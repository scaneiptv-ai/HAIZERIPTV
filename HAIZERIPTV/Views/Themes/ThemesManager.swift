import SwiftUI
import Foundation

/// Gestionnaire partagé du thème. Utilisé via `@StateObject private var themeManager = ThemeManager()`
@MainActor
final class ThemeManager: ObservableObject {

    /// Instance partagée (source de vérité unique pour toute l'application)
    static let shared = ThemeManager()

    // MARK: - Published Properties

    /// Thème actuellement actif
    @Published var currentTheme: Theme

    /// Prétens actuels (tous les paramètres d'interface)
    @Published var presets: ThemePresets

    /// Nombre de bascules de thème (affiche sur l'accueil pour vérifier l'installe)
    @Published var themeSwitchCount: Int

    // MARK: - Keys UserDefaults

    private enum Keys {
        static let currentTheme = "haizer_current_theme"
        static let presetsClassic = "haizer_presets_classic"
        static let presetsNight = "haizer_presets_night"
        static let presets = "haizer_presets"
        static let switchCount = "haizer_theme_switch_count"
    }

    /// Clé UserDefaults du thème actif
    var userDefaultsKey: String { Keys.currentTheme }

    // MARK: - Initialisation

    init() {
        // Nombre de bascules (persisté)
        themeSwitchCount = UserDefaults.standard.integer(forKey: Keys.switchCount)

        // Récupérer le thème sauvegardé ou par défaut
        let savedThemeID = UserDefaults.standard.string(forKey: Keys.currentTheme) ?? "classic"
        let theme = Theme.themes.first(where: { $0.id == savedThemeID }) ?? .classic
        currentTheme = theme

        // Charger les prétens sauvegardés pour ce thème (variables locales : self pas encore disponible)
        if let storedData = UserDefaults.standard.data(forKey: "\(Keys.presets)_\(theme.id)"),
           let decoded = try? JSONDecoder().decode(ThemePresets.self, from: storedData) {
            presets = decoded
        } else {
            // Première utilisation : utiliser les prétens du thème actif
            presets = theme.presets
            sauvegarderPresets()
        }
    }

    // MARK: - Change de thème

    /// Change le thème actif et migre TOUS les paramètres fonctionnels
    func setTheme(_ newTheme: Theme) {
        let oldID = currentTheme.id
        guard newTheme.id != oldID else { return }

        // 1. Sauvegarder les prétens actuels du thème source
        sauvegarderPresets()

        // 2. Changer le thème
        currentTheme = newTheme

        // 3. Migrer les prétens du thème source vers le nouveau thème
        if let migrated = migrerPresets(source: oldID, target: newTheme.id) {
            presets = migrated
        } else {
            // Fallback : préréglages par défaut du nouveau thème
            presets = newTheme.presets
        }

        // 4. Compteur de bascule (visible sur l'écran d'accueil)
        themeSwitchCount += 1
        UserDefaults.standard.set(themeSwitchCount, forKey: Keys.switchCount)

        // 5. Sauvegarder le thème actif + ses préréglages migrés
        sauvegarderPresets()
    }

    /// Alias spec : migre les préréglages d'un thème vers un autre (toutes les options fonctionnelles)
    func migratePresets(from: Theme, to: Theme) -> ThemePresets {
        migrerPresets(source: from.id, target: to.id) ?? to.presets
    }

    /// Rétablit les préréglages par défaut du thème courant
    func resetPresets() {
        presets = ThemeManager.presetsParDefaut(pour: currentTheme)
        sauvegarderPresets()
    }
    
    // MARK: - Migration des paramètres
    
