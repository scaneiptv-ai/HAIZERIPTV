import SwiftUI

// MARK: - Catalogue VOD

struct VodView: View {

    @ObservedObject var model: AppModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore

    var onPlay: (MediaItem) -> Void
    var onOpen: (MediaItem) -> Void
    var onSearch: () -> Void = {}
    /// Catégorie à ouvrir directement (thème STBEmu). Vide = toutes.
    var initialCategory: String = ""

    var body: some View {
        // Portail Stalker : chargement par pages (le portail ne rend que
        // 14 titres par requête). Les autres sources gardent la liste locale.
        if settings.activeSource?.kind == .stalker {
            PagedCatalogScreen(kind: .vod, model: model, settings: settings, library: library,
                               onPlay: onPlay, onOpen: onOpen, onSearch: onSearch,
                               initialCategory: initialCategory)
        } else {
            CatalogScreen(kind: .vod, model: model, settings: settings, library: library,
                          onPlay: onPlay, onOpen: onOpen, onSearch: onSearch,
                          initialCategory: initialCategory)
        }
    }
}

// MARK: - Fiche film

struct VodDetailView: View {

    let item: MediaItem
    @ObservedObject var model: AppModel
    @ObservedObject var library: LibraryStore
    var onPlay: (MediaItem) -> Void

    @State private var details: MediaDetails? = nil

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()
            ScrollView {
                HStack(alignment: .top, spacing: 40) {
                    Poster(url: item.logo, name: item.name, width: 300, height: 430)
                    VStack(alignment: .leading, spacing: 18) {
                        Text(item.name).font(.system(size: 40, weight: .bold))
                            .foregroundStyle(Palette.textPrimary)
                        HStack(spacing: 14) {
                            if let year = details?.year, !year.isEmpty { tag(year) }
                            if let rating = details?.rating, !rating.isEmpty { tag("★ \(rating)") }
                            if let genre = details?.genre, !genre.isEmpty { tag(genre) }
                            if let duration = details?.durationLabel, !duration.isEmpty { tag(duration) }
                        }
                        Text(details?.plot ?? item.plot)
                            .font(.system(size: 20))
                            .foregroundStyle(Palette.textSecondary)
                            .lineLimit(8)
                        if let cast = details?.cast, !cast.isEmpty {
                            Text("Avec : " + cast.prefix(6).joined(separator: ", "))
                                .font(.system(size: 17)).foregroundStyle(Palette.textMuted)
                        }
                        if let director = details?.director, !director.isEmpty {
                            Text("Réalisation : \(director)")
                                .font(.system(size: 17)).foregroundStyle(Palette.textMuted)
                        }
                        HStack(spacing: 18) {
                            Button {
                                onPlay(item)
                            } label: {
                                Label(savedProgress > 30 ? "Reprendre à \(timeShort(savedProgress))" : "Lire",
                                      systemImage: "play.fill")
                                    .font(.system(size: 22, weight: .semibold))
                                    .padding(.horizontal, 26).padding(.vertical, 14)
                            }
                            .buttonStyle(.card)

                            if savedProgress > 30 {
                                Button {
                                    library.clearProgress(for: item.id)
                                    onPlay(item)
                                } label: {
                                    Label("Depuis le début", systemImage: "backward.end.fill")
                                        .font(.system(size: 20, weight: .medium))
                                        .padding(.horizontal, 22).padding(.vertical, 14)
                                }
                                .buttonStyle(.card)
                            }

                            Button {
                                library.toggleFavorite(item)
                            } label: {
                                Label(library.isFavorite(item.id) ? "Retirer des favoris" : "Ajouter aux favoris",
                                      systemImage: library.isFavorite(item.id) ? "star.fill" : "star")
                                    .padding(.horizontal, 22).padding(.vertical, 14)
                            }
                            .buttonStyle(.card)
                        }
                        .padding(.top, 6)
                        if savedProgress > 30 {
                            Text("Reprise à \(timeShort(savedProgress))")
                                .font(.system(size: 16)).foregroundStyle(Palette.focusCyan)
                        }
                    }
                    Spacer()
                }
                .padding(60)
            }
        }
        .task {
            details = await model.details(for: item)
        }
        .navigationTitle("")
    }

    /// Point de reprise enregistré pour ce film (en secondes).
    private var savedProgress: Double { library.progress(for: item.id) }

    private func timeShort(_ seconds: Double) -> String {
        let total = Int(seconds)
        let h = total / 3600
        let m = (total % 3600) / 60
        return h > 0 ? "\(h) h \(String(format: "%02d", m))" : "\(m) min"
    }

    private func tag(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(Palette.textSecondary)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Color(hex: 0x0E1B2E), in: Capsule())
    }
}

// MARK: - Catalogue séries

struct SeriesView: View {

    @ObservedObject var model: AppModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore

    var onPlay: (MediaItem) -> Void
    var onOpen: (MediaItem) -> Void
    var onSearch: () -> Void = {}
    /// Catégorie à ouvrir directement (thème STBEmu). Vide = toutes.
    var initialCategory: String = ""

