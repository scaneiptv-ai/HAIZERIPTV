import SwiftUI

/// Bandeau de mesures, lisible à distance sur une TV 1080p.
///
/// Il reste au-dessus de l'interface et du lecteur : on voit donc les chiffres
/// au moment exact du démarrage et du changement de chaîne, sans avoir à ouvrir
/// un écran de réglages.
struct DebugOverlay: View {

    @ObservedObject var diag = Diagnostics.shared
    var fontSize: CGFloat = 19

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(diag.lines.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.system(size: fontSize, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Color.black.opacity(0.66), in: RoundedRectangle(cornerRadius: 10))
        .allowsHitTesting(false)
    }
}