    /// Migre les paramètres d'un thème vers un autre.
    /// Tout les paramètres fonctionnels sont préservés.
    /// Seules les propriétés visuelles (couleurs, polices) peuvent changer.
    private func migrerPresets(source: String, target: String) -> ThemePresets? {
        // Récupérer les présets sauvegardés du thème source
        guard let storedData = UserDefaults.standard.data(forKey: "\(Keys.presets)_\(source)"),
              var sourcePresets = try? JSONDecoder().decode(ThemePresets.self, from: storedData) else {
            // Pas de données sauvegardées, retourner nil
            return nil
        }
        
        // Créer les nouveaux présets avec les valeurs sauvegardées
        // Mais en forçant les valeurs visuelles spécifiques au thème cible
        var targetPresets = ThemePresets()
        
        // MAPAGE COMPLET : chaque propriété est explicitement mappée
        // Les valeurs visuelles (couleurs, polices) sont remplacées par celles du thème cible
        // Toutes les autres valeurs fonctionnelles sont préservées
        
        // --- Affichage ---
        targetPresets.showLogos = sourcePresets.showLogos
        targetPresets.showLogosDefault = sourcePresets.showLogosDefault
        targetPresets.osdDuration = sourcePresets.osdDuration
        targetPresets.swapUpDown = sourcePresets.swapUpDown
        
        // --- Affichage des listes ---
        targetPresets.channelCardStyle = sourcePresets.channelCardStyle
        targetPresets.gridColumnCount = sourcePresets.gridColumnCount
        targetPresets.itemSpacing = sourcePresets.itemSpacing
        
        // --- Lecture ---
        targetPresets.defaultPlaybackMode = sourcePresets.defaultPlaybackMode
        targetPresets.autoResume = sourcePresets.autoResume
        targetPresets.rememberPlaybackPosition = sourcePresets.rememberPlaybackPosition
        
        // --- Filtres ---
        targetPresets.adultFilter = sourcePresets.adultFilter
        targetPresets.countryFilterEnabled = sourcePresets.countryFilterEnabled
        // Priority: on préserve l'ordre mais on peut ajuster pour le nouveau thème
        targetPresets.countryFilterPriority = sourcePresets.countryFilterPriority
        
        // --- Télécommande ---
        targetPresets.remoteMode = sourcePresets.remoteMode
        targetPresets.remoteDelay = sourcePresets.remoteDelay
        
        // --- Affichage OSD ---
        targetPresets.osdStyle = sourcePresets.osdStyle
        targetPresets.showChannelNumber = sourcePresets.showChannelNumber
        targetPresets.showCurrentProgram = sourcePresets.showCurrentProgram
        
        // --- Notifications ---
        targetPresets.showNotifications = sourcePresets.showNotifications
        targetPresets.notificationSound = sourcePresets.notificationSound
        
        // --- Qualité ---
        targetPresets.videoQuality = sourcePresets.videoQuality
        targetPresets.audioTrackPreference = sourcePresets.audioTrackPreference
        
        // --- Interface ---
        targetPresets.sidebarCollapsedDefault = sourcePresets.sidebarCollapsedDefault
        targetPresets.favoriteSortMode = sourcePresets.favoriteSortMode
        targetPresets.compactViewMode = sourcePresets.compactViewMode
        
        return targetPresets
    }
    
    // MARK: - Sauvegarde
    
    /// Sauvegarde les prétens actuels dans UserDefaults
    func sauvegarderPresets() {
        if let encoded = try? JSONEncoder().encode(presets) {
            UserDefaults.standard.set(encoded, forKey: "\(Keys.presets)_\(currentTheme.id)")
        }
        UserDefaults.standard.set(currentTheme.id, forKey: Keys.currentTheme)
    }
    
    // MARK: - Prétens par défaut par thème
    
    /// Retourne les prétens par défaut pour un thème donné
    static func presetsParDefaut(pour theme: Theme) -> ThemePresets {
        // Initialiser avec les prétens du thème, ou des valeurs par défaut
        ThemePresets(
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
    }
}

// MARK: - Extensions utiles

extension Theme {
    /// Tous les thèmes disponibles dans l'application
    static var themes: [Theme] {
        [.classic, .night, .stbemu]
    }
    
    /// Titre affiché dans l'interface
    var displayName: String {
        name
    }
    
    /// Icône Image asset à utiliser
    var displayIcon: String {
        iconName
    }
}

// Helper pour Color(hex:) étendu dans Theme.swift
// (déjà inclus dans Theme.swift)
