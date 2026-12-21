import SwiftUI

/// Pavé numérique à l'écran : la Siri Remote n'a pas de touches chiffres,
/// on saisit donc le numéro de chaîne avec les flèches et le clic.
struct NumericKeypadView: View {

    var maxDigits: Int = 4
    var onSubmit: (Int) -> Void
    var onCancel: () -> Void

    @State private var digits: String = ""
    @FocusState private var focused: String?

    private let keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "⌫", "0", "OK"]

    var body: some View {
        ZStack {
            Color.black.opacity(0.78).ignoresSafeArea()
            VStack(spacing: 22) {
                VStack(spacing: 6) {
                    Text("Numéro de chaîne")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                    Text(digits.isEmpty ? "—" : digits)
                        .font(.system(size: 60, weight: .heavy, design: .rounded))
                        .foregroundStyle(digits.isEmpty ? .white.opacity(0.35) : Palette.green)
                        .frame(minWidth: 200)
                }

                LazyVGrid(columns: Array(repeating: GridItem(.fixed(96), spacing: 14), count: 3), spacing: 14) {
                    ForEach(keys, id: \.self) { key in
                        Button {
                            tap(key)
                        } label: {
                            Text(key)
                                .font(.system(size: key.count > 1 ? 22 : 32, weight: .bold, design: .rounded))
                                .frame(width: 96, height: 74)
                        }
                        .buttonStyle(.card)
                        .focused($focused, equals: key)
                    }
                }

                Text("Flèches pour choisir · OK pour valider · Menu pour fermer")
                    .font(.system(size: 15))
                    .foregroundStyle(.white.opacity(0.45))
            }
            .padding(40)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26))
        }
        .onAppear { focused = "1" }
        .onExitCommand { onCancel() }
    }

    private func tap(_ key: String) {
        switch key {
        case "⌫":
            if !digits.isEmpty { digits.removeLast() }
        case "OK":
            if let value = Int(digits), value > 0 {
                onSubmit(value)
            } else {
                onCancel()
            }
        default:
            guard digits.count < maxDigits else { return }
            if digits == "0" { digits = key } else { digits += key }
        }
    }
}
