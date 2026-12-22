import Foundation
import SwiftUI

/// État central : source active, contenus chargés, filtres.
@MainActor
final class AppModel: ObservableObject {

    @Published private(set) var items: [MediaItem] = [] {
        didSet { reindex() }
    }

    /// Index identifiant -> contenu.
    ///
    /// Il était jusqu'ici retrouvé par `items.first { $0.id == … }`, appelé
    /// pour CHAQUE ligne affichée (la ligne sait si elle est la chaîne en
    /// cours). Sur un portail de 16 000 contenus cela représentait des
    /// dizaines de millions de comparaisons par rendu : c'est la cause des
    /// saccades et des figements en naviguant dans la liste. Un dictionnaire
    /// répond en temps constant.
    private var index: [String: MediaItem] = [:]
    @Published private(set) var isLoading = false
    /// Avancement de la synchronisation en cours (0…1), affiché par la barre
    /// de progression plein écran de RootView.
    @Published private(set) var loadProgress: Double = 0
    /// Étape en cours (« Connexion… », « Chaînes… », « Terminé »).
    @Published private(set) var loadStage: String = ""
    @Published private(set) var status: String = ""
    @Published var errorMessage: String? = nil

    private var loadedSourceID: UUID?
    /// Numéro de la synchronisation courante. Chaque nouvelle demande
    /// l'incrémente : la plus récente gagne tout de suite, et l'ancienne
    /// s'arrête d'elle-même à son prochain point d'attente au lieu de retenir
    /// l'écran (c'était le « Mise à jour en attente… » qui restait affiché
    /// pendant tout l'import de la playlist précédente).
    private var generation = 0
    weak var log: LogStore?

    // Caches : avec 16 000 chaînes, recalculer le tri à chaque rendu saccadait l'interface.
    private var version = 0
    /// Incrémenté à chaque nouveau jeu de données : sert de clé de cache aux vues.
    var dataVersion: Int { version }
    private var filterCache: [String: [MediaItem]] = [:]
    private var categoryCache: [String: [Category]] = [:]
    /// Playlists déjà lues, gardées en mémoire : rebasculer sur l'une d'elles est
    /// instantané au lieu de re-télécharger 16 000 chaînes.
    private var sourceCache: [UUID: [MediaItem]] = [:]

    /// Liens de lecture déjà obtenus, par contenu.
    ///
    /// Le changement de chaîne coûtait 2,5 s sur ce portail : c'est le temps du
    /// `create_link` du portail, pas celui de l'image. Les box MAG demandent le
    /// lien de la chaîne suivante pendant que la chaîne en cours se lit ; on
    /// fait pareil (chaîne précédente et suivante), avec une validité courte
    /// car un lien de portail peut expirer.
    /// B4 : categories masquees par le filtre pays (vide = tout afficher).
    private var categoriesCacheesPays: Set<String> = []

    /// Categories a masquer, calculees sur la liste complete. Renvoie un
    /// ensemble vide si le filtre ne reconnait presque rien : mieux vaut
    /// tout afficher que vider la playlist.
    /// 2e : les 5 premieres categories dans l'ordre du serveur.
    nonisolated static func firstCategories(_ items: [MediaItem]) -> String {
        var vues: [String] = []
        var set = Set<String>()
        for item in items where !set.contains(item.category) {
            set.insert(item.category)
            vues.append("\(vues.count + 1).\(item.category)")
            if vues.count == 5 { break }
        }
        return vues.joined(separator: " | ")
    }

    nonisolated static func hiddenCountries(_ items: [MediaItem]) -> Set<String> {
        guard CountryFilter.isEnabled else { return [] }
        let noms = Set(items.map { $0.category })
        var cachees: Set<String> = []
        for nom in noms {
            // 2.51 : écartées ET non reconnues sont masquées ; seules les
            // catégories contenant un mot arabe/français restent visibles.
            if !CountryFilter.keep(category: nom) { cachees.insert(nom) }
        }
        return cachees
    }

    /// 3b : compteurs de l'accueil (films et series), calcules par le
    /// portail lui-meme (total_items d'une page 1). nil = « ... » a l'ecran,
    /// jamais « 0 ».
    @Published var vodTotal: Int? = nil
    @Published var seriesTotal: Int? = nil
    private var totauxCharges = false

    /// 3b : une requete par type, en arriere-plan, sans bloquer l'accueil.
    func loadHomeTotals(source: SourceConfig) async {
        guard source.kind == .stalker, loadedSourceID == source.id else { return }
        let cle = "totaux|\(source.id.uuidString)"
        if let cache = UserDefaults.standard.dictionary(forKey: cle),
           let date = cache["t"] as? Double,
           Date().timeIntervalSince1970 - date < 12 * 3600,
           let v = cache["vod"] as? Int, let s = cache["series"] as? Int {
            vodTotal = v
            seriesTotal = s
            totauxCharges = true
            Diagnostics.shared.home("films \(v) · series \(s) · source cache 12 h")
            return
        }
        guard !totauxCharges else { return }
        totauxCharges = true
        let debut = Date()
        let service = StalkerService(source: source)
        async let vod = service.page(type: "vod", genre: "", page: 1, genreName: "", forceNumber: false)
        async let ser = service.page(type: "series", genre: "", page: 1, genreName: "", forceNumber: false)
        let (v, s) = await (vod, ser)
        let ms = Date().timeIntervalSince(debut) * 1000
        guard loadedSourceID == source.id else { return }
        if v.total > 0 { vodTotal = v.total }
        if s.total > 0 { seriesTotal = s.total }
        UserDefaults.standard.set(["vod": vodTotal ?? 0, "series": seriesTotal ?? 0,
                                   "t": Date().timeIntervalSince1970], forKey: cle)
        Diagnostics.shared.home(String(format: "films %d · series %d · portail total_items · %.0f ms",
                                       vodTotal ?? -1, seriesTotal ?? -1, ms))
    }

    private var paysVersion = -1

    /// 2.51 : ordre exact du serveur. Le portail renvoie ses genres dans un
    /// ordre precis ; on le memorise pour ne plus trier alphabetiquement, et
    /// on garde aussi l'index d'origine de chaque contenu.
    private var genreIndex: [String: Int] = [:]
    private var genreOrdre: [String] = []
    private var itemIndex: [String: Int] = [:]
    /// 2.51 : ordre des genres du portail.
    private func majOrdreGenres(_ noms: [String]) {
        guard !noms.isEmpty else { return }
        genreOrdre = noms
        var table: [String: Int] = [:]
        for (i, nom) in noms.enumerated() where table[nom] == nil { table[nom] = i }
        genreIndex = table
        categoryCache.removeAll()
    }
    /// 2.51 : chaines epinglees, mises a jour par RootView depuis LibraryStore.
    var pinnedIDs: Set<String> = []

    /// Recalcule une seule fois par version de catalogue.
    private func ensureCountryFilter() {
        guard paysVersion != version else { return }
        paysVersion = version
        guard !items.isEmpty else { return }
        // Pas de publication ici : cette fonction est appelee pendant le calcul
        // d'une vue. Le rapport est ecrit par commitLive.
        categoriesCacheesPays = Self.hiddenCountries(items)
    }

    private var prefetchedLinks: [String: (url: String, at: Date)] = [:]
    /// Requêtes de préchargement en cours, par contenu : annulées dès qu'on
    /// zappe ailleurs, sinon un zap rapide laisse dix requêtes inutiles.
    private var prefetchTasks: [String: Task<Void, Never>] = [:]
    private let prefetchValidity: TimeInterval = 60

    // MARK: Chargement

