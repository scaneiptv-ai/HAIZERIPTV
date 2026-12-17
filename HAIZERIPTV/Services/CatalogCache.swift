import Foundation

/// Catalogue conservé sur le disque, playlist par playlist.
///
/// Une playlist n'était jusqu'ici gardée qu'en mémoire : elle disparaissait à
/// chaque relance de l'application, et il fallait donc se reconnecter au
/// panneau avant de revoir quoi que ce soit.
///
/// Le fichier garde le catalogue **brut**, tel que rendu par le portail :
/// changer un filtre ne demande plus de tout retélécharger.
///
/// Deux changements par rapport à la version JSON :
/// - format binaire (PropertyList), deux à trois fois plus petit et beaucoup
///   plus rapide à décoder pour 50 000 contenus ;
/// - toute erreur d'écriture ou de lecture est conservée et affichée à l'écran
///   (`Diagnostics`). Les échecs étaient jusqu'ici avalés en silence : c'est
///   pour cela que le cache restait vide sans que rien ne le signale.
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
    }

    /// Dernière erreur d'écriture, pour l'affichage à l'écran.
    private(set) static var lastWriteNote = "aucune ecriture"

    /// Dossier retenu et nom du dossier parent (« Library », « Documents »…).
    private static var resolvedFolder: URL? = nil
    private(set) static var folderNote = "dossier non teste"

    /// Cherche le premier dossier où l'application peut réellement écrire.
    ///
    /// Sur tvOS, `Application Support` existe mais refuse la création de
    /// sous-dossier pour une application installée hors App Store :
    /// `You don't have permission to save the file "Catalogues" in the folder
    /// "Application Support"`. Le catalogue n'était donc jamais écrit et
    /// chaque lancement repartait de zéro. Chaque emplacement est testé par une
    /// écriture réelle, pas par une simple vérification d'existence.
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
        // Le conteneur de l'application lui-même : c'est la voie qui marche
        // quand les dossiers « standard » sont refusés.
        bases.append(URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true))
        bases.append(URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
            .appendingPathComponent("Library", isDirectory: true))
        bases.append(URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true))

        var refus: [String] = []
        for base in bases {
            let dir = base.appendingPathComponent("Catalogues", isDirectory: true)
            do {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                // Preuve réelle : un témoin écrit puis effacé.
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
    private static let version = "v4"

    private static func file(for id: UUID, version v: String) -> URL? {
        folder?.appendingPathComponent("\(id.uuidString)-\(v).plist")
    }

    private static func currentFile(for id: UUID) -> URL? { file(for: id, version: version) }

    private static func metaURL(for id: UUID) -> URL? {
        folder?.appendingPathComponent("\(id.uuidString)-\(version)-meta.json")
    }

    /// Anciens catalogues (JSON), lus une seule fois après mise à jour.
    private static func legacyFiles(for id: UUID) -> [URL] {
        var urls: [URL] = []
        for v in ["v3", "v2"] {
            if let dir = folder {
                urls.append(dir.appendingPathComponent("\(id.uuidString)-\(v).json"))
            }
        }
        return urls
    }

    static func has(_ id: UUID) -> Bool {
        if let url = currentFile(for: id), FileManager.default.fileExists(atPath: url.path) { return true }
        return legacyFiles(for: id).contains { FileManager.default.fileExists(atPath: $0.path) }
    }

    static func age(for id: UUID) -> TimeInterval? {
        var candidates: [URL] = []
        if let url = currentFile(for: id) { candidates.append(url) }
        candidates.append(contentsOf: legacyFiles(for: id))
        for url in candidates {
            if let values = try? url.resourceValues(forKeys: [.contentModificationDateKey]),
               let date = values.contentModificationDate {
                return Date().timeIntervalSince(date)
            }
        }
        return nil
    }

    static func meta(for id: UUID) -> Meta? {
        guard let url = metaURL(for: id), let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Meta.self, from: data)
    }

    /// Vrai si le catalogue local est assez récent pour être affiché tel quel.
    static func isFresh(_ id: UUID, hours: Double = 12, incompleteHours: Double = 3) -> Bool {
        if let meta = meta(for: id) {
            let age = Date().timeIntervalSince(meta.savedAt)
            return age < (meta.complete ? hours : incompleteHours) * 3600
        }
        guard let age = age(for: id) else { return false }
        return age < incompleteHours * 3600
    }

    /// Vrai si une nouvelle tentative a du sens maintenant (attente doublante).
    static func shouldRetry(_ id: UUID, minimumDelay: Double = 900) -> Bool {
        guard let meta = meta(for: id), let attempt = meta.attemptAt, meta.failures > 0 else {
            return true
        }
        let delay = min(minimumDelay * pow(2, Double(meta.failures - 1)), 21600)
        return Date().timeIntervalSince(attempt) >= delay
    }

    /// Enregistre le catalogue brut et son état, hors du thread principal.
    static func save(_ items: [MediaItem], for id: UUID, complete: Bool) {
        guard !items.isEmpty else {
            lastWriteNote = "rien a ecrire (0 contenu)"
            return
        }
        guard let target = currentFile(for: id) else {
            lastWriteNote = "dossier indisponible"
            return
        }
        let metaPath = metaURL(for: id)
        let live = items.lazy.filter { $0.kind == .live }.count
        let vod = items.lazy.filter { $0.kind == .vod }.count
        let series = items.lazy.filter { $0.kind == .series }.count
        DispatchQueue.global(qos: .utility).async {
            var note = ""
            do {
                let encoder = PropertyListEncoder()
                encoder.outputFormat = .binary
                let data = try encoder.encode(items)
                try data.write(to: target, options: .atomic)
                note = "ecrit \(data.count / 1024) Ko"
                let meta = Meta(savedAt: Date(), complete: complete, live: live, vod: vod,
                                series: series, total: items.count, attemptAt: Date(),
                                failures: 0, note: note)
                if let metaPath, let metaData = try? JSONEncoder().encode(meta) {
                    try? metaData.write(to: metaPath, options: .atomic)
                }
                for legacy in legacyFiles(for: id) {
                    try? FileManager.default.removeItem(at: legacy)
                }
            } catch {
                note = "ECHEC ecriture : \(error.localizedDescription)"
            }
            lastWriteNote = note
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

    static func load(for id: UUID) -> [MediaItem] {
        // Format courant.
        if let url = currentFile(for: id), let data = try? Data(contentsOf: url) {
            do {
                let items = try PropertyListDecoder().decode([MediaItem].self, from: data)
                if !items.isEmpty { return items }
            } catch {
                lastWriteNote = "lecture KO : \(error.localizedDescription)"
            }
        }
        // Anciens formats JSON.
        for url in legacyFiles(for: id) {
            guard let data = try? Data(contentsOf: url) else { continue }
            if let items = try? JSONDecoder().decode([MediaItem].self, from: data), !items.isEmpty {
                return items
            }
        }
        return []
    }

    /// Lecture hors du thread principal.
    static func loadAsync(for id: UUID) async -> [MediaItem] {
        await Task.detached(priority: .userInitiated) { load(for: id) }.value
    }

    /// Taille du fichier, pour l'affichage.
    static func sizeLabel(for id: UUID) -> String {
        guard let url = currentFile(for: id),
              let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
              let size = values.fileSize else { return "aucun fichier" }
        return "\(size / 1024) Ko"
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
        } else {
            parts.append("pas de meta")
        }
        parts.append(lastWriteNote)
        return parts.joined(separator: " · ")
    }

    static func remove(for id: UUID) {
        var urls: [URL] = []
        if let url = currentFile(for: id) { urls.append(url) }
        if let url = metaURL(for: id) { urls.append(url) }
        urls.append(contentsOf: legacyFiles(for: id))
        for url in urls { try? FileManager.default.removeItem(at: url) }
    }
}
