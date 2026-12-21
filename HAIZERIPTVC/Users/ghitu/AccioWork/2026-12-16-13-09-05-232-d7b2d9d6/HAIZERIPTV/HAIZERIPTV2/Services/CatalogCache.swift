import Foundation

/// Catalogue conservé sur le disque, playlist par playlist, **section par
/// section** (direct, films, séries).
///
/// Trois formats ont été essayés et mesurés sur l'appareil :
/// - JSON : lisible, mais 71 368 contenus demandaient plusieurs secondes ;
/// - PropertyList binaire entier : 1 556 ms de lecture/décodage d'un bloc ;
/// - sections séparées (ce fichier) : le direct seul se décode en quelques
///   centaines de millisecondes, films et séries suivent en arrière-plan.
///
/// On garde en plus le résultat **déjà filtré**, avec une signature (version
/// des règles + qualité du filtre). Si la signature n'a pas changé, le
/// lancement ne refiltre rien du tout : c'est la correction des 9 051 ms de
/// filtrage mesurés à chaque démarrage.
///
/// Sur tvOS, `Application Support` refuse la création de sous-dossier pour une
/// application installée hors App Store : le dossier est donc choisi par une
/// écriture de test réelle, et non par une vérification d'existence.
enum CatalogCache {

    /// État de la copie locale. C'est lui qui décide si l'application rouvre
    /// son catalogue sans réseau, ou si elle relance un import.
    struct Meta: Codable {
        var savedAt: Date
        /// Faux quand les films et les séries manquaient encore à l'appel.
        var complete: Bool
        var live: Int
        var vod: Int
        var series: Int
        var total: Int
        /// Dernière tentative de synchronisation (réussie ou non).
        var attemptAt: Date? = nil
        /// Échecs consécutifs : sert au délai d'attente qui double à chaque fois.
        var failures: Int = 0
        /// Ce que le disque a répondu à la dernière écriture.
        var note: String = ""
        /// Empreinte des règles de filtrage du dernier enregistrement filtré.
        var filterSignature: String = ""
        /// Nombre de contenus conservés par les filtres, par section.
        var kept: [String: Int] = [:]
    }

    /// File d'écriture **série** : l'ordre compte. Le catalogue brut est écrit
    /// avant le résultat filtré ; sur une file concurrente, l'enregistrement du
    /// brut pouvait arriver après et effacer la signature du filtre, ce qui
    /// relançait un filtrage complet au démarrage suivant.
    private static let writeQueue = DispatchQueue(label: "haizer.catalog.writes", qos: .utility)

    /// Dernière erreur d'écriture, pour l'affichage à l'écran.
    private(set) static var lastWriteNote = "aucune ecriture"

    /// Dossier retenu et nom du dossier parent (« Caches », « Library »…).
    private static var resolvedFolder: URL? = nil
    private(set) static var folderNote = "dossier non teste"

