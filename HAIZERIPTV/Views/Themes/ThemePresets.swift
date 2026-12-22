import SwiftUI

/// Prétens de thème — TOUS les paramètres d'interface utilisateur.
/// Ces valeurs doivent être IDENTIQUES entre le thème "classic" et "night",
/// à l'exception éventuelle de :
/// - `accentColor` (diffère par définition)
/// - `backgroundGradient` (diffère par définition)
/// - `fontFamily` (peut différer)
///
/// Tout le reste (options de lecture, playlist, télécommande, filtres, etc.)
/// doit être absolument identique entre les deux thèmes.
struct ThemePresets: Codable {
    // MARK: - Affichage
    var showLogos: Bool = true
    var showLogosDefault: Bool = true
    var osdDuration: Double = 5  // en secondes
    var swapUpDown: Bool = false

    // MARK: - Affichage des listes
    var channelCardStyle: ChannelCardStyle = .standard  // .standard, .minimal, .withBadge
    var gridColumnCount: Double = 4  // 2, 3, 4 colonnes
    var itemSpacing: CGFloat = 12

    // MARK: - Lecture
    var defaultPlaybackMode: PlaybackMode = .auto  // .auto, .vlc, .avPlayer
    var autoResume: Bool = true
    var rememberPlaybackPosition: Bool = false

    // MARK: - Filtres
    var adultFilter: Bool = false
    var countryFilterEnabled: Bool = true
    var countryFilterPriority: [String] = ["ARABIC", "FRENCH"]

    // MARK: - Télécommande
    var remoteMode: RemoteMode = .auto  // .auto, .direct, .learning
    var remoteDelay: Double = 0.5  // en secondes

    // MARK: - Affichage OSD
    var osdStyle: OSDStyle = .detailed  // .simple, .detailed, .minimal
    var showChannelNumber: Bool = true
    var showCurrentProgram: Bool = true

    // MARK: - Notifications
    var showNotifications: Bool = true
    var notificationSound: Bool = false

    // MARK: - Qualité
    var videoQuality: VideoQuality = .high  // .low, .medium, .high, .auto
    var audioTrackPreference: AudioTrack = .original  // .original, .ac3, .dts, .aac

    // MARK: - Interface
    var sidebarCollapsedDefault: Bool = false
    var favoriteSortMode: FavoriteSortMode = .recent  // .recent, .alphabetical, .byViews
    var compactViewMode: Bool = false
}

// MARK: - Types associés (doivent être identiques entre thèmes)

enum ChannelCardStyle: String, CaseIterable, Codable {
    case standard = "standard"
    case minimal = "minimal"
    case withBadge = "with_badge"
}

enum PlaybackMode: String, CaseIterable, Codable {
    case auto = "auto"
    case vlc = "vlc"
    case avPlayer = "av_player"
}

enum OSDStyle: String, CaseIterable, Codable {
    case simple = "simple"
    case detailed = "detailed"
    case minimal = "minimal"
}

enum VideoQuality: String, CaseIterable, Codable {
    case low = "low"
    case medium = "medium"
    case high = "high"
    case auto = "auto"
}

enum AudioTrack: String, CaseIterable, Codable {
    case original = "original"
    case ac3 = "ac3"
    case dts = "dts"
    case aac = "aac"
}

enum RemoteMode: String, CaseIterable, Codable {
    case auto = "auto"
    case direct = "direct"
    case learning = "learning"
}

enum FavoriteSortMode: String, CaseIterable, Codable {
    case recent = "recent"
    case alphabetical = "alphabetical"
    case byViews = "by_views"
    case byDate = "by_date"
}
