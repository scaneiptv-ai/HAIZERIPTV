import Foundation
import SwiftUI

// MARK: - Favoris, récents, reprise, catégories masquées

struct RecentRef: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var kindRaw: String
    var logo: String
    var date: Date
    var progress: Double

    var kind: ContentKind { ContentKind(rawValue: kindRaw) ?? .live }
}

struct LibraryData: Codable {
    var favorites: [String] = []
    var recents: [RecentRef] = []
    var progress: [String: Double] = [:]
    var hiddenCategories: [String] = []
    var categoryOrder: [String] = []
    var categoryRenames: [String: String] = [:]
    /// Mémoire qualité : nom normalisé -> index de l'URL qui a le mieux fonctionné.
    var qualityMemory: [String: Int] = [:]
}

@MainActor
final class LibraryStore: ObservableObject {

    private static let key = "haizer.library.v2"
    private static let maxRecents = 40

    @Published private(set) var data: LibraryData {
        didSet { persist() }
    }

    init() {
        if let raw = UserDefaults.standard.data(forKey: Self.key),
           let decoded = try? JSONDecoder().decode(LibraryData.self, from: raw) {
            data = decoded
        } else if let favourites = UserDefaults.standard.array(forKey: "haizer.favorites.v1") as? [String] {
            var migrated = LibraryData()
            migrated.favorites = favourites
            data = migrated
        } else {
            data = LibraryData()
        }
    }

    private func persist() {
        guard let raw = try? JSONEncoder().encode(data) else { return }
        UserDefaults.standard.set(raw, forKey: Self.key)
    }

    // MARK: Favoris

    func isFavorite(_ id: String) -> Bool {
        data.favorites.contains(id)
    }

    func toggleFavorite(_ item: MediaItem) {
        if let index = data.favorites.firstIndex(of: item.id) {
            data.favorites.remove(at: index)
        } else {
            data.favorites.append(item.id)
        }
    }

    // MARK: Récents

    func markOpened(_ item: MediaItem) {
        var recents = data.recents
        recents.removeAll { $0.id == item.id }
        recents.insert(RecentRef(
            id: item.id,
            name: item.name,
            kindRaw: item.kind.rawValue,
            logo: item.logo,
            date: Date(),
            progress: data.progress[item.id] ?? 0
        ), at: 0)
        if recents.count > Self.maxRecents { recents = Array(recents.prefix(Self.maxRecents)) }
        data.recents = recents
    }

    func clearRecents() {
        data.recents = []
        data.progress = [:]
    }

    // MARK: Reprise

    func progress(for id: String) -> Double {
        data.progress[id] ?? 0
    }

    /// Repartir du début : efface le point de reprise enregistré.
    func clearProgress(for id: String) {
        data.progress.removeValue(forKey: id)
        if let index = data.recents.firstIndex(where: { $0.id == id }) {
            var recents = data.recents
            recents[index].progress = 0
            data.recents = recents
        }
    }

    func saveProgress(_ seconds: Double, for id: String, duration: Double) {
        guard seconds.isFinite, seconds > 5 else { return }
        var value = seconds
        if duration > 0, seconds >= duration - 25 { value = 0 }
        data.progress[id] = value
        if let index = data.recents.firstIndex(where: { $0.id == id }) {
            var recents = data.recents
            recents[index].progress = duration > 0 ? min(1, value / duration) : 0
            data.recents = recents
        }
    }

    // MARK: Catégories

    func isHidden(_ category: String) -> Bool {
        data.hiddenCategories.contains(category)
    }

    func toggleHidden(_ category: String) {
        if let index = data.hiddenCategories.firstIndex(of: category) {
            data.hiddenCategories.remove(at: index)
        } else {
            data.hiddenCategories.append(category)
        }
    }

    func title(for category: String) -> String {
        data.categoryRenames[category] ?? category
    }

    func rename(_ category: String, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            data.categoryRenames.removeValue(forKey: category)
        } else {
            data.categoryRenames[category] = trimmed
        }
    }

    /// Applique l'ordre personnalisé puis l'alphabet.
    func ordered(_ categories: [Category]) -> [Category] {
        let order = data.categoryOrder
        return categories.sorted { a, b in
            let ia = order.firstIndex(of: a.name) ?? Int.max
            let ib = order.firstIndex(of: b.name) ?? Int.max
            if ia != ib { return ia < ib }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    func moveCategory(_ name: String, up: Bool, all: [String]) {
        var order = data.categoryOrder
        for item in all where !order.contains(item) { order.append(item) }
        guard let index = order.firstIndex(of: name) else { return }
        let target = up ? index - 1 : index + 1
        guard target >= 0, target < order.count else { return }
        order.swapAt(index, target)
        data.categoryOrder = order
    }

    func moveCategoryToTop(_ name: String) {
        var order = data.categoryOrder.filter { $0 != name }
        order.insert(name, at: 0)
        data.categoryOrder = order
    }

    // MARK: Mémoire qualité

    func preferredIndex(for key: String) -> Int? {
        data.qualityMemory[key]
    }

    func rememberIndex(_ index: Int, for key: String) {
        data.qualityMemory[key] = index
        if data.qualityMemory.count > 350 {
            data.qualityMemory = [key: index]
        }
    }

    /// Nom normalisé servant de clé pour les miroirs et la mémoire qualité.
    static func mirrorKey(_ name: String) -> String {
        var text = name.lowercased()
        for token in ["4k", "uhd", "fhd", "full hd", "hd", "sd", "hevc", "h265", "h264", "backup", "secours", "mirror", "raw"] {
            text = text.replacingOccurrences(of: token, with: " ")
        }
        text = text.replacingOccurrences(of: "_", with: " ")
        let cleaned = text.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return cleaned
    }
}
