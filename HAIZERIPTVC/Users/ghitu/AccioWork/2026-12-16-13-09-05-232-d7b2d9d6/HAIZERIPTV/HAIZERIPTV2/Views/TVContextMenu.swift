import SwiftUI

/// Une entrée du petit menu d'appui long.
struct TVMenuAction: Identifiable {
    let id = UUID()
    var title: String
    var symbol: String
    var isDestructive: Bool = false
    var action: () -> Void
}

/// Petit menu contextuel maison, affiché après un appui long sur une chaîne,
/// un film, une série ou une catégorie.
///
/// Il remplace le menu système : l'affichage est stable (une simple
/// superposition), les options sont adaptées au type d'élément, et la
/// télécommande reste sur place. Le bouton Menu ferme le menu sans quitter la
/// liste.
struct TVContextMenu: View {

    let title: String
    let subtitle: String
    let actions: [TVMenuAction]
    var onClose: () -> Void

    @FocusState private var focusedAction: UUID?

    var body: some View {
        ZStack {
            Color.black.opacity(0.62).ignoresSafeArea()

            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 25, weight: .bold))
                        .foregroundStyle(Palette.textPrimary)
                        .lineLimit(2)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 16))
                            .foregroundStyle(Palette.textMuted)
                            .lineLimit(1)
                    }
                }
                .padding(.bottom, 4)

                ForEach(actions) { action in
                    Button {
                        onClose()
                        action.action()
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: action.symbol)
                                .font(.system(size: 20, weight: .semibold))
                                .frame(width: 30)
                            Text(action.title)
                                .font(.system(size: 21, weight: .medium))
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(action.isDestructive ? Palette.amberBright : Palette.textPrimary)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.card)
                    .focused($focusedAction, equals: action.id)
                }

                Button {
                    onClose()
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "xmark")
                            .font(.system(size: 18, weight: .semibold))
                            .frame(width: 30)
                        Text("Fermer")
                            .font(.system(size: 19, weight: .medium))
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(Palette.textMuted)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 9)
                }
                .buttonStyle(.card)
            }
            .padding(26)
            .frame(width: 580, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 24).fill(Color(hex: 0x0A1626).opacity(0.98))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 24).stroke(Color.white.opacity(0.12), lineWidth: 1)
            )
        }
        .transition(.opacity)
        .onAppear { focusedAction = actions.first?.id }
        .onExitCommand { onClose() }
    }
}
