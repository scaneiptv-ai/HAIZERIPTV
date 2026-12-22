import SwiftUI

// MARK: - Theme Modifier

/// View modifier qui applique automatiquement tous les paramètres d'un thème
/// à l'ensemble de la hiérarchie de vues.
struct ThemeModifier: ViewModifier {
    // Le thème à appliquer
    let theme: Theme
    
    // État local pour les overrides temporaires (optionnel)
    @State private var showLogos: Bool?
    @State private var osdDuration: Double?
    @State private var defaultPlaybackMode: PlaybackMode?
    @State private var remoteMode: RemoteMode?
    @State private var videoQuality: VideoQuality?
    @State private var channelCardStyle: ChannelCardStyle?
    @State private var favoriteSortMode: FavoriteSortMode?
    @State private var gridColumnCount: Double?
    @State private var itemSpacing: CGFloat?
    @State private var sidebarCollapsedDefault: Bool?
    @State private var compactViewMode: Bool?
    @State private var adultFilter: Bool?
    @State private var countryFilterEnabled: Bool?
    @State private var countryFilterPriority: [String]?
    @State private var remoteDelay: Double?
    @State private var osdStyle: OSDStyle?
    @State private var showChannelNumber: Bool?
    @State private var showCurrentProgram: Bool?
    @State private var showNotifications: Bool?
    @State private var notificationSound: Bool?
    @State private var audioTrackPreference: AudioTrack?
    
    // MARK: - Body
    
    func body(content: Content) -> some View {
        content
            .environment(\.themeAccentColor, theme.accentColor)
            .environment(\.themeBackgroundGradient, theme.backgroundGradient)
            .environment(\.themeFontFamily, theme.fontFamily)
            .environment(\.themePresets, theme.presets)
            .environment(\.themeId, theme.id)
    }
}

// MARK: - Environment Keys

/// Key for the theme accent color
struct ThemeAccentColorKey: EnvironmentKey {
    static var defaultValue: Color = Color.primary
}

extension EnvironmentValues {
    var themeAccentColor: Color {
        get { self[ThemeAccentColorKey.self] }
        set { self[ThemeAccentColorKey.self] = newValue }
    }
    
    var themeBackgroundGradient: [Color] {
        get { self[ThemeBackgroundGradientKey.self] }
        set { self[ThemeBackgroundGradientKey.self] = newValue }
    }
    
    var themeFontFamily: String {
        get { self[ThemeFontFamilyKey.self] }
        set { self[ThemeFontFamilyKey.self] = newValue }
    }
    
    var themePresets: ThemePresets {
        get { self[ThemePresetsKey.self] }
        set { self[ThemePresetsKey.self] = newValue }
    }
    
    var themeId: String {
        get { self[ThemeIdKey.self] }
        set { self[ThemeIdKey.self] = newValue }
    }
}

struct ThemeBackgroundGradientKey: EnvironmentKey {
    static var defaultValue: [Color] = [Color.white, Color.gray.opacity(0.1)]
}

struct ThemeFontFamilyKey: EnvironmentKey {
    static var defaultValue: String = "SF Pro Text"
}

struct ThemePresetsKey: EnvironmentKey {
    static var defaultValue: ThemePresets = ThemePresets()
}

struct ThemeIdKey: EnvironmentKey {
    static var defaultValue: String = "classic"
}

// MARK: - Extension View

extension View {
    /// Applique tous les paramètres d'un thème à la vue et à ses sous-vues.
    /// Ce modificateur :
    /// - Définit la couleur d'accent dans l'environnement
    /// - Définit le gradient de fond
    /// - Définit la famille de polices
    /// - Remplace les prétens par celles du thème actif
    /// - Rend les propriétés du thème disponibles via l'environnement
    func themeModifier(theme: Theme) -> some View {
        modifier(ThemeModifier(theme: theme))
    }
}

// MARK: - Prétens étendus pour l'environnement

extension ThemePresets {
    /// Crée des présets avec des valeurs par défaut pouvant être overridées
    static func withOverride(
        _ override: [String: Any]
    ) -> ThemePresets {
        var presets = ThemePresets()
        
        // Appliquer les overrides spécifiques
        if let showLogos = override["showLogos"] as? Bool {
            presets.showLogos = showLogos
        }
        if let osdDuration = override["osdDuration"] as? Double {
            presets.osdDuration = osdDuration
        }
        if let defaultPlaybackMode = override["defaultPlaybackMode"] as? String,
           let mode = PlaybackMode(rawValue: defaultPlaybackMode) {
            presets.defaultPlaybackMode = mode
        }
        // ... etc pour tous les autres paramètres
        
        return presets
    }
}

// MARK: - Prévisualisation

#Preview {
    ContentView()
        .environmentObject(ThemeManager())
        .environmentObject(SettingsStore.shared)
        .environmentObject(LibraryStore())
        .themeModifier(theme: .classic)
}