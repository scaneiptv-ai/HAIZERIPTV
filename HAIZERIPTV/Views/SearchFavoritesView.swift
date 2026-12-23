import SwiftUI

// MARK: - Recherche (2.86 : chaînes locales + films et séries du portail)

struct SearchView: View {

    @ObservedObject var model: AppModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore

    var onPlay: (MediaItem) -> Void
    /// Films et séries : ouvre la fiche (épisodes, synopsis, lecture).
    var onOpen: (MediaItem) -> Void = { _ in }

    @State private var query: String = ""
    @State private var favoritesOnly = false
    @State private var typeFilter: ContentKind? = nil
    /// Résultats calculés dans une tâche différée : le corps de la vue ne
    /// filtre jamais les ~16 000 contenus à chaque frappe.
    @State private var results: [MediaItem] = []
    @State private var searching = true
    /// Vrai pendant l'interrogation du portail pour les films et les séries.
    @State private var portalSearching = false
    @State private var portalNote = ""
    /// Résultats du portail déjà obtenus dans cette session : revenir sur une
    /// recherche ou changer de filtre est alors instantané, sans nouvelle requête.
    @State private var portalCache: [String: [MediaItem]] = [:]
    @FocusState private var isSearchFieldFocused: Bool

    private let maxResults = 160

    /// Réponse du portail pour un type : distingue « zéro résultat » d'un
    /// échec de session, pour ne pas mettre en cache une réponse invalide.
    private struct ResultatPortail {
        var items: [MediaItem] = []
        var failed = false
    }

    private var searchKey: String {
        "\(query)|\(typeFilter?.rawValue ?? "all")|\(favoritesOnly ? 1 : 0)|\(model.dataVersion)|\(library.data.favorites.count)"
    }

