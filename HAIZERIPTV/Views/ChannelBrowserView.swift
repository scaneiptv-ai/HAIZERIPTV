import SwiftUI

/// Direct TV — disposition 3 colonnes de `LiveTvScreen.kt` (Android) :
/// catégories (0,24) · chaînes (0,38) · aperçu (0,38).
struct LiveTVView: View {

    @ObservedObject var model: AppModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore

    var onPlay: (MediaItem) -> Void

    @State private var category: String = ""
    @State private var showKeypad = false
    @State private var preview: MediaItem? = nil

    private var categories: [Category] {
        library.ordered(model.categories(kind: .live, hidden: library.data.hiddenCategories,
                                        sort: settings.settings.sortMode, radio: settings.settings.tvRadio))
    }

    private var channels: [MediaItem] {
        var list = model.filtered(kind: .live, sort: settings.settings.sortMode, radio: settings.settings.tvRadio)
        list = list.filter { !library.isHidden($0.category) }
        if !category.isEmpty {
            list = list.filter { $0.category == category }
        }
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
            Palette.background.ignoresSafeArea()

            VStack(alignment: .leading, spacing: 18) {
                header

                GeometryReader { geo in
                    HStack(alignment: .top, spacing: 18) {
                        categoryColumn
                            .frame(width: geo.size.width * 0.24)
                        channelColumn
                            .frame(width: geo.size.width * 0.38)
                        previewColumn
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(.horizontal, 54)
            .padding(.top, 34)
            .padding(.bottom, 26)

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
        .navigationTitle("")
        .onAppear { if preview == nil { preview = channels.first } }
    }

    // MARK: Barre haute

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("LIVE TV")
                    .font(.system(size: 34, weight: .black))
                    .foregroundStyle(Palette.textPrimary)
                Text("\(channels.count) chaînes · \(settings.settings.tvRadio.title) · \(settings.settings.sortMode.title)")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Palette.textMuted)
            }
            Spacer()

            topButton("Clavier TV", "square.grid.3x3.fill") { showKeypad = true }
            topButton(settings.settings.sortMode.title, "arrow.up.arrow.down") { cycleSort() }
            topButton(settings.settings.tvRadio.title, "dot.radiowaves.left.and.right") { cycleRadio() }
            topButton(settings.settings.autoFailover ? "Anti-Coupure ON" : "Anti-Coupure OFF", "bolt.horizontal.circle") {
                settings.settings.autoFailover.toggle()
            }
        }
    }

    private func topButton(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: symbol).font(.system(size: 14, weight: .bold))
                Text(title).font(.system(size: 14, weight: .bold))
            }
            .foregroundStyle(Palette.textSecondary)
            .padding(.horizontal, 14).padding(.vertical, 9)
            .glassPanel(radius: 18)
        }
        .buttonStyle(.card)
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

    // MARK: Colonne catégories

    private var categoryColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            TVSectionTitle(text: "CATÉGORIES", subtitle: "\(categories.count)")
            ScrollView {
                VStack(spacing: 8) {
                    categoryRow(title: "TOUTES", count: nil, name: "")
                    ForEach(categories) { cat in
                        categoryRow(title: library.title(for: cat.name), count: cat.count, name: cat.name)
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(14)
        .glassPanel(radius: 20)
    }

    private func categoryRow(title: String, count: Int?, name: String) -> some View {
        let isOn = category == name
        return Button {
            category = name
            preview = channels.first
        } label: {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 16, weight: isOn ? .heavy : .semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let count {
                    Text("\(count)")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(isOn ? Palette.focusPillText.opacity(0.7) : Palette.textMuted)
                }
            }
            .foregroundStyle(isOn ? Palette.focusPillText : Palette.textSecondary)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isOn ? Palette.focusPill : Palette.glassElevated, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.card)
    }

    // MARK: Colonne chaînes

    private var channelColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            TVSectionTitle(text: category.isEmpty ? "CHAÎNES" : library.title(for: category),
                           subtitle: "\(channels.count)")
            if model.isLoading {
                LoadingState(text: "Chargement des chaînes…")
            } else if channels.isEmpty {
                MessageState(symbol: "tv.slash", title: "Aucune chaîne",
                             message: model.errorMessage ?? "Cette catégorie est vide.")
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(channels) { item in
                            channelRow(item)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(14)
        .glassPanel(radius: 20)
    }

    private func channelRow(_ item: MediaItem) -> some View {
        Button {
            preview = item
            onPlay(item)
        } label: {
            HStack(spacing: 12) {
                if settings.settings.showLogos {
                    MediaLogo(url: item.logo, name: item.name, size: CGSize(width: 62, height: 38))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .font(.system(size: 16, weight: .semibold))
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        if !item.displayNumber.isEmpty {
                            Text("#\(item.displayNumber)")
                                .font(.system(size: 12, weight: .heavy))
                                .foregroundStyle(Palette.focusCyan)
                        }
                        Text(item.currentProgram.isEmpty ? item.category : item.currentProgram)
                            .font(.system(size: 12))
                            .foregroundStyle(Palette.textMuted)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if item.isRadio {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.system(size: 12)).foregroundStyle(Palette.amberBright)
                }
                if library.isFavorite(item.id) {
                    Image(systemName: "star.fill")
                        .font(.system(size: 12)).foregroundStyle(Palette.amberBright)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.glassElevated, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.card)
        .onLongPressGesture(minimumDuration: 0.7) {
            library.toggleFavorite(item)
        }
        .onFocusChange { focused in
            if focused { preview = item }
        }
    }

    // MARK: Colonne aperçu

    private var previewColumn: some View {
        VStack(alignment: .leading, spacing: 14) {
            TVSectionTitle(text: "APERÇU", accent: Palette.amberBright)

            if let item = preview ?? channels.first {
                VStack(spacing: 12) {
                    MediaLogo(url: item.logo, name: item.name, size: CGSize(width: 300, height: 170))
                    Text(item.name)
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(Palette.textPrimary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                    HStack(spacing: 8) {
                        if !item.displayNumber.isEmpty {
                            Text("N° \(item.displayNumber)")
                                .font(.system(size: 12, weight: .heavy))
                                .foregroundStyle(Palette.focusPillText)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(Palette.focusPill, in: Capsule())
                        }
                        Text(item.category)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Palette.textMuted)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity)

                if !item.currentProgram.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("EN COURS").font(.system(size: 11, weight: .heavy)).foregroundStyle(Palette.liveRed)
                        Text(item.currentProgram).font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Palette.textPrimary).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                if !item.nextProgram.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("À SUIVRE").font(.system(size: 11, weight: .heavy)).foregroundStyle(Palette.textMuted)
                        Text(item.nextProgram).font(.system(size: 15))
                            .foregroundStyle(Palette.textSecondary).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                Spacer(minLength: 0)

                Button { onPlay(item) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "play.fill").font(.system(size: 16, weight: .bold))
                        Text("REGARDER").font(.system(size: 16, weight: .heavy))
                    }
                    .foregroundStyle(Palette.focusPillText)
                    .padding(.horizontal, 22).padding(.vertical, 12)
                    .background(Palette.focusPill, in: Capsule())
                }
                .buttonStyle(.card)

                TVHintBar(text: "Appui long : favori · Menu : retour")
            } else {
                Spacer()
                MessageState(symbol: "sparkles.tv", title: "Aperçu", message: "Sélectionne une chaîne.")
                Spacer()
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .padding(18)
        .glassPanel(radius: 20)
    }
}

// MARK: - Suivi du focus (tvOS)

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
