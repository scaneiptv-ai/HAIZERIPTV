import SwiftUI

// MARK: - Saisie de texte (tvOS)

/// Boîte de dialogue de saisie : adresse d'image, URL de sous-titres…
/// Sur tvOS le champ ouvre le clavier système dès qu'il a le focus.
struct TextPromptView: View {

    let titre: String
    var message: String = ""
    var placeholder: String = ""
    var valeurInitiale: String = ""
    var bouton: String = "Valider"
    let onValider: (String) -> Void
    let onAnnuler: () -> Void

    @State private var texte: String
    @FocusState private var champFocused: Bool

    init(titre: String,
         message: String = "",
         placeholder: String = "",
         valeurInitiale: String = "",
         bouton: String = "Valider",
         onValider: @escaping (String) -> Void,
         onAnnuler: @escaping () -> Void) {
        self.titre = titre
        self.message = message
        self.placeholder = placeholder
        self.valeurInitiale = valeurInitiale
        self.bouton = bouton
        self.onValider = onValider
        self.onAnnuler = onAnnuler
        _texte = State(initialValue: valeurInitiale)
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.78).ignoresSafeArea()

            VStack(alignment: .leading, spacing: 20) {
                Text(titre)
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(.white)
                if !message.isEmpty {
                    Text(message)
                        .font(.system(size: 19))
                        .foregroundStyle(.white.opacity(0.68))
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 12) {
                    Image(systemName: "keyboard")
                        .font(.system(size: 22))
                        .foregroundStyle(Palette.focusCyan)
                    TextField(placeholder, text: $texte)
                        .font(.system(size: 24))
                        .textFieldStyle(.plain)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .focused($champFocused)
                        .onSubmit { onValider(texte) }
                }
                .padding(.horizontal, 20).padding(.vertical, 16)
                .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.18), lineWidth: 1))

                HStack(spacing: 16) {
                    Button("Annuler") { onAnnuler() }
                        .buttonStyle(.card)
                    Button(bouton) { onValider(texte) }
                        .buttonStyle(.card)
                }
            }
            .padding(40)
            .frame(width: 940, alignment: .leading)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26))
            .overlay(RoundedRectangle(cornerRadius: 26).stroke(Color.white.opacity(0.14), lineWidth: 1))
        }
        .onAppear {
            DispatchQueue.main.async { champFocused = true }
        }
        .onExitCommand { onAnnuler() }
    }
}

// MARK: - Pavé PIN

/// Pavé numérique à 4 chiffres pour le contrôle parental. `onComplete`
/// renvoie true si le code est accepté ; sinon le pavé se vide et affiche
/// le message d'erreur.
struct PinPadView: View {

    let titre: String
    var sousTitre: String = ""
    var messageErreur: String = "Code incorrect"
    let onComplete: (String) -> Bool
    let onAnnuler: () -> Void

    @State private var digits: String = ""
    @State private var erreur: String? = nil
    @FocusState private var focused: String?

    private let keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "⌫", "0", "OK"]

    var body: some View {
        ZStack {
            Color.black.opacity(0.80).ignoresSafeArea()

            VStack(spacing: 18) {
                VStack(spacing: 6) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 30))
                        .foregroundStyle(Palette.focusCyan)
                    Text(titre)
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                    if !sousTitre.isEmpty {
                        Text(sousTitre)
                            .font(.system(size: 18))
                            .foregroundStyle(.white.opacity(0.65))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 520)
                    }
                }

                HStack(spacing: 18) {
                    ForEach(0..<4, id: \.self) { index in
                        Circle()
                            .fill(index < digits.count ? Palette.focusCyan : Color.white.opacity(0.18))
                            .frame(width: 22, height: 22)
                    }
                }
                .padding(.top, 2)

                if let erreur {
                    Text(erreur)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Palette.rose)
                }

                LazyVGrid(columns: Array(repeating: GridItem(.fixed(92), spacing: 14), count: 3), spacing: 14) {
                    ForEach(keys, id: \.self) { key in
                        Button {
                            tap(key)
                        } label: {
                            Text(key)
                                .font(.system(size: key.count > 1 ? 21 : 31, weight: .bold, design: .rounded))
                                .frame(width: 92, height: 68)
                        }
                        .buttonStyle(.card)
                        .focused($focused, equals: key)
                    }
                }

                Text("Flèches pour choisir · OK pour valider · Menu pour annuler")
                    .font(.system(size: 15))
                    .foregroundStyle(.white.opacity(0.45))
            }
            .padding(34)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26))
            .overlay(RoundedRectangle(cornerRadius: 26).stroke(Color.white.opacity(0.14), lineWidth: 1))
        }
        .onAppear {
            DispatchQueue.main.async { focused = "1" }
        }
        .onExitCommand { onAnnuler() }
    }

    private func tap(_ key: String) {
        switch key {
        case "⌫":
            if !digits.isEmpty { digits.removeLast() }
            erreur = nil
        case "OK":
            guard digits.count == 4 else { return }
            if onComplete(digits) {
                // Le parent a la main : rien d'autre à faire ici.
            } else {
                digits = ""
                erreur = messageErreur
                focused = "1"
            }
        default:
            guard digits.count < 4 else { return }
            digits += key
            erreur = nil
        }
    }
}

// MARK: - Qualité du signal

/// Quatre barres de qualité (façon réseau mobile) : vert ≥ 3, jaune 2, rouge 1.
struct SignalBarsView: View {
    var bars: Int

    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(0..<4, id: \.self) { index in
                Capsule()
                    .fill(index < bars ? couleur : Color.white.opacity(0.22))
                    .frame(width: 5, height: CGFloat(6 + index * 4))
            }
        }
        .frame(height: 20, alignment: .bottom)
        .accessibilityLabel("Qualité du signal \(max(0, min(4, bars))) sur 4")
    }

    private var couleur: Color {
        if bars >= 3 { return Color(hex: 0x22C55E) }
        if bars == 2 { return Color(hex: 0xFACC15) }
        if bars == 1 { return Color(hex: 0xEF4444) }
        return Color.white.opacity(0.3)
    }
}
