import SwiftUI

struct ChannelBrowserView: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var library: LibraryStore

    @State private var selectedGroup: String?
    @State private var search: String = ""
    @State private var startIndex = 0
    @State private var showPlayer = false

    private let columns = [GridItem(.adaptive(minimum: 320), spacing: 18)]

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .center, spacing: 24) {
                Text("Chaînes")
                    .font(.largeTitle.bold())

                TextField("Rechercher une chaîne", text: $search)
                    .frame(width: 480)

                Spacer()

                Button {
                    reload()
                } label: {
                    Label("Recharger", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.card)
            }

            groupChips

            if library.isLoading {
                HStack(spacing: 16) {
                    ProgressView()
                    Text(library.status)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 12)
            }

            if let error = library.errorMessage {
                Text(error)
                    .foregroundStyle(.orange)
            }

            if filtered.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Aucune chaîne à afficher")
                        .font(.title3)
                    Text("Recharge la source ou choisis un autre groupe.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 30)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 18) {
                        ForEach(filtered) { channel in
                            Button {
                                play(channel)
                            } label: {
                                HStack(spacing: 12) {
                                    if settings.settings.showLogos && !channel.logo.isEmpty {
                                        AsyncImage(url: URL(string: channel.logo)) { image in
                                            image.resizable().scaledToFit()
                                        } placeholder: {
                                            Image(systemName: "tv")
                                        }
                                        .frame(width: 40, height: 40)
                                    } else {
                                        Image(systemName: "tv")
                                    }
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(channel.name)
                                            .font(.callout)
                                            .lineLimit(1)
                                        Text(channel.group)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(14)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.card)
                        }
                    }
                    .padding(.bottom, 40)
                }
            }
        }
        .padding(.horizontal, 60)
        .padding(.top, 40)
        .fullScreenCover(isPresented: $showPlayer) {
            Group {
                if let source = library.loadedSource {
                    PlayerScreen(channels: filtered, startIndex: startIndex, source: source)
                        .environmentObject(settings)
                        .environmentObject(library)
                } else {
                    Text("Source perdue, recharge-la depuis l'accueil.")
                }
            }
        }
    }

    // MARK: Groupes

    private var groupChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                chip(title: "Toutes", active: selectedGroup == nil) {
                    selectedGroup = nil
                }
                ForEach(library.groups) { group in
                    chip(title: group.name, active: selectedGroup == group.name) {
                        selectedGroup = group.name
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func chip(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.callout)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
        }
        .buttonStyle(.card)
        .opacity(active ? 1 : 0.7)
    }

    // MARK: Données

    private var filtered: [Channel] {
        var list = library.channels
        if let group = selectedGroup {
            list = list.filter { $0.group == group }
        }
        let query = search.trimmed.lowercased()
        if !query.isEmpty {
            list = list.filter { $0.name.lowercased().contains(query) }
        }
        return list
    }

    private func play(_ channel: Channel) {
        if let index = filtered.firstIndex(where: { $0.id == channel.id }) {
            startIndex = index
        } else {
            startIndex = 0
        }
        showPlayer = true
    }

    private func reload() {
        guard let source = library.loadedSource ?? settings.sources.first else { return }
        Task { await library.load(source: source, useHLS: settings.settings.useHLS) }
    }
}
