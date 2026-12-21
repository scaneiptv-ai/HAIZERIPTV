import Foundation

/// Liste des chaînes du direct, gardée dans le dossier `Caches`.
///
/// 12 196 chaînes réduites à id, nom, numéro, genre, affiche et commande
/// pèsent quelques centaines de Ko : le lancement suivant affiche la liste
/// avant même d'interroger le portail, puis la rafraîchit en arrière-plan.
enum LiveCache {

    private static let version = "v1"
    private static let lifetime: Double = 12 * 3600

    private struct Box: Codable {
        var savedAt: Date
        var items: [MediaItem]
        var genres: [String: String]
    }

    static func url(_ id: UUID) -> URL? {
        guard let dir = CatalogCache.pagesFolder() else { return nil }
        return dir.appendingPathComponent("\(id.uuidString)-live-\(version).plist")
    }

    static func load(_ id: UUID) async -> (items: [MediaItem], genres: [String: String], age: Double)? {
        await Task.detached(priority: .userInitiated) {
            guard let url = url(id),
                  let data = try? Data(contentsOf: url),
                  let box = try? PropertyListDecoder().decode(Box.self, from: data),
                  !box.items.isEmpty else { return nil }
            let age = Date().timeIntervalSince(box.savedAt)
            guard age < lifetime else { return nil }
            return (box.items, box.genres, age)
        }.value
    }

    /// 2.51 : ordre des genres tel que le portail l'envoie. Un dictionnaire
    /// ne conserve pas l'ordre : on le garde a part, en clair.
    static func saveGenreOrder(_ noms: [String], for id: UUID) {
        guard !noms.isEmpty else { return }
        UserDefaults.standard.set(noms, forKey: "gorder-\(id.uuidString)")
    }

    static func genreOrder(for id: UUID) -> [String] {
        UserDefaults.standard.stringArray(forKey: "gorder-\(id.uuidString)") ?? []
    }

    static func save(_ items: [MediaItem], genres: [String: String], for id: UUID) {
        guard let url = url(id), !items.isEmpty else { return }
        let box = Box(savedAt: Date(), items: items, genres: genres)
        DispatchQueue.global(qos: .utility).async {
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            guard let data = try? encoder.encode(box) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }
}
