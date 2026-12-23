import SwiftUI

/// Catalogue VOD / Séries — maquette Android TV :
/// colonne de catégories (titre doré + pastilles dossier) à gauche,
/// en-tête « catégorie · N titres » et grille d'affiches à droite.
struct CatalogScreen: View {

    let kind: ContentKind

    @ObservedObject var model: AppModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore

    var onPlay: (MediaItem) -> Void
    var onOpen: (MediaItem) -> Void
    var onSearch: () -> Void = {}
    /// Catégorie à ouvrir directement (thème STBEmu : colonne de l'onglet VOD
    /// ou SÉRIES). Vide = « Tous les films / Toutes les séries », comportement
    /// inchangé pour le thème de base.
    var initialCategory: String = ""

    @State private var category: String = ""
    @State private var focusedID: String? = nil
    /// Élément visé par le petit menu d'appui long.
    @State private var menu: CatalogMenuTarget? = nil

    /// Menu appui long : un film/série ou une catégorie.
    private enum CatalogMenuTarget: Identifiable {
        case item(MediaItem)
        case category(String)

        var id: String {
            switch self {
            case .item(let media): return "it:" + media.id
            case .category(let name): return "cat:" + name
            }
        }
    }

    private let sidebarWidth: CGFloat = 360
    private let posterWidth: CGFloat = 552
    private let posterHeight: CGFloat = 468

    private var categories: [Category] {
        library.ordered(model.categories(kind: kind, hidden: library.data.hiddenCategories,
                                        sort: .original, radio: .all))
    }

    /// La liste est mémorisée : la recalculer à chaque mouvement de focus
    /// saccadait l'interface avec 13 000 films.
    @State private var cache: [MediaItem]? = nil

    private var cacheKey: String {
        "\(category)|\(library.data.hiddenCategories.count)|\(library.data.favorites.count)|\(model.dataVersion)"
            + "|\(library.data.hiddenItems.count)"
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
        return list.filter { !library.isHidden($0.category) && !library.isItemHidden($0.id) }
    }

    private var screenTitle: String {
        kind == .vod ? "VOD" : "SÉRIES"
    }

    private var headerTitle: String {
        if category == "__FAV__" { return "FAVORIS" }
        if category.isEmpty { return kind == .vod ? "TOUS LES FILMS" : "TOUTES LES SÉRIES" }
        return library.title(for: category).uppercased()
    }

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()

            HStack(alignment: .top, spacing: 26) {
                sidebar
                    .frame(width: sidebarWidth)

                VStack(alignment: .leading, spacing: 18) {
                    header
                    content
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .padding(.horizontal, 46)
            .padding(.top, 30)
            .padding(.bottom, 22)

            contextMenuOverlay
        }
        .navigationTitle("")
        .onAppear {
            if category.isEmpty, !initialCategory.isEmpty,
               categories.contains(where: { $0.name == initialCategory }) {
                category = initialCategory
            }
            cache = computeItems()
        }
        .onChange(of: cacheKey) { _, _ in cache = computeItems() }
    }

    // MARK: Colonne catégories

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(screenTitle)
                .font(.system(size: 34, weight: .bold))
                .kerning(1)
                .foregroundStyle(Palette.amberBright)
                .padding(.leading, 8)

            ScrollView {
                LazyVStack(spacing: 10) {
                    pill(name: "", label: "Toutes", icon: "folder.fill", tint: Palette.amberBright)
                    ForEach(categories) { cat in
                        pill(name: cat.name,
                             label: library.title(for: cat.name),
                             icon: "folder.fill",
                             tint: Palette.focusCyan)
                    }
                }
                .padding(.vertical, 4)
            }

            Spacer(minLength: 0)

            HStack(spacing: 10) {
                miniButton("star", "Favoris") {
                    category = (category == "__FAV__" ? "" : "__FAV__")
                }
                miniButton("arrow.up.arrow.down", "Tri") { cycleSort() }
                miniButton("magnifyingglass", "Recherche") { onSearch() }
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

    private func pill(name: String, label: String, icon: String, tint: Color) -> some View {
        let isOn = category == name
        let row = Button {
            category = name
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(isOn ? Palette.focusPillText : tint)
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

        // Appui long = menu contextuel natif tvOS (fiable avec le bouton OK).
        return row.contextMenu {
            if !name.isEmpty {
                menuButtons(categoryActions(name))
            }
        }
    }

    @ViewBuilder
    private func menuButtons(_ actions: [TVMenuAction]) -> some View {
        ForEach(actions) { action in
            Button(role: action.isDestructive ? .destructive : nil) {
                menu = nil
                action.action()
            } label: {
                Label(action.title, systemImage: action.symbol)
            }
        }
    }

    private func miniButton(_ icon: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 15, weight: .bold))
                Text(title).font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(Palette.textSecondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(Palette.glassElevated, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.card)
    }

    private func cycleSort() {
        // 2c : Defaut → A→Z → Z→A
        settings.settings.sortMode = settings.settings.sortMode.suivant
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

            if !items.isEmpty {
                Text("\(items.count) \(kind == .vod ? "titres" : "séries")")
                    .font(.system(size: 23, weight: .medium))
                    .foregroundStyle(Color(hex: 0x9FC6FF))
            }
        }
        .padding(.horizontal, 6)
        .padding(.top, 4)
    }

