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
        accentColor: Color(hex: 0x38BDF8), // Cyan de l'interface actuelle
        backgroundGradient: [
            Color(hex: 0x041744), // abyss
            Color(hex: 0x0F4EC2)  // sapphire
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
        accentColor: Color(hex: 0xFBBF24), // Ambre pour le thème nuit
        backgroundGradient: [
            Color(hex: 0x111111),
            Color(hex: 0x252526)
        ],
        fontFamily: "SF Pro Rounded",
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

// MARK: - Palette de couleurs du thème

struct ThemePalette {
    let backgroundGradient: [Color]
    let midnight: Color
    let abyss: Color
    let royalBlue: Color
    let sapphire: Color
    let azure: Color
    let glass: Color
    let glassElevated: Color
    let border: Color
    let borderBright: Color
    let focusCyan: Color
    let focusPill: Color
    let focusPillText: Color
    let textPrimary: Color
    let textSecondary: Color
    let textMuted: Color

    /// Bleu royal actuel de l'application (photos de référence)
    static let classic = ThemePalette(
        backgroundGradient: [Color(hex: 0x041744), Color(hex: 0x0F4EC2)],
        midnight: Color(hex: 0x020B24), abyss: Color(hex: 0x041744), royalBlue: Color(hex: 0x082D7B),
        sapphire: Color(hex: 0x0F4EC2), azure: Color(hex: 0x1E6BF1),
        glass: Color(hex: 0x072461).opacity(0.80), glassElevated: Color(hex: 0x0B3280).opacity(0.90),
        border: Color(hex: 0x7DD3FC).opacity(0.30), borderBright: Color(hex: 0x60A5FA),
        focusCyan: Color(hex: 0x38BDF8), focusPill: Color(hex: 0xF1F6FF), focusPillText: Color(hex: 0x061E54),
        textPrimary: Color(hex: 0xF8FAFC), textSecondary: Color(hex: 0xBFD4F5), textMuted: Color(hex: 0x7FA3D9)
    )

    /// Noir / ambre : fond sombre, accents ambre
    static let night = ThemePalette(
        backgroundGradient: [Color(hex: 0x0A0A0C), Color(hex: 0x1C1C20)],
        midnight: Color(hex: 0x000000), abyss: Color(hex: 0x0A0A0C), royalBlue: Color(hex: 0x141416),
        sapphire: Color(hex: 0x1E1E22), azure: Color(hex: 0x2A2A30),
        glass: Color(hex: 0x1A1A1E).opacity(0.85), glassElevated: Color(hex: 0x24242A).opacity(0.95),
        border: Color(hex: 0xFFFFFF).opacity(0.18), borderBright: Color(hex: 0xFBBF24),
        focusCyan: Color(hex: 0xFBBF24), focusPill: Color(hex: 0xF5F5F7), focusPillText: Color(hex: 0x111111),
        textPrimary: Color(hex: 0xF5F5F7), textSecondary: Color(hex: 0xC9C9CF), textMuted: Color(hex: 0x8E8E93)
    )
}

/// Palette active lue par `Palette` (mise à jour par ThemeManager)
enum ThemeRuntime {
    static var palette: ThemePalette = .classic
}

extension Theme {
    var palette: ThemePalette { id == "night" ? .night : (id == "stbemu" ? .stbemu : .classic) }

    static let stbemu = Theme(
        id: "stbemu",
        name: "STBEmu",
        iconName: "theme_stbemu",
        accentColor: Color(hex: 0x67E8F9),
        backgroundGradient: [Color(hex: 0x12306E), Color(hex: 0x0B1C46)],
        fontFamily: "SF Pro Text",
        presets: ThemePresets()
    )
}

extension ThemePalette {
    /// Bleu vitré du design STBEmu / MAG
    static let stbemu = ThemePalette(
        backgroundGradient: [Color(hex: 0x12306E), Color(hex: 0x0B1C46)],
        midnight: Color(hex: 0x041744), abyss: Color(hex: 0x0B1C46), royalBlue: Color(hex: 0x12306E),
        sapphire: Color(hex: 0x1E3A8A), azure: Color(hex: 0x2563EB),
        glass: Color(hex: 0x12306E).opacity(0.88), glassElevated: Color(hex: 0x123060).opacity(0.95),
        border: Color(hex: 0x82B9FF).opacity(0.45), borderBright: Color(hex: 0x67E8F9),
        focusCyan: Color(hex: 0x67E8F9), focusPill: Color(hex: 0xF1F6FF), focusPillText: Color(hex: 0x061E54),
        textPrimary: Color(hex: 0xFFFFFF), textSecondary: Color(hex: 0xCBDCF8), textMuted: Color(hex: 0x8FB0E0)
    )
}
