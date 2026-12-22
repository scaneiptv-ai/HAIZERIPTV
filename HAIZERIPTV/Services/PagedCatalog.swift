import Foundation
import SwiftUI

// MARK: - Genres du portail

/// Un genre tel que le portail le publie (`get_categories`).
struct PortalGenre: Identifiable, Codable, Hashable {
    var id: String
    var name: String
}

/// Liste des genres d'un type (« vod », « series »), gardée 12 h sur le
/// disque : c'est une requête de quelques Ko, mais elle ne doit pas être
/// refaite à chaque ouverture d'onglet.
@MainActor
final class GenreStore: ObservableObject {

    @Published private(set) var genres: [PortalGenre] = []
    @Published private(set) var ready = false

    private var loadedKey = ""
    private let lifetime: Double = 12 * 3600

    func load(source: SourceConfig, kind: ContentKind) async {
        let type = kind == .series ? "series" : "vod"
        let key = "\(source.id.uuidString)-\(type)"
        guard loadedKey != key else { return }
        loadedKey = key
        if let cached = readCache(source: source, type: type) {
            genres = cached.filter { CountryFilter.keep(category: $0.name) }
            ready = true
        }
        let frais = await StalkerService(source: source).genreList(type: type)
        guard !frais.isEmpty else {
            ready = true
            return
        }
        // 2.48 B4 : on ne garde que les catégories du monde arabe et de la
        // France ; les autres ne sont ni affichées ni préchargées.
        genres = frais.map { PortalGenre(id: $0.id, name: $0.name) }
            .filter { CountryFilter.keep(category: $0.name) }
        // 3a : preuve que toutes les categories du portail sont recues, et
        // combien le filtre en garde. « Tout afficher » doit donner
        // recu = affiche.
        let rapport = CountryFilter.report(frais.map { $0.name })
        Diagnostics.shared.catalogPage("\(type) : recu \(frais.count) · affiche \(genres.count) · \(rapport)")
        // 2.55 : si le filtre pays vide la liste des genres, on garde tout.
        if genres.isEmpty { genres = frais.map { PortalGenre(id: $0.id, name: $0.name) } }
        ready = true
        writeCache(source: source, type: type)
    }

    private func url(source: SourceConfig, type: String) -> URL? {
        guard let dir = CatalogCache.pagesFolder() else { return nil }
        return dir.appendingPathComponent("\(source.id.uuidString)-\(type)-genres.json")
    }

    private func readCache(source: SourceConfig, type: String) -> [PortalGenre]? {
        guard let url = url(source: source, type: type),
              let data = try? Data(contentsOf: url),
              let box = try? JSONDecoder().decode(Box.self, from: data),
              Date().timeIntervalSince(box.savedAt) < lifetime else { return nil }
        return box.genres.isEmpty ? nil : box.genres
    }

    private func writeCache(source: SourceConfig, type: String) {
        guard let url = url(source: source, type: type) else { return }
        let box = Box(savedAt: Date(), genres: genres)
        guard let data = try? JSONEncoder().encode(box) else { return }
        DispatchQueue.global(qos: .utility).async { try? data.write(to: url, options: .atomic) }
    }

    private struct Box: Codable {
        var savedAt: Date
        var genres: [PortalGenre]
    }
}

// MARK: - Catalogue par pages

/// Chargement d'une catégorie page par page, calqué sur STBEmu.
///
/// Mesuré sur ce portail : `get_ordered_list` rend `total_items = 27 148` et
/// `max_page_items = 14`, soit 1 939 pages de 6 à 7 Ko. Télécharger la
/// catégorie entière prenait deux heures et saturait le portail — le zap
/// passait de 2 s à 47 s. On ne demande donc que ce qui est regardé :
///
/// - page 1 à l'ouverture, affichée dès qu'elle arrive ;
/// - page suivante quand le focus approche de la fin des titres chargés ;
/// - saut direct à la page d'un index non chargé ;
/// - au maximum deux pages d'avance, une seule requête à la fois ;
/// - chaque page est gardée en mémoire **et** sur le disque (18 h).
@MainActor
final class PagedCatalog: ObservableObject {

    let source: SourceConfig
    let kind: ContentKind
    let genreID: String
    let genreName: String
    /// Recherche envoyée au portail (search=). Vide = pas de recherche.
    let search: String

