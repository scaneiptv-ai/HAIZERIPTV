import SwiftUI

/// Palette et metriques du nouveau design (v2).
///
/// Valeurs relevees sur les photos de reference, corrigees de l'ecart
/// habituel d'une photo de television (±10 %). Toutes les vues v2 lisent
/// ces constantes : une seule source de verite pour les couleurs.
enum Theme2 {

    // Fond : degrade diagonal du bleu nuit au bleu vif.
    static let fondHaut = Color(hex: 0x0A2380)
    static let fondBas = Color(hex: 0x1C4BD8)

    /// Panneau de categories : bleu profond legerement translucide.
    static let panneau = Color(hex: 0x123A9E).opacity(0.92)

    /// Ligne de categorie au repos.
    static let ligne = Color(hex: 0x1B45B4).opacity(0.85)
    /// Ligne selectionnee : fond blanc, texte bleu fonce.
    static let ligneActive = Color(hex: 0xF5F8FF)
    static let texteSurActive = Color(hex: 0x0B2A6B)

    static let texte = Color.white
    static let texteSecondaire = Color(hex: 0xA9BFEA)
    static let etoile = Color(hex: 0xA9BFEA)

    // Metriques : exprimees en points pour une scene 1920x1080.
    static let rayonPanneau: CGFloat = 14
    static let rayonLigne: CGFloat = 8
    static let rayonTuile: CGFloat = 12
    static let hauteurLigne: CGFloat = 56
    static let ecartLigne: CGFloat = 6
    static let largeurPanneau: CGFloat = 730

    static let policeLigne: CGFloat = 21
    static let policePetit: CGFloat = 14
    static let policeTitre: CGFloat = 26

    static var fond: some View {
        LinearGradient(
            colors: [fondHaut, fondBas],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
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
