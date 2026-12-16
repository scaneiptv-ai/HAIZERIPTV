import Foundation

@MainActor
final class LibraryStore: ObservableObject {

    @Published var channels: [Channel] = []
    @Published var groups: [ChannelGroup] = []
    @Published var favorites: Set<String> = []
    @Published var isLoading = false
    @Published var status: String = ""
    @Published var errorMessage: String?
    @Published var loadedSource: SourceConfig?

    private static let favoritesKey = "haizer.favorites.v1"

    init() {
        if let saved = UserDefaults.standard.array(forKey: Self.favoritesKey) as? [String] {
            favorites = Set(saved)
        }
    }

    var isLoaded: Bool { !channels.isEmpty }

    // MARK: Chargement

    func load(source: SourceConfig, useHLS: Bool) async {
        isLoading = true
        errorMessage = nil
        status = "Connexion à \(source.displayName)…"

        do {
            let list: [Channel]
            switch source.kind {
            case .xtream:
                status = "Lecture du catalogue Xtream…"
                list = try await XtreamService.load(source: source, useHLS: useHLS)
            case .m3u:
                status = "Téléchargement de la playlist…"
                list = try await M3UService.load(urlString: source.m3uURL)
            case .stalker:
                status = "Handshake du portail Stalker…"
                list = try await StalkerService.load(source: source)
            }

            channels = list
            groups = Self.group(list)
            loadedSource = source
            status = "\(list.count) chaînes · \(groups.count) groupes"
        } catch {
            channels = []
            groups = []
            loadedSource = nil
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            status = ""
        }

        isLoading = false
    }

    func clear() {
        channels = []
        groups = []
        loadedSource = nil
        status = ""
        errorMessage = nil
    }

    static func group(_ channels: [Channel]) -> [ChannelGroup] {
        var order: [String] = []
        var buckets: [String: [Channel]] = [:]
        for channel in channels {
            let key = channel.group.isEmpty ? "Toutes" : channel.group
            if buckets[key] == nil {
                buckets[key] = []
                order.append(key)
            }
            buckets[key]?.append(channel)
        }
        return order.map { ChannelGroup(name: $0, channels: buckets[$0] ?? []) }
    }

    // MARK: Accès

    func index(of id: String) -> Int? {
        channels.firstIndex { $0.id == id }
    }

    func channel(of id: String?) -> Channel? {
        guard let id else { return nil }
        return channels.first { $0.id == id }
    }

    // MARK: Favoris

    func isFavorite(_ id: String) -> Bool { favorites.contains(id) }

    func toggleFavorite(_ id: String) {
        if favorites.contains(id) {
            favorites.remove(id)
        } else {
            favorites.insert(id)
        }
        UserDefaults.standard.set(Array(favorites), forKey: Self.favoritesKey)
    }
}
