import SwiftUI

/// Palette et metriques validees de HAIZER IPTV 2.
///
/// Reproduit la maquette validee : panneau de verre bleu pose juste
/// au-dessus des tuiles, curseur cyan + liseré violet, accent or.
enum Theme2 {

    // Panneau
    static let panneauHaut = Color(hex: 0x12306E)
    static let panneauBas = Color(hex: 0x0B1C46)
    static let bordPanneau = Color(hex: 0x82B9FF).opacity(0.5)

    // Lignes
    static let ligneFond = Color.white.opacity(0.05)
    static let ligneBord = Color(hex: 0x96BEF5).opacity(0.22)
    static let ligneActiveFond = Color(hex: 0x123060)
    static let texte = Color.white
    static let texteSecondaire = Color(hex: 0xCBDCF8)

    // Curseur
    static let curseurCyan = Color(hex: 0x78E2FF)
    static let curseurViolet = Color(hex: 0xA078FF)
    static let accentOr = Color(hex: 0xFFC62A)

    // Metriques (scene 1920 x 1080)
    static let largeurPanneau: CGFloat = 680
    static let hauteurLigne: CGFloat = 56
    static let ecartLigne: CGFloat = 8
    static let margePanneau: CGFloat = 10
    static let rayonPanneau: CGFloat = 16
    static let rayonLigne: CGFloat = 10
    static let ecartPanneauTuiles: CGFloat = 26

    static let largeurTuile: CGFloat = 540
    static let hauteurTuile: CGFloat = 206
    static let ecartTuile: CGFloat = 30
    static let rayonTuile: CGFloat = 14

    static let policeLigne: CGFloat = 21
    static let policeTuile: CGFloat = 34

    static var fond: some View {
        ZStack {
            Image("AccueilFond")
                .resizable()
                .scaledToFill()
            LinearGradient(
                colors: [Color.black.opacity(0.30), Color(hex: 0x0A1A3C).opacity(0.45)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: 1
        )
    }
}