    /// Titres chargés, à leur position réelle dans la catégorie. Les trous
    /// (index non encore reçus) restent vides et s'affichent en attente.
    @Published private(set) var slots: [MediaItem?] = []
    @Published private(set) var total: Int = 0
    @Published private(set) var perPage: Int = 0
    @Published private(set) var loadedPages: Int = 0
    @Published private(set) var lastError = ""

    private let service: StalkerService
    private let type: String
    /// 2.72 : sept jours. À 18 h, chaque redémarrage du lendemain
    /// réinitialisait tout le catalogue déjà chargé et l'app moulinait.
    private let cacheLifetime: Double = 7 * 24 * 3600
    private var queue: [Int] = []
    /// 2.73 : jusqu'à trois pages en vol en même temps. Une seule à la fois
    /// laissait l'utilisateur devant des vignettes « chargement… » quand il
    /// sautait au milieu d'une grosse catégorie : chaque page attendait la
    /// précédente. Le plafond global (4 requêtes) reste le garde-fou.
    private var running = 0
    private var stopped = false
    private var done: Set<Int> = []
    /// Nombre d'essais par page (2 maximum), pour ne pas laisser une page
    /// refusee par le portail en attente eternelle.
    private var attempts: [Int: Int] = [:]

    init(source: SourceConfig, kind: ContentKind, genreID: String, genreName: String,
         search: String = "") {
        self.source = source
        self.kind = kind
        self.genreID = genreID
        self.genreName = genreName
        self.search = search
        self.service = StalkerService(source: source)
        self.type = kind == .series ? "series" : "vod"
    }

    var pageCount: Int {
        perPage > 0 ? Int(ceil(Double(total) / Double(perPage))) : 0
    }

    /// Nombre de cases réellement rendues par la grille. Afficher 54 000
    /// vignettes d'un coup (même en LazyVGrid) fige le moteur de focus tvOS.
    /// On rend la page en cours + la suivante ; le focus sur la dernière case
    /// déclenche la page d'après, qui agrandit la fenêtre.
    var visibleCount: Int {
        guard total > 0 else { return 0 }
        guard perPage > 0 else { return min(total, 60) }
        let derniereChargee = (done.max() ?? 1)
        let fenetre = min(pageCount, derniereChargee + 1) * perPage
        return min(total, max(fenetre, perPage))
    }

    /// Page qui contient un index donné — le calcul de STBEmu :
    /// `p = (index / max_page_items) + 1`.
    func pageIndex(for index: Int) -> Int {
        perPage > 0 ? index / perPage + 1 : 1
    }

    func slot(_ index: Int) -> MediaItem? {
        guard index >= 0, index < slots.count else { return nil }
        return slots[index]
    }

    /// Démarrage : page 1 du disque (instantanée), puis page 1 fraîche.
    func start() async {
        guard slots.isEmpty, !stopped else { return }
        // Page 1 déjà préchargée au focus : affichage immédiat, sans requête.
        // Une recherche (`search` non vide) ne doit JAMAIS partir du cache
        // d'une catégorie non filtrée : elle montre directement les résultats
        // renvoyés par le portail.
        if search.isEmpty {
            if let memoire = Self.memoryPage(source: source.id, type: type, genre: genreID) {
                apply(memoire, page: 1, fromCache: true, origin: "memoire")
            } else if let disque = readCache(1) {
                apply(disque, page: 1, fromCache: true, origin: "disque")
            }
        }
        // Les trois requêtes d'accompagnement (années, abc, genres par alias)
        // partent EN MÊME TEMPS que la page 1 : elles servent aux filtres et
        // ne retardent jamais l'affichage de la liste.
        let service = self.service
        let type = self.type
        let genre = self.genreID
        let name = self.genreName
        // Une recherche n'a pas de filtres (annees / A-Z / alias) : inutile
        // d'occuper le portail avec trois requetes supplementaires.
        if search.isEmpty {
            Task {
                let aux = await service.categoryAux(type: type, genre: genre, genreName: name)
                guard !self.stopped else { return }
                Diagnostics.shared.cat(String(format: "annees %.0f ms (%d) · abc %.0f ms (%d) · alias %.0f ms",
                                              aux.years, aux.yearsCount, aux.abc, aux.abcCount, aux.alias))
            }
        }
        enqueue(1, urgent: true)
        restaurerCacheDisque()
    }