    /// `startup` = lancement de l'application : on affiche le catalogue local
    /// tel quel, même s'il date de plus de 12 h ou s'il est incomplet, et on
    /// ne lance JAMAIS de synchronisation bloquante. Le réseau (chaînes) se
    /// rafraîchit en silence derrière. Seul « Resynchroniser » (force) ou un
    /// ajout de playlist déclenche la barre de progression.
    /// 2.84 rapide : vrai si le catalogue local est récent et exploitable
    /// sans aller toucher au portail. C'est ce qui permet à un retour sur une
    /// playlist déjà lue d'être instantané et sans barre de progression.
    static func hasFreshCatalog(_ id: UUID, completeOK: Bool = true) -> Bool {
        if CatalogCache.neverCompleted(id) && !completeOK { return false }
        return CatalogCache.isFresh(id)
    }

    func load(source: SourceConfig?, settings: AppSettings, force: Bool = false,
              startup: Bool = false) async {
        guard let source else {
            items = []
            errorMessage = "Aucune source configurée. Ajoute une playlist pour commencer."
            return
        }
        let keywords = SettingsStore.adultKeywords
        let adult = settings.adultFilter
        if !force, loadedSourceID == source.id {
            // Source inchangée au démarrage : essayer de charger depuis le
            /// disque immédiatement. Si le cache disque est vide, on charge
            /// les sections (live/vod/series) depuis les plists enregistrés.
            if items.isEmpty {
                await loadSectionsFromDisk(source: source, adult: adult, keywords: keywords)
            }
            // Si le cache disque a fourni du contenu, l'afficher tout de suite
            // et éviter le réseau (c'est ce qui rend le redémarrage instantané).
            if !items.isEmpty {
                return
            }
            // Sinon on continue vers le chargement normal (cache incomplet,
            /// première lancement, etc.)
        }

        // Changement de playlist : si elle a déjà été lue, on l'affiche
        // immédiatement depuis la mémoire, puis on rafraîchit en arrière-plan.
        // Fait AVANT le contrôle « chargement en cours », sinon une bascule
        // demandée pendant une synchronisation attendait la fin de celle-ci.
        if loadedSourceID != source.id {
            // Bascule de playlist : une synchronisation encore en vol sur
            // l'ancienne source ne doit plus publier ses données ni laisser
            // son écran de progression. On garde les caches mémoire des
            // playlists précédentes (3 max) pour un retour instantané.
            generation += 1
            isLoading = false
            loadProgress = 0
            loadStage = ""
            errorMessage = nil
            if let ancienne = loadedSourceID, !items.isEmpty {
                sourceCache[ancienne] = items
            }
            // 1) mémoire vive, 2) catalogue écrit sur le disque lors de l'ajout.
            // Le disque est ce qui rend le changement de playlist instantané
            // même après une relance de l'application.
            //
            // Les deux lectures se font hors du thread d'affichage : décoder
            // 40 000 contenus sur le thread principal figeait l'image au
            // démarrage, ce qui donnait exactement l'impression inverse.
            if let warm = sourceCache[source.id], !warm.isEmpty {
                publish(warm, source: source)
            } else {
                // On retire tout de suite les chaînes de l'ancienne liste :
                // si la nouvelle n'a encore rien en local, l'écran de
                // synchronisation doit s'afficher au lieu de montrer les
                // chaînes de l'ancienne playlist sous le nom de la nouvelle.
                items = []
                version += 1
                filterCache.removeAll()
                categoryCache.removeAll()
                await loadSectionsFromDisk(source: source, adult: adult, keywords: keywords)
            }
            loadedSourceID = items.isEmpty ? nil : source.id
        }

        // Catalogue local assez récent : on garde ce qui est affiché et on ne
        // retélécharge pas tout le portail à chaque lancement. C'est ce qui rend
        // l'ouverture de l'application et le changement de liste instantanés ;
        // une synchronisation forcée (bouton ou ajout de liste) passe outre.
        // Une copie locale jamais complétée (direct seul, films et séries
        // absents) ne doit PAS être considérée comme « à jour » : c'est ce qui
        // laissait l'onglet Films vide pendant trois heures, sans le moindre
        // essai de synchronisation. On la complète donc tout de suite.
        let incomplet = source.kind == .stalker && CatalogCache.neverCompleted(source.id)
        let frais = CatalogCache.isFresh(source.id) && !incomplet
        if !force, !items.isEmpty {
            loadedSourceID = source.id
            log?.info("SOURCE", "Catalogue local affiché immédiatement : portail non interrogé")
            Diagnostics.shared.sync("cache local affiche · rafraichissement en arriere-plan")
            // Le cache est affiché tout de suite ; la liste des chaînes est
            // rafraîchie derrière, sans jamais bloquer l'écran.
            if source.kind == .stalker {
                Task { await self.refreshLiveInBackground(source: source, settings: settings) }
                // 3b : compteurs d'accueil en arrière-plan, jamais bloquants.
                // Lancés avec un délai réduit pour ne pas retarder la
                // première chaîne : sur ce portail une requête bloque les autres.
                Task {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    guard self.loadedSourceID == source.id else { return }
                    await self.loadHomeTotals(source: source)
                }
                return
            }
            // Xtream / M3U : copie locale récente ou démarrage → rien à faire.
            // Copie plus ancienne → mise à jour silencieuse (sans overlay).
            if startup || frais { return }
        }
        if incomplet, !items.isEmpty {
            Diagnostics.shared.sync("direct deja en cache · films et series a completer")
        }

        // Dernier essai raté il y a peu (portail momentanément muet) : on garde
        // la liste affichée et on réessaiera plus tard. Sans ce garde-fou,
        // chaque allumage relançait un import complet.
        if !force, !items.isEmpty, !CatalogCache.shouldRetry(source.id) {
            loadedSourceID = source.id
            log?.info("SOURCE", "Synchronisation reportée (échec récent du portail)")
            Diagnostics.shared.sync("reportee (echec recent du portail)")
            return
        }

        // La dernière playlist demandée gagne immédiatement : on incrémente le
        // numéro de synchronisation. Toute synchronisation plus ancienne
        // s'arrête à son prochain point d'attente au lieu de bloquer l'écran
        // (« Mise à jour en attente… » restait affiché pendant tout l'import).
        let silencieux = !force && !items.isEmpty
        generation += 1
        let myGeneration = generation
        if !silencieux {
            isLoading = true
            loadProgress = 0.05
            loadStage = "Connexion à \(source.displayName)…"
        }
        errorMessage = nil
        // Liste déjà affichée depuis le disque : on ne recouvre pas l'écran
        // par « Connexion… », la mise à jour se fait discrètement derrière.
        if items.isEmpty {
            status = "Connexion à \(source.displayName)…"
        }
        log?.info("SOURCE", "Synchronisation de \(source.displayName) (\(source.kind.title))")
        CatalogCache.noteAttempt(source.id)
        let syncStart = Date()

        do {
            var loaded: [MediaItem] = []
            loadProgress = max(loadProgress, 0.12)
            loadStage = "Téléchargement de la playlist…"
            // Le catalogue n'est écrit sur le disque qu'une fois complet. Sans
            // cela, un import interrompu après le direct laissait sur le disque
            // une liste sans films ni séries, considérée comme récente pendant
            // 12 h : les films semblaient avoir disparu.
            var persist = true
            switch source.kind {
            case .xtream:
                var service = XtreamService(source: source)
                service.useHLS = settings.useHLS
                do {
                    loaded = try await service.loadAll()
                    loadProgress = max(loadProgress, 0.65)
                    loadStage = "Analyse du catalogue…"
                } catch {
                    // Plan B : certains panneaux répondent mal à l'API JSON mais
                    // servent très bien leur playlist get.php. On tente avant d'abandonner.
                    var fallback = source
                    fallback.kind = .m3u
                    fallback.m3uURL = "\(trimServer(source.server))/get.php?username=\(enc(source.username))&password=\(enc(source.password))&type=m3u_plus&output=ts"
                    if let alt = try? await M3UService(source: fallback).load(), !alt.isEmpty {
                        loaded = alt
                        log?.info("SOURCE", "API Xtream muette : playlist M3U de secours utilisée")
                    } else {
                        throw error
                    }
                }
            case .m3u:
                loaded = try await M3UService(source: source).load()
                loadProgress = max(loadProgress, 0.65)
                loadStage = "Analyse du catalogue…"
            case .stalker:
                // 1) Le direct seul est affiché dès qu'il arrive : l'écran est
                //    utilisable en quelques secondes, même avec un catalogue
                //    énorme. 2) Les films et les séries suivent derrière et
                //    remplacent la liste une fois complets.
                let service = StalkerService(source: source)
                let liveStart = Date()

                // 1) Cache des chaînes (dossier Caches) : affiché tout de suite,
                //    avant tout réseau. Une seule requête réseau suit, en
                //    arrière-plan, et remplace la liste si elle aboutit.
                var chaines: [MediaItem] = []
                loadProgress = max(loadProgress, 0.30)
                loadStage = "Lecture du cache des chaînes…"
                if let cache = await LiveCache.load(source.id) {
                    chaines = cache.items
                    // 2.51 : ordre des genres conserve entre deux lancements.
                    majOrdreGenres(LiveCache.genreOrder(for: source.id))
                    publish(chaines, source: source)
                    Diagnostics.shared.live(String(format: "cache %.0f min · %d chaînes",
                                                   cache.age / 60, chaines.count))
                    loadProgress = max(loadProgress, 0.40)
                }

                // 2) get_all_channels en UNE requête (≈ 545 Ko gzip), les
                //    catégories du direct en parallèle. Décodage JSON sur un
                //    thread utility, groupement par tv_genre_id en un passage.
                loadProgress = max(loadProgress, 0.45)
                loadStage = "Téléchargement des chaînes…"
                // 2.55 : le delai est porte par la requete elle-meme
                // (Http.probe, 15 s au lieu de 60). Une course de taches ici
                // aurait expose LiveLoad a des contraintes de concurrence.
                let direct = await service.liveFast()
                loadProgress = max(loadProgress, 0.80)
                loadStage = "Mise à jour des chaînes…"
                let liveDone = Date()

                // EPG fluide : des que les chaines arrivent, le prechargement du
                // guide part immediatement (guide global + 20 premieres chaines),
                // pour que le plein ecran ait le guide des l'ouverture.
                Task { @MainActor in
                    let canaux = direct.items.prefix(20).map { item -> (id: String, numero: Int) in
                        (id: item.id.hasPrefix("stk-") ? String(item.id.dropFirst(4)) : item.id, numero: item.number)
                    }
                    await EpgLive.shared.charger(source: source)
                    await EpgStore.precharger(source: source, canaux: canaux)
                }
                Diagnostics.shared.live(String(format: "net %.2fs · dec %.0f ms · groupes %.0f ms · %d Ko · gzip %@ · %d ch. · %d genres · 1re cat %.2fs",
                                               direct.networkMs / 1000, direct.decodeMs, direct.groupMs,
                                               direct.bytes / 1024, direct.gzip ? "oui" : "non",
                                               direct.items.count, direct.groups.count,
                                               direct.networkMs / 1000 + direct.decodeMs / 1000))
                if !direct.items.isEmpty {
                    chaines = direct.items
                    LiveCache.save(chaines, genres: direct.genreNames, for: source.id)
                    LiveCache.saveGenreOrder(direct.genreOrder, for: source.id)
                    majOrdreGenres(direct.genreOrder)
                }
                guard myGeneration == generation else { return }
                loaded = chaines
                if !chaines.isEmpty {
                    // Publication immédiate, sans filtre : les filtres ne
                    // s'appliquent plus à 12 196 chaînes au lancement, ils
                    // s'appliquent ensuite, en arrière-plan, par catégorie.
                    await commitLive(chaines, source: source, settings: settings)
                    loadProgress = max(loadProgress, 0.95)
                    loadStage = "Finalisation…"
                }
                // VOD et séries ne sont PLUS téléchargées en entier.
                //
                // Mesuré sur ce portail : 14 titres par page, 27 148 films
                // (1 939 pages) et 9 108 séries. L'import complet prenait deux
                // heures et, surtout, saturait le portail : create_link du zap
                // passait de 2 s à 47 s pendant qu'il tournait.
                //
                // Les onglets Films et Séries chargent désormais page par page,
                // à la demande (PagedCatalog), comme STBEmu. Le direct, lui,
                // reste entièrement en cache : liste complète, démarrage immédiat.
                Diagnostics.shared.sync(String(format: "live %.1fs (%d) · vod et series a la demande",
                                               liveDone.timeIntervalSince(liveStart), chaines.count))
                persist = true
                log?.info("SOURCE", "VOD et séries page par page (\(chaines.count) chaînes en cache)")
            }

            // Une playlist plus récente a été demandée entre-temps : cette
            // synchronisation n'écrase plus ce qui est affiché.
            guard myGeneration == generation else { return }
            if source.kind != .stalker {
                Diagnostics.shared.sync(String(format: "import %.1fs (%d contenus)",
                                               Date().timeIntervalSince(syncStart), loaded.count))
            }
            if source.kind == .stalker {
                // Le direct est déjà écrit et publié par commitLive : un
                // second passage refiltrait 12 196 chaînes pour rien.
                Diagnostics.shared.sync("direct pret · vod et series a la demande")
            } else {
                await commit(loaded, source: source, settings: settings,
                             persist: persist, complete: persist)
            }
        } catch {
            guard myGeneration == generation else { return }
            // Échec noté : la prochaine tentative attendra de plus en plus
            // longtemps au lieu de repartir à chaque démarrage.
            CatalogCache.noteFailure(source.id)
            // Une playlist déjà lue reste affichée : un simple échec réseau ne
            // doit pas vider l'écran. On note seulement que la mise à jour a
            // échoué, la liste locale reste utilisable.
            if sourceCache[source.id] == nil, items.isEmpty {
                // Le disque garde le catalogue brut : on le repasse par les
                // filtres, sinon un échec réseau réafficherait les contenus
                // masqués par les réglages.
                let raw = await CatalogCache.loadAsync(for: source.id)
                let visible = raw.isEmpty ? [] : await Self.applyFilters(raw, adult: adult, keywords: keywords)
                if visible.isEmpty { clearDisplay() } else {
                    sourceCache[source.id] = visible
                    publish(visible, source: source)
                }
            }
            if items.isEmpty {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                status = "Échec du chargement"
            } else {
                status = "\(items.count) contenus (hors ligne)"
            }
            log?.error("SOURCE", "Échec \(source.displayName) : \(errorMessage ?? "inconnu")")
        }

        // Seule la synchronisation la plus récente rend la main au bouton :
        // une synchronisation abandonnée ne doit pas éteindre l'indicateur de
        // celle qui la remplace.
        if myGeneration == generation {
            if !silencieux {
                loadProgress = 1
                loadStage = "Terminé"
                isLoading = false
            }
        }
    }
    /// Relit le catalogue local **section par section**.
    ///
    /// Trois raisons, toutes mesurées sur l'appareil :
    /// 1. le direct arrive en premier : l'écran est utilisable en quelques
    ///    centaines de millisecondes au lieu d'attendre les 71 368 contenus
    ///    (1 556 ms de décodage d'un bloc) ;
    /// 2. le résultat **déjà filtré** est relu tel quel quand les règles n'ont
    ///    pas changé — plus de 9 051 ms de filtrage à chaque démarrage ;
    /// 3. si un filtrage est nécessaire, il se fait hors du thread d'affichage
    ///    et seulement sur la section concernée.
    private func loadSectionsFromDisk(source: SourceConfig, adult: Bool,
                                       keywords: [String]) async {
        let signature = CatalogCache.filterSignature(adult: adult, keywords: keywords)
        let depart = Date()
        var accumules: [MediaItem] = []
        var filtreMs = 0.0
        var filtreFait = false
        var brutLive = 0

        for (position, kind) in [ContentKind.live, .vod, .series].enumerated() {
            if Task.isCancelled { return }
            var section: [MediaItem] = []
            if let deja = await CatalogCache.loadFiltered(source.id, kind: kind, signature: signature) {
                section = deja
            } else {
                let brut = await CatalogCache.loadSection(source.id, kind)
                if position == 0 { brutLive = brut.count }
                if !brut.isEmpty {
                    let t = Date()
                    section = await Self.applyFilters(brut, adult: adult, keywords: keywords)
                    filtreMs += Date().timeIntervalSince(t)
                    filtreFait = true
                    // Enregistré pour le prochain lancement : c'est ce qui rend
                    // le démarrage suivant instantané même avec 71 368 contenus.
                    CatalogCache.saveFiltered(section, for: source.id, kind: kind,
                                              signature: signature)
                }
            }
            guard !section.isEmpty else { continue }

            if position == 0 {
                // Direct seul : on affiche tout de suite.
                accumules = section
                sourceCache[source.id] = accumules
                publish(accumules, source: source)
                Diagnostics.shared.cache(ms: Date().timeIntervalSince(depart) * 1000,
                                         count: section.count)
                if filtreFait {
                    Diagnostics.shared.filters(ms: filtreMs * 1000,
                                               kept: section.count, total: brutLive)
                } else {
                    Diagnostics.shared.filtersCached(section.count)
                }
            } else {
                accumules.append(contentsOf: section)
                sourceCache[source.id] = accumules
                publish(accumules, source: source)
            }
        }

        guard !accumules.isEmpty else {
            clearDisplay()
            return
        }
    }

