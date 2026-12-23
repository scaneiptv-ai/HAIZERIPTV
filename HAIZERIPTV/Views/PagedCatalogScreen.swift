import SwiftUI

/// Onglet Films / Séries d'un portail Stalker : **chargement par pages**.
///
/// Le portail ne rend que 14 titres par page (`max_page_items`) : demander la
/// catégorie entière coûtait deux heures et saturait le portail. Ici on suit
/// exactement le comportement de STBEmu : page 1 à l'ouverture, page suivante
/// quand le focus approche de la fin, saut direct à la page d'un index non
/// chargé, et jamais plus de deux pages d'avance.
struct PagedCatalogScreen: View {

    let kind: ContentKind

    @ObservedObject var model: AppModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore

    var onPlay: (MediaItem) -> Void
    var onOpen: (MediaItem) -> Void
    var onSearch: () -> Void = {}
    /// Catégorie à ouvrir directement (thème STBEmu). Vide = toutes.
    var initialCategory: String = ""

    @StateObject private var genres = GenreStore()
    @State private var selection: PortalGenre? = nil
    @State private var catalog: PagedCatalog? = nil
    @State private var openedKey = ""
    @State private var searchText = ""
    @State private var appliedSearch = ""
    /// Préchargement lancé par le focus : annulé dès qu'on change de pastille.
    @State private var prefetchTask: Task<Void, Never>? = nil
    @State private var focusAt: Date? = nil
    @State private var clickAt: Date? = nil

    private var source: SourceConfig? { settings.activeSource }

    private let sidebarWidth: CGFloat = 360
    /// 2.52 : cadre au ratio des affiches (2:3). L'ancien 552 x 468 etait en
    /// paysage (ratio 1,18) et laissait deux larges bandes vides de chaque
    /// cote, alors que toutes les autres vues utilisent du portrait.
    private let posterWidth: CGFloat = 300
    private let posterHeight: CGFloat = 450

    private var screenTitle: String { kind == .vod ? "VOD" : "SÉRIES" }

    private var headerTitle: String {
        guard let selection else { return kind == .vod ? "TOUS LES FILMS" : "TOUTES LES SÉRIES" }
        return selection.name
    }

    private var key: String {
        guard let source else { return "none" }
        return "\(source.id.uuidString)|\(selection?.id ?? "all")|\(appliedSearch)"
    }

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()

            HStack(alignment: .top, spacing: 26) {
                sidebar.frame(width: sidebarWidth)

                VStack(alignment: .leading, spacing: 18) {
                    header
                    content.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .padding(.horizontal, 46)
            .padding(.top, 30)
            .padding(.bottom, 22)
        }
        .navigationTitle("")
        .task {
            if let source { await genres.load(source: source, kind: kind) }
            // Thème STBEmu : ouvre directement la catégorie choisie dans la
            // colonne de l'onglet. Sans catégorie demandée, rien ne change.
            if selection == nil, !initialCategory.isEmpty,
               let genre = genres.genres.first(where: {
                   $0.name.caseInsensitiveCompare(initialCategory) == .orderedSame
               }) {
                selection = genre
            }
        }
        .task(id: key) { await openCategory() }
        .task(id: genres.genres.count) { await prefetchCategories() }
        .onDisappear { catalog?.stop() }
    }

    // MARK: Colonne des genres

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(screenTitle)
                .font(.system(size: 34, weight: .bold))
                .kerning(1)
                .foregroundStyle(Palette.amberBright)
                .padding(.leading, 8)

            ScrollView {
                LazyVStack(spacing: 10) {
                    pill(nil)
                    ForEach(genres.genres) { genre in
                        pill(genre)
                    }
                }
                .padding(.vertical, 4)
            }

            Spacer(minLength: 0)

