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
}
