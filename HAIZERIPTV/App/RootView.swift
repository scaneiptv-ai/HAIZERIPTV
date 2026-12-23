import SwiftUI

// MARK: - Navigation

enum Route: Hashable {
    case live
    case liveAt(String)
    case vod
    case vodAt(String)
    case series
    case seriesAt(String)
    case search
    case favorites
    case sources
    case settings
    case remote
    case vodDetail(MediaItem)
    case seriesDetail(MediaItem)
    case sourceEditor(SourceConfig, Bool)
    case logs
    case theme
}

struct PlaybackRequest: Identifiable {
    let id = UUID()
    var item: MediaItem
    var urls: [String]
    var isLive: Bool
    var resumeAt: Double
    /// En-têtes exigés par le portail (Stalker : MAC + jeton). Vide ailleurs.
    var headers: [String: String] = [:]
    /// Conteneur illisible par AVFoundation : lecture par libVLC.
    var useVLC: Bool = false
}

// MARK: - Racine

struct RootView: View {

    @StateObject private var settings = SettingsStore()
    @StateObject private var library = LibraryStore()
    @StateObject private var model = AppModel()
    @StateObject private var player = PlayerModel()
    @StateObject private var log = LogStore()
    @StateObject private var themeManager = ThemeManager.shared

    @State private var path: [Route] = []
    @State private var request: PlaybackRequest? = nil
    @State private var resolving = false
    @State private var toast: String? = nil
    @State private var didLaunch = false
    @State private var lastItem: MediaItem? = nil
    /// 2.84 : quand vrai, le zapping circule uniquement parmi les chaînes favorites.
    @State private var favMode = false
    /// 2.51 : ligne jaune d'avancement (ajout de liste, synchro, changement
    /// de liste active), puis « c'est fait » et retour a l'accueil.
    @State private var avancement: String? = nil
    /// 2.84 : contrôle parental (code PIN avant lecture d'un contenu verrouillé).
    @State private var pinDemande: MediaItem? = nil
    /// 2.84 : lien profond haizer://channel/101 reçu avant la fin du chargement.
    @State private var pendingURLChannel: Int? = nil

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if themeManager.currentTheme.id == "stbemu" {
                    StbEmuHomeView(
                        model: model,
                        settings: settings,
                        library: library,
                        onNavigate: { path.append($0) },
                        onPlay: { play($0) }
                    )
                } else {
                    HomeHubView(
                        model: model,
                        settings: settings,
                        library: library,
                        onNavigate: { path.append($0) },
                        onPlay: { play($0) }
                    )
                }
            }
            .navigationDestination(for: Route.self) { route in
                destination(for: route)
            }
        }
        .preferredColorScheme(.dark)
        .tint(themeManager.currentTheme.accentColor)
        .themeModifier(theme: themeManager.currentTheme)
        .environmentObject(themeManager)
        .environmentObject(settings)
        .environmentObject(library)
        .background(
            LinearGradient(colors: themeManager.currentTheme.backgroundGradient,
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()
        )
        .onChange(of: library.data.pinned) { _, liste in
            model.setPinned(Set(liste))
        }
        .onChange(of: settings.sources.count) { ancien, nouveau in
            // Banniere uniquement quand une liste est AJOUTEE (pas a la
            // suppression, ou elle restait affichee sans raison).
            if nouveau > ancien {
                avancement = "Nouvelle liste ajoutée — synchronisation en cours…"
            }
        }
        .onChange(of: model.status) { _, nouveau in
            guard avancement != nil, !nouveau.isEmpty else { return }
            avancement = "C'est fait · \(nouveau)"
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                avancement = nil
                // 2.54 : plus de path.removeAll() ici. Le moindre changement
                // de statut renvoyait a l'accueil au bout de 2 s, y compris
                // quand l'utilisateur parcourait ses chaines. La navigation
                // lui appartient, pas au statut de chargement.
            }
        }
        .onChange(of: model.isLoading) { _, charge in
            // 2.76 : retour a l'accueil quand la synchronisation ou l'upload
            // est TERMINE. La barre de progression occupe tout l'ecran, donc
            // l'utilisateur ne navigue pas : le ramener chez lui est logique.
            //
            // On annonce d'abord « C'est fait », puis on revient. Avant, ce
            // retour ne se declenchait jamais : le chargement n'aboutissait pas
            // (blocage a 45 pourcent), donc isLoading ne repassait pas a faux.
            guard !charge else { return }
            let synchronisation = avancement != nil
            if synchronisation { avancement = "C'est fait" }
            Task { @MainActor in
                // UInt64 explicite : un ternaire de litteraux serait deduit en
                // Int, et Task.sleep refuse alors de compiler.
                let attente: UInt64 = synchronisation ? 1_400_000_000 : 600_000_000
                try? await Task.sleep(nanoseconds: attente)
                avancement = nil
                if !path.isEmpty { path.removeAll() }
            }
        }
        .overlay(alignment: .top) {
            if resolving {
                Text("Préparation du flux…")
                    .font(.system(size: 18, weight: .medium))
                    .padding(.horizontal, 22).padding(.vertical, 12)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.top, 30)
            }
            if let avancement {
                Text(avancement)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 22).padding(.vertical, 12)
                    .background(Color.yellow.opacity(0.94), in: Capsule())
                    .padding(.top, 76)
            }
            if model.isLoading {
                ZStack {
                    Color.black.opacity(0.74).ignoresSafeArea()
                    VStack(spacing: 26) {
                        Text(model.loadStage.isEmpty ? "Synchronisation…" : model.loadStage)
                            .font(.system(size: 32, weight: .semibold))
                            .foregroundStyle(.white)
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.14))
                                Capsule()
                                    .fill(LinearGradient(colors: [Color(hex: 0x2F7BE8), Color(hex: 0x62E8FF)],
                                                         startPoint: .leading, endPoint: .trailing))
                                    .frame(width: max(22, geo.size.width * CGFloat(min(max(model.loadProgress, 0), 1))))
                                    .shadow(color: Color(hex: 0x62E8FF).opacity(0.75), radius: 14)
                            }
                        }
                        .frame(width: 860, height: 22)
                        Text("\(Int((min(max(model.loadProgress, 0), 1) * 100).rounded())) %")
                            .font(.system(size: 58, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                        Text("Mise à jour de la playlist")
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.6))
                    }
                    .padding(.horizontal, 74).padding(.vertical, 58)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 36))
                    .overlay(RoundedRectangle(cornerRadius: 36).stroke(Color.white.opacity(0.14), lineWidth: 1))
                    .animation(.easeInOut(duration: 0.45), value: model.loadProgress)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity)
            }
            if let toast {
                Text(toast)
                    .font(.system(size: 18, weight: .medium))
                    .padding(.horizontal, 22).padding(.vertical, 12)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.top, 30)
            }
        }
        .fullScreenCover(item: $request) { req in
            PlayerScreen(
                model: player,
                settings: settings,
                library: library,
                app: model,
                item: req.item,
                urls: req.urls,
                resumeAt: req.resumeAt,
                headers: req.headers,
                useVLC: req.useVLC,
                onClose: { request = nil },
                onPrevChannel: { zap(reverse: true) },
                onNextChannel: { zap(reverse: false) },
                onLastChannel: { zapToLast() },
                onJumpToNumber: { jump(to: $0) },
                onSelectChannel: { play($0) },
                onResolveFresh: { await freshURLs() }
            )
            .ignoresSafeArea()
        }
        .overlay(alignment: .bottomLeading) {
            DebugOverlay()
        }
        // 2.84 : le menu protégé par code PIN.
        .overlay {
            if let cible = pinDemande {
                PinPadView(
                    titre: "Contrôle parental",
                    sousTitre: "Entre le code PIN pour regarder « \(cible.name) ».",
                    onComplete: { code in
                        guard ParentalControl.shared.verify(code) else { return false }
                        pinDemande = nil
                        play(cible, bypassParental: true)
                        return true
                    },
                    onAnnuler: { pinDemande = nil }
                )
                .id(cible.id)
            }
        }
        // 2.84 : raccourci haizer://channel/101.
        .onOpenURL { url in gererURL(url) }
        .task {
            // 2c : au lancement, l'ordre affiche est celui du serveur.
            settings.settings.sortMode = .original
            model.setPinned(Set(library.data.pinned))
            Diagnostics.shared.boot()
            SettingsStoreRef.current = settings
            model.log = log
            player.log = log
            let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
            let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
            log.info("APP", "Demarrage HAIZER IPTV+ \(version) (build \(build)) - direct 1 requete, VOD par pages, recherche portail - diagnostic a l'ecran - tvOS AVPlayer + libVLC")
            Diagnostics.shared.uiReady()
            await model.load(source: settings.activeSource, settings: settings.settings, startup: true)
            guard !didLaunch else { return }
            didLaunch = true
            if let numero = pendingURLChannel {
                pendingURLChannel = nil
                if let chaine = model.channel(number: numero) {
                    play(chaine)
                    return
                }
            }
            if settings.settings.startLastChannel,
               let lastID = settings.settings.lastChannelID,
               let last = model.item(id: lastID) {
                play(last, silent: true)
            }
        }
    }

    @ViewBuilder
    private func destination(for route: Route) -> some View {
        switch route {
        case .live:
            LiveTVView(model: model, settings: settings, library: library, onPlay: { play($0) })
        case .liveAt(let category):
            LiveTVView(model: model, settings: settings, library: library,
                       onPlay: { play($0) }, initialCategory: category)
        case .vod:
            VodView(model: model, settings: settings, library: library,
                    onPlay: { play($0) },
                    onOpen: { path.append(.vodDetail($0)) },
                    onSearch: { path.append(.search) })
        case .vodAt(let category):
            VodView(model: model, settings: settings, library: library,
                    onPlay: { play($0) },
                    onOpen: { path.append(.vodDetail($0)) },
                    onSearch: { path.append(.search) },
                    initialCategory: category)
        case .series:
            SeriesView(model: model, settings: settings, library: library,
                       onPlay: { play($0) },
                       onOpen: { path.append(.seriesDetail($0)) },
                       onSearch: { path.append(.search) })
        case .seriesAt(let category):
            SeriesView(model: model, settings: settings, library: library,
                       onPlay: { play($0) },
                       onOpen: { path.append(.seriesDetail($0)) },
                       onSearch: { path.append(.search) },
                       initialCategory: category)
        case .vodDetail(let item):
            VodDetailView(item: item, model: model, library: library) { play($0) }
        case .seriesDetail(let item):
            SeriesDetailView(item: item, model: model, library: library) { play($0) }
        case .search:
            SearchView(model: model, settings: settings, library: library,
                       onPlay: { play($0) },
                       onOpen: { item in
                           if item.kind == .series {
                               path.append(.seriesDetail(item))
                           } else if item.kind == .vod {
                               path.append(.vodDetail(item))
                           } else {
                               play(item)
                           }
                       })
        case .favorites:
            FavoritesView(model: model, settings: settings, library: library, onPlay: { play($0, fromFavorites: true) })
        case .sources:
            SourcesView(settings: settings, library: library,
                        onChanged: { force in
                            // Bascule de playlist : retour immédiat à l'accueil,
                            // sans attendre quoi que ce soit du portail.
                            if !force, !path.isEmpty { path.removeAll() }
                            reloadActive(force: force)
                        }) { source, isNew in
                path.append(.sourceEditor(source, isNew))
            }
        case .sourceEditor(let source, let isNew):
            SourceEditorScreen(settings: settings, source: source, isNew: isNew) {
                if !path.isEmpty { path.removeLast() }
                // Liste modifiée : son catalogue local ne correspond plus,
                // on relit (relit le disque puis, si trop ancien, rafraîchit).
                // Liste ajoutée : rien en local, l'import part de toute façon.
                reloadActive(force: isNew)
            }
        case .settings:
            GeneralSettingsView(settings: settings, library: library, onOpenLog: {
                path.append(.logs)
            }, onReload: {
                // B5 : le filtre pays vient de changer, la liste locale est
                // relue depuis le disque sans rien télécharger.
                Task { await model.load(source: settings.activeSource, settings: settings.settings, force: true) }
            })
        case .logs:
            LogView(log: log)
        case .theme:
            SettingsThemeView()
        case .remote:
            RemoteSettingsView(settings: settings)
        }
    }

    /// `force` seulement sur demande explicite (« Resynchroniser »).
    /// Une simple bascule de playlist doit rester instantanée : le catalogue
    /// enregistré sur l'appareil s'affiche, la synchro suit en arrière-plan.
    private func reloadActive(force: Bool = false) {
        Task { await model.load(source: settings.activeSource, settings: settings.settings, force: force) }
    }

    // MARK: Lecture

    private func play(_ item: MediaItem, silent: Bool = false, bypassParental: Bool = false,
                      fromFavorites: Bool = false) {
        // 2.84 isolation : quand on joue depuis l'onglet FAVORIS, le zap
        // ne circule que dans les favoris.
        favMode = fromFavorites && item.kind == .live
        // 2.84 : chaîne / contenu verrouillé -> code PIN avant toute requête.
        if !bypassParental, ParentalControl.shared.isLocked(item) {
            pinDemande = item
            return
        }
        Task {
            Diagnostics.shared.zapBegin(item.name)
            // Au lancement (relance auto de la dernière chaîne), aucun message
            // « Préparation du flux… » : l'accueil reste affiché tel quel.
            if !silent { resolving = true }
            defer { if !silent { resolving = false } }
            // L'adresse est vérifiée avant d'ouvrir le lecteur : on ne montre
            // plus « Lecture impossible » pour un simple mauvais conteneur.
            let resolved = await model.resolveStream(for: item, library: library)
            Diagnostics.shared.zapResolved()
            guard !resolved.urls.isEmpty else {
                toast = resolved.detail.isEmpty ? "Aucun flux disponible pour \(item.name)" : resolved.detail
                clearToastLater()
                return
            }
            if !resolved.detail.isEmpty {
                log.info("LECTURE", "\(item.name) · \(resolved.detail)")
            }
            let resume = settings.settings.resumePlayback ? library.progress(for: item.id) : 0
            if let current = request?.item, current.kind == .live, current.id != item.id {
                lastItem = current
            }
            // Portail Stalker : le flux exige la MAC et le jeton de session,
            // même une fois l'adresse obtenue. Sans eux le portail renvoie une
            // page d'erreur et le lecteur affiche « Cannot Open ».
            var headers: [String: String] = [:]
            if let source = settings.source(withID: item.sourceID), source.kind == .stalker {
                headers = StalkerService.playbackHeaders(
                    for: source,
                    token: StalkerService.cachedToken(for: source.id))
            }
            if request == nil {
                request = PlaybackRequest(item: item, urls: resolved.urls, isLive: item.kind == .live,
                                          resumeAt: resume, headers: headers, useVLC: resolved.useVLC)
            } else {
                request?.item = item
                request?.urls = resolved.urls
                request?.isLive = item.kind == .live
                request?.resumeAt = resume
                request?.headers = headers
                request?.useVLC = resolved.useVLC
            }
            library.markOpened(item)
            if let source = settings.source(withID: item.sourceID) {
                settings.remember(source: source, itemID: item.id)
            }
        }
    }

    /// Adresses neuves pour la chaîne en cours : utilisé quand le direct ne
    /// répond plus, pour relancer sans repartir de zéro.
    private func freshURLs() async -> [String] {
        guard let item = request?.item else { return [] }
        let resolved = await model.resolveStream(for: item, library: library, ignoreMemory: true)
        return resolved.urls
    }

    private func zap(reverse: Bool) {
        guard let current = request?.item, current.kind == .live else { return }
        // 2.84 isolation favoris : quand on est entré par l'onglet FAVORIS,
        // le zap ne circule que parmi les chaînes live favorites.
        let target: MediaItem?
        if favMode {
            target = reverse
                ? model.previousFavoriteChannel(before: current, library: library)
                : model.nextFavoriteChannel(after: current, library: library)
        } else {
            target = reverse
                ? model.previousChannel(before: current, sort: settings.settings.sortMode)
                : model.nextChannel(after: current, sort: settings.settings.sortMode)
        }
        guard let target, target.id != current.id else { return }
        // Préserver l'isolation : si on zappe depuis les favoris, on reste
        // dans les favoris. Sans ça, le 2e zap repartait dans toutes les
        // chaines (fromFavorites redescendait a faux par defaut).
        play(target, fromFavorites: favMode)
    }

    private func zapToLast() {
        guard let lastItem else {
            toast = "Aucune chaîne précédente"
            clearToastLater()
            return
        }
        // L'isolation favoris est preservere sur "chaîne précédente" aussi.
        play(lastItem, fromFavorites: favMode)
    }

    private func jump(to number: Int) {
        guard let channel = model.channel(number: number) else {
            toast = "Chaîne n°\(number) introuvable"
            clearToastLater()
            return
        }
        play(channel)
    }

    /// 2.84 : lien profond haizer://channel/101 (ou haizer://101).
    private func gererURL(_ url: URL) {
        guard url.scheme?.lowercased() == "haizer" else { return }
        var texte = ""
        if let host = url.host, host.lowercased() == "channel" {
            texte = url.pathComponents.first(where: { $0 != "/" }) ?? ""
        } else {
            texte = url.host ?? url.pathComponents.first(where: { $0 != "/" }) ?? ""
        }
        let chiffres = String(texte.filter { $0.isNumber })
        guard let numero = Int(chiffres) else { return }
        if let chaine = model.channel(number: numero) {
            play(chaine)
        } else {
            pendingURLChannel = numero
        }
    }

    private func clearToastLater() {
        let message = toast
        Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if toast == message { toast = nil }
        }
    }
}






