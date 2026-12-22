import SwiftUI

@main
struct HAIZERIPTV: App {
    // MARK: - Observed Objects
    
    @StateObject private var themeManager = ThemeManager()
    @StateObject private var settings = SettingsStore.shared
    @StateObject private var library = LibraryStore()
    @State private var isSearchFieldFocused = false
    
    // MARK: - Body
    
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(themeManager)
                .environmentObject(settings)
                .environmentObject(library)
                .themeModifier(theme: themeManager.currentTheme)
                .onAppear {
                    // S'assurer que les prétens sont initialisés pour le thème actif
                    if themeManager.presets.showLogos == false {
                        // Première utilisation, initialiser avec les valeurs par défaut du thème
                        themeManager.presets = ThemeManager.presetsParDefaut(pour: themeManager.currentTheme)
                    }
                }
        }
    }
}

// MARK: - Root View

struct RootView: View {
    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var library: LibraryStore
    
    var body: some View {
        // Utilisation d'un NavigationView ou TabView selon la version
        // Le themeModifier est appliqué au contenu principal
        ContentView()
            .environmentObject(themeManager)
            .environmentObject(settings)
            .environmentObject(library)
    }
}

// MARK: - Content View

struct ContentView: View {
    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var library: LibraryStore
    
    // Helper to format date
    private func formatDate(_ date: Date?) -> String {
        guard let date = date else { return "Jamais" }
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }
    
    var body: some View {
        // Exemple de contenu qui utilise le thème
        VStack(alignment: .leading, spacing: 18) {
            Text("Bienvenue dans HAIZER IPTV")
                .font(.system(size: 34, weight: .bold))
                .foregroundColor(themeManager.currentTheme.accentColor)
            
            // Exemple d'élément utilisant les présets du thème
            Text("Paramètres du thème actif : \(themeManager.currentTheme.name)")
                .font(.system(size: 20))
                .foregroundColor(.primary)
            
            // Nouvelle section : date d'expiration de la playlist en cours
            if let activeSource = settings.activeSource {
                HStack {
                    Image(systemName: "calendar")
                        .foregroundColor(.secondary)
                    Text("Expiration playlist : \(formatDate(activeSource.playlistExpiration))")
                        .font(.system(size: 16))
                        .foregroundColor(.secondary)
                }
            }
            
            // Bouton pour accéder aux réglages de thème
            NavigationLink(destination: SettingsThemeView()) {
                Text("Thèmes et paramètres")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundColor(themeManager.currentTheme.accentColor)
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(themeManager.currentTheme.backgroundGradient.first?.opacity(0.3) ?? Color.gray.opacity(0.3))
                    )
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            LinearGradient(
                colors: themeManager.currentTheme.backgroundGradient,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
    }
}