    /// Applique les filtres, met l'écran à jour et écrit le catalogue sur le
    /// disque.
    ///
    /// Appelée plusieurs fois pendant une synchronisation Stalker : d'abord le
    /// direct, puis les films et les séries. L'écran n'attend donc jamais la fin
    /// du téléchargement complet — c'est ce qui le rendait « interminable ».
    private func commit(_ loaded: [MediaItem], source: SourceConfig, settings: AppSettings,
                        persist: Bool = true, complete: Bool = true) async {
        // Le catalogue part sur le disque **tel que le portail l'a rendu** :
        // on garde toutes les infos, donc changer un filtre ne demande plus de
        // retélécharger la playlist entière.
        if persist { CatalogCache.save(loaded, for: source.id, complete: complete) }

        // Filtrage hors du thread d'affichage : sur 40 000 contenus, ce travail
        // sur le thread principal figeait l'image plusieurs secondes.
        let keywords = SettingsStore.adultKeywords
        let visible = await Self.applyFilters(loaded, adult: settings.adultFilter, keywords: keywords)

        publish(visible, source: source)
        // Résultat filtré conservé sur le disque : au prochain lancement, la
        // section est relue telle quelle, sans repasser par les 200 marqueurs
        // de langue sur 71 368 contenus.
        let signature = CatalogCache.filterSignature(adult: settings.adultFilter,
                                                     keywords: keywords)
        for kind in ContentKind.allCases {
            CatalogCache.saveFiltered(visible, for: source.id, kind: kind, signature: signature)
        }
        // Mémorisé pour un retour instantané sur cette playlist.
        sourceCache[source.id] = visible
        if sourceCache.count > 3 {
            let others = sourceCache.keys.filter { $0 != source.id }
            for key in others {
                sourceCache.removeValue(forKey: key)
                if sourceCache.count <= 3 { break }
            }
        }
        let live = visible.lazy.filter { $0.kind == .live }.count
        let vod = visible.lazy.filter { $0.kind == .vod }.count
        let series = visible.lazy.filter { $0.kind == .series }.count
        log?.success("SOURCE", "\(live) chaînes, \(vod) films, \(series) séries importés depuis \(source.displayName)")
        let dropped = loaded.count - visible.count
        if dropped > 0 {
            log?.info("FILTRE", "\(visible.count) contenus conservés sur \(loaded.count) (\(dropped) retirés : filtre de zone du direct et filtre adulte)")
        }
    }