    // MARK: Grille

    private var content: some View {
        Group {
            // Le catalogue déjà en mémoire reste affiché pendant un rafraîchissement :
            // changer de playlist doit être instantané, pas repasser par un écran d'attente.
            if model.isLoading && items.isEmpty {
                LoadingState(text: kind == .vod ? "Chargement du catalogue…" : "Chargement des séries…")
            } else if items.isEmpty {
                MessageState(symbol: kind == .vod ? "film" : "play.rectangle.on.rectangle",
                             title: kind == .vod ? "Aucun film" : "Aucune série",
                             message: "Cette source ne propose rien dans cette catégorie.")
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.fixed(posterWidth), spacing: 26),
                                        GridItem(.fixed(posterWidth), spacing: 26)],
                              spacing: 26) {
                        ForEach(items) { item in
                            TVPosterTile(
                                item: item,
                                badge: ratingBadge(for: item),
                                quality: quality(for: item),
                                width: posterWidth,
                                height: posterHeight,
                                isFocused: focusedID == item.id,
                                isFavorite: library.isFavorite(item.id)
                            ) {
                                onOpen(item)
                            }
                            .onFocusChange { focused in
                                if focused { focusedID = item.id }
                            }
                            .contextMenu { menuButtons(itemActions(item)) }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    // MARK: Menu appui long

    @ViewBuilder
    private var contextMenuOverlay: some View {
        if let target = menu {
            switch target {
            case .item(let media):
                TVContextMenu(
                    title: media.name,
                    subtitle: media.category + (media.year.isEmpty ? "" : " · " + media.year),
                    actions: itemActions(media),
                    onClose: { menu = nil }
                )
            case .category(let name):
                TVContextMenu(
                    title: library.title(for: name),
                    subtitle: kind == .vod ? "Catégorie de films" : "Catégorie de séries",
                    actions: categoryActions(name),
                    onClose: { menu = nil }
                )
            }
        }
    }

    /// Options d'un film ou d'une série : favori, ouverture, lecture, suppression.
    private func itemActions(_ media: MediaItem) -> [TVMenuAction] {
        var list: [TVMenuAction] = []

        let favorite = library.isFavorite(media.id)
        list.append(TVMenuAction(title: favorite ? "Retirer des favoris" : "Ajouter aux favoris",
                                 symbol: favorite ? "star.slash" : "star") {
            library.toggleFavorite(media)
            cache = computeItems()
        })

        let pinned = library.isPinned(media.id)
        list.append(TVMenuAction(title: pinned ? "Ne plus épingler en haut" : "Déplacer en haut",
                                 symbol: pinned ? "arrow.down.to.line" : "arrow.up.to.line") {
            library.togglePinned(media.id)
            cache = computeItems()
        })

        list.append(TVMenuAction(title: media.kind == .series ? "Voir les épisodes" : "Ouvrir la fiche",
                                 symbol: "info.circle") {
            onOpen(media)
        })

        if media.kind == .vod {
            list.append(TVMenuAction(title: "Lire maintenant", symbol: "play.fill") {
                onPlay(media)
            })
        }

        list.append(TVMenuAction(title: "Supprimer de la liste", symbol: "eye.slash", isDestructive: true) {
            library.hideItem(media.id)
            cache = computeItems()
            if focusedID == media.id { focusedID = nil }
        })

        return list
    }

    /// Options d'une catégorie : déplacement, filtre, masquage.
    private func categoryActions(_ name: String) -> [TVMenuAction] {
        [
            TVMenuAction(title: "Déplacer en haut", symbol: "arrow.up.to.line") {
                library.moveCategoryToTop(name)
                cache = computeItems()
            },
            TVMenuAction(title: "Afficher seulement cette catégorie", symbol: "line.3.horizontal.decrease") {
                category = name
                cache = computeItems()
                focusedID = cache?.first?.id
            },
            TVMenuAction(title: "Masquer la catégorie", symbol: "eye.slash", isDestructive: true) {
                library.toggleHidden(name)
                if category == name { category = "" }
                cache = computeItems()
                focusedID = cache?.first?.id
            }
        ]
    }

    private func ratingBadge(for item: MediaItem) -> String? {
        // 2.44 : le badge de nouveauté passe avant la note.
        if let nouveau = item.newBadge { return nouveau }
        let rating = item.rating.trimmingCharacters(in: .whitespaces)
        guard !rating.isEmpty, rating != "0", rating != "0.0" else { return nil }
        return "★ \(rating)"
    }

    private func quality(for item: MediaItem) -> String? {
        let haystack = (item.name + " " + item.extensionHint).lowercased()
        if haystack.contains("4k") { return "4K" }
        if haystack.contains("hd") { return "HD" }
        return nil
    }
}
