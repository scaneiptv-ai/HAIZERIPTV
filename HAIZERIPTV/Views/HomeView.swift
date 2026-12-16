import SwiftUI

struct HomeHubView: View {

    @ObservedObject var model: AppModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore

    var onNavigate: (Route) -> Void
    var onPlay: (MediaItem) -> Void

    private var live: [MediaItem] { model.filtered(kind: .live, sort: settings.settings.sortMode, radio: settings.settings.tvRadio) }
    private var films: [MediaItem] { model.items(kind: .vod) }
    private var series: [MediaItem] { model.items(kind: .series) }

    var body: some View {
        ZStack {
            background
            ScrollView {
                VStack(alignment: .leading, spacing: 38) {
                    header
                    if let error = model.errorMessage {
                        errorCard(error)
                    }
                    quickTiles
                    if !live.isEmpty {
                        rail(title: "EN DIRECT", items: Array(live.prefix(24)))
                    }
                    if !films.isEmpty {
                        posterRail(title: "FILMS", items: Array(films.prefix(24)))
                    }
                    if !series.isEmpty {
                        posterRail(title: "SÉRIES", items: Array(series.prefix(24)))
                    }
                    if live.isEmpty && films.isEmpty && series.isEmpty && model.errorMessage == nil {
                        emptyCard
                    }
                }
                .padding(.horizontal, 70)
                .padding(.vertical, 50)
            }
        }
        .navigationTitle("")
    }

    // MARK: Blocs

    private var background: some View {
        LinearGradient(colors: [Palette.deep, Color.black], startPoint: .topLeading, endPoint: .bottomTrailing)
            .ignoresSafeArea()
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 8) {
                Text("HAIZER IPTV")
                    .font(.system(size: 46, weight: .heavy))
                    .foregroundStyle(.white)
                HStack(spacing: 12) {
                    if let source = settings.activeSource {
                        Label(source.displayName, systemImage: source.kind.symbol)
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(Palette.green)
                    }
                    Text(model.status)
                        .font(.system(size: 18))
                        .foregroundStyle(.white.opacity(0.55))
                    if model.isLoading { ProgressView().scaleEffect(0.7) }
                }
            }
            Spacer()
            Button {
                onNavigate(.settings)
            } label: {
                Label("Réglages", systemImage: "gearshape")
                    .font(.system(size: 20, weight: .medium))
                    .padding(.horizontal, 20).padding(.vertical, 12)
                    .background(Palette.card, in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private var quickTiles: some View {
        VStack(alignment: .leading, spacing: 16) {
            RailTitle(title: "Accès rapide")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 22) {
                    SectionTile(title: "Direct TV", subtitle: "\(live.count) chaînes", symbol: "tv") {
                        onNavigate(.live)
                    }
                    SectionTile(title: "Films", subtitle: "\(films.count) titres", symbol: "film") {
                        onNavigate(.vod)
                    }
                    SectionTile(title: "Séries", subtitle: "\(series.count) séries", symbol: "play.rectangle.on.rectangle") {
                        onNavigate(.series)
                    }
                    SectionTile(title: "Recherche", subtitle: "Chaîne, film ou série", symbol: "magnifyingglass") {
                        onNavigate(.search)
                    }
                    SectionTile(title: "Favoris", subtitle: "\(library.data.favorites.count) favoris", symbol: "star") {
                        onNavigate(.favorites)
                    }
                    SectionTile(title: "Sources", subtitle: "\(settings.sources.count) source(s)", symbol: "externaldrive.connected.to.line.below") {
                        onNavigate(.sources)
                    }
                    SectionTile(title: "Télécommande", subtitle: "Touches personnalisées", symbol: "appletvremote.gen4") {
                        onNavigate(.remote)
                    }
                    SectionTile(title: "Réglages", subtitle: "Lecture, confort, filtres", symbol: "gearshape") {
                        onNavigate(.settings)
                    }
                }
                .padding(.vertical, 6)
            }
        }
    }

    private func rail(title: String, items: [MediaItem]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            RailTitle(title: title, count: items.count)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 16) {
                    ForEach(items) { item in
                        ChannelCard(item: item, isFavorite: library.isFavorite(item.id), showLogo: settings.settings.showLogos) {
                            onPlay(item)
                        }
                        .frame(width: 460)
                    }
                }
                .padding(.vertical, 6)
            }
        }
    }

    private func posterRail(title: String, items: [MediaItem]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            RailTitle(title: title, count: items.count)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 18) {
                    ForEach(items) { item in
                        Button {
                            onPlay(item)
                        } label: {
                            VStack(alignment: .leading, spacing: 10) {
                                Poster(url: item.logo, name: item.name)
                                Text(item.name)
                                    .font(.system(size: 18, weight: .semibold))
                                    .lineLimit(1)
                                    .frame(width: 240, alignment: .leading)
                            }
                        }
                        .buttonStyle(.card)
                    }
                }
                .padding(.vertical, 6)
            }
        }
    }

    private func errorCard(_ message: String) -> some View {
        HStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 30)).foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 4) {
                Text("Source indisponible").font(.system(size: 22, weight: .bold))
                Text(message).font(.system(size: 18)).foregroundStyle(.white.opacity(0.7))
            }
            Spacer()
            Button("Sources") { onNavigate(.sources) }.buttonStyle(.card)
        }
        .padding(24)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 18))
    }

    private var emptyCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Aucune playlist configurée").font(.system(size: 26, weight: .bold))
            Text("Ajoute une source Xtream Codes, une playlist M3U ou un portail Stalker pour commencer.")
                .font(.system(size: 19))
                .foregroundStyle(.white.opacity(0.7))
            Button("Ajouter une source") { onNavigate(.sources) }
                .buttonStyle(.card)
                .padding(.top, 6)
        }
        .padding(30)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 20))
    }
}