    /// Rafraîchissement silencieux : le cache est déjà à l'écran, la nouvelle
    /// liste des chaînes arrive quand elle arrive.
    private func refreshLiveInBackground(source: SourceConfig, settings: AppSettings) async {
        let direct = await StalkerService(source: source).liveFast()
        guard !direct.items.isEmpty, loadedSourceID == source.id else { return }
        Diagnostics.shared.live(String(format: "rafraichi · net %.2fs · dec %.0f ms · groupes %.0f ms · %d Ko · gzip %@ · %d ch.",
                                       direct.networkMs / 1000, direct.decodeMs, direct.groupMs,
                                       direct.bytes / 1024, direct.gzip ? "oui" : "non",
                                       direct.items.count))
        LiveCache.save(direct.items, genres: direct.genreNames, for: source.id)
        LiveCache.saveGenreOrder(direct.genreOrder, for: source.id)
        majOrdreGenres(direct.genreOrder)
        await commitLive(direct.items, source: source, settings: settings)
    }

    /// Direct : écrit sur le disque et publié **sans filtrage global**.
    ///
    /// Le filtre de zone retirait 6 932 chaînes sur 12 196 et coûtait 600 ms à
    /// chaque lancement. Il ne s'applique plus qu'après coup, en arrière-plan :
    /// l'écran est utilisable avant, et les chaînes ne disparaissent plus de la
    /// liste des catégories.
    private func commitLive(_ chaines: [MediaItem], source: SourceConfig,
                            settings: AppSettings) async {
        // 1e (2.51) : le filtre pays s'applique AVANT la mise en cache de la
        // liste affichee : les bouquets etrangers ne sont plus ecrits. La
        // reponse brute reste dans LiveCache, donc un rafraichissement avec
        // « Tout afficher » les retrouve.
        // 2.51 : on evalue le filtre PAR CATEGORIE (quelques dizaines) et non
        // par chaine (12 196) : c'est ce qui prenait une dizaine de secondes.
        var gardees: [MediaItem]
        if CountryFilter.isEnabled {
            var autorisees = Set<String>()
            for categorie in Set(chaines.map { $0.category }) where CountryFilter.keep(category: categorie) {
                autorisees.insert(categorie)
            }
            gardees = chaines.filter { autorisees.contains($0.category) }
            // 2.55 : garde-fou. Un portail dont les libelles ne
            // contiennent ni mot arabe ni mot francais perdait TOUT
            // (zero live). Si le filtre vide la liste, on le neutralise
            // pour cette source, et le diag le dit.
            if gardees.isEmpty {
                gardees = chaines
                Diagnostics.shared.countryFilter("filtre pays neutralise : aucune categorie reconnue sur cette source")
            }
        } else {
            gardees = chaines
        }
        CatalogCache.save(gardees, for: source.id, complete: true)
        categoriesCacheesPays = Self.hiddenCountries(chaines)
        Diagnostics.shared.countryFilter(CountryFilter.report(chaines.map { $0.category }))
        publish(gardees, source: source)
        sourceCache[source.id] = gardees
        Diagnostics.shared.order("serveur · \(Set(gardees.map { $0.category }).count) categories · \(Self.firstCategories(gardees))")
        let keywords = SettingsStore.adultKeywords
        let visible = await Self.applyFilters(chaines, adult: settings.adultFilter, keywords: keywords)
        guard !Task.isCancelled else { return }
        if visible.count != chaines.count {
            publish(visible, source: source)
            sourceCache[source.id] = visible
            Diagnostics.shared.filters(ms: 0, kept: visible.count, total: chaines.count)
        } else {
            Diagnostics.shared.filters(ms: 0, kept: chaines.count, total: chaines.count)
        }
    }

