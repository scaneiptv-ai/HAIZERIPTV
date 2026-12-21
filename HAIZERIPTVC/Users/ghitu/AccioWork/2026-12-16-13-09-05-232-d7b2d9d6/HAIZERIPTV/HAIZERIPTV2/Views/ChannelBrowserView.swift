import SwiftUI

/// Direct TV — catégories · chaînes · aperçu vidéo.
/// Le simple passage du focus lance la chaîne dans l'aperçu ; OK passe en plein écran.
struct LiveTVView: View {

    @ObservedObject var model: AppModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore

    var onPlay: (MediaItem) -> Void
    var initialCategory: String = ""

    @State private var category: String = ""
    @State private var showKeypad = false
    @State private var showStreamInfo = false
    /// Élément visé par le petit menu d'appui long.
    @State private var menu: LiveMenuTarget? = nil

    /// Menu appui long : une chaîne ou une catégorie.
    private enum LiveMenuTarget: Identifiable {
        case channel(MediaItem)
        case category(String)

        var id: String {
            switch self {
            case .channel(let item): return "ch:" + item.id
            case .category(let name): return "cat:" + name
            }
        }
    }

    @StateObject private var preview = PreviewPlayer()
    @State private var focusedItem: MediaItem? = nil
    @State private var previewJob: Task<Void, Never>? = nil

    // MARK: Données

    private var allCategories: [Category] {
        library.ordered(model.categories(kind: .live, hidden: library.data.hiddenCategories,
                                        sort: settings.settings.sortMode, radio: settings.settings.tvRadio))
    }

    /// La liste est mémorisée : filtrer 16 000 chaînes à chaque rendu saccadait l'interface.
    @State private var cache: [MediaItem]? = nil

    private var cacheKey: String {
        "\(category)|\(settings.settings.sortMode.rawValue)|\(settings.settings.tvRadio.rawValue)"
            + "|\(library.data.hiddenCategories.count)|\(library.data.favorites.count)|\(model.dataVersion)"
            + "|\(library.data.hiddenItems.count)|\(library.data.pinned.count)"
    }

    private var channels: [MediaItem] {
        if let cache { return cache }
        return computeChannels()
    }

    private func computeChannels() -> [MediaItem] {
        var list = model.filtered(kind: .live, sort: settings.settings.sortMode, radio: settings.settings.tvRadio)
        // Catégories masquées et chaînes supprimées via le menu appui long.
        list = list.filter { !library.isHidden($0.category) && !library.isItemHidden($0.id) }
        if category == "__FAV__" {
            list = list.filter { library.isFavorite($0.id) }
        } else if !category.isEmpty {
            list = list.filter { $0.category == category }
        }
        // Les chaînes « déplacées en haut » remontent dans l'ordre d'épinglage.
        let pinned = library.data.pinned
        if !pinned.isEmpty {
            var rank: [String: Int] = [:]
            for (position, identifier) in pinned.enumerated() where rank[identifier] == nil {
                rank[identifier] = position
            }
            list.sort { a, b in
                let ra = rank[a.id] ?? Int.max
                let rb = rank[b.id] ?? Int.max
                if ra != rb { return ra < rb }
                return false
            }
        }
        return list
    }

    /// Version fraîche de l'élément (l'EPG peut arriver après le focus).
    private var current: MediaItem? {
        if let focusedItem, let fresh = model.item(id: focusedItem.id) { return fresh }
        return focusedItem ?? channels.first
    }

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()

            VStack(spacing: 16) {
                topBar

                HStack(alignment: .top, spacing: 16) {
                    sidebar
                        .frame(width: 330)

                    channelsPanel
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    previewPanel
                        .frame(width: 470)
                }
                .frame(maxHeight: .infinity)
            }
            .padding(.horizontal, 44)
            .padding(.top, 26)
            .padding(.bottom, 20)

