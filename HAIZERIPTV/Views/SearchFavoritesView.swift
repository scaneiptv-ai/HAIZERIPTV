import SwiftUI

// MARK: - Recherche

struct SearchView: View {

    @ObservedObject var model: AppModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore

    var onPlay: (MediaItem) -> Void

    @State private var query: String = ""
    @State private var favoritesOnly = false
    @FocusState private var isSearchFieldFocused: Bool

    private var results: [MediaItem] {
        model.search(query, favoritesOnly: favoritesOnly, library: library)
    }

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 22) {
                Text("Recherche").font(.system(size: 40, weight: .bold))

                HStack(spacing: 18) {
                    HStack(spacing: 12) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.5))
                        TextField("Nom d'une chaîne, d'un film, d'une série ou d'une catégorie", text: $query)
                            .font(.system(size: 26))
                            .textFieldStyle(.plain)
                            .focused($isSearchFieldFocused)
                    }
                    .padding(.horizontal, 22).padding(.vertical, 16)
                    .background(Palette.card, in: RoundedRectangle(cornerRadius: 14))

                    Button {
                        favoritesOnly.toggle()
                    } label: {
                        Label("Favoris seulement", systemImage: favoritesOnly ? "star.fill" : "star")
                            .padding(.horizontal, 18).padding(.vertical, 14)
                            .background(favoritesOnly ? Palette.green.opacity(0.9) : Palette.card, in: Capsule())
                            .foregroundStyle(favoritesOnly ? .black : .white)
                    }
                    .buttonStyle(.plain)
                }

                Text("\(results.count) résultat(s)")
                    .font(.system(size: 22)).foregroundStyle(.white.opacity(0.5))

                if results.isEmpty {
                    MessageState(symbol: "magnifyingglass", title: "Aucun résultat",
                                 message: "Essaie un autre mot-clé ou vérifie que la source est chargée.")
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 18), GridItem(.flexible(), spacing: 18)],
                                  spacing: 12) {
                            ForEach(results) { item in
                                ChannelCard(item: item, isFavorite: library.isFavorite(item.id),
                                            showLogo: settings.settings.showLogos) {
                                    onPlay(item)
                                }
                            }
                        }
                        .padding(.vertical, 6)
                    }
                }
            }
            .padding(.horizontal, 60)
            .padding(.vertical, 40)
        }
        .navigationTitle("Recherche")
    }
}

// MARK: - Favoris : chaînes live uniquement, avec petit écran d'aperçu

struct FavoritesView: View {

    @ObservedObject var model: AppModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore

    var onPlay: (MediaItem) -> Void

    @StateObject private var preview = PreviewPlayer()
    @State private var previewJob: Task<Void, Never>? = nil
    @State private var focusedItem: MediaItem? = nil
    /// Cache des chaînes live favorites : recalculé SEULEMENT quand la
    /// liste ou les favoris changent. Sans ça, chaque mise à jour du
    /// preview refiltrerait les ~16 000 items et saccadait la navigation.
    @State private var liveFavorites: [MediaItem] = []

    @Environment(\.dismiss) private var dismiss

    private func refreshFavorites() {
        liveFavorites = model.items.filter { $0.kind == .live && library.isFavorite($0.id) }
        // La chaine survolée n'existe plus : on remet l'apercu a zero.
        if let focused = focusedItem, !liveFavorites.contains(where: { $0.id == focused.id }) {
            focusedItem = nil
            previewJob?.cancel()
            preview.stop()
        }
    }

    // MARK: - Corps

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()

