import SwiftUI

/// Structure représentant un thème complet pour HAIZERIPTV.
/// Deux thèmes sont disponibles :
/// - .classic : thème par défaut, avec ses couleurs et sa police
/// - .night : thème secondaire, avec apparence différente
///
/// CRÈME RÈGLE : TOUS les paramètres de ThemePresets doivent être
/// identiques entre les deux thèmes, à l'exception de :
/// - `accentColor` (diffère par définition)
/// - `backgroundGradient` (diffère par définition)
/// - `fontFamily` (peut différer)
/// - Toute propriété liée au nom ou à l'icône du thème
struct Theme: Identifiable {
    let id: String  // "classic" ou "night"
    let name: String  // "Classique" ou "Noir"
    let iconName: String  // nom de l'image dans Assets.xcassets
    let accentColor: Color  // couleur principale du thème
    let backgroundGradient: [Color]  // couleurs du fond
    let fontFamily: String  // "SF Pro Text" ou "SF Pro Rounded"
    
    /// Tous les paramètres d'interface. Doivent être identiques entre themes.
    var presets: ThemePresets
    
    init(
        id: String,
        name: String,
        iconName: String,
        accentColor: Color,
        backgroundGradient: [Color],
        fontFamily: String,
        presets: ThemePresets = ThemePresets()
    ) {
        self.id = id
        self.name = name
        self.iconName = iconName
        self.accentColor = accentColor
        self.backgroundGradient = backgroundGradient
        self.fontFamily = fontFamily
        self.presets = presets
    }
    
    // Deux thèmes statiques par défaut, préconfigurés
    static let classic = Theme(
        id: "classic",
        name: "Classique",
        iconName: "theme_classic",
        accentColor: Color(hex: 0x007AFF), // Bleu Apple par défaut
        backgroundGradient: [
            Color(hex: 0xFFFFFF),
            Color(hex: 0xF5F5F7)
        ],
        fontFamily: "SF Pro Text",
        presets: ThemePresets(
            showLogos: true,
            showLogosDefault: true,
            osdDuration: 5,
            swapUpDown: false,
            channelCardStyle: .standard,
            gridColumnCount: 4,
            itemSpacing: 12,
            defaultPlaybackMode: .auto,
            autoResume: true,
            rememberPlaybackPosition: false,
            adultFilter: false,
            countryFilterEnabled: true,
            countryFilterPriority: ["ARABIC", "FRENCH"],
            remoteMode: .auto,
            remoteDelay: 0.5,
            osdStyle: .detailed,
            showChannelNumber: true,
            showCurrentProgram: true,
            showNotifications: true,
            notificationSound: false,
            videoQuality: .high,
            audioTrackPreference: .original,
            sidebarCollapsedDefault: false,
            favoriteSortMode: .recent,
            compactViewMode: false
        )
    )
    
    static let night = Theme(
        id: "night",
        name: "Noir",
        iconName: "theme_night",
        accentColor: Color(hex: 0xFFFFFF), // Blanc pour thème nuit
        backgroundGradient: [
            Color(hex: 0x1A1A1A),
            Color(hex: 0x252526)
        ],
        fontFamily: "SF Pro Text",
        presets: ThemePresets(
            showLogos: true,
            showLogosDefault: true,
            osdDuration: 5,
            swapUpDown: false,
            channelCardStyle: .standard,
            gridColumnCount: 4,
            itemSpacing: 12,
            defaultPlaybackMode: .auto,
            autoResume: true,
            rememberPlaybackPosition: false,
            adultFilter: false,
            countryFilterEnabled: true,
            countryFilterPriority: ["ARABIC", "FRENCH"],
            remoteMode: .auto,
            remoteDelay: 0.5,
            osdStyle: .detailed,
            showChannelNumber: true,
            showCurrentProgram: true,
            showNotifications: true,
            notificationSound: false,
            videoQuality: .high,
            audioTrackPreference: .original,
            sidebarCollapsedDefault: false,
            favoriteSortMode: .recent,
            compactViewMode: false
        )
    )
}

// Pour pouvoir utiliser Color(hex:)
extension Color {
    init(hex: UInt, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: alpha
        )
    }
}
#endif