    /// Met l'écran à jour en un seul passage : contenus, index, caches des vues
    /// et compteurs. Aucun filtre ici — le travail lourd est fait avant, hors
    /// du thread principal.
    private func publish(_ visible: [MediaItem], source: SourceConfig) {
        items = visible
        // 2b : index d'origine de chaque contenu, tel que recu du portail.
        var table: [String: Int] = [:]
        table.reserveCapacity(visible.count)
        for (i, item) in visible.enumerated() where table[item.id] == nil { table[item.id] = i }
        itemIndex = table
        version += 1
        filterCache.removeAll()
        categoryCache.removeAll()
        loadedSourceID = source.id
        let live = visible.lazy.filter { $0.kind == .live }.count
        let vod = visible.lazy.filter { $0.kind == .vod }.count
        let series = visible.lazy.filter { $0.kind == .series }.count
        status = "\(live) chaînes · \(vod) films · \(series) séries"
        Diagnostics.shared.catalog(live: live, vod: vod, series: series, source: source.displayName)
    }

    private func clearDisplay() {
        items = []
        version += 1
        filterCache.removeAll()
        categoryCache.removeAll()
        status = ""
    }

    /// Applique le filtre adulte puis le filtre de zone, sur un thread de fond.
    /// `nonisolated` : rien ici ne touche à l'état publié de l'écran.
    nonisolated static func applyFilters(_ raw: [MediaItem], adult: Bool,
                                         keywords: [String]) async -> [MediaItem] {
        await Task.detached(priority: .userInitiated) {
            var list = raw
            if adult {
                // 2.68 : mots courts (« 18 ») compares en mots entiers.
                list = list.filter { item in
                    let haystack = (item.name + " " + item.category).lowercased()
                    let mots = Set(haystack.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
                    return !keywords.contains { mot in mot.count <= 4 ? mots.contains(mot) : haystack.contains(mot) }
                }
            }
            // Le filtre de zone (France + monde arabe) ne concerne QUE le
            // direct : c'est une liste de bouquets. Sur les films et les
            // séries il écartait des titres entiers à cause du nom de leur
            // catégorie (« VOD ITALIE », « US MOVIES »…), ce qui vidaient les
            // onglets Films et Séries. Toute la VOD est donc gardée, sans
            // limite, comme demandé.
            return list.filter { item in
                item.kind == .live ? LiveLanguageFilter.keep(item) : true
            }
        }.value
    }

    // Le regroupement de « miroirs » (chaînes de même nom) a été supprimé : il
    // fabriquait de fausses adresses de secours qui faisaient échouer la
    // lecture (« Lecture impossible / Autre flux 5/6 »).

    func reset() {
        items = []
        version += 1
        filterCache.removeAll()
        categoryCache.removeAll()
        loadedSourceID = nil
        status = ""
        sourceCache.removeAll()
    }

    // MARK: Accès

    func items(kind: ContentKind) -> [MediaItem] {
        items.filter { $0.kind == kind }
    }

    func item(id: String) -> MediaItem? {
        if let known = index[id] { return known }
        // Index pas encore construit (ou contenu arrivé entre-temps) : on
        // répond quand même, sans jamais renvoyer un contenu d'une autre liste.
        return items.first { $0.id == id }
    }

    /// Reconstruit l'index. Appelé une fois par nouveau jeu de données
    /// seulement, jamais à l'affichage.
    private func reindex() {
        var table = [String: MediaItem](minimumCapacity: items.count)
        for entry in items { table[entry.id] = entry }
        index = table
    }

    /// 2.51 : les chaines epinglees viennent de LibraryStore.
    func setPinned(_ ids: Set<String>) {
        guard ids != pinnedIDs else { return }
        pinnedIDs = ids
        version += 1
        filterCache.removeAll()
        categoryCache.removeAll()
    }

    func categories(kind: ContentKind, hidden: [String], sort: ChannelSortMode, radio: TvRadioFilter) -> [Category] {
        let key = "c|\(kind.rawValue)|\(sort.rawValue)|\(radio.rawValue)|\(version)|\(hidden.count)"
        if let cached = categoryCache[key] { return cached }
        var counts: [String: Int] = [:]
        // 2a : ordre d'apparition dans la reponse du portail. Le premier
        // passage suffit ; aucun tri alphabetique n'intervient plus.
        var apparition: [String: Int] = [:]
        for item in filtered(kind: kind, sort: sort, radio: radio) {
            counts[item.category, default: 0] += 1
            if apparition[item.category] == nil { apparition[item.category] = apparition.count }
        }
        // 2.51 : ordre EXACT du portail (index du genre), plus jamais
        // alphabetique. Les genres inconnus du portail passent a la fin.
        let result = counts
            .filter { !hidden.contains($0.key) }
            .map { Category(name: $0.key, count: $0.value) }
            .sorted { a, b in
                let ia = genreIndex[a.name] ?? apparition[a.name] ?? Int.max
                let ib = genreIndex[b.name] ?? apparition[b.name] ?? Int.max
                if ia != ib { return ia < ib }
                return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }
        if categoryCache.count > 24 { categoryCache.removeAll() }
        categoryCache[key] = result
        return result
    }

    func filtered(kind: ContentKind, sort: ChannelSortMode = .original, radio: TvRadioFilter = .all) -> [MediaItem] {
        let key = "f|\(kind.rawValue)|\(sort.rawValue)|\(radio.rawValue)|\(version)"
        if let cached = filterCache[key] { return cached }
        // 2.50i : le masquage doit aussi s'appliquer quand le direct vient du
        // cache disque (aucun commit ne l'avait calcule) : c'est pour cela que
        // les bouquets etrangers restaient visibles au demarrage.
        ensureCountryFilter()
        var list = items.filter { $0.kind == kind }
        if kind == .live, !categoriesCacheesPays.isEmpty {
            list = list.filter { !categoriesCacheesPays.contains($0.category) }
        }
        if kind == .live {
            switch radio {
            case .tvOnly: list = list.filter { !$0.isRadio }
            case .radioOnly: list = list.filter { $0.isRadio }
            case .all: break
            }
        }
        switch sort {
        case .original:
            // 2b : ordre exact du tableau renvoye par get_all_channels.
            list.sort { (itemIndex[$0.id] ?? Int.max) < (itemIndex[$1.id] ?? Int.max) }
        case .nameAsc:
            list.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .nameDesc:
            list.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedDescending }
        case .favoritesFirst:
            break
        }
        // 2.51 : « Deplacer en haut » sur une chaine ecrit `pinned`, mais
        // rien ne le lisait : la chaine ne bougeait pas. Les epinglees
        // remontent en tete, dans l'ordre du serveur pour le reste.
        if kind == .live, !pinnedIDs.isEmpty {
            let tete = list.filter { pinnedIDs.contains($0.id) }
            if !tete.isEmpty {
                let reste = list.filter { !pinnedIDs.contains($0.id) }
                list = tete + reste
            }
        }
        if filterCache.count > 12 { filterCache.removeAll() }
        filterCache[key] = list
        return list
    }