            VStack(alignment: .leading, spacing: 16) {
                // Barre haut : retour + titre + compteur
                HStack(spacing: 12) {
                    TVPillButton(icon: "arrow.left", title: "Accueil") { dismiss() }
                    HStack(spacing: 8) {
                        Image(systemName: "star.fill").foregroundStyle(Palette.amber)
                        Text("MES FAVORIS")
                            .font(.system(size: 26, weight: .heavy))
                            .foregroundStyle(Palette.textPrimary)
                        Text("\(liveFavorites.count)")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(Palette.textMuted)
                    }
                    Spacer()
                    TVHintBar(text: "Sélectionne une chaîne pour l'aperçu · Appui long pour retirer")
                }

                HStack(alignment: .top, spacing: 20) {
                    // Panneau gauche : liste des chaînes live favorites
                    favoritesPanel
                    // Panneau droit : petit écran d'aperçu
                    previewPanel
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 44)
            .padding(.top, 24)
            .padding(.bottom, 18)
        }
        .navigationTitle("")
        .onAppear {
            refreshFavorites()
        }
        .onChange(of: model.dataVersion) { _ in
            refreshFavorites()
        }
        .onChange(of: library.data.favorites) { _ in
            refreshFavorites()
        }
        .onDisappear {
            previewJob?.cancel()
            preview.stop()
        }
        .onReceive(NotificationCenter.default.publisher(for: .haizerPlayerClosed)) { _ in
            // Retour du plein écran : le petit aperçu reprend le son.
            preview.unmute()
        }
    }

    // MARK: - Panneau gauche : chaînes live favorites

    private var favoritesPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            TVSectionTitle(text: "Chaînes en favoris", accent: Palette.amber)
            if liveFavorites.isEmpty {
                Text("Aucun favori live. Utilise l'appui long dans LIVE TV pour ajouter une chaîne.")
                    .font(.system(size: 20))
                    .foregroundStyle(Palette.textMuted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(liveFavorites) { item in
                            LiveFavoriteRow(
                                item: item,
                                logo: library.logo(for: item),
                                isFocused: focusedItem?.id == item.id,
                                onFocus: { startPreview(item) },
                                onRemove: {
                                    library.toggleFavorite(item)
                                    refreshFavorites()
                                }
                            )
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .glassPanel(radius: 18)
    }

    // MARK: - Panneau droit : petit écran d'aperçu

    private var previewPanel: some View {
        VStack(spacing: 14) {
            TVSectionTitle(text: "Aperçu", accent: Palette.focusCyan)
            ZStack {
                // Fond de l'aperçu
                RoundedRectangle(cornerRadius: 14).fill(Palette.midnight)

                // Les deux moteurs sont montés en permanence : libVLC a besoin
                // que sa surface existe AVANT l'ouverture du flux, sinon le
                // petit écran reste noir (même pattern que LiveTVView).
                ZStack {
                    PreviewSurface(player: preview.player)
                        .opacity(preview.usesVLC ? 0 : 1)
                    VLCSurface(engine: preview.vlc)
                        .opacity(preview.usesVLC ? 1 : 0)
                }
                .opacity(preview.currentURL.isEmpty ? 0.001 : 1)

                if preview.currentURL.isEmpty {
                    // Pas de chaîne en focus : placeholder
                    VStack(spacing: 10) {
                        Image(systemName: "tv").font(.system(size: 48)).foregroundStyle(Palette.textMuted.opacity(0.5))
                        Text("Sélectionne une chaîne")
                            .font(.system(size: 18)).foregroundStyle(Palette.textMuted)
                    }
                }

                // Nom de la chaîne survolée, en bas de l'aperçu
                if let focused = focusedItem {
                    VStack {
                        Spacer()
                        HStack(spacing: 8) {
                            MediaLogo(url: library.logo(for: focused), name: focused.name,
                                     size: CGSize(width: 56, height: 36))
                            Text(focused.name)
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(.ultraThinMaterial.opacity(0.75), in: Capsule())
                        .padding(10)
                    }
                }
            }
            .frame(height: 250)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(
                RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.12), lineWidth: 1)
            )

            // Bouton lire en plein écran
            if let focused = focusedItem {
                TVPillButton(icon: "play.fill", title: "Plein écran", filled: true) {
                    preview.mute()
                    onPlay(focused)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .glassPanel(radius: 18)
    }

    // MARK: - Preview job

    private func startPreview(_ item: MediaItem) {
        guard focusedItem?.id != item.id else { return }
        focusedItem = item
        previewJob?.cancel()
        previewJob = Task {
            // 300 ms de délai pour ne pas saturer en faisant défiler vite
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            if let urls = try? await model.playableURLs(for: item) {
                let known = library.knownStream(for: item.id)
                let first = known.flatMap { urls.contains($0) ? $0 : nil } ?? urls.first
                if let first {
                    let source = SettingsStoreRef.source(for: item.sourceID)
                    let stalkerLive = item.kind == .live && source?.kind == .stalker
                    var headers: [String: String] = [:]
                    if stalkerLive, let source {
                        headers = StalkerService.playbackHeaders(
                            for: source,
                            token: StalkerService.cachedToken(for: source.id))
                    }
                    preview.play(url: first, headers: headers, engineVLC: stalkerLive)
                    library.rememberStream(first, for: item.id)
                }
            }
        }
    }
}

// MARK: - Ligne de chaîne favorite

struct LiveFavoriteRow: View {
    let item: MediaItem
    /// Logo effectif (personnalise si le user a choisi un autre).
    let logo: String
    let isFocused: Bool
    var onFocus: () -> Void
    var onRemove: () -> Void

    var body: some View {
        // Tap = petit écran d'aperçu (pas plein écran direct)
        // Plein écran = bouton "Plein écran" dans le panneau d'aperçu
        Button {
            onFocus()
        } label: {
            HStack(spacing: 12) {
                MediaLogo(url: logo, name: item.name, size: CGSize(width: 64, height: 40))
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.name)
                        .font(.system(size: 20, weight: isFocused ? .heavy : .semibold))
                        .foregroundStyle(isFocused ? Palette.amberBright : Palette.textPrimary)
                        .lineLimit(1)
                    if !item.currentProgram.isEmpty {
                        Text(item.currentProgram)
                            .font(.system(size: 15))
                            .foregroundStyle(Palette.textMuted)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                // Badge focus = chaîne d'aperçu
                if isFocused {
                    HStack(spacing: 4) {
                        Circle().fill(Palette.liveRed).frame(width: 8, height: 8)
                        Text("APERÇU")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Palette.liveRed)
                    }
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isFocused ? Palette.glassElevated : Color(hex: 0x0B1A30).opacity(0.7))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isFocused ? Palette.focusCyan.opacity(0.7) : Color.clear,
                            lineWidth: isFocused ? 2 : 0)
            )
            .animation(.easeOut(duration: 0.12), value: isFocused)
        }
        .buttonStyle(.card)
        // Focus tvOS : le petit écran démarre quand la ligne est survolée.
        .onFocusChange { focused in
            if focused { onFocus() }
        }
        // Appui long = retirer du favoris
        .onLongPressGesture(minimumDuration: 0.7) { onRemove() }
    }
}