    /// 2.72 : au démarrage d'une catégorie, on relit du disque TOUTES les
    /// pages déjà chargées (pas seulement la page 1). Un redémarrage doit
    /// retrouver instantanément tout ce qui a déjà été vu : sans cela, se
    /// déplacer vers le bas de la liste redemandait chaque page au portail
    /// et l'app « moulinait » à chaque lancement.
    private func restaurerCacheDisque() {
        guard search.isEmpty else { return }
        // Lecture + décodage HORS du thread principal : plusieurs centaines de
        // pages ne doivent jamais figer la grille au lancement.
        let sourceID = source.id
        let type = self.type
        let genre = genreID
        let lifetime = cacheLifetime
        Task.detached(priority: .userInitiated) { [weak self] in
            var page = 1
            var lues: [(Int, StalkerService.PageResult)] = []
            while page <= 400 {
                guard let (result, _) = await Self.diskPage(source: sourceID, type: type,
                                                            genre: genre, page: page,
                                                            lifetime: lifetime) else { break }
                lues.append((page, result))
                page += 1
            }
            let restaurees = await MainActor.run { [weak self] () -> Int in
                guard let self, !self.stopped else { return 0 }
                var n = 0
                for (page, result) in lues {
                    guard !self.stopped else { return n }
                    if self.done.contains(page) { continue }
                    _ = self.apply(result, page: page, fromCache: true, origin: "disque")
                    n += 1
                }
                if n > 1 {
                    Diagnostics.shared.catalogPage("\(self.type) \(self.genreID) : \(n) pages restaurées du disque, affichage immédiat")
                }
                return n
            }
            _ = restaurees
            // Une fois le disque vidé dans la grille, on continue en tâche de
            // fond : le catalogue se remplit tout seul, page après page.
            await MainActor.run { [weak self] in
                self?.prefond()
            }
        }
    }

    /// Préchargement de fond : la prochaine page manquante part SEULEMENT
    /// quand la file d'affichage est vide (le focus a toujours la priorité)
    /// et que le portail respire. Résultat : au fil de la session, tout le
    /// catalogue arrive en cache — et le prochain démarrage est instantané,
    /// jusqu'en bas de la liste.
    private func prefond() {
        guard !stopped, search.isEmpty else { return }
        Task { [weak self] in
            while let self, !self.stopped {
                // La moindre demande du focus passe devant : on attend.
                if !self.queue.isEmpty || Self.inFlight >= 4 {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    continue
                }
                guard let page = self.premierePageManquante() else { return }
                let essai = self.attempts[page, default: 0]
                Self.inFlight += 1
                let result = await self.service.page(type: self.type, genre: self.genreID,
                                                     page: page, genreName: self.genreName,
                                                     search: self.search,
                                                     forceNumber: essai >= 1)
                Self.inFlight -= 1
                guard !self.stopped else { return }
                let ok = self.apply(result, page: page, fromCache: false)
                if !ok {
                    self.attempts[page, default: 0] += 1
                    if (self.attempts[page] ?? 0) >= 3 { return }
                }
                // Une page à la fois, 300 ms d'écart : le zap reste prioritaire.
                try? await Task.sleep(nanoseconds: 300_000_000)
            }
        }
    }

    /// La plus petite page de la catégorie encore absente de la grille.
    private func premierePageManquante() -> Int? {
        let maxPage = pageCount
        guard maxPage > 0 else { return nil }
        var page = 1
        while page <= maxPage, done.contains(page) { page += 1 }
        return page <= maxPage ? page : nil
    }

    /// Appelé par le focus de la grille. C'est l'index qui décide, pas un
    /// événement de défilement : un saut de 400 lignes doit demander la bonne
    /// page tout de suite.
    func ensureFocus(index: Int) {
        guard !stopped, total > 0, perPage > 0, index >= 0, index < total else { return }
        let page = pageIndex(for: index)
        if slot(index) == nil {
            // Saut direct (molette rapide, bas de liste) : la page demandée
            // ET les deux suivantes partent en même temps — trois requêtes en
            // vol au lieu d'une file qui mouline derrière la télécommande.
            enqueue(page, urgent: true)
            enqueue(page + 1, urgent: true)
            enqueue(page + 2, urgent: true)
            return
        }
        guard let last = lastLoadedIndex else { return }
        // Moins de 5 titres restants : on demande la page suivante, et rien de
        // plus (deux pages d'avance au maximum). Le plafond est deja tenu par
        // enqueue() : inutile d'ajouter un test sur queue.count, qui bloquait
        // la demande quand deux pages etaient deja en attente.
        enqueue(page + 1, urgent: false)
        if index >= last - 5 {
            enqueue(page + 2, urgent: false)
        }
    }