    private var statutRecherche: String {
        if searching { return "Recherche…" }
        if portalSearching { return "Recherche sur le portail…" }
        return "\(results.count) résultat(s)"
    }

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 18) {
                Text("Recherche").font(.system(size: 40, weight: .bold))

                HStack(spacing: 14) {
                    HStack(spacing: 12) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.5))
                        TextField("Chaîne, film, série ou catégorie", text: $query)
                            .font(.system(size: 26))
                            .textFieldStyle(.plain)
                            .focused($isSearchFieldFocused)
                    }
                    .padding(.horizontal, 22)
                    .padding(.vertical, 14)
                    .background(Palette.card, in: RoundedRectangle(cornerRadius: 14))
                    .frame(maxWidth: 720)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        typeFilterButton("Tous", kind: nil, icon: "square.grid.2x2")
                        typeFilterButton("LIVE", kind: .live, icon: "tv")
                        typeFilterButton("FILMS", kind: .vod, icon: "film")
                        typeFilterButton("SÉRIES", kind: .series, icon: "play.rectangle")
                        Button {
                            favoritesOnly.toggle()
                        } label: {
                            Label("Favoris seulement", systemImage: favoritesOnly ? "star.fill" : "star")
                                .font(.system(size: 19, weight: .semibold))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                                .background(favoritesOnly ? Palette.amber.opacity(0.92) : Palette.card, in: Capsule())
                                .foregroundStyle(favoritesOnly ? .black : .white)
                        }
                        .buttonStyle(.card)
                    }
                    .padding(.vertical, 4)
                }

                HStack(spacing: 10) {
                    if searching || portalSearching {
                        ProgressView().scaleEffect(0.55)
                    }
                    Text(statutRecherche)
                        .font(.system(size: 22))
                        .foregroundStyle(.white.opacity(0.55))
                    if !portalSearching, !portalNote.isEmpty {
                        Text("· \(portalNote)")
                            .font(.system(size: 18))
                            .foregroundStyle(Palette.focusCyan.opacity(0.9))
                            .lineLimit(1)
                    }
                    if results.count >= maxResults, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("· affine avec un filtre ou un mot plus précis")
                            .font(.system(size: 18))
                            .foregroundStyle(Palette.amberBright.opacity(0.9))
                    }
                }

                if results.isEmpty && !searching && !portalSearching {
                    MessageState(symbol: "magnifyingglass", title: "Aucun résultat",
                                 message: "Essaie un autre mot-clé ou vérifie que la source est chargée.")
                } else if results.isEmpty {
                    LoadingState(text: portalSearching ? "Recherche sur le portail…" : "Recherche…")
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 18), GridItem(.flexible(), spacing: 18)],
                                  spacing: 12) {
                            ForEach(results) { item in
                                SearchResultCard(item: item,
                                                 isFavorite: library.isFavorite(item.id),
                                                 showLogo: settings.settings.showLogos) {
                                    // Chaîne : lecture directe. Film ou série :
                                    // fiche complète (synopsis, saisons, lecture).
                                    if item.kind == .live {
                                        onPlay(item)
                                    } else {
                                        onOpen(item)
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 6)
                    }
                }
            }
            .padding(.horizontal, 60)
            .padding(.vertical, 36)
        }
        .navigationTitle("Recherche")
        .onAppear {
            // Laisse la vue entrer dans la hiérarchie avant de donner le focus
            // au champ : le clavier tvOS s'ouvre directement, on peut taper.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                isSearchFieldFocused = true
            }
        }
        .task(id: searchKey) {
            await lancerRecherche()
        }
    }

    @MainActor
    private func lancerRecherche() async {
        let propre = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let kind = typeFilter
        let favOnly = favoritesOnly

        if propre.isEmpty {
            portalSearching = false
            portalNote = ""
            var pool = model.items
            if favOnly { pool = pool.filter { library.isFavorite($0.id) } }
            if let kind { pool = pool.filter { $0.kind == kind } }
            results = Array(pool.prefix(maxResults))
            searching = false
            return
        }

        // Anti-rebond : on attend une courte pause avant d'interroger le
        // portail, pour ne pas lancer une requête à chaque lettre.
        searching = true
        try? await Task.sleep(nanoseconds: 280_000_000)
        if Task.isCancelled { return }

        // 1) Résultats locaux immédiats : les chaînes en direct (et, pour
        //    Xtream / M3U, tous les contenus déjà dans model.items).
        var locaux = model.search(propre, favoritesOnly: favOnly, library: library)
        if let kind {
            locaux = locaux.filter { $0.kind == kind }
        }
        if Task.isCancelled { return }
        searching = false
        results = Self.classer(locaux, needle: propre, limite: maxResults)

        // 2) Portail Stalker : films et séries ne sont pas dans model.items
        //    (chargés page par page) : le portail les cherche lui-même via
        //    `search=` sur les types vod et series.
        guard let source = settings.activeSource, source.kind == .stalker,
              propre.count >= 1,
              kind == nil || kind == .vod || kind == .series else {
            portalSearching = false
            portalNote = ""
            return
        }
        let veutFilms = (kind == nil || kind == .vod)
        let veutSeries = (kind == nil || kind == .series)
        let cacheKey = "\(source.id.uuidString)|\(propre.lowercased())|\(kind?.rawValue ?? "all")"

        if let cached = portalCache[cacheKey] {
            portalSearching = false
            let portail = favOnly ? cached.filter { library.isFavorite($0.id) } : cached
            results = Self.fusionner(locaux: results, portail: portail,
                                     needle: propre, limite: maxResults)
            return
        }

        portalSearching = true
        portalNote = ""
        let service = StalkerService(source: source)
        // Un seul handshake avant de lancer films et séries en parallèle :
        // deux handshakes simultanés peuvent invalider le jeton de l'autre.
        guard let (token, endpoint) = await service.session() else {
            portalSearching = false
            portalNote = "portail : session expirée, relance la recherche"
            return
        }
        if Task.isCancelled { return }
        var resultat = ResultatPortail()
        if veutFilms && veutSeries {
            async let films = Self.chercherPortail(service: service, type: "vod", query: propre)
            async let series = Self.chercherPortail(service: service, type: "series", query: propre)
            let (f, s) = await (films, series)
            resultat.items = f.items + s.items
            resultat.failed = f.failed && s.failed
        } else if veutFilms {
            resultat = await Self.chercherPortail(service: service, type: "vod", query: propre)
        } else if veutSeries {
            resultat = await Self.chercherPortail(service: service, type: "series", query: propre)
        }
        if Task.isCancelled { return }
        // Le cache garde la réponse brute du portail (sans le filtre favoris) :
        // sinon une recherche « favoris seulement » empoisonnait la suivante.
        if !resultat.failed {
            if portalCache.count > 40 { portalCache.removeAll() }
            portalCache[cacheKey] = resultat.items
        }
        var portail = resultat.items
        if favOnly { portail = portail.filter { library.isFavorite($0.id) } }
        portalSearching = false
        let nbFilms = portail.filter { $0.kind == .vod }.count
        let nbSeries = portail.filter { $0.kind == .series }.count
        if resultat.failed {
            portalNote = "portail : session expirée, relance la recherche"
        } else if portail.isEmpty {
            portalNote = "aucun film ni série sur le portail"
        } else {
            portalNote = "\(nbFilms) film(s) · \(nbSeries) série(s) sur le portail"
        }
        results = Self.fusionner(locaux: results, portail: portail,
                                 needle: propre, limite: maxResults)
    }

    /// Interroge le portail sur un type (`vod` ou `series`) : deux pages au
    /// maximum (14 titres par page), jamais tout le catalogue.
    nonisolated private static func chercherPortail(service: StalkerService, type: String,
                                                   query: String) async -> ResultatPortail {
        var premier = await service.page(type: type, genre: "", page: 1, genreName: "",
                                         search: query, forceNumber: false)
        // Certains panneaux répondent une liste vide (au lieu de
        // « UDONTHAVEACCESS ») quand le jeton a expiré : une seule relance
        // avec un handshake neuf évite de conclure « aucun film » à tort.
        if premier.items.isEmpty, !premier.failed {
            premier = await service.page(type: type, genre: "", page: 1, genreName: "",
                                         search: query, forceNumber: false,
                                         sessionFraiche: true)
        }
        if premier.failed { return ResultatPortail(items: [], failed: true) }
        var items = premier.items
        // Repli Stalker : certains portails ignorent `search=` et renvoient une liste vide.
        // On parcourt alors les 3 premieres pages du catalogue et on filtre localement sur le nom.
        if items.isEmpty {
            let aiguille = query.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            var trouve: [MediaItem] = []
            var vus = Set<String>()
            for numero in 1...3 {
                let p = await service.page(type: type, genre: "*", page: numero, genreName: "",
                                           search: "", forceNumber: false)
                if p.failed || p.items.isEmpty { break }
                for it in p.items {
                    let nom = it.name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
                    if nom.contains(aiguille), vus.insert(it.id).inserted { trouve.append(it) }
                }
                if trouve.count >= 20 { break }
            }
            items = trouve
        }
        let perPage = premier.perPage > 0 ? premier.perPage : items.count
        if perPage > 0, premier.total > items.count, items.count >= perPage {
            let suite = await service.page(type: type, genre: "*", page: 2, genreName: "",
                                           search: query, forceNumber: premier.sortby == "number")
            var vus = Set(items.map { $0.id })
            for item in suite.items where vus.insert(item.id).inserted {
                items.append(item)
            }
        }
        return ResultatPortail(items: Array(items.prefix(40)), failed: false)
    }

    /// Priorité : nom qui COMMENCE par la recherche, puis nom qui la
    /// contient, puis catégorie / reste. Parcours linéaire, plafonné.
    nonisolated private static func classer(_ base: [MediaItem], needle: String,
                                            limite: Int) -> [MediaItem] {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        let anchored: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .anchored]
        var debut: [MediaItem] = []
        var nom: [MediaItem] = []
        var reste: [MediaItem] = []
        for item in base {
            if item.name.range(of: needle, options: anchored) != nil {
                debut.append(item)
            } else if item.name.range(of: needle, options: options) != nil {
                nom.append(item)
            } else {
                reste.append(item)
            }
        }
        var sortie: [MediaItem] = []
        sortie.reserveCapacity(min(limite, base.count))
        for groupe in [debut, nom, reste] {
            for item in groupe where sortie.count < limite {
                sortie.append(item)
            }
            if sortie.count >= limite { break }
        }
        return sortie
    }

    nonisolated private static func fusionner(locaux: [MediaItem], portail: [MediaItem],
                                              needle: String, limite: Int) -> [MediaItem] {
        var vus = Set(locaux.map { $0.id })
        var uniques: [MediaItem] = []
        for item in portail where vus.insert(item.id).inserted {
            uniques.append(item)
        }
        guard !uniques.isEmpty else {
            return classer(locaux, needle: needle, limite: limite)
        }
        // Réserve une part de l'écran aux films et séries du portail : sur un
        // mot courant, les chaînes live peuvent être des centaines et les
        // masquer complètement. Les deux paquets sont ensuite classés ensemble
        // (nom qui commence par la recherche d'abord).
        let partPortail = min(uniques.count, max(limite / 2, limite - 80))
        let partLocaux = max(0, limite - partPortail)
        var sortie = classer(locaux, needle: needle, limite: partLocaux)
        sortie.append(contentsOf: classer(uniques, needle: needle, limite: partPortail))
        return classer(sortie, needle: needle, limite: limite)
    }

    private func typeFilterButton(_ title: String, kind: ContentKind?, icon: String) -> some View {
        let isSelected = (kind == nil ? typeFilter == nil : typeFilter == kind)
        return Button {
            typeFilter = kind
        } label: {
            Label(title, systemImage: icon)
                .font(.system(size: 19, weight: .semibold))
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(isSelected ? Palette.focusCyan.opacity(0.9) : Palette.card, in: Capsule())
                .foregroundStyle(isSelected ? .black : .white)
        }
        .buttonStyle(.card)
    }
}

