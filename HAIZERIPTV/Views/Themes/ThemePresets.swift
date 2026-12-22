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
struct ThemePresets {
    // MARK: - Affichage
    var showLogos: Bool
    var showLogosDefault: Bool
    var osdDuration: Double  // en secondes
    var swapUpDown: Bool
    
    // MARK: - Affichage des listes
    var channelCardStyle: ChannelCardStyle  // .standard, .minimal, .withBadge
    var gridColumnCount: Double  // 2, 3, 4 colonnes
    var itemSpacing: CGFloat
    
    // MARK: - Lecture
    var defaultPlaybackMode: PlaybackMode  // .auto, .vlc, .avPlayer
    var autoResume: Bool
    var rememberPlaybackPosition: Bool
    
    // MARK: - Filtres
    var adultFilter: Bool
    var countryFilterEnabled: Bool
    var countryFilterPriority: [String]  // ["ARABIC", "FRENCH"]
    
    // MARK: - Télécommande
    var remoteMode: RemoteMode  // .auto, .direct, .learning
    var remoteDelay: Double  // en secondes
    
    // MARK: - Affichage OSD
    var osdStyle: OSDStyle  // .simple, .detailed, .minimal
    var showChannelNumber: Bool
    var showCurrentProgram: Bool
    
    // MARK: - Notifications
    var showNotifications: Bool
    var notificationSound: Bool
    
    // MARK: - Qualité
    var videoQuality: VideoQuality  // .low, .medium, .high, .auto
    var audioTrackPreference: AudioTrack  // .original, .ac3, .dts, .aac
    
    // MARK: - Interface
    var sidebarCollapsedDefault: Bool
    var favoriteSortMode: FavoriteSortMode  // .recent, .alphabetical, .byViews
    var compactViewMode: Bool
}

// MARK: - Types associés (doivent être identiques entre thèmes)

enum ChannelCardStyle: String, CaseIterable {
    case standard = "standard"
    case minimal = "minimal"
    case withBadge = "with_badge"
}

enum PlaybackMode: String, CaseIterable {
    case auto = "auto"
    case vlc = "vlc"
    case avPlayer = "av_player"
}

enum OSDStyle: String, CaseIterable {
    case simple = "simple"
    case detailed = "detailed"
    case minimal = "minimal"
}

enum VideoQuality: String, CaseIterable {
    case low = "low"
    case medium = "medium"
    case high = "high"
    case auto = "auto"
}

enum AudioTrack: String, CaseIterable {
    case original = "original"
    case ac3 = "ac3"
    case dts = "dts"
    case aac = "aac"
}

enum RemoteMode: String, CaseIterable {
    case auto = "auto"
    case direct = "direct"
    case learning = "learning"
}

enum FavoriteSortMode: String, CaseIterable {
    case recent = "recent"
    case alphabetical = "alphabetical"
    case byViews = "by_views"
    case byDate = "by_date"
}
#endif