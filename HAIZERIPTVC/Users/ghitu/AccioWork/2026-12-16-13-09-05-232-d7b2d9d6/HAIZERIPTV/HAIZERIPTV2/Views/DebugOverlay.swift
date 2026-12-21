import SwiftUI

/// Bandeau de mesures, lisible à distance sur une TV 1080p.
///
/// Il reste au-dessus de l'interface et du lecteur : on voit donc les chiffres
/// au moment exact du démarrage et du changement de chaîne, sans avoir à ouvrir
/// un écran de réglages.
struct DebugOverlay: View {

    @ObservedObject var diag = Diagnostics.shared
    var fontSize: CGFloat = 19

    /// 2.50 : le diagnostic se masque. Il reste disponible via
    /// Réglages → « Afficher le diagnostic » pour les prochaines mesures.
    /// Masque par defaut : plus rien a l'ecran. Reactivable dans
    /// Reglages -> « Afficher le diagnostic ».
    private var visible: Bool {
        // Mise au point EPG : affiche par defaut. Se coupe dans Reglages.
        if UserDefaults.standard.object(forKey: "diagAffiche") == nil { return false }
        return UserDefaults.standard.bool(forKey: "diagAffiche")
    }

    var body: some View {
        if visible {
            contenu
        }
    }

    private var contenu: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(diag.lines.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.system(size: fontSize, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        // Sans cela, tvOS conserve l'ancien texte sous le nouveau pendant le
        // changement de longueur des lignes : deux lignes se superposaient
        // (« zap » par-dessus « catalogue »).
        .transaction { $0.animation = nil }
        .animation(nil, value: diag.lines)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Color.black.opacity(0.66), in: RoundedRectangle(cornerRadius: 10))
        .allowsHitTesting(false)
        .task {
            // Le catalogue part sur le disque en tâche de fond : la ligne
            // « disque » est donc relue régulièrement, sinon elle resterait
            // figée sur l'état du démarrage et ne montrerait jamais l'échec.
            while !Task.isCancelled {
                refreshDisk()
                try? await Task.sleep(nanoseconds: 1_500_000_000)
            }
        }
    }

    @MainActor
    private func refreshDisk() {
        guard let source = SettingsStoreRef.current?.activeSource else { return }
        Diagnostics.shared.disk(CatalogCache.diagnosticLine(for: source.id))
    }
}
