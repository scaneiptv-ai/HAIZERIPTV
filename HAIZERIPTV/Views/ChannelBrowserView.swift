import SwiftUI

/// Direct TV — maquette Android TV : catégories · chaînes · aperçu + En cours/À suivre.
struct LiveTVView: View {

    @ObservedObject var model: AppModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore

    var onPlay: (MediaItem) -> Void
    var initialCategory: String = ""

    @State private var category: String = ""
    @State private var showKeypad = false
    @State private var preview: MediaItem? = nil
    @State private var showStreamInfo = false

    private var allCategories: [Category] {
        library.ordered(model.categories(kind: .live, hidden: library.data.hiddenCategories,
                                        sort: settings.settings.sortMode, radio: settings.settings.tvRadio))
    }

    /// Idem : 16 000 chaînes ne peuvent pas être filtrées à chaque rendu.
    @State private var cache: [MediaItem]? = nil

    private var cacheKey: String {
        "\(category)|\(settings.settings.sortMode.rawValue)|\(settings.settings.tvRadio.rawValue)"
            + "|\(library.data.hiddenCategories.count)|\(library.data.favorites.count)|\(model.dataVersion)"
    }

    private var channels: [MediaItem] {
        if let cache { return cache }
        return computeChannels()
    }

    private func computeChannels() -> [MediaItem] {
        var list = model.filtered(kind: .live, sort: settings.settings.sortMode, radio: settings.settings.tvRadio)
        list = list.filter { !library.isHidden($0.category) }
        if category == "__FAV__" {
            list = list.filter { library.isFavorite($0.id) }
        } else if !category.isEmpty {
            list = list.filter { $0.category == category }
        }
        return list
    }

    private var current: MediaItem? { preview ?? channels.first }

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()