/// Carte de résultat avec badge de type (LIVE / FILM / SÉRIE).
struct SearchResultCard: View {
    let item: MediaItem
    let isFavorite: Bool
    let showLogo: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                if showLogo {
                    MediaLogo(url: item.logo, name: item.name, size: CGSize(width: 96, height: 56))
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        typeBadge
                        Text(item.name)
                            .font(.system(size: 20, weight: .semibold))
                            .lineLimit(1)
                    }
                    HStack(spacing: 6) {
                        if !item.displayNumber.isEmpty {
                            Text("#\(item.displayNumber)")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(Palette.green)
                        }
                        Text(subtitleText)
                            .font(.system(size: 15))
                            .foregroundStyle(Palette.textSecondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if isFavorite {
                    Image(systemName: "star.fill")
                        .foregroundStyle(Palette.amber)
                        .font(.system(size: 16))
                }
                Image(systemName: item.kind == .live ? "play.circle.fill" : "chevron.right.circle.fill")
                    .foregroundStyle(Palette.focusCyan.opacity(0.8))
                    .font(.system(size: 20))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.card)
    }

    private var badgeText: String {
        switch item.kind {
        case .live: return "LIVE"
        case .vod: return "FILM"
        case .series: return "SÉRIE"
        }
    }

    private var badgeColor: Color {
        switch item.kind {
        case .live: return Palette.liveRed
        case .vod: return Palette.focusCyan
        case .series: return Palette.amber
        }
    }