    var body: some View {
        if settings.activeSource?.kind == .stalker {
            PagedCatalogScreen(kind: .series, model: model, settings: settings, library: library,
                               onPlay: onPlay, onOpen: onOpen, onSearch: onSearch,
                               initialCategory: initialCategory)
        } else {
            CatalogScreen(kind: .series, model: model, settings: settings, library: library,
                          onPlay: onPlay, onOpen: onOpen, onSearch: onSearch,
                          initialCategory: initialCategory)
        }
    }
}

// MARK: - Fiche série

struct SeriesDetailView: View {

    let item: MediaItem
    @ObservedObject var model: AppModel
    @ObservedObject var library: LibraryStore
    var onPlay: (MediaItem) -> Void

    @State private var details: MediaDetails? = nil
    @State private var season: Int = 0

    private var seasons: [Int] {
        Array(Set((details?.episodes ?? []).map { $0.season })).sorted()
    }

    private var episodes: [SeriesEpisode] {
        (details?.episodes ?? []).filter { $0.season == season }
    }

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .top, spacing: 34) {
                    Poster(url: item.logo, name: item.name, width: 220, height: 312)
                    VStack(alignment: .leading, spacing: 12) {
                        Text(item.name).font(.system(size: 38, weight: .bold))
                            .foregroundStyle(Palette.textPrimary)
                        if let plot = details?.plot, !plot.isEmpty {
                            Text(plot).font(.system(size: 19)).foregroundStyle(Palette.textSecondary).lineLimit(5)
                        } else if !item.plot.isEmpty {
                            Text(item.plot).font(.system(size: 19)).foregroundStyle(Palette.textSecondary).lineLimit(5)
                        }
                        if let cast = details?.cast, !cast.isEmpty {
                            Text("Avec : " + cast.prefix(5).joined(separator: ", "))
                                .font(.system(size: 16)).foregroundStyle(Palette.textMuted)
                        }
                        Button {
                            library.toggleFavorite(item)
                        } label: {
                            Label(library.isFavorite(item.id) ? "Retirer des favoris" : "Ajouter aux favoris",
                                  systemImage: library.isFavorite(item.id) ? "star.fill" : "star")
                                .font(.system(size: 19, weight: .medium))
                                .padding(.horizontal, 20).padding(.vertical, 11)
                        }
                        .buttonStyle(.card)
                        if details == nil {
                            HStack(spacing: 10) { ProgressView().scaleEffect(0.7); Text("Chargement des épisodes…") }
                                .font(.system(size: 16)).foregroundStyle(Palette.textMuted)
                        }
                    }
                    Spacer()
                }

                if !seasons.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(seasons, id: \.self) { value in
                                Button { season = value } label: {
                                    Text("Saison \(value)")
                                        .font(.system(size: 17, weight: season == value ? .bold : .medium))
                                        .padding(.horizontal, 18).padding(.vertical, 9)
                                        .background(season == value ? Palette.focusPill : Color(hex: 0x0E1B2E), in: Capsule())
                                        .foregroundStyle(season == value ? Palette.focusPillText : Palette.textSecondary)
                                }
                                .buttonStyle(.card)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(episodes) { episode in
                            Button {
                                var media = item
                                media.url = episode.url
                                media.name = "\(item.name) · S\(episode.season)E\(episode.episode)"
                                media.kind = .vod
                                media.plot = episode.plot
                                media.xtreamID = 0
                                media.seriesID = 0
                                // Un portail Stalker ne donne pas d'adresse fixe
                                // pour un épisode : on garde sa commande et on
                                // l'échange contre un lien au moment du clic.
                                media.resolveCmd = episode.cmd.isEmpty ? nil : episode.cmd
                                media.id = item.id + "-" + episode.id
                                onPlay(media)
                            } label: {
                                HStack(spacing: 16) {
                                    Text("S\(episode.season)E\(episode.episode)")
                                        .font(.system(size: 17, weight: .bold))
                                        .foregroundStyle(Palette.focusCyan)
                                        .frame(width: 90, alignment: .leading)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(episode.title)
                                            .font(.system(size: 19, weight: .semibold))
                                            .foregroundStyle(Palette.textPrimary)
                                        if !episode.plot.isEmpty {
                                            Text(episode.plot).font(.system(size: 15))
                                                .foregroundStyle(Palette.textMuted).lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                    if !episode.durationLabel.isEmpty {
                                        Text(episode.durationLabel).font(.system(size: 15))
                                            .foregroundStyle(Palette.textMuted)
                                    }
                                    Image(systemName: "play.circle.fill")
                                        .font(.system(size: 24))
                                        .foregroundStyle(Palette.textSecondary)
                                }
                                .padding(.horizontal, 18).padding(.vertical, 12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color(hex: 0x0A1626).opacity(0.7), in: RoundedRectangle(cornerRadius: 12))
                            }
                            .buttonStyle(.card)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
            .padding(.horizontal, 54)
            .padding(.vertical, 32)
        }
        .task {
            let loaded = await model.details(for: item)
            details = loaded
            season = Set(loaded.episodes.map { $0.season }).sorted().first ?? 1
        }
        .navigationTitle("")
    }
}