            HStack(spacing: 10) {
                Button { onSearch() } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "magnifyingglass").font(.system(size: 15, weight: .bold))
                        Text("Recherche").font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(Palette.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(Palette.glassElevated, in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.card)
            }
        }
        .padding(18)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(
            RoundedRectangle(cornerRadius: 22).fill(Color(hex: 0x0B2A66).opacity(0.72))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22).stroke(Color.white.opacity(0.10), lineWidth: 1)
        )
    }

    private func pill(_ genre: PortalGenre?) -> some View {
        let isOn = (selection?.id ?? "") == (genre?.id ?? "")
        let label = genre?.name ?? (kind == .vod ? "Tous les films" : "Toutes les séries")
        return Button {
            selection = genre
            if genre == nil { selection = nil }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "folder.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(isOn ? Palette.focusPillText : Palette.focusCyan)
                Text(label)
                    .font(.system(size: 21, weight: isOn ? .bold : .medium))
                    .lineLimit(1)
                    .foregroundStyle(isOn ? Palette.focusPillText : Palette.textPrimary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isOn ? Color(hex: 0x2F7BE8) : Color(hex: 0x0A2450).opacity(0.9))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isOn ? Color.white : Color(hex: 0x3C7BD8).opacity(0.45),
                            lineWidth: isOn ? 3 : 1)
            )
        }
        .buttonStyle(.plain)
        .onFocusChange { focused in
            guard focused, let source else { return }
            // La page 1 part AVANT le clic : au clic, elle est en mémoire.
            focusAt = Date()
            prefetchTask?.cancel()
            prefetchTask = Task(priority: .userInitiated) {
                await PagedCatalog.prefetch(source: source, kind: kind,
                                            genreID: genre?.id ?? "",
                                            genreName: genre?.name ?? "")
            }
        }
    }

    // MARK: En-tête

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: kind == .vod ? "film.fill" : "tv.fill")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Palette.textPrimary)

            Text(headerTitle)
                .font(.system(size: 29, weight: .medium))
                .kerning(0.8)
                .foregroundStyle(Palette.textPrimary)
                .lineLimit(1)

            Spacer(minLength: 0)

            // Recherche envoyée au portail (search=), jamais un filtrage
            // local de tout le catalogue.
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Palette.textSecondary)
                TextField("Rechercher…", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 18))
                    .frame(width: 260)
                    .onSubmit { appliedSearch = searchText.trimmingCharacters(in: .whitespaces) }
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Palette.glassElevated, in: Capsule())

            if !appliedSearch.isEmpty {
                Button("Effacer") {
                    searchText = ""
                    appliedSearch = ""
                }
                .buttonStyle(.plain)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Palette.textSecondary)
            }

            if let catalog, catalog.total > 0 {
                Text("\(catalog.total) \(kind == .vod ? "titres" : "séries")")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(Color(hex: 0x9FC6FF))
                Text("pages \(catalog.loadedPages)/\(catalog.pageCount)")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(Palette.textSecondary)
            }
        }
        .padding(.horizontal, 6)
        .padding(.top, 4)
    }

    // MARK: Grille

    private var content: some View {
        Group {
            if let catalog, catalog.total > 0 {
                PagedGrid(catalog: catalog, library: library,
                          posterWidth: posterWidth, posterHeight: posterHeight,
                          onOpen: onOpen)
            } else if let catalog, !catalog.lastError.isEmpty {
                MessageState(symbol: "exclamationmark.triangle",
                             title: "Portail muet",
                             message: catalog.lastError)
            } else {
                LoadingState(text: "Chargement de la page 1…")
            }
        }
    }

    /// Préchauffe la page 1 des huit premières catégories, deux à la fois,
    /// priorité basse. Celles dont le cache a moins de 12 h sont sautées.
    private func prefetchCategories() async {
        guard let source, !genres.genres.isEmpty else { return }
        // Laisse la page 1 de la catégorie affichée respirer avant de lancer
        // le préchargement des autres catégories (portail plus réactif).
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        if Task.isCancelled { return }
        let lot = Array(genres.genres.prefix(6))
        var index = 0
        while index < lot.count {
            if Task.isCancelled { return }
            let tranche = Array(lot[index..<min(index + 2, lot.count)])
            await withTaskGroup(of: Void.self) { group in
                for genre in tranche {
                    group.addTask(priority: .utility) {
                        if let disque = await PagedCatalog.diskPage(source: source.id,
                                                             type: kind == .series ? "series" : "vod",
                                                             genre: genre.id, page: 1,
                                                             lifetime: 12 * 3600) {
                            _ = disque
                            return
                        }
                        await PagedCatalog.prefetch(source: source, kind: kind,
                                                    genreID: genre.id, genreName: genre.name)
                    }
                }
            }
            index += 2
        }
    }

    private func openCategory() async {
        guard let source else { return }
        let fresh = key
        guard fresh != openedKey else { return }
        openedKey = fresh
        clickAt = Date()
        catalog?.stop()
        catalog = nil
        let paged = PagedCatalog(source: source, kind: kind,
                                 genreID: selection?.id ?? "",
                                 genreName: selection?.name ?? "",
                                 search: appliedSearch)
        catalog = paged
        await paged.start()
        // t1 : la liste est visible (page 1 affichée). t2 (première affiche)
        // dépend des images et n'est pas mesuré ici.
        if let t0 = clickAt {
            let t1 = Date().timeIntervalSince(t0) * 1000
            let ecart = focusAt.map { t0.timeIntervalSince($0) * 1000 } ?? 0
            Diagnostics.shared.open(String(format: "t1 %.0f ms · focus→clic %.0f ms · %d req. en vol",
                                           t1, ecart, PagedCatalog.inFlight))
        }
    }
}

