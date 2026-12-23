import SwiftUI

/// Vue de sélection de thème dans les Réglages.
/// Bascule entre Classique (bleu royal) et Noir (fond sombre, accents ambre)
/// en conservant TOUS les paramètres fonctionnels.
struct SettingsThemeView: View {
    @EnvironmentObject var themeManager: ThemeManager

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                Text("Choisissez l'apparence de l'application. Toutes vos options (lecture, playlist, télécommande, filtres) sont conservées.")
                    .font(.system(size: 18))
                    .foregroundColor(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(spacing: 16) {
                    ForEach(Theme.themes) { theme in
                        ThemeRowView(theme: theme, isSelected: themeManager.currentTheme.id == theme.id) {
                            themeManager.setTheme(theme)
                        }
                    }
                }

                Button(action: { themeManager.resetPresets() }) {
                    HStack(spacing: 12) {
                        Image(systemName: "arrow.counterclockwise")
                        Text("Rétablir les paramètres par défaut")
                            .font(.system(size: 19, weight: .medium))
                        Spacer()
                    }
                    .padding(16)
                    .foregroundColor(Palette.textPrimary)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Palette.glass))
                }
                .buttonStyle(.plain)
            }
            .padding(36)
        }
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle("Thème")
    }
}

// MARK: - Ligne de thème

struct ThemeRowView: View {
    let theme: Theme
    let isSelected: Bool
    let action: () -> Void

    private var subtitle: String {
        theme.id == "night" ? "Fond noir, accents ambre" : "Bleu royal, accents cyan"
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 18) {
                // Aperçu miniature : fond dégradé + couleur d'accent
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(LinearGradient(colors: theme.backgroundGradient,
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 78, height: 50)
                    RoundedRectangle(cornerRadius: 4)
                        .fill(theme.accentColor)
                        .frame(width: 36, height: 8)
                        .offset(y: 12)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(theme.name)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundColor(Palette.textPrimary)
                    Text(subtitle)
                        .font(.system(size: 15))
                        .foregroundColor(Palette.textMuted)
                }

                Spacer()

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 26))
                        .foregroundColor(theme.accentColor)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16).fill(isSelected ? Palette.glassElevated : Palette.glass))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(isSelected ? theme.accentColor : Palette.border, lineWidth: isSelected ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
    }
}
