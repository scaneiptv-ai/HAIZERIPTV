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
enum CatalogCache {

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
    private static let version = "v2"

    private static func file(for id: UUID) -> URL {
        folder.appendingPathComponent("\(id.uuidString)-\(version).json")
    }

    /// Vrai si cette playlist a déjà été lue au moins une fois.
    static func has(_ id: UUID) -> Bool {
        FileManager.default.fileExists(atPath: file(for: id).path)
    }

    /// Âge du catalogue écrit sur le disque, en secondes.
    static func age(for id: UUID) -> TimeInterval? {
        let url = file(for: id)
        guard let values = try? url.resourceValues(forKeys: [.contentModificationDateKey]),
              let date = values.contentModificationDate else { return nil }
        return Date().timeIntervalSince(date)
    }

    /// Vrai si le catalogue local est assez récent pour être affiché tel quel,
    /// sans retélécharger tout le portail (12 h par défaut). Une relance de
    /// l'application ne doit pas relancer un import complet.
    static func isFresh(_ id: UUID, hours: Double = 12) -> Bool {
        // Catalogue enregistré alors que les films et les séries n'étaient pas
        // encore arrivés : il reste affiché tout de suite, mais il ne compte
        // pas comme « à jour ». Sinon la VOD manquante ne revenait qu'au bout
        // de 12 h.
        if FileManager.default.fileExists(atPath: marker(for: id).path) { return false }
        guard let age = age(for: id) else { return false }
        return age < hours * 3600
    }

    /// Marque le catalogue comme incomplet (direct enregistré avant l'arrivée
    /// des films et des séries).
    private static func marker(for id: UUID) -> URL {
        folder.appendingPathComponent("\(id.uuidString)-\(version)-partiel")
    }

    /// `complete` à faux = le catalogue ne contient encore que le direct.
    static func save(_ items: [MediaItem], for id: UUID, complete: Bool = true) {
        guard !items.isEmpty else { return }
        let target = file(for: id)
        let mark = marker(for: id)
        DispatchQueue.global(qos: .utility).async {
            guard let data = try? JSONEncoder().encode(items) else { return }
            try? data.write(to: target, options: .atomic)
            if complete {
                try? FileManager.default.removeItem(at: mark)
            } else {
                FileManager.default.createFile(atPath: mark.path, contents: Data())
            }
        }
    }

    static func load(for id: UUID) -> [MediaItem] {
        guard let data = try? Data(contentsOf: file(for: id)) else { return [] }
        return (try? JSONDecoder().decode([MediaItem].self, from: data)) ?? []
    }

    static func remove(for id: UUID) {
        try? FileManager.default.removeItem(at: file(for: id))
    }
}