            if showKeypad {
                NumericKeypadView(
                    onSubmit: { number in
                        showKeypad = false
                        if let channel = model.channel(number: number) { openFullScreen(channel) }
                    },
                    onCancel: { showKeypad = false }
                )
            }

            if showStreamInfo { streamInfoOverlay }

            contextMenuOverlay
        }
        .navigationTitle("")
        .onAppear {
            if !initialCategory.isEmpty, category.isEmpty { category = initialCategory }
            cache = computeChannels()
        }
        .onChange(of: cacheKey) { _, _ in cache = computeChannels() }
        .onDisappear {
            previewJob?.cancel()
            preview.stop()
        }
        .onReceive(NotificationCenter.default.publisher(for: .haizerPlayerClosed)) { _ in
            // Retour du plein écran : l'aperçu reprend le son.
            preview.unmute()
        }
    }

    /// Le plein écran prend la main sur le son : on coupe l'aperçu pour éviter
    /// deux bandes-son simultanées, puis on le rétablit au retour.
    private func openFullScreen(_ item: MediaItem) {
        previewJob?.cancel()
        preview.mute()
        onPlay(item)
    }

    // MARK: Barre haute

    private var topBar: some View {
        HStack(spacing: 16) {
            Text("LIVE TV")
                .font(.system(size: 32, weight: .black))
                .foregroundStyle(Palette.textPrimary)
            Text("\(channels.count) chaînes")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(Palette.textMuted)

            Spacer()

            TVPillButton(icon: "square.grid.3x3.fill", title: "Clavier TV") { showKeypad = true }
            TVPillButton(icon: "arrow.up.arrow.down", title: settings.settings.sortMode.title) { cycleSort() }
            TVPillButton(icon: "dot.radiowaves.left.and.right", title: settings.settings.tvRadio.title) { cycleRadio() }
            TVPillButton(icon: "info.circle", title: "Flux") { showStreamInfo = true }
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
            Text("CATÉGORIES")
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(Palette.textPrimary)
                .padding(.leading, 6)

            ScrollView {
                LazyVStack(spacing: 6) {
                    categoryRow("__ALL__", "TOUTES", nil)
                    categoryRow("__FAV__", "FAVORIS", library.data.favorites.count)
                    ForEach(allCategories) { cat in
                        categoryRow(cat.name, library.title(for: cat.name), cat.count)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .padding(16)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(hex: 0x0A1626).opacity(0.9)))
    }

    private func categoryRow(_ value: String, _ label: String, _ count: Int?) -> some View {
        let isOn = category == value
        let menuEligible = !value.hasPrefix("__")
        let row = Button {
            category = (value == "__ALL__" ? "" : value)
            focusedItem = computeChannels().first
        } label: {
            HStack(spacing: 10) {
                Text(label)
                    .font(.system(size: 24, weight: isOn ? .bold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 6)
                if let count, count > 0 {
                    Text("\(count)")
                        .font(.system(size: 18, weight: .semibold))
                        .monospacedDigit()
                        .opacity(0.75)
                }
            }
            .foregroundStyle(isOn ? Palette.focusPillText : Palette.textSecondary)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(isOn ? Palette.focusCyan : Color.clear))
        }
        .buttonStyle(.card)

        // Appui long = menu contextuel natif de tvOS : il s'ouvre de façon fiable
        // quand on maintient le bouton OK. Un geste SwiftUI posé sur un Button
        // était avalé par le bouton et ne déclenchait jamais rien.
        return row.contextMenu {
            if menuEligible {
                menuButtons(categoryActions(value))
            }
        }
    }

    /// Transforme la liste d'options en boutons de menu contextuel.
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

    // MARK: Menu appui long

    @ViewBuilder
    private var contextMenuOverlay: some View {
        if let target = menu {
            switch target {
            case .channel(let item):
                TVContextMenu(
                    title: item.name,
                    subtitle: channelSubtitle(item),
                    actions: channelActions(item),
                    onClose: { menu = nil }
                )
            case .category(let name):
                TVContextMenu(
                    title: library.title(for: name),
                    subtitle: "Catégorie",
                    actions: categoryActions(name),
                    onClose: { menu = nil }
                )
            }
        }
    }

    private func channelSubtitle(_ item: MediaItem) -> String {
        let number = item.displayNumber.isEmpty ? "" : item.displayNumber + " · "
        return number + item.category
    }

    /// Options d'une chaîne : favori, déplacement, lecture, suppression.
    private func channelActions(_ item: MediaItem) -> [TVMenuAction] {
        var list: [TVMenuAction] = []

        let favorite = library.isFavorite(item.id)
        list.append(TVMenuAction(title: favorite ? "Retirer des favoris" : "Ajouter aux favoris",
                                 symbol: favorite ? "star.slash" : "star") {
            library.toggleFavorite(item)
            cache = computeChannels()
        })

        let pinned = library.isPinned(item.id)
        list.append(TVMenuAction(title: pinned ? "Ne plus épingler en haut" : "Déplacer en haut",
                                 symbol: pinned ? "arrow.down.to.line" : "arrow.up.to.line") {
            library.togglePinned(item.id)
            cache = computeChannels()
        })

        list.append(TVMenuAction(title: "Regarder en plein écran", symbol: "play.rectangle.fill") {
            openFullScreen(item)
        })

        list.append(TVMenuAction(title: "Supprimer de la liste", symbol: "eye.slash", isDestructive: true) {
            library.hideItem(item.id)
            cache = computeChannels()
            if focusedItem?.id == item.id { focusedItem = nil }
            if current == nil { preview.stop() }
        })

        return list
    }

    /// Options d'une catégorie : déplacement, masquage.
    private func categoryActions(_ name: String) -> [TVMenuAction] {
        [
            TVMenuAction(title: "Déplacer en haut", symbol: "arrow.up.to.line") {
                library.moveCategoryToTop(name)
                cache = computeChannels()
            },
            TVMenuAction(title: "Afficher seulement cette catégorie", symbol: "line.3.horizontal.decrease") {
                category = name
                cache = computeChannels()
                focusedItem = cache?.first
            },
            TVMenuAction(title: "Masquer la catégorie", symbol: "eye.slash", isDestructive: true) {
                library.toggleHidden(name)
                if category == name { category = "" }
                cache = computeChannels()
                focusedItem = cache?.first
            }
        ]
    }

    // MARK: Chaînes

    private var channelsPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("CHAÎNES")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(Palette.textPrimary)
                Text(category.isEmpty ? "Toutes" : category == "__FAV__" ? "Favoris" : library.title(for: category))
                    .font(.system(size: 18))
                    .foregroundStyle(Palette.textMuted)
                    .lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 6)

            if model.isLoading && channels.isEmpty {
                LoadingState(text: "Chargement des chaînes…")
            } else if channels.isEmpty {
                MessageState(symbol: "tv.slash", title: "Aucune chaîne",
                             message: model.errorMessage ?? "Cette catégorie est vide.")
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(channels) { item in
                            channelRow(item)
                                .contextMenu { menuButtons(channelActions(item)) }
                                .onFocusChange { focused in
                                    if focused { startPreview(item) }
                                }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(16)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(hex: 0x080F1C).opacity(0.85)))
    }

    private func channelRow(_ item: MediaItem) -> some View {
        let isSelected = current?.id == item.id
        return Button { openFullScreen(item) } label: {
            HStack(spacing: 14) {
                if settings.settings.showLogos {
                    MediaLogo(url: item.logo, name: item.name, size: CGSize(width: 62, height: 48))
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        if !item.displayNumber.isEmpty {
                            Text(item.displayNumber + ".")
                                .font(.system(size: 19, weight: .bold))
                                .foregroundStyle(isSelected ? Palette.focusPillText.opacity(0.7) : Palette.focusCyan)
                        }
                        Text(item.name)
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(isSelected ? Palette.focusPillText : Palette.textPrimary)
                            .lineLimit(1)
                    }
                    if !item.currentProgram.isEmpty {
                        Text(item.currentProgram)
                            .font(.system(size: 18))
                            .foregroundStyle(isSelected ? Palette.focusPillText.opacity(0.8) : Palette.textMuted)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if library.isFavorite(item.id) {
                    Image(systemName: "star.fill")
                        .font(.system(size: 19))
                        .foregroundStyle(isSelected ? Palette.focusPillText : .yellow)
                }
                if isSelected {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 26))
                        .foregroundStyle(Palette.focusPillText)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isSelected ? Palette.focusPill : Color(hex: 0x0A1626).opacity(0.65))
            )
        }
        .buttonStyle(.card)
    }

    // MARK: Aperçu

    private var previewPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14).fill(Color.black)
                // Les deux moteurs sont montés en permanence : libVLC a besoin
                // que sa surface existe AVANT l'ouverture du flux, sinon il lit
                // le son sans jamais dessiner l'image dans le petit écran.
                ZStack {
                    PreviewSurface(player: preview.player)
                        .opacity(preview.usesVLC ? 0 : 1)
                    VLCSurface(engine: preview.vlc)
                        .opacity(preview.usesVLC ? 1 : 0)
                }
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .opacity(preview.currentURL.isEmpty ? 0.001 : 1)
                if preview.currentURL.isEmpty {
                    VStack(spacing: 10) {
                        if let item = current {
                            MediaLogo(url: item.logo, name: item.name, size: CGSize(width: 150, height: 96))
                        } else {
                            Image(systemName: "tv").font(.system(size: 46)).foregroundStyle(Palette.textMuted)
                        }
                        Text("Passez sur une chaîne : elle démarre ici")
                            .font(.system(size: 18))
                            .foregroundStyle(Palette.textMuted)
                            .multilineTextAlignment(.center)
                    }
                    .padding(20)
                }
            }
            .frame(height: 264)
            .overlay(
                RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.12), lineWidth: 1)
            )

            if let item = current {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        if !item.displayNumber.isEmpty {
                            Text(item.displayNumber)
                                .font(.system(size: 22, weight: .heavy))
                                .foregroundStyle(Palette.focusCyan)
                        }
                        Text(item.name)
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(Palette.textPrimary)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    Text(item.category)
                        .font(.system(size: 18))
                        .foregroundStyle(Palette.textMuted)
                        .lineLimit(1)

                    Text("MAINTENANT")
                        .font(.system(size: 15, weight: .heavy))
                        .foregroundStyle(Palette.focusCyan)
                        .padding(.top, 2)
                    Text(item.currentProgram.isEmpty ? "Programme non communiqué" : item.currentProgram)
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundStyle(Palette.textPrimary)
                        .lineLimit(2)
                    if let start = item.epgStart, let end = item.epgEnd, end > start {
                        TVProgressBar(value: min(1, max(0, Date().timeIntervalSince(start) / end.timeIntervalSince(start))),
                                      height: 6)
                        Text("\(clock(start)) – \(clock(end))")
                            .font(.system(size: 17))
                            .foregroundStyle(Palette.textMuted)
                    } else {
                        TVProgressBar(value: 0.45, height: 6)
                    }
                    if !item.nextProgram.isEmpty {
                        Text("À suivre : \(item.nextProgram)")
                            .font(.system(size: 18))
                            .foregroundStyle(Palette.textSecondary)
                            .lineLimit(2)
                    }
                }
            }

            Spacer(minLength: 0)

            if let item = current {
                HStack(spacing: 12) {
                    Button { openFullScreen(item) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "play.fill").font(.system(size: 18, weight: .bold))
                            Text("PLEIN ÉCRAN").font(.system(size: 22, weight: .heavy))
                        }
                        .foregroundStyle(Palette.focusPillText)
                        .padding(.horizontal, 22).padding(.vertical, 12)
                        .frame(maxWidth: .infinity)
                        .background(Palette.focusPill, in: Capsule())
                    }
                    .buttonStyle(.card)

                    // Ajout aux favoris directement depuis la liste des chaînes.
                    Button { library.toggleFavorite(item) } label: {
                        Image(systemName: library.isFavorite(item.id) ? "star.fill" : "star")
                            .font(.system(size: 24, weight: .bold))
                            .foregroundStyle(library.isFavorite(item.id) ? Palette.amberBright : Palette.textSecondary)
                            .padding(.horizontal, 18).padding(.vertical, 12)
                            .background(Color(hex: 0x0E1B2E), in: Capsule())
                            .overlay(Capsule().stroke(Color(hex: 0x2A3F5C), lineWidth: 1))
                    }
                    .buttonStyle(.card)
                }
            }
        }
        .padding(16)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(hex: 0x0A1626).opacity(0.9)))
    }

    // MARK: Aperçu automatique

    private func startPreview(_ item: MediaItem) {
        guard focusedItem?.id != item.id else { return }
        focusedItem = item
        previewJob?.cancel()
        previewJob = Task {
            // 450 ms : en faisant défiler la liste, l'aperçu ne démarre plus sur
            // chaque chaîne survolée, ce qui supprime les saccades du catalogue.
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled else { return }
            if let urls = try? await model.playableURLs(for: item) {
                // Adresse déjà validée pour cette chaîne : l'aperçu part tout de suite.
                let known = library.knownStream(for: item.id)
                let first = known.flatMap { urls.contains($0) ? $0 : nil } ?? urls.first
                if let first {
                    // Direct Stalker : MPEG-TS derrière une redirection, avec
                    // l'identité MAG. AVPlayer n'en affiche rien — c'est le
                    // moteur libVLC qui alimente l'aperçu.
                    let source = SettingsStoreRef.source(for: item.sourceID)
                    let stalkerLive = item.kind == .live && source?.kind == .stalker
                    var headers: [String: String] = [:]
                    if stalkerLive, let source {
                        headers = StalkerService.playbackHeaders(
                            for: source,
                            token: StalkerService.cachedToken(for: source.id))
                    }
                    preview.play(url: first, headers: headers, engineVLC: stalkerLive)
                    // Mémorisée : revenir sur cette chaîne relance l'aperçu
                    // sans redemander un lien au portail.
                    library.rememberStream(first, for: item.id)
                }
            }
            if item.xtreamID > 0, item.currentProgram.isEmpty {
                await model.refreshEPG(for: [item], source: settings.activeSource, limit: 1)
            }
        }
    }

    private func clock(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    // MARK: Superposition flux

    /// Adresse affichée sans le mot de passe du compte.
    private var maskedURL: String {
        guard let raw = current?.url, !raw.isEmpty, let url = URL(string: raw) else { return "Aucune URL" }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard parts.count >= 3 else { return raw }
        var hidden = parts
        hidden[hidden.count - 2] = "••••"
        return (url.host ?? "") + "/" + hidden.joined(separator: "/")
    }

    private var streamInfoOverlay: some View {
        ZStack {
            Color.black.opacity(0.65).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14) {
                Text("FLUX SÉLECTIONNÉ")
                    .font(.system(size: 18, weight: .heavy)).foregroundStyle(Palette.focusCyan)
                Text(current?.name ?? "—")
                    .font(.system(size: 26, weight: .bold)).foregroundStyle(Palette.textPrimary)
                Text(maskedURL)
                    .font(.system(size: 16, design: .monospaced))
                    .foregroundStyle(Palette.textSecondary)
                    .lineLimit(4)
                Button("Fermer") { showStreamInfo = false }
                    .buttonStyle(.card)
                    .padding(.top, 4)
            }
            .padding(28)
            .frame(width: 800, alignment: .leading)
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
