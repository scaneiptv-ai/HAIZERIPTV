import SwiftUI

struct LiveTVView: View {

    @ObservedObject var model: AppModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore

    var onPlay: (MediaItem) -> Void

    @State private var category: String = ""
    @State private var showKeypad = false

    private var categories: [Category] {
        model.categories(kind: .live, hidden: library.data.hiddenCategories,
                         sort: settings.settings.sortMode, radio: settings.settings.tvRadio)
    }

    private var channels: [MediaItem] {
        var list = model.filtered(kind: .live, sort: settings.settings.sortMode, radio: settings.settings.tvRadio)
        if !category.isEmpty {
            list = list.filter { $0.category == category }
        }
        list = list.filter { !library.isHidden($0.category) }
        if settings.settings.sortMode == .favoritesFirst {
            list.sort { a, b in
                let fa = library.isFavorite(a.id), fb = library.isFavorite(b.id)
                if fa != fb { return fa }
                return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }
        }
        return list
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Palette.deep, .black], startPoint: .top, endPoint: .bottom).ignoresSafeArea()

            VStack(alignment: .leading, spacing: 20) {
                header
                ChipRow(categories: categories, selection: $category)
                if model.isLoading {
                    LoadingState(text: "Chargement des chaînes…")
                } else if channels.isEmpty {
                    MessageState(symbol: "tv.slash", title: "Aucune chaîne",
                                 message: model.errorMessage ?? "Cette catégorie est vide.")
                } else {
                    grid
                }
            }
            .padding(.horizontal, 60)
            .padding(.vertical, 40)

            if showKeypad {
                NumericKeypadView(
                    onSubmit: { number in
                        showKeypad = false
                        if let channel = model.channel(number: number) {
                            onPlay(channel)
                        }
                    },
                    onCancel: { showKeypad = false }
                )
            }
        }
        .navigationTitle("Direct TV")
    }

    private var header: some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Direct TV").font(.system(size: 40, weight: .bold))
                Text("\(channels.count) chaînes · \(model.status)")
                    .font(.system(size: 18)).foregroundStyle(.white.opacity(0.55))
            }
            Spacer()
            Button {
                showKeypad = true
            } label: {
                Label("N°", systemImage: "square.grid.3x3.topleft.filled")
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Palette.card, in: Capsule())
            }
            .buttonStyle(.plain)

            Button {
                let modes = ChannelSortMode.allCases
                if let index = modes.firstIndex(of: settings.settings.sortMode) {
                    settings.settings.sortMode = modes[(index + 1) % modes.count]
                }
            } label: {
                Label(settings.settings.sortMode.title, systemImage: "arrow.up.arrow.down")
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Palette.card, in: Capsule())
            }
            .buttonStyle(.plain)

            Button {
                switch settings.settings.tvRadio {
                case .all: settings.settings.tvRadio = .tvOnly
                case .tvOnly: settings.settings.tvRadio = .radioOnly
                case .radioOnly: settings.settings.tvRadio = .all
                }
            } label: {
                Label(settings.settings.tvRadio.title, systemImage: "dot.radiowaves.left.and.right")
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Palette.card, in: Capsule())
            }
            .buttonStyle(.plain)

            if !category.isEmpty {
                Button {
                    library.toggleHidden(category)
                    category = ""
                } label: {
                    Label("Masquer cette catégorie", systemImage: "eye.slash")
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(Palette.card, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 18), GridItem(.flexible(), spacing: 18)],
                      spacing: 14) {
                ForEach(channels) { item in
                    ChannelCard(item: item, isFavorite: library.isFavorite(item.id), showLogo: settings.settings.showLogos) {
                        onPlay(item)
                    }
                }
            }
            .padding(.vertical, 8)
        }
    }
}
