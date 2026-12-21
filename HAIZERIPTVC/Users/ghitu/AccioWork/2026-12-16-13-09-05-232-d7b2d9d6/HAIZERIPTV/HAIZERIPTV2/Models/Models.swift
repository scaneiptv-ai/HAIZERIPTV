import Foundation

// MARK: - Sources

enum SourceKind: String, Codable, CaseIterable, Identifiable {
    case xtream
    case m3u
    case stalker

    var id: String { rawValue }

    var title: String {
        switch self {
        case .xtream: return "Xtream Codes"
        case .m3u: return "Playlist M3U"
        case .stalker: return "Stalker / Ministra"
        }
    }

    var subtitle: String {
        switch self {
        case .xtream: return "Serveur + identifiant + mot de passe"
        case .m3u: return "Lien .m3u / .m3u8 ou Xtream get.php"
        case .stalker: return "Portail MAG et adresse MAC"
        }
    }

    var symbol: String {
        switch self {
        case .xtream: return "server.rack"
        case .m3u: return "list.bullet.rectangle"
        case .stalker: return "antenna.radiowaves.left.and.right"
        }
    }
}

struct SourceConfig: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var kind: SourceKind = .xtream
    var name: String = ""
    var server: String = ""
    var username: String = ""
    var password: String = ""
    var m3uURL: String = ""
    var portalURL: String = ""
    var mac: String = ""
    var serial: String = ""
    var deviceID: String = ""
    var isActive: Bool = false
    var lastCount: Int = 0
    var lastSync: Date? = nil
    var lastError: String? = nil

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        switch kind {
        case .xtream: return server.isEmpty ? "Xtream" : server
        case .m3u: return m3uURL.isEmpty ? "Playlist M3U" : "Playlist M3U"
        case .stalker: return portalURL.isEmpty ? "Stalker" : portalURL
        }
    }

    var detail: String {
        switch kind {
        case .xtream: return server.isEmpty ? "—" : server
        case .m3u: return m3uURL.isEmpty ? "—" : m3uURL
        case .stalker: return portalURL.isEmpty ? "—" : portalURL
        }
    }

    var isValid: Bool {
        switch kind {
        case .xtream:
            return !server.trimmingCharacters(in: .whitespaces).isEmpty
                && !username.trimmingCharacters(in: .whitespaces).isEmpty
        case .m3u:
            return !m3uURL.trimmingCharacters(in: .whitespaces).isEmpty
        case .stalker:
            return !portalURL.trimmingCharacters(in: .whitespaces).isEmpty
        }
    }
}

// MARK: - Contenus

enum ContentKind: String, Codable, CaseIterable, Identifiable {
    case live
    case vod
    case series

    var id: String { rawValue }

    var title: String {
        switch self {
        case .live: return "LIVE TV"
        case .vod: return "FILMS"
        case .series: return "SÉRIES"
        }
    }

    var symbol: String {
        switch self {
        case .live: return "tv"
        case .vod: return "film"
        case .series: return "play.rectangle.on.rectangle"
        }
    }
}

struct MediaItem: Identifiable, Hashable, Codable {
    var id: String
    var sourceID: UUID
    var kind: ContentKind
    var name: String
    var category: String
    var logo: String = ""
    var url: String = ""
    var backups: [String] = []
    var resolveCmd: String? = nil
    var xtreamID: Int = 0
    var plot: String = ""
    var year: String = ""
    var rating: String = ""
    var castNames: String = ""
    var durationLabel: String = ""
    var seriesID: Int = 0
    var season: Int = 0
    var episode: Int = 0
    var isRadio: Bool = false
    var number: Int = 0
    var currentProgram: String = ""
    var nextProgram: String = ""
    /// Date d'ajout telle que le portail la donne, gardée BRUTE dans le
    /// cache : le badge est calculé à l'affichage, jamais stocké.
    var addedRaw: String? = nil
    var epgStart: Date? = nil
    var epgEnd: Date? = nil
    var extensionHint: String = ""

    var needsResolve: Bool { !(resolveCmd ?? "").isEmpty }

    /// Une seule adresse : un contenu = un flux. Les variantes de conteneur
    /// (.m3u8 / .ts / .mp4 …) sont calculées à la volée par `AppModel`, pas
    /// stockées ici, pour ne plus jamais afficher de « flux de secours ».
    func candidates() -> [String] {
        var list: [String] = []
        if let cmd = resolveCmd, !cmd.isEmpty { list.append("stalker://" + cmd) }
        if !url.isEmpty { list.append(url) }
        return list
    }

    var displayNumber: String { number > 0 ? String(number) : "" }
}

struct SeriesEpisode: Identifiable, Hashable {
    var id: String
    var title: String
    var season: Int
    var episode: Int
    var url: String
    var durationLabel: String = ""
    var plot: String = ""
    /// Commande publiée par un portail Stalker pour cet épisode. Elle doit être
    /// échangée contre une adresse de lecture au moment du clic, pas au
    /// moment du listing : les liens du portail expirent.
    var cmd: String = ""
    var movieID: String = ""
    var seasonID: String = ""
}

struct MediaDetails: Hashable {
    var plot: String = ""
    var year: String = ""
    var rating: String = ""
    var director: String = ""
    var genre: String = ""
    var cast: [String] = []
    var backdrop: String = ""
    var durationLabel: String = ""
    var episodes: [SeriesEpisode] = []
}

struct Category: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let count: Int
}

// MARK: - Réglages annexes

enum ChannelSortMode: String, Codable, CaseIterable, Identifiable {
    case original
    case nameAsc
    case nameDesc
    case favoritesFirst

    var id: String { rawValue }
    var title: String {
        switch self {
        case .original: return "Défaut"
        case .nameAsc: return "A → Z"
        case .nameDesc: return "Z → A"
        case .favoritesFirst: return "Favoris d'abord"
        }
    }

    /// 2c : le bouton de tri enchaine Defaut, A→Z, Z→A (sans passer par
    /// « Favoris d'abord »).
    var suivant: ChannelSortMode {
        switch self {
        case .original: return .nameAsc
        case .nameAsc: return .nameDesc
        case .nameDesc, .favoritesFirst: return .original
        }
    }
}

enum TvRadioFilter: String, Codable, CaseIterable, Identifiable {
    case all
    case tvOnly
    case radioOnly

    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: return "TV + Radio"
        case .tvOnly: return "TV"
        case .radioOnly: return "Radio"
        }
    }
}

enum VideoAspectMode: String, Codable, CaseIterable, Identifiable {
    case fit
    case fill
    case zoom

    var id: String { rawValue }
    var title: String {
        switch self {
        case .fit: return "Adapter"
        case .fill: return "Remplir"
        case .zoom: return "Zoom 16:9"
        }
    }
}

enum SleepTimer: Int, Codable, CaseIterable, Identifiable {
    case off = 0
    case m30 = 30
    case m60 = 60
    case m90 = 90
    case m120 = 120

    var id: Int { rawValue }
    var title: String {
        switch self {
        case .off: return "Désactivée"
        case .m30: return "30 min"
        case .m60: return "60 min"
        case .m90: return "90 min"
        case .m120: return "120 min"
        }
    }
}

// MARK: - Erreurs

struct LoadError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
    init(_ message: String) { self.message = message }
}
