import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var library: LibraryStore

    @State private var showPlayer = false
    @State private var notice: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 38) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("HAIZER IPTV")
                        .font(.system(size: 54, weight: .heavy))
                        .tracking(2)
                    Text("Lecteur IPTV · Xtream Codes · Playlist M3U · Stalker Portal")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 24) {
                    Button {
                        watch()
                    } label: {
                        TileLabel(
                            icon: "play.rectangle.fill",
                            title: "Regarder",
                            subtitle: library.isLoaded ? library.status : "Charger la source et lancer la TV"
                        )
                    }
                    .buttonStyle(.card)

                    NavigationLink(value: AppRoute.channels) {
                        TileLabel(
                            icon: "tv",
                            title: "Chaînes",
                            subtitle: library.isLoaded ? "\(library.channels.count) chaînes, \(library.groups.count) groupes" : "Aucune liste chargée"
                        )
                    }
                    .buttonStyle(.card)

                    NavigationLink(value: AppRoute.sources) {
                        TileLabel(
                            icon: "externaldrive.connected.to.line.below",
                            title: "Sources",
                            subtitle: "\(settings.sources.count) source(s) enregistrée(s)"
                        )
                    }
                    .buttonStyle(.card)

                    NavigationLink(value: AppRoute.remote) {
                        TileLabel(
                            icon: "appletvremote.gen4",
                            title: "Télécommande",
                            subtitle: "Réaffecter chaque touche de la Siri Remote"
                        )
                    }
                    .buttonStyle(.card)

                    NavigationLink(value: AppRoute.settings) {
                        TileLabel(
                            icon: "gearshape.fill",
                            title: "Réglages",
                            subtitle: "Options générales et lecteur"
                        )
                    }
                    .buttonStyle(.card)
                }

                if !library.status.isEmpty {
                    Text(library.status)
                        .font(.callout)
                }

                if let error = library.errorMessage {
                    Text(error)
                        .font(.callout)
                        .foregroundStyle(.orange)
                        .frame(maxWidth: 1200, alignment: .leading)
                }

                if let notice {
                    Text(notice)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                if let source = library.loadedSource {
                    Text("Source active : \(source.displayName) · \(source.kind.title)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)
            }
            .padding(60)
        }
        .fullScreenCover(isPresented: $showPlayer) {
            Group {
                if let source = library.loadedSource {
                    PlayerScreen(
                        channels: library.channels,
                        startIndex: startIndex,
                        source: source
                    )
                    .environmentObject(settings)
                    .environmentObject(library)
                } else {
                    VStack(spacing: 20) {
                        Text("Aucune source chargée")
                            .font(.title3)
                        Text("Ouvre « Sources » pour en ajouter une.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var startIndex: Int {
        if settings.settings.startLastChannel,
           let id = settings.settings.lastChannelID,
           let index = library.index(of: id) {
            return index
        }
        return 0
    }

    private func watch() {
        if library.isLoaded {
            showPlayer = true
            return
        }
        guard let source = settings.sources.first else {
            notice = "Aucune source enregistrée. Ouvre « Sources » pour ajouter ton fournisseur."
            return
        }
        notice = "Chargement de \(source.displayName)…"
        Task {
            await library.load(source: source, useHLS: settings.settings.useHLS)
            notice = library.errorMessage == nil ? library.status : nil
            if library.isLoaded { showPlayer = true }
        }
    }
}