    private var typeBadge: some View {
        Text(badgeText)
            .font(.system(size: 12, weight: .bold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(badgeColor.opacity(0.25), in: Capsule())
            .foregroundStyle(badgeColor)
    }

    private var subtitleText: String {
        switch item.kind {
        case .live:
            return item.currentProgram.isEmpty ? item.category : item.currentProgram
        case .vod:
            let year = item.year.isEmpty ? "" : " · \(item.year)"
            return item.category.isEmpty ? "Film\(year)" : item.category + year
        case .series:
            if item.category.isEmpty {
                let year = item.year.isEmpty ? "" : " · \(item.year)"
                return "Série\(year)"
            }
            return item.category
        }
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
                    TVHintBar(text: "Appuie sur une chaîne pour le plein écran · Appui long pour retirer")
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
                                onSelect: {
                                    // 2.85 : OK sur une chaîne ouvre DIRECTEMENT
                                    // le plein écran (avant, il fallait viser un
                                    // second bouton « Plein écran »).
                                    previewJob?.cancel()
                                    preview.mute()
                                    onPlay(item)
                                },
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
                        Text("Survole une chaîne pour l'aperçu, appuie pour le plein écran")
                            .font(.system(size: 18))
                            .foregroundStyle(Palette.textMuted)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 16)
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
                    previewJob?.cancel()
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
    /// 2.85 : appui OK = plein écran direct.
    var onSelect: () -> Void
    var onRemove: () -> Void

    var body: some View {
        Button {
            onSelect()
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
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(isFocused ? Palette.focusCyan : Palette.textMuted.opacity(0.7))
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
        // Appui long = retirer des favoris (menu contextuel natif tvOS,
        // plus fiable qu'un geste posé sur un Button).
        .contextMenu {
            Button(role: .destructive) {
                onRemove()
            } label: {
                Label("Retirer des favoris", systemImage: "star.slash")
            }
        }
    }
}
