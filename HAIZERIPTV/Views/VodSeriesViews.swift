import SwiftUI

// MARK: - Catalogue VOD

struct VodView: View {

    @ObservedObject var model: AppModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore

    var onPlay: (MediaItem) -> Void
    var onOpen: (MediaItem) -> Void

    @State private var category: String = ""

    private var categories: [Category] {
        model.categories(kind: .vod, hidden: library.data.hiddenCategories, sort: .original, radio: .all)
    }

    private var items: [MediaItem] {
        var list = model.filtered(kind: .vod)
        if !category.isEmpty { list = list.filter { $0.category == category } }
        return list.filter { !library.isHidden($0.category) }
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Palette.deep, .black], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Films").font(.system(size: 40, weight: .bold))
                        Text("\(items.count) titres").font(.system(size: 18)).foregroundStyle(.white.opacity(0.55))
                    }
                    Spacer()
                }
                ChipRow(categories: categories, selection: $category)
                if model.isLoading {
                    LoadingState(text: "Chargement du catalogue…")
                } else if items.isEmpty {
                    MessageState(symbol: "film", title: "Aucun film",
                                 message: "Cette source ne propose pas de VOD, ou la catégorie est vide.")
                } else {
                    grid
                }
            }
            .padding(.horizontal, 60)
            .padding(.vertical, 40)
        }
        .navigationTitle("Films")
    }

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 22), count: 5), spacing: 26) {
                ForEach(items) { item in
                    Button { onOpen(item) } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            Poster(url: item.logo, name: item.name, width: 220, height: 312)
                            Text(item.name).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                                .frame(width: 220, alignment: .leading)
                            Text([item.year, item.rating].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.system(size: 14)).foregroundStyle(.white.opacity(0.5))
                                .frame(width: 220, alignment: .leading)
                        }
                    }
                    .buttonStyle(.card)
                }
            }
            .padding(.vertical, 8)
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
            LinearGradient(colors: [Palette.deep, .black], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            ScrollView {
                HStack(alignment: .top, spacing: 40) {
                    Poster(url: item.logo, name: item.name, width: 300, height: 430)
                    VStack(alignment: .leading, spacing: 18) {
                        Text(item.name).font(.system(size: 40, weight: .bold))
                        HStack(spacing: 14) {
                            if let year = details?.year, !year.isEmpty { tag(year) }
                            if let rating = details?.rating, !rating.isEmpty { tag("★ \(rating)") }
                            if let genre = details?.genre, !genre.isEmpty { tag(genre) }
                            if let duration = details?.durationLabel, !duration.isEmpty { tag(duration) }
                        }
                        Text(details?.plot ?? item.plot)
                            .font(.system(size: 20))
                            .foregroundStyle(.white.opacity(0.8))
                            .lineLimit(8)
                        if let cast = details?.cast, !cast.isEmpty {
                            Text("Avec : " + cast.prefix(6).joined(separator: ", "))
                                .font(.system(size: 17)).foregroundStyle(.white.opacity(0.6))
                        }
                        if let director = details?.director, !director.isEmpty {
                            Text("Réalisation : \(director)")
                                .font(.system(size: 17)).foregroundStyle(.white.opacity(0.6))
                        }
                        HStack(spacing: 18) {
                            Button {
                                onPlay(item)
                            } label: {
                                Label("Lire", systemImage: "play.fill")
                                    .font(.system(size: 22, weight: .semibold))
                                    .padding(.horizontal, 26).padding(.vertical, 14)
                            }
                            .buttonStyle(.card)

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
                        if library.progress(for: item.id) > 0 {
                            Text("Reprise à \(Int(library.progress(for: item.id) / 60)) min")
                                .font(.system(size: 16)).foregroundStyle(Palette.green)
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
        .navigationTitle(item.name)
    }

    private func tag(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 16, weight: .medium))
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Palette.card, in: Capsule())
    }
}

// MARK: - Catalogue séries

struct SeriesView: View {

    @ObservedObject var model: AppModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore

    var onPlay: (MediaItem) -> Void
    var onOpen: (MediaItem) -> Void

    @State private var category: String = ""

    private var categories: [Category] {
        model.categories(kind: .series, hidden: library.data.hiddenCategories, sort: .original, radio: .all)
    }

    private var items: [MediaItem] {
        var list = model.filtered(kind: .series)
        if !category.isEmpty { list = list.filter { $0.category == category } }
        return list.filter { !library.isHidden($0.category) }
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Palette.deep, .black], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Séries").font(.system(size: 40, weight: .bold))
                        Text("\(items.count) séries").font(.system(size: 18)).foregroundStyle(.white.opacity(0.55))
                    }
                    Spacer()
                }
                ChipRow(categories: categories, selection: $category)
                if model.isLoading {
                    LoadingState(text: "Chargement des séries…")
                } else if items.isEmpty {
                    MessageState(symbol: "play.rectangle.on.rectangle", title: "Aucune série",
                                 message: "Cette source ne propose pas de séries.")
                } else {
                    ScrollView {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 22), count: 5), spacing: 26) {
                            ForEach(items) { item in
                                Button { onOpen(item) } label: {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Poster(url: item.logo, name: item.name, width: 220, height: 312)
                                        Text(item.name).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                                            .frame(width: 220, alignment: .leading)
                                    }
                                }
                                .buttonStyle(.card)
                            }
                        }
                        .padding(.vertical, 8)
                    }
                }
            }
            .padding(.horizontal, 60)
            .padding(.vertical, 40)
        }
        .navigationTitle("Séries")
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
            LinearGradient(colors: [Palette.deep, .black], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .top, spacing: 34) {
                    Poster(url: item.logo, name: item.name, width: 220, height: 312)
                    VStack(alignment: .leading, spacing: 12) {
                        Text(item.name).font(.system(size: 38, weight: .bold))
                        if let plot = details?.plot, !plot.isEmpty {
                            Text(plot).font(.system(size: 19)).foregroundStyle(.white.opacity(0.78)).lineLimit(5)
                        } else if !item.plot.isEmpty {
                            Text(item.plot).font(.system(size: 19)).foregroundStyle(.white.opacity(0.78)).lineLimit(5)
                        }
                        HStack(spacing: 12) {
                            if let cast = details?.cast, !cast.isEmpty {
                                Text("Avec : " + cast.prefix(5).joined(separator: ", "))
                                    .font(.system(size: 16)).foregroundStyle(.white.opacity(0.55))
                            }
                        }
                        if details == nil {
                            HStack(spacing: 10) { ProgressView().scaleEffect(0.7); Text("Chargement des épisodes…") }
                                .font(.system(size: 16)).foregroundStyle(.white.opacity(0.6))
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
                                        .background(season == value ? Palette.green.opacity(0.9) : Palette.card, in: Capsule())
                                        .foregroundStyle(season == value ? .black : .white)
                                }
                                .buttonStyle(.plain)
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
                                media.id = item.id + "-" + episode.id
                                onPlay(media)
                            } label: {
                                HStack(spacing: 16) {
                                    Text("S\(episode.season)E\(episode.episode)")
                                        .font(.system(size: 17, weight: .bold))
                                        .foregroundStyle(Palette.green)
                                        .frame(width: 90, alignment: .leading)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(episode.title).font(.system(size: 19, weight: .semibold))
                                        if !episode.plot.isEmpty {
                                            Text(episode.plot).font(.system(size: 15))
                                                .foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                    if !episode.durationLabel.isEmpty {
                                        Text(episode.durationLabel).font(.system(size: 15))
                                            .foregroundStyle(.white.opacity(0.5))
                                    }
                                    Image(systemName: "play.circle.fill").font(.system(size: 24))
                                }
                                .padding(.horizontal, 18).padding(.vertical, 12)
                            }
                            .buttonStyle(.card)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
            .padding(.horizontal, 60)
            .padding(.vertical, 40)
        }
        .task {
            let loaded = await model.details(for: item)
            details = loaded
            season = Set(loaded.episodes.map { $0.season }).sorted().first ?? 1
        }
        .navigationTitle(item.name)
    }
}
