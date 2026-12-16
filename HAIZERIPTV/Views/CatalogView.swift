import SwiftUI

/// Catalogue VOD / Séries — maquette Android TV : barre d'actions, catégories à gauche,
/// grille d'affiches avec fiche agrandie sur l'élément sélectionné.
struct CatalogScreen: View {

    let kind: ContentKind

    @ObservedObject var model: AppModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore

    var onPlay: (MediaItem) -> Void
    var onOpen: (MediaItem) -> Void
    var onSearch: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @State private var category: String = ""
    @State private var focusedID: String? = nil

    private var categories: [Category] {
        library.ordered(model.categories(kind: kind, hidden: library.data.hiddenCategories,
                                        sort: .original, radio: .all))
    }

    /// La liste est mémorisée : la recalculer à chaque mouvement de focus
    /// saccadait l'interface avec 13 000 films.
    @State private var cache: [MediaItem]? = nil

    private var cacheKey: String {
        "\(category)|\(library.data.hiddenCategories.count)|\(library.data.favorites.count)|\(model.dataVersion)"
    }

    private var items: [MediaItem] {
        if let cache { return cache }
        return computeItems()
    }

    private func computeItems() -> [MediaItem] {
        var list = model.filtered(kind: kind)
        if category == "__FAV__" {
            list = list.filter { library.isFavorite($0.id) }
        } else if !category.isEmpty {
            list = list.filter { $0.category == category }
        }
        return list.filter { !library.isHidden($0.category) }
    }

    private var title: String {
        kind == .vod ? "VOD Cinema" : "Séries TV"
    }

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()

            VStack(alignment: .leading, spacing: 18) {
                topBar

                HStack(alignment: .top, spacing: 20) {
                    sidebar
                        .frame(width: 300)

                    content
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 44)
            .padding(.top, 28)
            .padding(.bottom, 20)
        }
        .navigationTitle("")
        .onAppear { cache = computeItems() }
        .onChange(of: cacheKey) { _, _ in cache = computeItems() }
    }

    // MARK: Barre haute

    private var topBar: some View {
        HStack(spacing: 12) {
            TVPillButton(icon: "arrow.left", title: "Retour") { dismiss() }

            HStack(spacing: 9) {
                Image(systemName: kind == .vod ? "play.rectangle.fill" : "tv.fill")
                    .font(.system(size: 17, weight: .semibold))
                Text(title).font(.system(size: 24, weight: .bold))
            }
            .foregroundStyle(Palette.focusPillText)
            .padding(.horizontal, 20).padding(.vertical, 10)
            .background(Palette.focusPill, in: Capsule())

            Spacer()

            TVPillButton(icon: "arrow.up.arrow.down", title: "Tri") { cycleSort() }
            TVPillButton(icon: "star", title: "Favoris") { category = (category == "__FAV__" ? "" : "__FAV__") }
            TVPillButton(icon: "magnifyingglass", title: "Recherche") { onSearch() }
        }
    }

    private func cycleSort() {
        let modes = ChannelSortMode.allCases
        if let index = modes.firstIndex(of: settings.settings.sortMode) {
            settings.settings.sortMode = modes[(index + 1) % modes.count]
        }
    }

    // MARK: Catégories

    private var sidebar: some View {
        TVSidebar(entries: entries, selection: $category, width: 300)
    }

    private var entries: [TVSidebar.Entry] {
        var list: [TVSidebar.Entry] = [
            .init(name: "", label: "TOUTES", icon: "square.grid.2x2", count: nil),
            .init(name: "__FAV__", label: "FAVORIS", icon: "heart.fill", count: library.data.favorites.count)
        ]
        for cat in categories {
            list.append(.init(name: cat.name, label: library.title(for: cat.name).uppercased(),
                              icon: "circle", count: cat.count))
        }
        return list
    }

    // MARK: Grille

    private var content: some View {
        Group {
            if model.isLoading {
                LoadingState(text: kind == .vod ? "Chargement du catalogue…" : "Chargement des séries…")
            } else if items.isEmpty {
                MessageState(symbol: kind == .vod ? "film" : "play.rectangle.on.rectangle",
                             title: kind == .vod ? "Aucun film" : "Aucune série",
                             message: "Cette source ne propose rien dans cette catégorie.")
            } else {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: 4),
                              spacing: 22) {
                        ForEach(items) { item in
                            VStack(spacing: 8) {
                                TVPosterTile(
                                    item: item,
                                    badge: badge(for: item),
                                    quality: quality(for: item),
                                    width: 232, height: 320,
                                    isFocused: focusedID == item.id,
                                    isFavorite: library.isFavorite(item.id)
                                ) {
                                    onOpen(item)
                                }
                                .onFocusChange { focused in
                                    if focused { focusedID = item.id }
                                }

                                Text(item.name)
                                    .font(.system(size: 20, weight: .semibold))
                                    .foregroundStyle(Palette.textPrimary)
                                    .lineLimit(1)
                                    .frame(width: 232, alignment: .leading)
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
        }
    }

    private func badge(for item: MediaItem) -> String? {
        guard kind == .series else { return nil }
        if item.season > 0 && item.episode > 0 { return "S\(item.season) · \(item.episode) Ep" }
        return item.extensionHint.isEmpty ? nil : item.extensionHint
    }

    private func quality(for item: MediaItem) -> String? {
        let haystack = (item.name + " " + item.extensionHint).lowercased()
        if haystack.contains("4k") { return "4K" }
        if haystack.contains("hd") { return "HD" }
        return nil
    }
}