    /// Cherche le premier dossier où l'application peut réellement écrire.
    ///
    /// Chaque emplacement est testé par une écriture réelle, pas par une simple
    /// vérification d'existence.
    private static func resolveFolder() -> URL? {
        if let resolvedFolder { return resolvedFolder }
        let fm = FileManager.default
        var bases: [URL] = []
        for dossier in [FileManager.SearchPathDirectory.applicationSupportDirectory,
                        .documentDirectory, .cachesDirectory] {
            if let base = fm.urls(for: dossier, in: .userDomainMask).first {
                bases.append(base)
            }
        }
        bases.append(URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true))
        bases.append(URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
            .appendingPathComponent("Library", isDirectory: true))
        bases.append(URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true))

        var refus: [String] = []
        for base in bases {
            let dir = base.appendingPathComponent("Catalogues", isDirectory: true)
            do {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                let temoin = dir.appendingPathComponent("temoin.txt")
                try Data("ok".utf8).write(to: temoin, options: .atomic)
                try? fm.removeItem(at: temoin)
                resolvedFolder = dir
                folderNote = "dossier \(base.lastPathComponent)"
                lastWriteNote = "dossier pret (\(base.lastPathComponent))"
                return dir
            } catch {
                let message = String(error.localizedDescription.prefix(60))
                refus.append("\(base.lastPathComponent) : \(message)")
            }
        }
        folderNote = "aucun dossier inscriptible"
        lastWriteNote = "aucun dossier inscriptible · " + refus.joined(separator: " | ")
        return nil
    }

    private static var folder: URL? { resolveFolder() }

    /// Version du format. La changer fait ignorer les catalogues écrits par une
    /// version précédente ; les anciens formats restent lus en secours.
    private static let version = "v6"

    private static func name(_ kind: ContentKind) -> String {
        switch kind {
        case .live: return "live"
        case .vod: return "vod"
        case .series: return "series"
        }
    }

    private static func sectionFile(_ id: UUID, _ kind: ContentKind) -> URL? {
        folder?.appendingPathComponent("\(id.uuidString)-\(version)-\(name(kind)).plist")
    }

    private static func filteredFile(_ id: UUID, _ kind: ContentKind) -> URL? {
        folder?.appendingPathComponent("\(id.uuidString)-\(version)-filtre-\(name(kind)).plist")
    }

    private static func metaURL(for id: UUID) -> URL? {
        folder?.appendingPathComponent("\(id.uuidString)-\(version)-meta.json")
    }

    /// Anciens catalogues d'un seul bloc, lus une seule fois après mise à jour.
    private static func legacyFiles(for id: UUID) -> [URL] {
        guard let dir = folder else { return [] }
        var urls: [URL] = []
        for v in ["v4", "v3"] {
            urls.append(dir.appendingPathComponent("\(id.uuidString)-\(v).plist"))
            urls.append(dir.appendingPathComponent("\(id.uuidString)-\(v).json"))
        }
        urls.append(dir.appendingPathComponent("\(id.uuidString)-v2.json"))
        return urls
    }

    // MARK: Lecture

    static func has(_ id: UUID) -> Bool {
        for kind in ContentKind.allCases {
            if let url = sectionFile(id, kind), FileManager.default.fileExists(atPath: url.path) {
                return true
            }
        }
        return legacyFiles(for: id).contains { FileManager.default.fileExists(atPath: $0.path) }
    }

    static func meta(for id: UUID) -> Meta? {
        guard let url = metaURL(for: id), let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Meta.self, from: data)
    }

    /// Vrai quand la copie locale n'a jamais abouti à un catalogue complet.
    ///
    /// Distingue « partiel parce que l'import est en cours » de « complet mais
    /// ancien ». Sur le portail, un import interrompu après le direct laissait
    /// une copie partielle considérée comme fraîche pendant 3 h : l'onglet
    /// Films restait vide pendant ce temps, sans aucun essai de synchronisation.
    static func neverCompleted(_ id: UUID) -> Bool {
        guard let meta = meta(for: id) else { return true }
        return !meta.complete
    }

    /// Vrai si le catalogue local est assez récent pour être affiché tel quel.
    static func isFresh(_ id: UUID, hours: Double = 12, incompleteHours: Double = 3) -> Bool {
        if let meta = meta(for: id) {
            let age = Date().timeIntervalSince(meta.savedAt)
            return age < (meta.complete ? hours : incompleteHours) * 3600
        }
        return false
    }

    /// Vrai si une nouvelle tentative a du sens maintenant (attente doublante).
    static func shouldRetry(_ id: UUID, minimumDelay: Double = 900) -> Bool {
        guard let meta = meta(for: id), let attempt = meta.attemptAt, meta.failures > 0 else {
            return true
        }
        let delay = min(minimumDelay * pow(2, Double(meta.failures - 1)), 21600)
        return Date().timeIntervalSince(attempt) >= delay
    }

    /// Une seule section, décodée hors du thread d'affichage.
    static func loadSection(_ id: UUID, _ kind: ContentKind) async -> [MediaItem] {
        await Task.detached(priority: .userInitiated) { section(id, kind) }.value
    }

    /// Temps de la dernière lecture, séparés : le disque d'un côté, le
    /// décodage de l'autre. Les deux n'ont pas le même remède (format de
    /// fichier contre structure à décoder), et l'écran de diagnostic les
    /// affiche distinctement.
    private static let timingLock = NSLock()
    private static var readMsTotal: Double = 0
    private static var decodeMsTotal: Double = 0

    static var lastReadMs: Double {
        timingLock.lock(); defer { timingLock.unlock() }
        return readMsTotal
    }

    static var lastDecodeMs: Double {
        timingLock.lock(); defer { timingLock.unlock() }
        return decodeMsTotal
    }

    /// Les compteurs sont écrits depuis les tâches de fond : sans verrou, la
    /// lecture sur le thread principal affichait « 0 » alors que le disque
    /// avait bien travaillé.
    static func addTiming(read: Double, decode: Double) {
        timingLock.lock()
        readMsTotal += read
        decodeMsTotal += decode
        timingLock.unlock()
    }

    private static func section(_ id: UUID, _ kind: ContentKind) -> [MediaItem] {
        if let url = sectionFile(id, kind) {
            let t0 = Date()
            let data = try? Data(contentsOf: url)
            let t1 = Date()
            Self.addTiming(read: t1.timeIntervalSince(t0) * 1000, decode: 0)
            if let data {
                let items = try? PropertyListDecoder().decode([MediaItem].self, from: data)
                Self.addTiming(read: 0, decode: Date().timeIntervalSince(t1) * 1000)
                if let items { return items }
            }
        }
        // Ancien catalogue d'un seul bloc : on en extrait la section demandée.
        for url in legacyFiles(for: id) {
            guard let data = try? Data(contentsOf: url) else { continue }
            var items: [MediaItem] = []
            if let decoded = try? PropertyListDecoder().decode([MediaItem].self, from: data) {
                items = decoded
            } else if let decoded = try? JSONDecoder().decode([MediaItem].self, from: data) {
                items = decoded
            }
            if !items.isEmpty {
                return items.filter { $0.kind == kind }
            }
        }
        return []
    }

    /// Toutes les sections (compatibilité : reprise d'une playlist en mémoire).
    static func loadAsync(for id: UUID) async -> [MediaItem] {
        await Task.detached(priority: .userInitiated) {
            var tout: [MediaItem] = []
            for kind in ContentKind.allCases {
                tout.append(contentsOf: section(id, kind))
            }
            return tout
        }.value
    }

    static func load(for id: UUID) -> [MediaItem] {
        var tout: [MediaItem] = []
        for kind in ContentKind.allCases { tout.append(contentsOf: section(id, kind)) }
        return tout
    }

    // MARK: Résultat déjà filtré

    /// Empreinte des règles de filtrage : version du code + réglages.
    static func filterSignature(adult: Bool, keywords: [String]) -> String {
        let regles = "\(version)-\(adult)-\(keywords.count)-\(adult ? stableHash(keywords.joined(separator: "|")) : "off")"
        return regles
    }

    static func saveFiltered(_ items: [MediaItem], for id: UUID, kind: ContentKind, signature: String) {
        guard let target = filteredFile(id, kind) else { return }
        let part = items.filter { $0.kind == kind }
        // Ne jamais écraser une section utile par une section vide : un import
        // de films interrompu ne doit pas effacer les films déjà connus.
        if part.isEmpty, FileManager.default.fileExists(atPath: target.path) { return }
        let metaPath = metaURL(for: id)
        let nom = name(kind)
        let nombre = part.count
        writeQueue.async {
            do {
                let encoder = PropertyListEncoder()
                encoder.outputFormat = .binary
                let data = try encoder.encode(part)
                try data.write(to: target, options: .atomic)
                if let metaPath {
                    var meta = (try? JSONDecoder().decode(Meta.self, from: Data(contentsOf: metaPath)))
                        ?? Meta(savedAt: Date(), complete: false, live: 0, vod: 0, series: 0,
                                total: 0, failures: 0, note: "")
                    meta.filterSignature = signature
                    meta.kept[nom] = nombre
                    if let encoded = try? JSONEncoder().encode(meta) {
                        try? encoded.write(to: metaPath, options: .atomic)
                    }
                }
            } catch {
                lastWriteNote = "filtre non ecrit : \(error.localizedDescription)"
            }
        }
    }

    /// Résultat filtré de la session précédente, si les règles n'ont pas changé.
    static func loadFiltered(_ id: UUID, kind: ContentKind, signature: String) async -> [MediaItem]? {
        await Task.detached(priority: .userInitiated) {
            guard let meta = meta(for: id), meta.filterSignature == signature else { return nil }
            guard let url = filteredFile(id, kind) else { return nil }
            let t0 = Date()
            guard let data = try? Data(contentsOf: url) else { return nil }
            let t1 = Date()
            Self.addTiming(read: t1.timeIntervalSince(t0) * 1000, decode: 0)
            let items = try? PropertyListDecoder().decode([MediaItem].self, from: data)
            Self.addTiming(read: 0, decode: Date().timeIntervalSince(t1) * 1000)
            guard let items, !items.isEmpty else { return nil }
            return items
        }.value
    }

    // MARK: Écriture du catalogue brut

    /// Enregistre le catalogue brut, section par section, hors du thread principal.
    static func save(_ items: [MediaItem], for id: UUID, complete: Bool) {
        guard !items.isEmpty else {
            lastWriteNote = "rien a ecrire (0 contenu)"
            return
        }
        guard let dossier = folder else {
            lastWriteNote = "dossier indisponible"
            return
        }
        let metaPath = metaURL(for: id)
        let live = items.lazy.filter { $0.kind == .live }.count
        let vod = items.lazy.filter { $0.kind == .vod }.count
        let series = items.lazy.filter { $0.kind == .series }.count
        let total = items.count
        var parts: [(ContentKind, URL, [MediaItem])] = []
        for kind in ContentKind.allCases {
            let part = items.filter { $0.kind == kind }
            let url = dossier.appendingPathComponent("\(id.uuidString)-\(version)-\(name(kind)).plist")
            parts.append((kind, url, part))
        }
        writeQueue.async {
            var ecrits: [String] = []
            var note = ""
            for (kind, url, part) in parts {
                let existant = FileManager.default.fileExists(atPath: url.path)
                // Une section vide ne remplace pas une section déjà remplie.
                if part.isEmpty, existant { continue }
                do {
                    let encoder = PropertyListEncoder()
                    encoder.outputFormat = .binary
                    let data = try encoder.encode(part)
                    try data.write(to: url, options: .atomic)
                    ecrits.append("\(name(kind)) \(data.count / 1024) Ko")
                } catch {
                    note = "ECHEC \(name(kind)) : \(error.localizedDescription)"
                }
            }
            if note.isEmpty { note = "ecrit " + ecrits.joined(separator: " · ") }
            var info = Meta(savedAt: Date(), complete: complete, live: live, vod: vod,
                            series: series, total: total, attemptAt: Date(),
                            failures: 0, note: note)
            if let ancien = Self.meta(for: id) {
                // Compteurs conservés pour l'affichage. La signature du filtre
                // est réécrite juste après par `saveFiltered`, sur la même file
                // série : le catalogue brut et son résultat filtré restent
                // cohérents.
                info.kept = ancien.kept
                info.filterSignature = ancien.filterSignature
            }
            if let metaPath, let metaData = try? JSONEncoder().encode(info) {
                try? metaData.write(to: metaPath, options: .atomic)
            }
            lastWriteNote = note
            for legacy in legacyFiles(for: id) {
                try? FileManager.default.removeItem(at: legacy)
            }
        }
    }

    static func noteAttempt(_ id: UUID) {
        guard var current = meta(for: id), let url = metaURL(for: id) else { return }
        current.attemptAt = Date()
        guard let data = try? JSONEncoder().encode(current) else { return }
        try? data.write(to: url, options: .atomic)
    }

    static func noteFailure(_ id: UUID) {
        guard var current = meta(for: id), let url = metaURL(for: id) else { return }
        current.attemptAt = Date()
        current.failures += 1
        guard let data = try? JSONEncoder().encode(current) else { return }
        try? data.write(to: url, options: .atomic)
    }

    // MARK: Affichage

    /// Taille totale des fichiers d'une playlist, pour l'affichage.
    static func sizeLabel(for id: UUID) -> String {
        var octets = 0
        for kind in ContentKind.allCases {
            for url in [sectionFile(id, kind), filteredFile(id, kind)] {
                guard let url,
                      let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
                      let size = values.fileSize else { continue }
                octets += size
            }
        }
        return octets == 0 ? "aucun fichier" : "\(octets / 1024) Ko"
    }

    /// Une seule ligne pour le bandeau de diagnostic : ce que le disque contient
    /// réellement, son âge, et ce qu'il a répondu à la dernière écriture.
    static func diagnosticLine(for id: UUID) -> String {
        var parts: [String] = []
        parts.append(folderNote)
        parts.append(sizeLabel(for: id))
        if let meta = meta(for: id) {
            let minutes = Int(Date().timeIntervalSince(meta.savedAt) / 60)
            let age = minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h"
            parts.append(meta.complete ? "complet" : "partiel")
            parts.append(age)
            parts.append("\(meta.total) c.")
            if meta.failures > 0 { parts.append("echecs \(meta.failures)") }
            if !meta.filterSignature.isEmpty { parts.append("filtre pret") }
        } else {
            parts.append("pas de meta")
        }
        parts.append(lastWriteNote)
        return parts.joined(separator: " · ")
    }

    static func remove(for id: UUID) {
        var urls: [URL] = []
        for kind in ContentKind.allCases {
            if let url = sectionFile(id, kind) { urls.append(url) }
            if let url = filteredFile(id, kind) { urls.append(url) }
        }
        if let url = metaURL(for: id) { urls.append(url) }
        urls.append(contentsOf: legacyFiles(for: id))
        for url in urls { try? FileManager.default.removeItem(at: url) }
    }

    /// Dossier des pages de catalogue (2.34), dans le même dossier que le
    /// reste : c'est celui dont l'écriture a été testée au démarrage.
    static func pagesFolder() -> URL? {
        guard let base = folder else { return nil }
        let dir = base.appendingPathComponent("pages", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}

