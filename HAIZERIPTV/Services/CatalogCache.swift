import Foundation

/// Catalogue conservé sur le disque, playlist par playlist.
///
/// Une playlist n'était jusqu'ici gardée qu'en mémoire : elle disparaissait à
/// chaque relance de l'application, et il fallait donc se reconnecter au
/// panneau (connexion, poignée de main, 16 000 chaînes) avant de revoir quoi
/// que ce soit. C'est ce qui donnait l'impression d'un changement de source
/// interminable.
///
/// Désormais la liste complète — direct, films et séries — est écrite sur le
/// disque au moment de l'ajout puis après chaque synchronisation réussie. Au
/// démarrage comme au changement de playlist, elle est relue en local et
/// affichée immédiatement ; la mise à jour se fait ensuite en arrière-plan,
/// sans jamais bloquer l'interface.
///
/// Le fichier garde le catalogue **brut**, tel que rendu par le portail :
/// changer un filtre (adulte, zone) ne demande donc plus de tout
/// retélécharger, puisqu'on garde « toutes les infos ».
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
    }

    private static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("Catalogues", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    /// Version du format gardé sur le disque. La changer fait ignorer les
    /// catalogues écrits par une version précédente : leurs jaquettes relatives
    /// et leur contenu non filtré (Allemagne, Albanie…) ne doivent pas survivre
    /// à la mise à jour. La playlist est alors relue du portail une fois.
    private static let version = "v3"

    private static func file(for id: UUID) -> URL {
        folder.appendingPathComponent("\(id.uuidString)-\(version).json")
    }

    private static func metaURL(for id: UUID) -> URL {
        folder.appendingPathComponent("\(id.uuidString)-\(version)-meta.json")
    }

    /// Ancien catalogue (v2), déjà filtré. Il n'est plus écrit mais reste lu :
    /// juste après une mise à jour, l'utilisateur revoit sa liste tout de suite
    /// au lieu d'attendre un import complet.
    private static func legacyFile(for id: UUID) -> URL {
        folder.appendingPathComponent("\(id.uuidString)-v2.json")
    }

    private static func legacyMarker(for id: UUID) -> URL {
        folder.appendingPathComponent("\(id.uuidString)-v2-partiel")
    }

    /// Vrai si cette playlist a déjà été lue au moins une fois.
    static func has(_ id: UUID) -> Bool {
        FileManager.default.fileExists(atPath: file(for: id).path)
            || FileManager.default.fileExists(atPath: legacyFile(for: id).path)
    }

    /// Âge du catalogue écrit sur le disque, en secondes.
    static func age(for id: UUID) -> TimeInterval? {
        for url in [file(for: id), legacyFile(for: id)] {
            if let values = try? url.resourceValues(forKeys: [.contentModificationDateKey]),
               let date = values.contentModificationDate {
                return Date().timeIntervalSince(date)
            }
        }
        return nil
    }

    static func meta(for id: UUID) -> Meta? {
        guard let data = try? Data(contentsOf: metaURL(for: id)) else { return nil }
        return try? JSONDecoder().decode(Meta.self, from: data)
    }

    /// Vrai si le catalogue local est assez récent pour être affiché tel quel,
    /// sans retélécharger tout le portail.
    ///
    /// - catalogue complet : 12 h ;
    /// - catalogue dont la VOD manquait encore : 3 h seulement.
    ///
    /// Ce second délai remplace l'ancien marqueur « partiel », qui rendait la
    /// copie locale périmée **à chaque lancement** tant qu'un import complet
    /// n'avait pas abouti : quand un portail ne rend jamais ses films, chaque
    /// démarrage relançait tout l'import, d'où le démarrage interminable.
    static func isFresh(_ id: UUID, hours: Double = 12, incompleteHours: Double = 3) -> Bool {
        if let meta = meta(for: id) {
            let age = Date().timeIntervalSince(meta.savedAt)
            return age < (meta.complete ? hours : incompleteHours) * 3600
        }
        // Ancien format : pas d'état, on se fie à la date du fichier.
        guard let age = age(for: id) else { return false }
        let incomplete = FileManager.default.fileExists(atPath: legacyMarker(for: id).path)
        return age < (incomplete ? incompleteHours : hours) * 3600
    }

    /// Vrai si une nouvelle tentative de synchronisation a du sens maintenant.
    ///
    /// Après un échec, l'attente double à chaque essai (15 min, 30 min, 1 h…
    /// jusqu'à 6 h). Un portail momentanément muet ne provoque donc plus un
    /// import à chaque allumage de l'Apple TV.
    static func shouldRetry(_ id: UUID, minimumDelay: Double = 900) -> Bool {
        guard let meta = meta(for: id), let attempt = meta.attemptAt, meta.failures > 0 else {
            return true
        }
        let delay = min(minimumDelay * pow(2, Double(meta.failures - 1)), 21600)
        return Date().timeIntervalSince(attempt) >= delay
    }

    /// Enregistre le catalogue brut et son état, hors du thread principal.
    static func save(_ items: [MediaItem], for id: UUID, complete: Bool) {
        guard !items.isEmpty else { return }
        let target = file(for: id)
        let metaTarget = metaURL(for: id)
        let live = items.lazy.filter { $0.kind == .live }.count
        let vod = items.lazy.filter { $0.kind == .vod }.count
        let series = items.lazy.filter { $0.kind == .series }.count
        let meta = Meta(savedAt: Date(), complete: complete, live: live, vod: vod,
                        series: series, total: items.count, attemptAt: Date(), failures: 0)
        DispatchQueue.global(qos: .utility).async {
            guard let data = try? JSONEncoder().encode(items) else { return }
            try? data.write(to: target, options: .atomic)
            if let metaData = try? JSONEncoder().encode(meta) {
                try? metaData.write(to: metaTarget, options: .atomic)
            }
            // L'ancien catalogue et son marqueur ne servent plus.
            try? FileManager.default.removeItem(at: legacyFile(for: id))
            try? FileManager.default.removeItem(at: legacyMarker(for: id))
        }
    }

    /// Note le début d'une tentative, sans effacer le catalogue affichable.
    static func noteAttempt(_ id: UUID) {
        guard var current = meta(for: id) else { return }
        current.attemptAt = Date()
        guard let data = try? JSONEncoder().encode(current) else { return }
        try? data.write(to: metaURL(for: id), options: .atomic)
    }

    /// Note un échec : l'attente avant le prochain essai augmente.
    static func noteFailure(_ id: UUID) {
        guard var current = meta(for: id) else { return }
        current.attemptAt = Date()
        current.failures += 1
        guard let data = try? JSONEncoder().encode(current) else { return }
        try? data.write(to: metaURL(for: id), options: .atomic)
    }

    static func load(for id: UUID) -> [MediaItem] {
        let urls = [file(for: id), legacyFile(for: id)]
        for url in urls {
            guard let data = try? Data(contentsOf: url) else { continue }
            if let items = try? JSONDecoder().decode([MediaItem].self, from: data), !items.isEmpty {
                return items
            }
        }
        return []
    }

    /// Lecture hors du thread principal : décoder plusieurs dizaines de milliers
    /// de contenus sur le thread d'affichage figeait l'écran au démarrage.
    static func loadAsync(for id: UUID) async -> [MediaItem] {
        await Task.detached(priority: .userInitiated) { load(for: id) }.value
    }

    static func remove(for id: UUID) {
        for url in [file(for: id), metaURL(for: id), legacyFile(for: id), legacyMarker(for: id)] {
            try? FileManager.default.removeItem(at: url)
        }
    }
}