            VStack(spacing: 16) {
                topBar

                HStack(alignment: .top, spacing: 16) {
                    sidebar
                        .frame(width: 280)

                    channelsPanel
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    previewPanel
                        .frame(width: 430)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 44)
            .padding(.top, 28)
            .padding(.bottom, 20)

            if showKeypad {
                NumericKeypadView(
                    onSubmit: { number in
                        showKeypad = false
                        if let channel = model.channel(number: number) { onPlay(channel) }
                    },
                    onCancel: { showKeypad = false }
                )
            }

            if showStreamInfo {
                streamInfoOverlay
            }
        }
        .navigationTitle("")
        .onAppear {
            if !initialCategory.isEmpty, category.isEmpty { category = initialCategory }
            cache = computeChannels()
        }
        .onChange(of: cacheKey) { _, _ in cache = computeChannels() }
    }

    private var topBar: some View {
        HStack(spacing: 14) {
            Text("LIVE TV")
                .font(.system(size: 26, weight: .black))
                .foregroundStyle(Palette.textPrimary)
            Text("\(channels.count) chaînes")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Palette.textMuted)

            Spacer()

            TVPillButton(icon: "square.grid.3x3.fill", title: "Clavier TV") { showKeypad = true }
            TVPillButton(icon: "arrow.up.arrow.down", title: settings.settings.sortMode.title) { cycleSort() }
            TVPillButton(icon: "dot.radiowaves.left.and.right", title: settings.settings.tvRadio.title) { cycleRadio() }
            TVPillButton(icon: "info.circle", title: "Copier le flux") { showStreamInfo = true }
        }
    }

    private func cycleSort() {
        let modes = ChannelSortMode.allCases
        if let index = modes.firstIndex(of: settings.settings.sortMode) {
            settings.settings.sortMode = modes[(index + 1) % modes.count]
        }
    }

    private func cycleRadio() {
        switch settings.settings.tvRadio {
        case .all: settings.settings.tvRadio = .tvOnly
        case .tvOnly: settings.settings.tvRadio = .radioOnly
        case .radioOnly: settings.settings.tvRadio = .all
        }
    }

    // MARK: Catégories

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Categories")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Palette.textPrimary)
                .padding(.leading, 6)

            ScrollView {
                VStack(spacing: 6) {
                    categoryRow("__ALL__", "TOUTES", nil)
                    categoryRow("__FAV__", "FAVORIS", library.data.favorites.count)
                    ForEach(allCategories) { cat in
                        categoryRow(cat.name, library.title(for: cat.name), cat.count)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .padding(14)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(
            RoundedRectangle(cornerRadius: 14).fill(Color(hex: 0x0A1626).opacity(0.9))
        )
    }

    private func categoryRow(_ value: String, _ label: String, _ count: Int?) -> some View {
        let isOn = category == value
        return Button {
            category = (value == "__ALL__" ? "" : value)
            preview = computeChannels().first
        } label: {
            HStack(spacing: 8) {
                Text(label)
                    .font(.system(size: 16, weight: isOn ? .bold : .medium))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let count, count > 0 {
                    Text("\(count)").font(.system(size: 12, weight: .semibold)).opacity(0.7)
                }
            }
            .foregroundStyle(isOn ? Palette.focusPillText : Palette.textSecondary)
            .padding(.horizontal, 14).padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(isOn ? Palette.focusCyan : Color.clear))
        }
        .buttonStyle(.card)
    }

    // MARK: Chaînes

    private var channelsPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Channels")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Palette.textPrimary)
                Text(category.isEmpty || category == "__ALL__" ? "Toutes" : category == "__FAV__" ? "Favoris" : library.title(for: category))
                    .font(.system(size: 14))
                    .foregroundStyle(Palette.textMuted)
                Spacer()
            }
            .padding(.horizontal, 6)

            if model.isLoading {
                LoadingState(text: "Chargement des chaînes…")
            } else if channels.isEmpty {
                MessageState(symbol: "tv.slash", title: "Aucune chaîne",
                             message: model.errorMessage ?? "Cette catégorie est vide.")
            } else {
                ScrollView {
                    LazyVStack(spacing: 7) {
                        ForEach(channels) { item in
                            TVChannelLine(item: item,
                                          isSelected: current?.id == item.id,
                                          showLogo: settings.settings.showLogos) {
                                onPlay(item)
                            }
                            .onLongPressGesture(minimumDuration: 0.7) {
                                library.toggleFavorite(item)
                            }
                            .onFocusChange { focused in
                                if focused { preview = item }
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(14)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: 0x080F1C).opacity(0.85)))
    }

    // MARK: Aperçu

    private var previewPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0x0A1626))
                if let item = current {
                    MediaLogo(url: item.logo, name: item.name, size: CGSize(width: 380, height: 214))
                } else {
                    Image(systemName: "tv").font(.system(size: 40)).foregroundStyle(Palette.textMuted)
                }
            }
            .frame(height: 214)

            VStack(alignment: .leading, spacing: 8) {
                Text("En cours / À suivre")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Palette.textPrimary)

                if let item = current {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.currentProgram.isEmpty ? item.category : item.currentProgram)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Palette.textPrimary)
                            .lineLimit(1)
                        TVProgressBar(value: 0.45, height: 5)
                        Text(item.nextProgram.isEmpty ? item.name : item.nextProgram)
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.textMuted)
                            .lineLimit(1)
                        TVProgressBar(value: 0.15, tint: Palette.textMuted.opacity(0.6), height: 5)
                    }
                }

                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Anti-Coupure")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(Palette.textPrimary)
                        Text(settings.settings.autoFailover ? "Flux #1/\(max(1, (current?.backups.count ?? 0) + 1))" : "Désactivée")
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.textSecondary)
                        Text(settings.settings.autoFailover ? "Tampon 15.0 s" : "Bascule manuelle")
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.textSecondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: settings.settings.autoFailover ? "bolt.fill" : "bolt.slash.fill")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(settings.settings.autoFailover ? Palette.midnight : Palette.textMuted)
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(settings.settings.autoFailover ? Palette.emerald.opacity(0.85) : Color(hex: 0x14263F))
                )

                if let item = current {
                    Button { onPlay(item) } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "play.fill").font(.system(size: 14, weight: .bold))
                            Text("REGARDER").font(.system(size: 15, weight: .heavy))
                        }
                        .foregroundStyle(Palette.focusPillText)
                        .padding(.horizontal, 18).padding(.vertical, 10)
                        .background(Palette.focusPill, in: Capsule())
                    }
                    .buttonStyle(.card)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: 0x0A1626).opacity(0.9)))
    }

    private var streamInfoOverlay: some View {
        ZStack {
            Color.black.opacity(0.65).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14) {
                Text("FLUX SÉLECTIONNÉ")
                    .font(.system(size: 18, weight: .heavy)).foregroundStyle(Palette.focusCyan)
                Text(current?.name ?? "—")
                    .font(.system(size: 24, weight: .bold)).foregroundStyle(Palette.textPrimary)
                Text(current?.url ?? "Aucune URL")
                    .font(.system(size: 15, design: .monospaced))
                    .foregroundStyle(Palette.textSecondary)
                    .lineLimit(4)
                if let backups = current?.backups, !backups.isEmpty {
                    Text("\(backups.count) flux de secours")
                        .font(.system(size: 14)).foregroundStyle(Palette.textMuted)
                }
                Button("Fermer") { showStreamInfo = false }
                    .buttonStyle(.card)
                    .padding(.top, 4)
            }
            .padding(28)
            .frame(width: 780, alignment: .leading)
            .glassPanel(radius: 22, strong: true)
        }
    }
}

// MARK: - Suivi du focus

extension View {
    func onFocusChange(_ action: @escaping (Bool) -> Void) -> some View {
        modifier(FocusObserver(action: action))
    }
}

private struct FocusObserver: ViewModifier {
    let action: (Bool) -> Void
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .focused($focused)
            .onChange(of: focused) { _, value in action(value) }
    }
}