    /// Quitter la catégorie : plus aucune requête ne part.
    func stop() {
        stopped = true
        queue.removeAll()
    }

    private var lastLoadedIndex: Int? {
        slots.lastIndex { $0 != nil }
    }

    // MARK: File d'attente (une requête à la fois)

    private func enqueue(_ page: Int, urgent: Bool) {
        guard !stopped else { return }
        let maxPage = pageCount
        if maxPage > 0 {
            guard page >= 1, page <= maxPage else { return }
        } else {
            guard page == 1 else { return }
        }
        guard !done.contains(page) else { return }
        if urgent {
            queue.removeAll { $0 == page }
            queue.insert(page, at: 0)
        } else if !queue.contains(page) {
            // Plafond : jamais plus de deux pages au-delà de la dernière reçue.
            let loadedPage = lastLoadedIndex.map { pageIndex(for: $0) } ?? 1
            guard page <= loadedPage + 2 else { return }
            queue.append(page)
        }
        pump()
    }

    /// Une seule requête a la fois par catalogue (`running`), et un plafond
    /// global de 4 requetes tous catalogues confondus. Le plafond ne doit
    /// JAMAIS bloquer la file : si le quota est pris, on reessaie dans 250 ms
    /// au lieu d'abandonner la page (c'etait la cause des vignettes
    /// « chargement… » definitives).
    private func pump() {
        guard running < 3, !stopped, !queue.isEmpty else { return }
        if Self.inFlight >= 4 {
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard let self, !self.stopped else { return }
                self.pump()
            }
            return
        }
        let page = queue.removeFirst()
        let essai = attempts[page, default: 0]
        running += 1
        Self.inFlight += 1
        Task {
            let result = await self.service.page(type: self.type, genre: self.genreID,
                                                 page: page, genreName: self.genreName,
                                                 search: self.search,
                                                 forceNumber: essai >= 1)
            Self.inFlight -= 1
            guard !self.stopped else {
                self.running -= 1
                return
            }
            let accepte = self.apply(result, page: page, fromCache: false)
            self.running -= 1
            if !accepte, self.attempts[page, default: 0] < 2 {
                // Page refusee (portail muet, tri refuse, ou liste vide alors
                // qu'il annonce des titres) : on retente, avec sortby=number
                // au deuxieme essai. Sans cela les vignettes restaient en
                // « chargement… » pour toujours.
                self.attempts[page, default: 0] += 1
                let n = self.attempts[page] ?? 1
                Task { [weak self] in
                    try? await Task.sleep(nanoseconds: UInt64(900_000_000) * UInt64(n))
                    guard let self, !self.stopped else { return }
                    self.enqueue(page, urgent: true)
                }
            }
            self.pump()
        }
    }

    // MARK: Application d'une page

    /// Applique une page recue. Renvoie `false` si la page doit etre
    /// redemandee (portail muet, ou liste vide alors qu'il annonce des titres).
    @discardableResult
    private func apply(_ result: StalkerService.PageResult, page: Int, fromCache: Bool,
                       origin: String = "portail") -> Bool {
        if result.failed {
            lastError = search.isEmpty
                ? "page \(page) : portail muet"
                : "aucun resultat pour « \(search) » (search= non gere ?)"
            report(page: page, result: result, fromCache: fromCache, origin: origin)
            return false
        }
        // Page recue mais vide : le portail annonce un total et ne rend aucune
        // ligne. Ne pas la marquer « faite » — c'est exactement ce qui laissait
        // toutes les vignettes en « chargement… » sur les gros catalogues.
        if result.items.isEmpty, !fromCache {
            lastError = total > 0 || result.total > 0
                ? "page \(page) : aucune ligne recue (\(max(total, result.total)) titres annonces)"
                : "aucun titre dans cette categorie"
            report(page: page, result: result, fromCache: fromCache, origin: origin)
            return total == 0 && result.total == 0
        }
        if result.total > 0 { total = result.total }
        if result.perPage > 0 { perPage = result.perPage }
        if perPage <= 0 { perPage = max(result.items.count, 1) }
        if total < perPage { total = max(total, result.items.count) }

        var next = slots
        if next.count < total {
            next.append(contentsOf: Array<MediaItem?>(repeating: nil, count: total - next.count))
        } else if next.count > total {
            next.removeLast(next.count - total)
        }
        let base = (page - 1) * perPage
        for (offset, item) in result.items.enumerated() where base + offset < next.count {
            next[base + offset] = item
        }
        slots = next
        done.insert(page)
        loadedPages = done.count
        report(page: page, result: result, fromCache: fromCache, origin: origin)
        if !fromCache { writeCache(page) }
        if !fromCache, search.isEmpty {
            Self.keepMemory(Self.memoryKey(source.id, type, genreID), result)
        }
        return true
    }

    /// Ligne de diagnostic demandée : numéro de page, temps de réponse, taille
    /// reçue, nombre de titres, total annoncé, pages chargées sur le total.
    private func report(page: Int, result: StalkerService.PageResult, fromCache: Bool,
                        origin: String) {
        let ko = String(format: "%.1f", Double(result.bytes) / 1024)
        let etat: String
        if fromCache {
            etat = origin
        } else if result.failed {
            etat = "echec"
        } else {
            etat = String(format: "%.0f ms", result.ms)
        }
        let pages = pageCount > 0 ? String(pageCount) : "?"
        var auj = 0
        var hier = 0
        for item in result.items {
            guard let date = AddedDate.parse(item.addedRaw) else { continue }
            if Calendar.current.isDateInToday(date) { auj += 1 }
            if Calendar.current.isDateInYesterday(date) { hier += 1 }
        }
        let champ = result.dateField.isEmpty ? (result.dateRaw.isEmpty ? "date absente" : "date: added") : "date: \(result.dateField)"
        // E1 : category_id demandée / reçue, clé de cache, et les trois
        // premières cartes (id, nom, fin de l'URL d'affiche).
        let cle = Self.diskURL(source: source.id, type: type, genre: genreID, page: page)?
            .lastPathComponent ?? "-"
        let trois = result.items.prefix(3).map {
            "\($0.id)|\($0.name.prefix(16))|\(String($0.logo.suffix(30)))"
        }.joined(separator: " ; ")
        let premierID = result.items.first?.id ?? ""
        let recue = fromCache ? "cache" : (result.categoryID.isEmpty ? "?" : result.categoryID)
        let doublon = !Self.dernierFilm.isEmpty && Self.dernierFilm == premierID
            && Self.dernierTotal != total
        if page == 1 {
            Self.dernierFilm = premierID
            Self.dernierTotal = total
        }
        Diagnostics.shared.page("\(type) cat \(genreID)/\(recue) · p\(page)/\(pages) · \(etat) · \(ko) Ko · \(result.items.count) titres · total \(total) · \(perPage)/page · \(loadedPages) p · \(Self.inFlight) vol · \(auj) auj · \(hier) hier · \(champ) \(result.dateRaw) · tri \(result.sortby) · cle \(cle) · 3: \(trois)\(doublon ? " · ALERTE DOUBLON" : "")")
    }

    // MARK: Cache disque

    // MARK: Cache disque et mémoire (partagés avec le préchargement)

    private static var memory: [String: StalkerService.PageResult] = [:]
    private static var memoryOrder: [String] = []
    /// Requêtes en vol, toutes catégories confondues : plafond 6.
    private(set) static var inFlight = 0
    /// Détection de doublon entre deux catégories (E1).
    private static var dernierFilm = ""
    private static var dernierTotal = 0

    static func memoryKey(_ source: UUID, _ type: String, _ genre: String) -> String {
        "\(source.uuidString)|\(type)|\(genre)"
    }

    static func memoryPage(source: UUID, type: String, genre: String) -> StalkerService.PageResult? {
        memory[memoryKey(source, type, genre)]
    }

    private static func keepMemory(_ key: String, _ result: StalkerService.PageResult) {
        memory[key] = result
        memoryOrder.removeAll { $0 == key }
        memoryOrder.append(key)
        while memoryOrder.count > 24 {
            let vieux = memoryOrder.removeFirst()
            memory.removeValue(forKey: vieux)
        }
    }

    nonisolated static func diskURL(source: UUID, type: String, genre: String, page: Int) -> URL? {
        guard let dir = CatalogCache.pagesFolder() else { return nil }
        let g = genre.isEmpty ? "all" : genre
        return dir.appendingPathComponent("\(source.uuidString)-\(type)-\(g)-added-p\(page).json")
    }

    /// 2.72 : nonisolated — la restauration du cache au démarrage relit des
    /// centaines de pages depuis une tâche détachée ; décoder sur le thread
    /// principal figeait la grille.
    nonisolated static func diskPage(source: UUID, type: String, genre: String, page: Int,
                         lifetime: Double = 18 * 3600) -> (page: StalkerService.PageResult, age: Double)? {
        guard let url = diskURL(source: source, type: type, genre: genre, page: page),
              let data = try? Data(contentsOf: url),
              let box = try? JSONDecoder().decode(Box.self, from: data) else { return nil }
        let age = Date().timeIntervalSince(box.savedAt)
        guard age < lifetime else { return nil }
        if let cid = box.categoryID, cid != genre { return nil }
        var result = StalkerService.PageResult()
        result.items = box.items
        result.total = box.total
        result.perPage = box.perPage
        return result.items.isEmpty ? nil : (result, age)
    }

    nonisolated static func writeDisk(_ result: StalkerService.PageResult, source: UUID, type: String,
                          genre: String, page: Int) {
        guard result.perPage > 0 || !result.items.isEmpty,
              let url = diskURL(source: source, type: type, genre: genre, page: page) else { return }
        let perPage = result.perPage > 0 ? result.perPage : result.items.count
        let box = Box(page: page, categoryID: genre, total: result.total, perPage: perPage,
                      savedAt: Date(), items: result.items)
        guard let data = try? JSONEncoder().encode(box) else { return }
        DispatchQueue.global(qos: .utility).async { try? data.write(to: url, options: .atomic) }
    }

    /// Précharge la page 1 d'une catégorie **avant le clic** (focus sur la
    /// pastille). Résultat gardé en mémoire puis sur disque, affiches des six
    /// premiers titres chargées derrière.
    static func prefetch(source: SourceConfig, kind: ContentKind,
                         genreID: String, genreName: String) async {
        let type = kind == .series ? "series" : "vod"
        let key = memoryKey(source.id, type, genreID)
        if memory[key] != nil { return }
        if let disque = diskPage(source: source.id, type: type, genre: genreID, page: 1) {
            keepMemory(key, disque.page)
            return
        }
        guard inFlight < 6 else { return }
        inFlight += 1
        let result = await StalkerService(source: source).page(type: type, genre: genreID,
                                                              page: 1, genreName: genreName)
        inFlight -= 1
        guard !result.failed, !result.items.isEmpty else { return }
        keepMemory(key, result)
        writeDisk(result, source: source.id, type: type, genre: genreID, page: 1)
        // Affiches des six premiers titres : prêtes au clic.
        for item in result.items.prefix(6) where !item.logo.isEmpty {
            _ = await ImageStore.shared.image(item.logo)
        }
    }

    private func cacheURL(_ page: Int) -> URL? {
        Self.diskURL(source: source.id, type: type, genre: genreID, page: page)
    }

    private func readCache(_ page: Int) -> StalkerService.PageResult? {
        guard search.isEmpty else { return nil }
        return Self.diskPage(source: source.id, type: type, genre: genreID, page: page,
                             lifetime: cacheLifetime)?.page
    }

    private func writeCache(_ page: Int) {
        guard search.isEmpty, perPage > 0 else { return }
        let base = (page - 1) * perPage
        guard base < slots.count else { return }
        let slice = slots[base..<min(base + perPage, slots.count)].compactMap { $0 }
        guard !slice.isEmpty else { return }
        var result = StalkerService.PageResult()
        result.items = slice
        result.total = total
        result.perPage = perPage
        Self.writeDisk(result, source: source.id, type: type, genre: genreID, page: page)
    }

    private struct Box: Codable {
        var page: Int
        var categoryID: String? = nil
        var total: Int
        var perPage: Int
        var savedAt: Date
        var items: [MediaItem]
    }
}