// MARK: - Grille paginée

private struct PagedGrid: View {

    @ObservedObject var catalog: PagedCatalog
    @ObservedObject var library: LibraryStore

    let posterWidth: CGFloat
    let posterHeight: CGFloat
    var onOpen: (MediaItem) -> Void

    @State private var focusedIndex: Int? = nil

    var body: some View {
        ScrollView {
            // 2.52 : quatre colonnes fixes. Deux ne convenaient qu'a l'ancien
            // cadre paysage ; en portrait il en faut davantage. On garde
            // .fixed plutot que .adaptive : le moteur de focus tvOS a besoin
            // d'une grille previsible. 4 x 300 + 3 x 26 = 1278 points.
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(posterWidth),
                                                         spacing: 26),
                                     count: 4),
                      spacing: 26) {
                // Fenêtre glissante : on ne rend que les pages chargées + la
            // suivante. Avec 54 000 titres, tout rendre d'un coup figeait la
            // grille et le moteur de focus tvOS.
            ForEach(0..<catalog.visibleCount, id: \.self) { index in
                    tile(index)
                }
            }
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder
    private func tile(_ index: Int) -> some View {
        if let item = catalog.slot(index) {
            TVPosterTile(item: item,
                         badge: item.newBadge,
                         width: posterWidth,
                         height: posterHeight,
                         isFocused: focusedIndex == index,
                         isFavorite: library.isFavorite(item.id)) {
                onOpen(item)
            }
            // A1 : la carte est identifiée par l'id du film, jamais par sa
            // position. Quand le film change, la vue (et son affiche) est
            // recréée.
            .id(item.id)
            .onFocusChange { focused in
                guard focused else { return }
                focusedIndex = index
                catalog.ensureFocus(index: index)
            }
        } else {
            PendingTile(width: posterWidth, height: posterHeight)
                .id("attente-\(index)")
                .onFocusChange { focused in
                    guard focused else { return }
                    focusedIndex = index
                    catalog.ensureFocus(index: index)
                }
        }
    }
}

/// Emplacement d'un titre dont la page n'est pas encore arrivée.
private struct PendingTile: View {

    let width: CGFloat
    let height: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12).fill(Palette.glass)
            VStack(spacing: 10) {
                ProgressView()
                Text("chargement…")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Palette.textMuted)
            }
        }
        .frame(width: width, height: height)
    }
}