    func search(_ query: String, favoritesOnly: Bool, library: LibraryStore) -> [MediaItem] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var pool = items
        if favoritesOnly { pool = pool.filter { library.isFavorite($0.id) } }
        guard !needle.isEmpty else { return Array(pool.prefix(120)) }
        // 2.53 : `lowercased()` allouait une nouvelle chaine pour CHAQUE
        // element, a chaque recherche. On compare directement, sans casse ni
        // accent : « e » trouve « é », et plus aucune allocation par element.
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return pool.filter {
            $0.name.range(of: needle, options: options) != nil
                || $0.category.range(of: needle, options: options) != nil
        }
    }

    /// Retrouve une chaîne par son numéro (saisie au pavé numérique).
    func channel(number: Int) -> MediaItem? {
        items.first { $0.kind == .live && $0.number == number }
    }

    /// Demande en tâche de fond le lien de la chaîne suivante et précédente.
    ///
    /// C'est exactement ce que fait une box MAG : elle prépare le lien du
    /// voisin pendant la lecture. Ici, le `create_link` du portail prenait
    /// 2,5 s sur 3 s de changement de chaîne ; préchargé, il ne reste que
    /// l'ouverture du flux. Aucun échec n'est signalé : au pire le lien
    /// manque et le zapping repart par le chemin normal.
    private func prefetchLinks(around item: MediaItem, source: SourceConfig) {
        guard source.kind == .stalker else { return }
        // D7 : le reglage est reellement respecte, et la raison d'un envoi
        // nul est visible dans le diag.
        let actif = UserDefaults.standard.object(forKey: "prefetchLinks") == nil
            || UserDefaults.standard.bool(forKey: "prefetchLinks")
        guard actif else {
            Diagnostics.shared.prefetchNote("desactive")
            return
        }
        let sort = SettingsStoreRef.current?.settings.sortMode ?? .original
        // Deux chaînes avant, deux après : c'est ce qui couvre un zap en rafale
        // sans ouvrir dix requêtes sur le portail.
        var cibles: [MediaItem] = []
        var curseur = item
        for _ in 0..<2 {
            guard let suivant = nextChannel(after: curseur, sort: sort),
                  suivant.id != item.id else { break }
            cibles.append(suivant)
            curseur = suivant
        }
        curseur = item
        for _ in 0..<2 {
            guard let precedent = previousChannel(before: curseur, sort: sort),
                  precedent.id != item.id else { break }
            cibles.append(precedent)
            curseur = precedent
        }

        if cibles.isEmpty {
            Diagnostics.shared.prefetchNote("aucun voisin")
            return
        }
        let avecCmd = cibles.filter { (($0.resolveCmd ?? "").isEmpty == false) }
        Diagnostics.shared.prefetchNote("\(avecCmd.count)/\(cibles.count) voisin(s) avec cmd")
        let voulus = Set(cibles.map { $0.id })
        // Zap rapide : les préchargements devenus inutiles sont annulés.
        let obsoletes = prefetchTasks.keys.filter { !voulus.contains($0) }
        for cle in obsoletes {
            prefetchTasks[cle]?.cancel()
            prefetchTasks.removeValue(forKey: cle)
        }
        for cible in cibles {
            guard let cmd = cible.resolveCmd, !cmd.isEmpty,
                  prefetchedLinks[cible.id] == nil,
                  prefetchTasks[cible.id] == nil else { continue }
            let tache = Task.detached(priority: .utility) {
                guard !Task.isCancelled,
                      let brut = try? await StalkerService(source: source)
                        .resolve(cmd: cmd, type: cible.kind == .live ? "itv" : (cible.kind == .series ? "series" : "vod")) else {
                    await MainActor.run { Diagnostics.shared.prefetchNote("create_link vide") }
                    return
                }
                if Task.isCancelled { return }
                let adresse = StreamAddress.normalize(brut) ?? brut
                guard StreamAddress.isHTTP(adresse) else {
                    await MainActor.run { Diagnostics.shared.prefetchNote("adresse refusee") }
                    return
                }
                await MainActor.run {
                    self.prefetchedLinks[cible.id] = (adresse, Date())
                    self.prefetchTasks.removeValue(forKey: cible.id)
                    Diagnostics.shared.prefetchSent()
                }
            }
            prefetchTasks[cible.id] = tache
        }
    }

    func nextChannel(after item: MediaItem, sort: ChannelSortMode) -> MediaItem? {
        let list = filtered(kind: .live, sort: sort)
        guard let index = list.firstIndex(where: { $0.id == item.id }) else { return nil }
        return list[(index + 1) % max(list.count, 1)]
    }

    func previousChannel(before item: MediaItem, sort: ChannelSortMode) -> MediaItem? {
        let list = filtered(kind: .live, sort: sort)
        guard let index = list.firstIndex(where: { $0.id == item.id }) else { return nil }
        return list[(index - 1 + list.count) % max(list.count, 1)]
    }

    /// 2.84 : zapping restreint aux chaînes favorites.
    /// Quand l'utilisateur a lancé une chaîne depuis l'onglet FAVORIS,
    /// le zap ne circule que parmi les chaînes live en favori.
    func nextFavoriteChannel(after item: MediaItem, library: LibraryStore) -> MediaItem? {
        let list = filtered(kind: .live, sort: .original)
        let favList = list.filter { library.isFavorite($0.id) }
        guard let index = favList.firstIndex(where: { $0.id == item.id }) else {
            // Si la chaîne courante n'est pas dans les favoris, on revient au premier favori
            return favList.first
        }
        guard favList.count > 1 else { return nil }
        return favList[(index + 1) % favList.count]
    }

    func previousFavoriteChannel(before item: MediaItem, library: LibraryStore) -> MediaItem? {
        let list = filtered(kind: .live, sort: .original)
        let favList = list.filter { library.isFavorite($0.id) }
        guard let index = favList.firstIndex(where: { $0.id == item.id }) else {
            return favList.last
        }
        guard favList.count > 1 else { return nil }
        return favList[(index - 1 + favList.count) % favList.count]
    }

    // MARK: Lecture

    /// Toutes les adresses réellement tentables pour un contenu, la meilleure d'abord.
    func playableURLs(for item: MediaItem) async throws -> [String] {
        guard let source = SettingsStoreRef.source(for: item.sourceID) else {
            // Aucune source retrouvée : on ne rend que des adresses réellement
            // lisibles, jamais une commande de portail.
            return item.candidates().compactMap { StreamAddress.normalize($0) }
        }
        if item.needsResolve, source.kind == .stalker, let cmd = item.resolveCmd {
            // Lien déjà obtenu pour cette chaîne (préchargé pendant la lecture
            // de la précédente) : on le rend sans aucun aller-retour portail.
            if item.kind == .live, let connu = prefetchedLinks[item.id],
               Date().timeIntervalSince(connu.at) < prefetchValidity {
                prefetchedLinks.removeValue(forKey: item.id)
                Diagnostics.shared.zapPrefetched(true)
                return [connu.url]
            }
            if item.kind == .live { Diagnostics.shared.zapPrefetched(false) }
            // create_link change de type selon le contenu : « itv » pour une
            // chaîne, « vod » pour un film, « series » pour une série.
            let typeStalker = item.kind == .live ? "itv" : (item.kind == .series ? "series" : "vod")
            // Sur le direct, la box ouvre la session de lecture avant de
            // demander le lien : sans elle le CDN répond 403 / « Operation
            // Stopped » alors que `create_link` a bien rendu une adresse.
            // Session déjà réveillée il y a moins de 45 s (zapping en rafale) :
            // on la rafraîchit sans bloquer, au lieu d'ajouter un aller-retour
            // devant chaque changement de chaîne.
            if typeStalker == "itv" {
                let portail = StalkerService(source: source)
                if StalkerService.recentInit(for: source.id) {
                    Task { await portail.watchdog(init: true) }
                } else {
                    await portail.watchdog(init: true)
                }
            }
            let resolved: String
            do {
                resolved = try await StalkerService(source: source).resolve(cmd: cmd, type: typeStalker)
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                // Filet de sécurité pour le direct : quand le portail ne
                // fabrique aucun lien mais que sa commande est déjà une adresse
                // de flux complète, elle reste lisible telle quelle.
                guard typeStalker == "itv", !Task.isCancelled,
                      let direct = StreamAddress.normalize(cmd) else {
                    log?.error("LECTURE", "\(item.name) · \(message)")
                    throw error
                }
                log?.info("LECTURE", "\(item.name) · lien direct (create_link muet) : \(StreamAddress.masked(direct))")
                resolved = direct
            }
            let address = StreamAddress.normalize(resolved) ?? resolved
            log?.info("LECTURE", "\(item.name) · lien du portail : \(StreamAddress.masked(address))")
            if typeStalker == "itv" {
                prefetchLinks(around: item, source: source)
            }
            // udp / rtsp / rtmp : AVPlayer les refuse (-1002), libVLC les lit.
            // Aucune variante d'extension n'a de sens sur ces schémas.
            if !StreamAddress.isHTTP(address) { return [address] }
            // Le direct Stalker est du MPEG-TS brut, servi après une
            // redirection 302 vers un serveur d'arêtes. AVPlayer ne lit pas
            // ce type de flux et échoue sur « Operation Stopped » (affiché
            // « le serveur a interrompu le flux »). TVVLCKit, déjà embarqué
            // pour les MKV, le lit nativement. Une seule adresse : inutile de
            // fabriquer des variantes .m3u8/.ts, elles répondent vide ici.
            if item.kind == .live { return [address] }
            // Beaucoup de portails MAG renvoient une adresse sans extension :
            // l'Apple TV refuse alors de démarrer. On propose les formes usuelles.
            if splitExtension(address) != nil {
                return streamVariants(for: item, base: address)
            }
            var list = [address]
            if !address.lowercased().hasSuffix(".m3u8") { list.append(address + ".m3u8") }
            if !address.lowercased().hasSuffix(".ts") { list.append(address + ".ts") }
            return list
        }

        let annoncee = item.candidates().first ?? item.url
        let base = StreamAddress.normalize(annoncee) ?? annoncee
        let variants = streamVariants(for: item, base: base)
        return variants.isEmpty ? item.candidates().compactMap { StreamAddress.normalize($0) } : variants
    }

    /// Variantes d'adresse autour de l'adresse annoncée.
    ///
    /// Direct : beaucoup de panneaux ne servent qu'en `.ts` alors que l'app
    /// demande `.m3u8` (et inversement) — d'où un écran noir sur toutes les
    /// chaînes. Films et séries : le conteneur annoncé est fréquemment faux.
    func streamVariants(for item: MediaItem, base: String) -> [String] {
        guard let parts = splitExtension(base) else { return base.isEmpty ? [] : [base] }
        let announced = parts.ext.lowercased()
        var exts: [String] = []
        switch item.kind {
        case .live:
            exts = [announced, "m3u8", "ts"]
        case .vod, .series:
            // Conteneur que l'Apple TV ne décode pas : le fournisseur a annoncé
            // lui-même un MKV, donc c'est cette adresse-là qu'il sert. Elle part
            // en tête et libVLC la lit telle quelle (pas de conversion).
            let unreadable = ["mkv", "avi", "divx", "flv", "wmv", "rar", "iso"]
            if unreadable.contains(announced) {
                exts = [announced, "mp4", "m4v", "ts"]
            } else {
                exts = [announced, "mp4", "m4v", "ts"]
            }
            if !item.extensionHint.isEmpty { exts.append(item.extensionHint) }
            exts.append(contentsOf: ["mp4", "mkv", "avi", "m4v", "mov", "ts"])
        }
        var result: [String] = []
        for ext in exts where !ext.isEmpty {
            let candidate = "\(parts.stem).\(ext)"
            if !result.contains(candidate) { result.append(candidate) }
        }
        // Dernier recours : certains panneaux servent le fichier sans extension
        // et décident du format par l'en-tête Content-Type.
        let bare = parts.stem
        if !bare.isEmpty, !result.contains(bare) { result.append(bare) }
        return result.isEmpty ? [base] : result
    }

    /// Sépare « …/film.mkv » en (« …/film », « mkv »). Refuse de couper un nom
    /// d'hôte ou un port : l'extension doit appartenir au dernier segment.
    private func splitExtension(_ address: String) -> (stem: String, ext: String)? {
        guard let dot = address.lastIndex(of: ".") else { return nil }
        let ext = String(address[address.index(after: dot)...])
        guard !ext.isEmpty, ext.count <= 5,
              ext.allSatisfy({ $0.isLetter || $0.isNumber }) else { return nil }
        let stem = String(address[..<dot])
        guard let slash = stem.lastIndex(of: "/"), stem.index(after: slash) < stem.endIndex else {
            return nil
        }
        return (stem, ext)
    }

    /// Choisit l'adresse à confier au lecteur pour un contenu.
    ///
    /// 1. une adresse déjà validée pour ce contenu repart en tête (zapping immédiat) ;
    /// 2. sinon les variantes sont interrogées en parallèle et la première qui
    ///    répond passe en tête ;
    /// 3. si aucune ne répond franchement (réseau lent), on rend la liste
    ///    complète au lecteur et on explique seulement le doute.
    /// - Parameter ignoreMemory: ignore l'adresse déjà validée. Utilisé par la
    ///   relance automatique : si elle ne marche plus, il faut re-sonder.
    func resolveStream(for item: MediaItem, library: LibraryStore?, ignoreMemory: Bool = false) async -> ResolvedStream {
        let urls: [String]
        do {
            urls = try await playableURLs(for: item)
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            return ResolvedStream(urls: [], detail: message)
        }
        guard !urls.isEmpty else {
            return ResolvedStream(urls: [], detail: "Aucune adresse pour ce contenu.")
        }

        // Direct Stalker : MPEG-TS brut. AVPlayer ne sait pas le démuxer et
        // renvoie « Operation Stopped » ; libVLC (TVVLCKit) en est capable.
        // On part directement sur VLC, sans sonde : inutile d'ouvrir plusieurs
        // connexions sur la chaîne juste avant de la lire.
        if item.kind == .live,
           let source = SettingsStoreRef.source(for: item.sourceID), source.kind == .stalker {
            log?.info("LECTURE", "\(item.name) · direct Stalker MPEG-TS · moteur libVLC")
            return ResolvedStream(urls: urls, detail: "", useVLC: true)
        }

        // Adresse d'un autre protocole (udp, rtsp, rtmp) : AVPlayer la refuse
        // en -1002, libVLC la lit. Inutile de sonder, on part sur VLC.
        if let first = urls.first, StreamAddress.requiresVLC(first) {
            let protocole = StreamAddress.scheme(of: first) ?? "?"
            log?.info("LECTURE", "\(item.name) · protocole \(protocole) · moteur libVLC")
            return ResolvedStream(urls: urls, detail: "", useVLC: true)
        }

        // Une adresse annoncée en .mkv / .avi / .wmv ne sera jamais lue par
        // AVFoundation, quelle que soit la version de tvOS. On la confie
        // directement à libVLC : aucune sonde à attendre, donc le film démarre
        // tout de suite. VLC lit aussi le MP4 et le HLS, ce choix ne peut pas
        // se tromper.
        let vlcExtensions = ["mkv", "avi", "divx", "flv", "wmv", "iso"]
        if let vlcAddress = urls.first(where: {
            vlcExtensions.contains(splitExtension($0)?.ext.lowercased() ?? "")
        }) {
            var ordered = [vlcAddress]
            ordered.append(contentsOf: urls.filter { $0 != vlcAddress })
            let label = splitExtension(vlcAddress)?.ext.uppercased() ?? "MKV"
            log?.info("LECTURE", "\(item.name) · \(label) · moteur libVLC")
            return ResolvedStream(urls: ordered, detail: "", useVLC: true)
        }

        if urls.count == 1 {
            return ResolvedStream(urls: urls, detail: "")
        }

        // Adresse déjà validée pour ce contenu : zapping immédiat, sans sonde.
        if !ignoreMemory, let known = library?.knownStream(for: item.id), urls.contains(known) {
            var reordered = urls.filter { $0 != known }
            reordered.insert(known, at: 0)
            return ResolvedStream(urls: reordered, detail: "")
        }

        let live = item.kind == .live
        // Un film ne se sonde pas comme une chaîne : interroger six variantes en
        // parallèle ouvre six connexions sur le MÊME titre, et beaucoup de
        // fournisseurs coupent alors la session (d'où « flux interrompu »).
        // On ne teste donc que la meilleure adresse ; les autres restent en
        // secours pour le lecteur, qui les essaie une par une.
        let probeTargets = live ? urls : Array(urls.prefix(1))
        var verdicts = await StreamProbe.scan(probeTargets)
        if !live, !verdicts.contains(where: { $0.usable || $0.format == .matroska }) {
            // Rien de clair sur la première variante : on interroge la forme
            // brute (sans extension), que beaucoup de portails servent en
            // réalité. Une seule requête de plus, et on saura si le fichier
            // est un MKV déguisé.
            if let bare = urls.last, !probeTargets.contains(bare) {
                verdicts += await StreamProbe.scan([bare])
            }
        }
        // Trace lisible dans le journal : sans elle, impossible de savoir si le
        // serveur refuse, renvoie du HTML ou sert un format non décodable.
        for verdict in verdicts {
            let state: String
            if verdict.outcome.isPlayable {
                state = "OK \(verdict.format.label)"
            } else if let code = verdict.outcome.code {
                state = "refus \(code)"
            } else {
                state = "sans réponse"
            }
            log?.info("SONDE", "\(item.name) · \(tailAddress(verdict.address)) · \(state)")
        }
        // On garde celles qui répondent ET que l'Apple TV sait décoder.
        let usable = verdicts.filter { $0.usable }
            .sorted { formatRank($0.format, live: live) < formatRank($1.format, live: live) }

        if let best = usable.first {
            library?.rememberStream(best.address, for: item.id)
            // Écarte les variantes que la sonde a explicitement refusées
            // (par exemple un `.ts` ajouté qui répond vide) : les réessayer à
            // chaque reprise retardait le retour de l'image. Les adresses
            // sans verdict clair restent, elles, en secours.
            let rejected = verdicts.filter { $0.outcome.code != nil }.map { $0.address }
            var ordered = [best.address]
            ordered.append(contentsOf: urls.filter { $0 != best.address && !rejected.contains($0) })
            log?.info("LECTURE", "\(item.name) · \(best.format.label) retenu")
            return ResolvedStream(urls: ordered, detail: "")
        }

        // Le serveur répond, mais en MKV. AVFoundation ne décode pas ce
        // conteneur : on ne renonce pas pour autant, on confie le fichier à
        // libVLC (TVVLCKit), embarqué dans l'application. L'adresse MKV passe
        // donc en tête et le lecteur sait qu'il doit changer de moteur.
        if let mkv = verdicts.first(where: { $0.outcome.isPlayable && $0.format == .matroska }) {            var ordered = [mkv.address]
            ordered.append(contentsOf: urls.filter { $0 != mkv.address })
            log?.info("LECTURE", "\(item.name) · MKV · moteur libVLC")
            return ResolvedStream(urls: ordered, detail: "", useVLC: true)
        }

        // L'adresse annoncée porte une extension qu'AVFoundation ne sait pas
        // ouvrir : même si la sonde n'a rien confirmé (serveur lent), on part
        // directement sur libVLC plutôt que d'échouer sur un format.
        let announcedExtension = splitExtension(item.candidates().first ?? "")?.ext.lowercased() ?? ""
        let vlcOnly = ["mkv", "avi", "divx", "flv", "wmv", "iso", "rar"]
        if vlcOnly.contains(announcedExtension) {
            return ResolvedStream(urls: urls, detail: "", useVLC: true)
        }

        // Rien n'est confirmé : on laisse quand même le lecteur essayer toutes
        // les adresses. Bloquer ici privait l'utilisateur de toute lecture
        // simplement parce que la sonde n'avait pas eu de réponse claire.
        if let code = verdicts.compactMap({ $0.outcome.code }).first {
            return ResolvedStream(urls: urls, detail: refusalReason(code))
        }
        return ResolvedStream(urls: urls, detail: "Adresse non confirmée par le serveur")
    }

    /// Fin d'adresse lisible dans le journal : « …/movie/user/pass/1234.mp4 ».
    private func tailAddress(_ raw: String) -> String {
        guard let url = URL(string: raw) else { return "" }
        let parts = url.pathComponents.filter { $0 != "/" }
        return parts.suffix(1).joined()
    }

    /// Priorité de format : on veut ce que le lecteur affiche le mieux.
    private func formatRank(_ format: StreamProbe.Format, live: Bool) -> Int {
        switch format {
        case .hls: return 0
        case .ts: return live ? 1 : 1
        case .mp4: return live ? 2 : 0
        case .other: return 3
        case .matroska: return 9
        case .unknown: return 4
        }
    }

    private func refusalReason(_ code: Int) -> String {
        switch code {
        case 401, 403:
            return "Le serveur refuse l'accès (code \(code)). Vérifie que l'abonnement est actif."
        case 404, 410:
            return "Ce fichier n'existe plus chez le serveur (code \(code))."
        case 500...599:
            return "Le serveur de ton fournisseur est momentanément en panne (code \(code))."
        default:
            return "Le serveur a répondu par une erreur \(code)."
        }
    }

    func details(for item: MediaItem) async -> MediaDetails {
        let needsDetails = (item.kind == .series || item.kind == .vod)
        guard needsDetails, let source = SettingsStoreRef.source(for: item.sourceID) else {
            return MediaDetails(plot: item.plot, year: item.year, rating: item.rating, cast: [], episodes: [])
        }
        // Portail Stalker : les saisons et les épisodes se demandent en deux
        // requêtes, l'identifiant du film étant porté par la fiche.
        if source.kind == .stalker {
            let movieID = item.seriesID > 0 ? String(item.seriesID) : String(item.xtreamID)
            var details = await StalkerService(source: source).seasonsAndEpisodes(movieID: movieID)
            if details.plot.isEmpty { details.plot = item.plot }
            if details.backdrop.isEmpty { details.backdrop = item.logo }
            return details
        }
        guard item.xtreamID > 0 else {
            return MediaDetails(plot: item.plot, year: item.year, rating: item.rating, cast: [], episodes: [])
        }
        let service = XtreamService(source: source)
        if item.kind == .series {
            return await service.seriesEpisodes(seriesID: item.xtreamID)
        }
        return await service.vodDetails(streamID: item.xtreamID)
    }

    func refreshEPG(for items: [MediaItem], source: SourceConfig?, limit: Int = 40) async {
        guard let source, source.kind == .xtream else { return }
        let service = XtreamService(source: source)
        var updated = self.items
        // 2.53 : deux corrections de fond.
        // 1. `self.items = updated` etait DANS la boucle : jusqu'a 40
        //    reconstructions de l'index complet (16 000 entrees) pour une
        //    seule actualisation EPG. On ecrit une seule fois, a la fin.
        // 2. `firstIndex(where:)` balayait tout le tableau pour chaque chaine.
        //    Une table de positions construite une fois repond en temps constant.
        var positions: [String: Int] = [:]
        positions.reserveCapacity(updated.count)
        for (i, entry) in updated.enumerated() where positions[entry.id] == nil {
            positions[entry.id] = i
        }
        var modifie = false
        for item in items.prefix(limit) where item.kind == .live && item.xtreamID > 0 {
            let info = await service.epg(streamID: item.xtreamID)
            guard let place = positions[item.id] else { continue }
            updated[place].currentProgram = info.current
            updated[place].nextProgram = info.next
            updated[place].epgStart = info.start
            updated[place].epgEnd = info.end
            modifie = true
        }
        if modifie { self.items = updated }
    }
}

/// Résultat de la préparation d'un flux avant lecture.
struct ResolvedStream {
    /// Adresses à essayer, la plus probable en tête.
    var urls: [String]
    /// Vide si l'adresse a été confirmée, sinon raison lisible du doute.
    var detail: String
    /// Vrai si le contenu doit être lu par libVLC (MKV, AVI, WMV…).
    var useVLC: Bool = false
}

// Petit accesseur global utilisé par le modèle (rempli par RootView).
@MainActor
enum SettingsStoreRef {
    static var current: SettingsStore?

    static func source(for id: UUID) -> SourceConfig? {
        current?.settings.sources.first { $0.id == id }
    }
}
