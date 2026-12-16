import SwiftUI

struct GeneralSettingsView: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var library: LibraryStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                Text("Réglages")
                    .font(.largeTitle.bold())

                // Lecteur
                card(title: "Lecteur") {
                    VStack(alignment: .leading, spacing: 20) {
                        Toggle("Format de flux HLS (.m3u8)", isOn: $settings.settings.useHLS)
                            .frame(maxWidth: 900, alignment: .leading)
                        Text("Désactive pour forcer le format TS (.ts), utile avec certains serveurs Xtream anciens.")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Text("Durée d'affichage de l'OSD")
                            .font(.callout)
                        HStack(spacing: 14) {
                            ForEach([2.0, 4.0, 6.0, 10.0], id: \.self) { value in
                                Button {
                                    settings.settings.osdDuration = value
                                } label: {
                                    Text("\(Int(value)) s")
                                        .padding(.horizontal, 18)
                                        .padding(.vertical, 8)
                                }
                                .buttonStyle(.card)
                                .opacity(settings.settings.osdDuration == value ? 1 : 0.6)
                            }
                        }

                        Toggle("Afficher les logos des chaînes", isOn: $settings.settings.showLogos)
                            .frame(maxWidth: 900, alignment: .leading)
                    }
                }

                // Télécommande
                card(title: "Télécommande") {
                    VStack(alignment: .leading, spacing: 20) {
                        Toggle("Inverser flèche haut et flèche bas (zapping)", isOn: $settings.settings.swapUpDown)
                            .frame(maxWidth: 900, alignment: .leading)

                        HStack(spacing: 16) {
                            NavigationLink(value: AppRoute.remote) {
                                Label("Affecter les touches", systemImage: "appletvremote.gen4")
                                    .padding(.horizontal, 18)
                                    .padding(.vertical, 8)
                            }
                            .buttonStyle(.card)

                            Button {
                                settings.resetMapping()
                            } label: {
                                Label("Réinitialiser", systemImage: "arrow.counterclockwise")
                                    .padding(.horizontal, 18)
                                    .padding(.vertical, 8)
                            }
                            .buttonStyle(.card)
                        }
                    }
                }

                // Reprise
                card(title: "Démarrage") {
                    VStack(alignment: .leading, spacing: 18) {
                        Toggle("Reprendre sur la dernière chaîne regardée", isOn: $settings.settings.startLastChannel)
                            .frame(maxWidth: 900, alignment: .leading)
                        if let id = settings.settings.lastChannelID,
                           let channel = library.channel(of: id) {
                            Text("Dernière chaîne : \(channel.name)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                // À propos
                card(title: "À propos") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("HAIZER IPTV 1.2")
                            .font(.callout)
                        Text("Version non signée installée via Sideloadly. La signature gratuite Apple expire au bout de 7 jours : réinstalle ou utilise atvloadly pour la renouveler automatiquement.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: 1000, alignment: .leading)
                    }
                }
            }
            .padding(60)
        }
    }

    @ViewBuilder
    private func card<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(title)
                .font(.title3.bold())
            content()
        }
        .padding(26)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22))
    }
}
