import SwiftUI

struct RemoteSettingsView: View {
    @ObservedObject var settings: SettingsStore
    @State private var editing: RemoteButton?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Télécommande")
                        .font(.largeTitle.bold())
                    Text("Choisis l'action de chaque touche pendant la lecture. La Siri Remote garde ses gestes système : ici tu définis ce que fait l'app quand la touche arrive dessus.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: 1200, alignment: .leading)
                }

                VStack(spacing: 12) {
                    ForEach(RemoteButton.allButtons) { button in
                        Button {
                            editing = button
                        } label: {
                            HStack(spacing: 18) {
                                Image(systemName: button.symbol)
                                    .font(.system(size: 22))
                                    .frame(width: 40)
                                Text(button.title)
                                    .font(.callout)
                                Spacer()
                                Text(storedAction(for: button).title)
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 22)
                            .padding(.vertical, 14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.card)
                    }
                }

                HStack(spacing: 16) {
                    Button {
                        settings.resetMapping()
                    } label: {
                        Label("Réinitialiser les touches", systemImage: "arrow.counterclockwise")
                            .padding(.horizontal, 18)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.card)

                    Toggle("Inverser haut / bas", isOn: $settings.settings.swapUpDown)
                        .frame(width: 520)
                }
                .padding(.top, 10)
            }
            .padding(60)
        }
        .sheet(item: $editing) { button in
            ActionPickerView(button: button)
                .environmentObject(settings)
        }
    }

    private func storedAction(for button: RemoteButton) -> RemoteAction {
        settings.settings.mapping[button.rawValue] ?? .none
    }
}

struct ActionPickerView: View {
    let button: RemoteButton
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Action pour « \(button.title) »")
                    .font(.title3.bold())
                    .padding(.bottom, 8)

                ForEach(RemoteAction.allCases) { action in
                    Button {
                        settings.setAction(action, for: button)
                        dismiss()
                    } label: {
                        HStack(spacing: 16) {
                            Image(systemName: action.symbol)
                                .frame(width: 34)
                            Text(action.title)
                            Spacer()
                            if settings.settings.mapping[button.rawValue] == action {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.card)
                }
            }
            .padding(50)
        }
    }
}
