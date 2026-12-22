import SwiftUI

/// Vue de sélection de thème dans les Réglages.
/// Affiche la liste des thèmes disponibles avec leur icône,
/// permet de basculer entre le thème Classique et Noir,
/// et assure la migration complète de tous les paramètres.
struct SettingsThemeView: View {
    // MARK: - Environment
    
    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var library: LibraryStore
    
    // MARK: - Body
    
    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 28) {
                    // En-tête
                    themeHeaderSection
                    
                    // Liste des thèmes
                    themeSelectionSection
                    
                    // Informations de migration
                    migrationInfoSection
                    
                    // Bouton de restauration
                    restoreButtonSection
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .navigationTitle("Thème")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.large)
                #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Terminé") {
                            // Retour sans changement
                        }
                    }
                }
            }
            .background(
                LinearGradient(
                    colors: themeManager.currentTheme.backgroundGradient,
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .foregroundColor(themeManager.currentTheme.accentColor)
        }
    }
    
    // MARK: - En-tête
    
    private var themeHeaderSection: some View {
        VStack(spacing: 16) {
            // Aperçu du thème actuel
            HStack(alignment: .center, spacing: 16) {
                // Icône du thème
                ZStack {
                    Circle()
                        .fill(themeManager.currentTheme.accentColor.opacity(0.2))
                        .frame(width: 60, height: 60)
                    
                    Image(themeManager.currentTheme.iconName)
                        .renderingMode(.template)
                        .foregroundColor(themeManager.currentTheme.accentColor)
                        .frame(width: 30, height: 30)
                }
                
                // Nom du thème
                VStack(alignment: .leading, spacing: 4) {
                    Text(themeManager.currentTheme.name)
                        .font(.system(size: 30, weight: .bold))
                        .foregroundColor(themeManager.currentTheme.accentColor)
                    
                    Text("ID: \(themeManager.currentTheme.id)")
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                }
                
                // Indicateur "actif"
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(themeManager.currentTheme.accentColor)
            }
            
            // Description visuelle
            HStack(spacing: 12) {
                // Aperçu couleur d'accent
                Rectangle()
                    .fill(themeManager.currentTheme.accentColor)
                    .frame(width: 40, height: 20)
                    .cornerRadius(4)
                    .overlay(
                        Text("Aperçu")
                            .font(.system(size: 10))
                            .foregroundColor(.primary)
                    )
                
                // Aperçu fond
                Rectangle()
                    .fill(themeManager.currentTheme.backgroundGradient[0])
                    .frame(width: 40, height: 20)
                    .cornerRadius(4)
                    .overlay(
                        Text("Fond")
                            .font(.system(size: 10))
                            .foregroundColor(.primary)
                    )
            }
        }
    }
    
    // MARK: - Sélection de thème
    
    private var themeSelectionSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Sélectionner un thème")
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(.primary)
            
            VStack(spacing: 12) {
                ForEach(Theme.themes) { theme in
                    ThemeRowView(
                        theme: theme,
                        isSelected: themeManager.currentTheme.id == theme.id,
                        action: { switchTheme(theme) }
                    )
                }
            }
        }
    }
    
    // MARK: - Section migration
    
    private var migrationInfoSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Migration des paramètres")
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(.primary)
            
            Text("""
                Tous vos paramètres de lecture, playlist, télécommande et filtres seront préservés lors du changement de thème.
                Seules l'apparence (couleurs, fond) changera.
                """)
                .font(.system(size: 14))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
    
    // MARK: - Bouton restauration
    
    private var restoreButtonSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(action: resetToDefaults) {
                HStack {
                    Image(systemName: "arrow.counterclockwise")
                    Text("Rétablir les paramètres par défaut")
                        .font(.system(size: 17, weight: .medium))
                    Spacer()
                }
                .padding(12)
                .foregroundColor(.red)
                .background(Color.red.opacity(0.1))
                .cornerRadius(10)
            }
            
            Button(action: exportPresets) {
                HStack {
                    Image(systemName: "square.and.arrow.up")
                    Text("Exporter les paramètres")
                        .font(.system(size: 17, weight: .medium))
                    Spacer()
                }
                .padding(12)
                .foregroundColor(.blue)
                .background(Color.blue.opacity(0.1))
                .cornerRadius(10)
            }
        }
    }
    
    // MARK: - Actions
    
    private func switchTheme(_ newTheme: Theme) {
        // 1. Sauvegarder les présets actuels avant de changer
        themeManager.sauvegarderPresets()
        
        // 2. Changer le thème
        themeManager.setTheme(newTheme)
        
        // 3. Les présets migrés sont maintenant actifs
        // Afficher un message de confirmation (optionnel)
    }
    
    private func resetToDefaults() {
        // Réinitialiser aux présets par défaut du thème actuel
        themeManager.presets = ThemeManager.presetsParDefaut(pour: themeManager.currentTheme)
        // Sauvegarder immédiatement
        themeManager.sauvegarderPresets()
    }
    
    private func exportPresets() {
        // Exporter les présets actuels vers UserDefaults pour sauvegarde
        if let encoded = try? JSONEncoder().encode(themeManager.presets) {
            UserDefaults.standard.set(encoded, forKey: "haizer_exported_presets")
            // Message de confirmation (simulé)
        }
    }
}

// MARK: - Theme Row View

struct ThemeRowView: View {
    let theme: Theme
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                // Icône du thème
                ZStack {
                    Circle()
                        .fill(isSelected ? theme.accentColor.opacity(0.2) : Color.clear)
                        .frame(width: 44, height: 44)
                    
                    Image(theme.iconName)
                        .renderingMode(.template)
                        .foregroundColor(isSelected ? theme.accentColor : .primary)
                        .frame(width: 24, height: 24)
                }
                
                // Nom du thème
                VStack(alignment: .leading, spacing: 4) {
                    Text(theme.name)
                        .font(.system(size: 18, weight: .medium))
                        .foregroundColor(isSelected ? theme.accentColor : .primary)
                    
                    Text("ID: \(theme.id)")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
                
                // Indicateur "sélectionné"
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(theme.accentColor)
                        .font(.system(size: 22))
                }
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isSelected ? theme.accentColor.opacity(0.1) : Color.clear)
            )
        }
    }
}