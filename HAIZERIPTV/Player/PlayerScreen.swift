import AVFoundation
import Combine
import SwiftUI

// MARK: - Surface vidéo

struct PlayerSurface: UIViewRepresentable {
    let player: AVPlayer
    let aspect: VideoAspectMode

    func makeUIView(context: Context) -> PlayerUIView {
        let view = PlayerUIView()
        view.playerLayer.player = player
        view.apply(aspect)
        return view
    }

    func updateUIView(_ uiView: PlayerUIView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
        uiView.apply(aspect)
    }
}

final class PlayerUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        playerLayer.videoGravity = .resizeAspect
    }

    required init?(coder: NSCoder) { fatalError() }

    func apply(_ aspect: VideoAspectMode) {
        switch aspect {
        case .fit: playerLayer.videoGravity = .resizeAspect
        case .fill, .zoom: playerLayer.videoGravity = .resizeAspectFill
        }
    }
}

// MARK: - Écran de lecture

struct PlayerScreen: View {

    @ObservedObject var model: PlayerModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore
    /// Catalogue (catégories + chaînes) pour le sélecteur deux colonnes du direct.
    @ObservedObject var app: AppModel

    let item: MediaItem
    let urls: [String]
    let resumeAt: Double
    /// En-têtes exigés par le portail (Stalker : MAC + jeton). Vide ailleurs.
    var headers: [String: String] = [:]
    /// Conteneur illisible par AVFoundation : la lecture passe par libVLC.
    var useVLC: Bool = false
    var onClose: () -> Void
    var onPrevChannel: () -> Void
    var onNextChannel: () -> Void
    var onLastChannel: () -> Void
    var onJumpToNumber: (Int) -> Void
    /// Chaîne choisie dans le sélecteur deux colonnes (catégories / chaînes).
    var onSelectChannel: (MediaItem) -> Void = { _ in }
    /// Redemande des adresses fraîches pour le contenu courant (relance auto).
    var onResolveFresh: () async -> [String] = { [] }

    @State private var panel: Panel? = nil
    /// 4a : focus explicite sur le premier bouton du menu, et fermeture
    /// automatique apres 8 s sans action.
    @FocusState private var focusMenu: MenuID?
    @State private var menuTask: Task<Void, Never>? = nil
    @State private var showKeypad = false
    @State private var sleepTask: Task<Void, Never>? = nil
    @State private var watchdogTask: Task<Void, Never>? = nil
    @State private var epgCurrent = ""
    @State private var epgNext = ""
    @State private var epgStart: Date? = nil
    @State private var epgEnd: Date? = nil
    @State private var now = Date()
    @State private var favoritePulse = false
    /// F5 : dialogue de reprise avant lecture d'un film ou d'un episode.
    @State private var repriseDialog = false
    /// 5d : bandeau de reprise avec le bouton « Depuis le debut ».
    @State private var bandeauReprise: Double? = nil
    @State private var repriseCible: Double = 0
    @State private var repriseTache: Task<Void, Never>? = nil
    @Environment(\.scenePhase) private var scenePhase

    // MARK: Sélecteur deux colonnes du direct (flèche HAUT)
    @State private var browseCategories: [BrowseCategorie] = []
    @State private var browseGroupes: [String: [MediaItem]] = [:]
    @State private var browseFavoris: Set<String> = []

    // MARK: Fonctionnalités 2.84
    /// Mini-lecteur flottant (Picture-in-Picture in-app).
    @State private var miniPlayer = false
    /// Mini-guide EPG affiché par-dessus la lecture.
    @State private var miniGuide = false
    /// Recherche rapide de chaîne (nom / numéro).
    @State private var quickSearch = false
    /// Téléchargement de sous-titres OpenSubtitles / URL externe.
    @State private var subSearch = false
    @State private var subURL = false
    @State private var externalCues: [SubtitleCue] = []
    @State private var externalNom = ""
    @State private var extActif = false
    @State private var subChargement = false
    /// Auto-skip intro : vrai une fois l'intro passée pour cet épisode.
    @State private var introFaite = false

    enum Panel: String, Identifiable {
        /// Direct : fiche de la chaîne + toutes les options (OK en plein écran).
        case info
        /// Films / séries : petite barre d'options de lecture.
        case controls
        /// Direct : deux colonnes transparentes catégories / chaînes (flèche HAUT).
        case browse
        case audio, subtitles
        var id: String { rawValue }
    }

    var body: some View {
        ZStack {
            if miniPlayer {
                // Mode mini-lecteur : la vidéo quitte le plein écran pour une
                // petite fenêtre flottante ; le son continue.
                Palette.background.ignoresSafeArea()
                VStack(spacing: 12) {
                    Image(systemName: "pip.fill")
                        .font(.system(size: 58))
                        .foregroundStyle(.white.opacity(0.20))
                    Text("Mini-lecteur actif")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.5))
                    Text("OK : options · Menu : quitter")
                        .font(.system(size: 20))
                        .foregroundStyle(.white.opacity(0.34))
                }
            } else {
                Color.black.ignoresSafeArea()
                // Le lecteur affiché change d'un bloc au moment du zapping :
                // l'ancienne chaîne reste visible jusqu'à ce que la nouvelle soit prête.
                if model.useVLC {
                    // Matroska / AVI / WMV : c'est libVLC qui dessine l'image.
                    VLCSurface()
                        .ignoresSafeArea()
                } else {
                    PlayerSurface(player: model.activePlayer, aspect: model.aspect)
                        .ignoresSafeArea()
                }
            }

            // Sous-titres externes (OpenSubtitles / fichier .srt-.vtt).
            if extActif, let cue = cueCourante {
                externalSubtitleOverlay(cue.text)
            }

            if model.showOSD, panel == nil, !showKeypad, !miniGuide, !subSearch, !subURL, !quickSearch {
                osd
                    .transition(.opacity)
            }

            if let hint = model.seekHint {
                seekBadge(hint)
                    .transition(.opacity)
            }

            if model.isSwitching {
                switchingBadge
                    .transition(.opacity)
            }

            if let panel {
                panelOverlay(panel)
                    .transition(.opacity)
            }

            // PiP in-app : la fenêtre flottante reste au-dessus des menus.
            if miniPlayer {
                miniPlayerWindow
            }

            if miniGuide {
                MiniGuideView(channelID: canalID,
                              source: settings.activeSource ?? SettingsStoreRef.source(for: item.sourceID),
                              fallbackTitre: nowTitle,
                              fallbackSuivant: epgNext.isEmpty ? item.nextProgram : epgNext,
                              onClose: { miniGuide = false })
            }

            if showKeypad {
                NumericKeypadView(
                    onSubmit: { number in
                        showKeypad = false
                        onJumpToNumber(number)
                    },
                    onCancel: { showKeypad = false }
                )
                .transition(.opacity)
            }

            if subSearch {
                OpenSubtitlesView(
                    requeteInitiale: externalNom.isEmpty ? item.name : externalNom,
                    onChoisir: { resultat in telechargerSousTitre(resultat) },
                    onAnnuler: { subSearch = false }
                )
            }

            if subURL {
                TextPromptView(
                    titre: "Sous-titres externes",
                    message: "Colle l'adresse d'un fichier .srt ou .vtt.",
                    placeholder: "https://exemple.com/film.srt",
                    valeurInitiale: "",
                    bouton: "Charger",
                    onValider: { adresse in chargerSousTitreURL(adresse) },
                    onAnnuler: { subURL = false }
                )
            }

            if quickSearch {
                QuickChannelSearchView(
                    items: chainesDirect,
                    titre: "Recherche de chaîne",
                    onSelect: { cible in
                        quickSearch = false
                        if cible.id != item.id { onSelectChannel(cible) }
                    },
                    onClose: { quickSearch = false }
                )
            }

            if let error = model.errorText {
                errorOverlay(error)
            }


        }
        .animation(.easeInOut(duration: 0.18), value: model.showOSD)
        .animation(.easeInOut(duration: 0.15), value: model.seekHint)
        .animation(.easeOut(duration: 0.12), value: panel)
        .overlay(alignment: .topTrailing) {
            DebugOverlay(fontSize: 16)
        }
        // 2.50j : quand le menu est ouvert, c'est lui qui recoit le focus de la
        // telecommande. Avant, l'image gardait le focus et aucun bouton
        // n'etait atteignable.
        .focusable(panel == nil && !showKeypad && !subSearch && !subURL && !quickSearch)
        // 5d : « Reprise a hh:mm:ss » + « Depuis le debut » pendant 5 s.
        .overlay(alignment: .bottomLeading) {
            if let cible = bandeauReprise {
                HStack(spacing: 22) {
                    Text("Reprise a \(horodatage(cible))")
                        .font(.system(size: 24, weight: .semibold))
                    Button {
                        model.seek(to: 0)
                        bandeauReprise = nil
                        Diagnostics.shared.resume("depuis le debut · \(item.id)")
                    } label: {
                        Text("Depuis le debut").font(.system(size: 22, weight: .medium))
                    }
                    .buttonStyle(.card)
                }
                .padding(.horizontal, 26).padding(.vertical, 16)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(.leading, 60).padding(.bottom, 70)
            }
        }
        .onChange(of: model.isPlaying) { _, playing in
            if playing {
                Diagnostics.shared.zapPlaying()
                Diagnostics.shared.playing()
            }
        }
        // EPG : SwiftUI annule et relance cette tache a chaque changement de
        // chaine. Aucun etat conserve, donc aucun risque de plantage.
        .task(id: "epg-\(item.id)") {
            await chargerEPG()
        }
        .onAppear {
            model.osdDuration = settings.settings.osdDuration
            model.resolveFresh = onResolveFresh
            // F9 : ce que l'appareil a reellement en memoire pour ce contenu.
            Diagnostics.shared.resume("cle \(item.id) · enregistree \(Int(library.progress(for: item.id))) s · duree connue \(Int(model.duration)) s")
            preparerReprise()
            introFaite = false
            startSleepTimerIfNeeded()
        }
        .onChange(of: item.id) { _, _ in
            introFaite = false
            extActif = false
            externalCues = []
            externalNom = ""
            miniGuide = false
            quickSearch = false
            subSearch = false
            subURL = false
            startPlayback()
        }
        .onChange(of: model.position) { _, position in
            verifierIntroAutomatique(position)
        }
        .onReceive(Timer.publish(every: 15, on: .main, in: .common).autoconnect()) { value in
            now = value
        }
        // F2 : toutes les 10 s pendant la lecture, et à la mise en pause.
        .onReceive(Timer.publish(every: 10, on: .main, in: .common).autoconnect()) { _ in
            if model.isPlaying { saveProgress() }
        }
        .onChange(of: model.isPlaying) { _, playing in
            if !playing { saveProgress() }
        }
        .onChange(of: scenePhase) { _, phase in
            // F2 : tvOS peut endormir l'app sans passer par onDisappear.
            if phase != .active { saveProgress() }
        }
        .onDisappear {
            saveProgress()
            sleepTask?.cancel()
            watchdogTask?.cancel()
            model.stop()
            NotificationCenter.default.post(name: .haizerPlayerClosed, object: nil)
        }
        .onChange(of: focusMenu) { _, _ in relancerFermetureAuto() }
        // Panneau fermé (Menu, OK, choix d'une piste) : on rend le focus à
        // l'image et on arrête la minuterie de fermeture automatique.
        .onChange(of: panel) { _, nouveau in
            if nouveau == nil {
                menuTask?.cancel()
                menuTask = nil
                focusMenu = nil
            }
        }
        .onExitCommand {
            if miniGuide {
                miniGuide = false
            } else if panel != nil {
                fermerPanneau()
            } else if subSearch {
                subSearch = false
            } else if subURL {
                subURL = false
            } else if quickSearch {
                quickSearch = false
            } else if showKeypad {
                showKeypad = false
            } else {
                onClose()
            }
        }
        .onPlayPauseCommand {
            model.toggleLivePlayPause()
            model.bumpOSD()
        }
        // 4b : quand le menu est ouvert, les fleches doivent aller au focus
        // des boutons. Un onMoveCommand laisse en place les CONSOMME : c'est
        // pour cela qu'on ne pouvait rien selectionner. Le modificateur
        // n'est donc pose que menu ferme.
        .onMoveCommand { direction in
            handleMove(direction)
        }
        // OK en plein écran : direct = fiche de la chaîne + options (audio,
        // sous-titres, format, favori, chaînes…) ; film / série = barre de
        // lecture avec les mêmes options.
        .onTapGesture {
            if miniGuide { miniGuide = false; return }
            guard panel == nil, !showKeypad, !subSearch, !subURL, !quickSearch else { return }
            model.showOSD = false
            ouvrirMenu(model.isLive ? .info : .controls)
        }
        .onLongPressGesture(minimumDuration: 0.7) {
            guard panel == nil, !showKeypad, !subSearch, !subURL, !quickSearch, !miniGuide else { return }
            model.showOSD = false
            ouvrirMenu(model.isLive ? .info : .controls)
        }
    }

    // MARK: Télécommande

    private func handleMove(_ direction: MoveCommandDirection) {
        // Les boîtes de saisie et le mini-guide gèrent seuls la navigation.
        if subSearch || subURL || quickSearch || miniGuide { return }
        // 4c : menu ouvert, on deplace NOUS-MEMES le focus d'un bouton a
        // l'autre. Le moteur de focus de tvOS ne suffisait pas : les fleches
        // restaient sans effet dans le panneau.
        if panel != nil {
            deplacerFocus(direction)
            return
        }
        guard !showKeypad else { return }

        // Flèche HAUT : en direct, ouvre le sélecteur à deux colonnes
        // (catégories puis chaînes) ; en film / série, la barre de lecture.
        if direction == .up {
            model.showOSD = false
            ouvrirMenu(model.isLive ? .browse : .controls)
            return
        }

        // DIRECT : le zapping se fait avec les flèches GAUCHE / DROITE, comme
        // sur toutes les box. Les flèches haut / bas ne changent plus de
        // chaîne (elles ne faisaient que rappeler le bandeau avant, alors que
        // gauche/droite servaient à ça : le geste naturel était inversé).
        if model.isLive {
            switch direction {
            case .left: onPrevChannel()
            case .right: onNextChannel()
            default: model.bumpOSD()
            }
            return
        }

        switch direction {
        case .left:
            // Film / série : ± 30 s.
            model.seek(by: -30)

        case .right:
            model.seek(by: 30)

        case .up, .down:
            let button: RemoteButton = direction == .up ? .up : .down
            switch settings.action(for: button) {
            case .channelUp: onNextChannel()
            case .channelDown: onPrevChannel()
            case .lastChannel: onLastChannel()
            case .openKeypad: showKeypad = true
            case .seekForward: model.seek(by: 30)
            case .seekBackward: model.seek(by: -30)
            case .togglePlayPause: model.togglePlayPause()
            case .reload: model.reload()
            case .showInfo, .toggleOSD: model.bumpOSD()
            default: model.bumpOSD()
            }

        @unknown default:
            model.bumpOSD()
        }
    }

    // MARK: OSD

    private var osd: some View {
        VStack(spacing: 0) {
            if !model.isLive {
                topBar
            }

            Spacer(minLength: 0)

            if let notice = model.notice {
                Text(notice)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 24).padding(.vertical, 12)
                    .background(.black.opacity(0.65), in: Capsule())
                    .padding(.bottom, 18)
            }

            if model.isLive {
                liveInfoBar
                    .padding(.horizontal, 56)
                    .padding(.bottom, 40)
            } else {
                playbackBar
                    .padding(.horizontal, 64)
                    .padding(.bottom, 42)
            }
        }
        .background(
            LinearGradient(colors: [.black.opacity(0.72), .clear, .clear, .black.opacity(0.82)],
                           startPoint: .top, endPoint: .bottom)
        )
    }

    private var topBar: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(model.title)
                    .font(.system(size: 38, weight: .bold))
                    .foregroundStyle(.white)
                if !model.subtitle.isEmpty {
                    Text(model.subtitle)
                        .font(.system(size: 22))
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(1)
                }
                HStack(spacing: 12) {
                    if model.isSwitching {
                        Label("Bascule en cours", systemImage: "arrow.triangle.2.circlepath")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    if model.isBuffering {
                        Label("Mise en tampon", systemImage: "clock.arrow.circlepath")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(.orange)
                    }
                    if model.resumePoint > 5, model.position < model.resumePoint + 5 {
                        Label("Reprise à \(timeString(model.resumePoint))", systemImage: "arrow.uturn.right.circle")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(Palette.focusCyan)
                    }
                }
            }
            Spacer()
            if library.isFavorite(item.id) {
                Image(systemName: "star.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(.yellow)
                    .scaleEffect(favoritePulse ? 1.18 : 1)
            }
        }
        .padding(.horizontal, 66)
        .padding(.top, 44)
    }

    /// Bandeau d'informations du direct : numéro, nom, catégorie, EPG en cours,
    /// programme suivant, horaires, état du flux. Il suit la temporisation de
    /// l'OSD et disparaît donc tout seul après quelques secondes.
    private var liveInfoBar: some View {
        HStack(alignment: .center, spacing: 26) {
            MediaLogo(url: library.logo(for: item), name: item.name, size: CGSize(width: 110, height: 74))

            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 12) {
                    if !item.displayNumber.isEmpty {
                        Text(item.displayNumber)
                            .font(.system(size: 27, weight: .heavy))
                            .foregroundStyle(Palette.focusCyan)
                    }
                    Text(item.name)
                        .font(.system(size: 38, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text("DIRECT")
                        .font(.system(size: 16, weight: .heavy))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Color.red.opacity(0.92), in: Capsule())
                    if library.isFavorite(item.id) {
                        Image(systemName: "star.fill")
                            .font(.system(size: 20))
                            .foregroundStyle(.yellow)
                    }
                }

                HStack(spacing: 12) {
                    if !item.category.isEmpty {
                        Text(item.category)
                            .font(.system(size: 21))
                            .foregroundStyle(.white.opacity(0.78))
                            .lineLimit(1)
                    }
                    if model.isSwitching {
                        Text("bascule")
                            .font(.system(size: 18))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    if let ahead = bufferLabel {
                        Text(ahead)
                            .font(.system(size: 18))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    if model.isBuffering {
                        Text("mise en tampon")
                            .font(.system(size: 18))
                            .foregroundStyle(.orange)
                    }
                    // 2.84 : force du signal en temps réel.
                    HStack(spacing: 7) {
                        SignalBarsView(bars: model.signalBars)
                        Text(qualiteSignalLabel)
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(.white.opacity(0.72))
                    }
                    // 2.84 : time-shift du direct (retard / pause).
                    if model.isLive, model.errorText == nil {
                        if !model.isPlaying {
                            Text(model.liveDelay > 2 ? "Direct en pause · retard \(horodatage(model.liveDelay))" : "Direct en pause")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(Palette.amberBright)
                        } else if model.liveDelay > 2 {
                            Text("Retard \(horodatage(model.liveDelay))")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(Palette.amberBright)
                        }
                    }
                }
            }

            Spacer(minLength: 18)

            VStack(alignment: .leading, spacing: 6) {
                Text("MAINTENANT")
                    .font(.system(size: 14, weight: .heavy))
                    .foregroundStyle(.white.opacity(0.55))
                Text(nowTitle)
                    .font(.system(size: 25, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if let start = epgStart, let end = epgEnd, end > start {
                    TVProgressBar(value: min(1, max(0, now.timeIntervalSince(start) / end.timeIntervalSince(start))),
                                  height: 7)
                    Text("\(clockText(start)) – \(clockText(end))")
                        .font(.system(size: 17))
                        .foregroundStyle(.white.opacity(0.72))
                } else {
                    Text("Programme non communiqué")
                        .font(.system(size: 16))
                        .foregroundStyle(.white.opacity(0.5))
                }
                Text(nextTitle)
                    .font(.system(size: 18))
                    .foregroundStyle(.white.opacity(0.72))
                    .lineLimit(1)
            }
            .frame(width: 520, alignment: .leading)

            VStack(alignment: .trailing, spacing: 6) {
                Text(clockText(now))
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(.white)
                    .monospacedDigit()
                Text(dayText(now))
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
            }
            .frame(width: 150, alignment: .trailing)
        }
        .padding(.horizontal, 30)
        .padding(.vertical, 22)
        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(.white.opacity(0.14), lineWidth: 1))
    }

    /// Bandeau des films et séries : position, durée, reprise, raccourcis.
    private var playbackBar: some View {
        VStack(spacing: 12) {
            if model.duration > 0 {
                VStack(spacing: 8) {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.22)).frame(height: 8)
                            Capsule().fill(.white)
                                .frame(width: max(0, min(geo.size.width, geo.size.width * model.position / max(model.duration, 1))),
                                       height: 8)
                        }
                    }
                    .frame(height: 8)
                    HStack {
                        Text(timeString(model.position))
                        Spacer()
                        Text("-" + timeString(max(0, model.duration - model.position)))
                    }
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.white.opacity(0.82))
                    .monospacedDigit()
                }
                .padding(.bottom, 4)
            }
            HStack(spacing: 26) {
                hint("◀ ▶", "± 30 s")
                hint("OK", model.isPlaying ? "Pause" : "Lecture")
                hint("Maintenir OK", "Options · ★ favori")
                hint("Menu", "Retour")
            }
        }
    }

    private func seekBadge(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 44, weight: .heavy))
            .foregroundStyle(.white)
            .padding(.horizontal, 34).padding(.vertical, 20)
            .background(.black.opacity(0.55), in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.2), lineWidth: 1))
    }

    /// Petit repère discret pendant une bascule de chaîne : l'image de l'ancienne
    /// chaîne reste affichée, on indique simplement que la suivante arrive.
    private var switchingBadge: some View {
        VStack(alignment: .trailing, spacing: 8) {
            HStack(spacing: 12) {
                ProgressView()
                    .scaleEffect(0.9)
                Text("Recherche du signal…")
                    .font(.system(size: 20, weight: .semibold))
                SignalBarsView(bars: model.signalBars)
            }
            Text(item.name)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(.white.opacity(0.72))
                .lineLimit(1)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 22).padding(.vertical, 12)
        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(.white.opacity(0.18), lineWidth: 1))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .padding(38)
    }

    // MARK: 2.84 · qualité du signal, sous-titres externes, mini-lecteur

    private var qualiteSignalLabel: String {
        switch model.signalBars {
        case 4: return "Signal excellent"
        case 3: return "Signal bon"
        case 2: return "Signal moyen"
        case 1: return "Signal faible"
        default: return "Signal —"
        }
    }

    /// Identifiant portail de la chaîne (clé de l'index EPG).
    private var canalID: String {
        item.id.hasPrefix("stk-") ? String(item.id.dropFirst(4)) : item.id
    }

    private var chainesDirect: [MediaItem] {
        app.filtered(kind: .live, sort: settings.settings.sortMode, radio: settings.settings.tvRadio)
            .filter { !library.isHidden($0.category) && !library.isItemHidden($0.id) }
    }

    private var cueCourante: SubtitleCue? {
        guard extActif, !externalCues.isEmpty else { return nil }
        let t = model.position + settings.subtitleDelay
        return externalCues.first { t >= $0.start && t <= $0.end }
    }

    private func externalSubtitleOverlay(_ texte: String) -> some View {
        Text(texte)
            .font(.system(size: CGFloat(settings.subtitleFontSize), weight: .semibold))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 18).padding(.vertical, 8)
            .background(Color.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 10))
            .shadow(color: .black.opacity(0.9), radius: 3, x: 0, y: 2)
            .frame(maxWidth: 1500)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .padding(.bottom, model.showOSD ? 190 : 64)
            .allowsHitTesting(false)
    }

    /// Mini-lecteur flottant : la vidéo continue dans une petite fenêtre en
    /// haut à droite, au-dessus des menus et des panneaux.
    private var miniPlayerWindow: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                Color.black
                if model.useVLC {
                    VLCSurface()
                } else {
                    PlayerSurface(player: model.activePlayer, aspect: model.aspect)
                }
            }
            .frame(width: 560, height: 315)
            .clipShape(RoundedRectangle(cornerRadius: 18))

            HStack(spacing: 10) {
                Image(systemName: "pip.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Palette.focusCyan)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.title)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if !model.subtitle.isEmpty {
                        Text(model.subtitle)
                            .font(.system(size: 15))
                            .foregroundStyle(.white.opacity(0.65))
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 6)
                SignalBarsView(bars: model.signalBars)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(Color.black.opacity(0.78))
        }
        .frame(width: 560)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.white.opacity(0.22), lineWidth: 1.5))
        .shadow(color: .black.opacity(0.55), radius: 18, y: 8)
        .padding(.trailing, 56).padding(.top, 54)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
    }

    private func basculerMiniPlayer() {
        miniPlayer.toggle()
        fermerPanneau()
        if !miniPlayer { model.bumpOSD() }
    }

    private func ouvrirMiniGuide() {
        fermerPanneau()
        miniGuide = true
    }

    private func ouvrirRechercheRapide() {
        fermerPanneau()
        quickSearch = true
    }

    /// 2.84 : saut automatique du générique d'ouverture des séries.
    private func verifierIntroAutomatique(_ pos: Double) {
        guard item.kind == .series, settings.autoSkipIntro, !introFaite else { return }
        let intro = max(10, settings.introSeconds)
        guard repriseCible < 5, model.isPlaying else { return }
        guard pos >= 0.4, pos < intro - 3 else { return }
        introFaite = true
        model.seek(to: intro)
        model.notice = "Intro passée · +\(Int(intro)) s"
        model.bumpOSD()
    }

    private func passerIntro() {
        introFaite = true
        var cible = max(settings.introSeconds, model.position + 5)
        if model.duration > 0 { cible = min(cible, max(0, model.duration - 1)) }
        model.seek(to: cible)
        fermerPanneau()
        model.notice = "Intro passée"
        model.bumpOSD()
    }

    private func telechargerSousTitre(_ resultat: SubtitleSearchResult) {
        subSearch = false
        subChargement = true
        model.notice = "Téléchargement des sous-titres…"
        model.bumpOSD()
        Task { @MainActor in
            do {
                let cues = try await SubtitleService.downloadOpenSubtitles(resultat)
                guard !cues.isEmpty else { throw SubtitleError.illisible }
                externalCues = cues
                externalNom = resultat.name
                extActif = true
                model.selectSubtitle(TrackChoice(id: "off", label: "Désactivés", language: ""))
                model.notice = "Sous-titres chargés · \(cues.count) répliques"
            } catch {
                model.notice = "Sous-titres : \((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)"
            }
            subChargement = false
            model.bumpOSD()
        }
    }

    private func chargerSousTitreURL(_ adresse: String) {
        let propre = adresse.trimmingCharacters(in: .whitespacesAndNewlines)
        subURL = false
        guard !propre.isEmpty else { return }
        subChargement = true
        model.notice = "Chargement des sous-titres…"
        model.bumpOSD()
        Task { @MainActor in
            do {
                let cues = try await SubtitleService.load(from: propre)
                externalCues = cues
                externalNom = propre
                extActif = true
                model.selectSubtitle(TrackChoice(id: "off", label: "Désactivés", language: ""))
                model.notice = "Sous-titres chargés · \(cues.count) répliques"
            } catch {
                model.notice = "Sous-titres : \((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)"
            }
            subChargement = false
            model.bumpOSD()
        }
    }

    private func cycleSubtitleFontSize() {
        let valeurs: [Double] = [24, 28, 34, 40, 48, 56]
        if let index = valeurs.firstIndex(of: settings.subtitleFontSize) {
            settings.settings.subtitleFontSize = valeurs[(index + 1) % valeurs.count]
        } else {
            settings.settings.subtitleFontSize = 34
        }
        relancerFermetureAuto()
    }

    private func cycleSubtitleDelay() {
        let valeurs: [Double] = [-5, -2, -1, -0.5, 0, 0.5, 1, 2, 5]
        if let index = valeurs.firstIndex(of: settings.subtitleDelay) {
            settings.settings.subtitleDelay = valeurs[(index + 1) % valeurs.count]
        } else {
            settings.settings.subtitleDelay = 0
        }
        relancerFermetureAuto()
    }

    private func formaterDecalage(_ valeur: Double) -> String {
        if abs(valeur) < 0.01 { return "0 s" }
        let signe = valeur > 0 ? "+" : "−"
        let absValeur = abs(valeur)
        let texte = absValeur == absValeur.rounded()
            ? String(format: "%.0f", absValeur)
            : String(format: "%.1f", absValeur)
        return "\(signe) \(texte) s"
    }

    private var nowTitle: String {
        if !epgCurrent.isEmpty { return epgCurrent }
        if !item.currentProgram.isEmpty { return item.currentProgram }
        return ""
    }

    private var nextTitle: String {
        if !epgNext.isEmpty { return "À suivre : \(epgNext)" }
        if !item.nextProgram.isEmpty { return "À suivre : \(item.nextProgram)" }
        return ""
    }

    private var bufferLabel: String? {
        model.bufferAhead > 1 ? "tampon \(Int(model.bufferAhead)) s" : nil
    }

    private func clockText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    private func dayText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = "EEEE d MMMM"
        return formatter.string(from: date).capitalized
    }

    private func hint(_ keys: String, _ label: String) -> some View {
        HStack(spacing: 8) {
            Text(keys)
                .font(.system(size: 18, weight: .bold))
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 8))
            Text(label)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(.white.opacity(0.78))
        }
    }

    // MARK: Panneaux

    @ViewBuilder
    private func panelOverlay(_ panel: Panel) -> some View {
        if panel == .browse {
            // Direct, flèche HAUT : deux colonnes transparentes par-dessus
            // l'image. Le panneau gère lui-même les flèches (gauche/droite =
            // changer de colonne, haut/bas = défiler, OK = choisir).
            DirectBrowserView(
                currentID: item.id,
                currentCategory: item.kind == .live ? item.category : "__ALL__",
                categories: browseCategories,
                groupes: browseGroupes,
                favoris: browseFavoris,
                onActivity: { relancerFermetureAuto() },
                onSelect: { cible in
                    fermerPanneau()
                    if cible.id != item.id { onSelectChannel(cible) }
                },
                onClose: { fermerPanneau() }
            )
        } else {
            // Menu en bas de l'ecran, comme sur les autres applications IPTV.
            ZStack(alignment: .bottom) {
                Color.black.opacity(0.55).ignoresSafeArea()
                VStack(alignment: .leading, spacing: 22) {
                    Text(title(for: panel))
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(.white)

                    switch panel {
                    case .info:
                        // Direct, OK : la fiche complete de la chaine (logo, numero,
                        // nom, categorie, EPG en cours / suivant, horaires) puis
                        // toutes les options des grandes applications IPTV.
                        VStack(alignment: .leading, spacing: 20) {
                            liveInfoBar
                            optionsDirect
                        }
                    case .controls:
                        // Films / series : barre de lecture stable + options.
                        VStack(alignment: .leading, spacing: 16) {
                            HStack(spacing: 16) {
                                tuile(model.isPlaying ? "Pause" : "Lecture",
                                      model.isPlaying ? "pause.fill" : "play.fill", id: .lecture) {
                                    model.togglePlayPause()
                                }
                                tuile("− 30 s", "gobackward.30", id: .moins) { model.seek(by: -30) }
                                tuile("+ 30 s", "goforward.30", id: .plus) { model.seek(by: 30) }
                                tuile(library.isFavorite(item.id) ? "Favori ✓" : "Favori", "star", id: .favori) {
                                    toggleFavorite()
                                }
                                tuile(miniPlayer ? "Plein écran" : "Mini-lecteur",
                                      miniPlayer ? "arrow.up.left.and.arrow.down.right" : "pip", id: .mini) {
                                    basculerMiniPlayer()
                                }
                                tuile("Recharger", "arrow.clockwise", id: .recharger) { model.reload() }
                                tuile("Fermer", "xmark", id: .fermer) { fermerPanneau() }
                            }
                            HStack(spacing: 16) {
                                tuileLarge(sousTitreLabel, "captions.bubble", 270, id: .st) { ouvrirMenu(.subtitles) }
                                tuileLarge(audioLabel, "speaker.wave.2", 270, id: .audio) { ouvrirMenu(.audio) }
                                tuileLarge("Format : \(model.aspect.title)", "rectangle.on.rectangle", 270, id: .format) {
                                    model.cycleAspect()
                                }
                                tuileLarge("Passer l'intro", "forward.end", 270, id: .intro) { passerIntro() }
                            }
                        }
                    case .audio:
                        VStack(spacing: 12) {
                            ForEach(Array(model.audioTracks.enumerated()), id: \.element.id) { index, track in
                                lignePiste(track.label + (track.language.isEmpty ? "" : " · \(track.language)"),
                                           actif: track.id == model.selectedAudioID, id: .piste(index)) {
                                    model.selectAudio(track)
                                    fermerPanneau()
                                    model.bumpOSD()
                                }
                            }
                            lignePiste("Fermer", actif: false, id: .fermer) { fermerPanneau() }
                        }
                        .frame(width: 720, alignment: .leading)
                    case .subtitles:
                        VStack(spacing: 10) {
                            if subChargement {
                                HStack(spacing: 8) {
                                    ProgressView().scaleEffect(0.8)
                                    Text("Chargement des sous-titres…")
                                        .font(.system(size: 18))
                                        .foregroundStyle(.white.opacity(0.7))
                                }
                            }
                            // 2.84 : piste externe téléchargée (OpenSubtitles / .srt).
                            if extActif {
                                lignePiste("Externe : \(externalNom.isEmpty ? "sous-titres" : externalNom)",
                                           actif: true, id: .piste(-2)) {
                                    extActif = true
                                    fermerPanneau()
                                    model.bumpOSD()
                                }
                            }
                            // Toujours proposer « Desactives » en tete, meme quand
                            // le fichier n'annonce aucune piste.
                            lignePiste("Désactivés", actif: !extActif && model.selectedSubtitleID == "off", id: .piste(-1)) {
                                extActif = false
                                model.selectSubtitle(TrackChoice(id: "off", label: "Désactivés", language: ""))
                                fermerPanneau()
                                model.bumpOSD()
                            }
                            ForEach(Array(model.subtitleTracks.enumerated()), id: \.element.id) { index, track in
                                lignePiste(track.label + (track.language.isEmpty ? "" : " · \(track.language)"),
                                           actif: !extActif && track.id == model.selectedSubtitleID, id: .piste(index)) {
                                    extActif = false
                                    model.selectSubtitle(track)
                                    fermerPanneau()
                                    model.bumpOSD()
                                }
                            }
                            ligneOption("Télécharger (OpenSubtitles)", "arrow.down.circle", id: .stOpen) {
                                fermerPanneau()
                                subSearch = true
                            }
                            ligneOption("Charger un fichier .srt / .vtt", "link", id: .stURL) {
                                fermerPanneau()
                                subURL = true
                            }
                            ligneOption("Taille : \(Int(settings.subtitleFontSize)) pt", "textformat.size", id: .stTaille) {
                                cycleSubtitleFontSize()
                            }
                            ligneOption("Décalage : \(formaterDecalage(settings.subtitleDelay))", "clock.arrow.circlepath", id: .stDecalage) {
                                cycleSubtitleDelay()
                            }
                            lignePiste("Fermer", actif: false, id: .fermer) { fermerPanneau() }
                        }
                        .frame(width: 720, alignment: .leading)
                    case .browse:
                        EmptyView()
                    }
                }
                .padding(panel == .controls || panel == .info ? 38 : 46)
                .frame(width: panel == .controls || panel == .info ? 1500 : 820, alignment: .leading)
                // Fond opaque plutôt que du flou « material » : le flou en
                // direct sur du 1080p coûtait cher au GPU et ralentissait
                // l'ouverture comme les déplacements.
                .background(Color.black.opacity(0.84), in: RoundedRectangle(cornerRadius: 26))
                .overlay(
                    RoundedRectangle(cornerRadius: 26)
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
                )
                .padding(.bottom, 46)
            }
        }
    }

    /// Options du direct : lecture, favori, sélecteur de chaînes, recharger,
    /// fermer + sous-titres, audio, format d'image.
    private var optionsDirect: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                tuile(model.isPlaying ? "Pause" : "Reprendre",
                      model.isPlaying ? "pause.fill" : "play.fill", id: .timeshift) {
                    model.toggleLivePlayPause()
                }
                tuile("Direct", "forward.end.fill", id: .direct) {
                    model.retourAuDirect()
                    fermerPanneau()
                    model.bumpOSD()
                }
                tuile(library.isFavorite(item.id) ? "Favori ✓" : "Favori", "star", id: .favori) {
                    toggleFavorite()
                }
                tuile("Chaînes", "list.bullet", id: .chaines) { ouvrirMenu(.browse) }
                tuile(miniPlayer ? "Plein écran" : "Mini-lecteur",
                      miniPlayer ? "arrow.up.left.and.arrow.down.right" : "pip", id: .mini) {
                    basculerMiniPlayer()
                }
                tuile("Recharger", "arrow.clockwise", id: .recharger) { model.reload() }
                tuile("Fermer", "xmark", id: .fermer) { fermerPanneau() }
            }
            HStack(spacing: 16) {
                tuileLarge(sousTitreLabel, "captions.bubble", 270, id: .st) { ouvrirMenu(.subtitles) }
                tuileLarge(audioLabel, "speaker.wave.2", 270, id: .audio) { ouvrirMenu(.audio) }
                tuileLarge("Format : \(model.aspect.title)", "rectangle.on.rectangle", 270, id: .format) {
                    model.cycleAspect()
                }
                tuileLarge("Mini-guide", "calendar.badge.clock", 270, id: .miniguide) { ouvrirMiniGuide() }
                tuileLarge("Recherche", "magnifyingglass", 270, id: .recherche) { ouvrirRechercheRapide() }
            }
        }
    }

    /// « ST : desactives » / « ST : FR » / « ST : externe » : l'etat est lisible sans ouvrir.
    private var sousTitreLabel: String {
        if extActif { return "ST : externe" }
        guard model.selectedSubtitleID != "off" else { return "ST : desactives" }
        if let choix = model.subtitleTracks.first(where: { $0.id == model.selectedSubtitleID }) {
            return "ST : \(choix.language.isEmpty ? choix.label : choix.language)"
        }
        return "ST : actifs"
    }

    private var audioLabel: String {
        if let choix = model.audioTracks.first(where: { $0.id == model.selectedAudioID }) {
            return "Audio : \(choix.language.isEmpty ? choix.label : choix.language)"
        }
        return "Audio"
    }

    private func toggleFavorite() {
        library.toggleFavorite(item)
        favoritePulse = true
        model.bumpOSD()
        Task {
            try? await Task.sleep(nanoseconds: 400_000_000)
            favoritePulse = false
        }
    }

    private func title(for panel: Panel) -> String {
        switch panel {
        case .info: return "Informations"
        case .controls: return "Options de lecture"
        case .browse: return "Chaînes"
        case .audio: return "Piste audio"
        case .subtitles: return "Sous-titres"
        }
    }

    /// Identifiants de focus du menu : un par bouton.
    enum MenuID: Hashable {
        case lecture, moins, plus, favori, chaines, recharger, fermer, st, audio, format, piste(Int)
        case timeshift, direct, mini, miniguide, recherche, intro
        case stOpen, stURL, stTaille, stDecalage
    }

    /// Ordre des boutons du panneau courant (navigation lineaire).
    private func idsMenu() -> [MenuID] {
        switch panel {
        case .info:
            return [.timeshift, .direct, .favori, .chaines, .mini, .recharger, .fermer,
                    .st, .audio, .format, .miniguide, .recherche]
        case .controls:
            var ids: [MenuID] = [.lecture]
            if !model.isLive { ids += [.moins, .plus] }
            ids += [.favori, .mini, .recharger, .fermer, .st, .audio, .format, .intro]
            return ids
        case .audio:
            return model.audioTracks.indices.map { MenuID.piste($0) } + [.fermer]
        case .subtitles:
            var ids: [MenuID] = []
            if extActif { ids.append(.piste(-2)) }
            ids.append(.piste(-1))
            ids += model.subtitleTracks.indices.map { MenuID.piste($0) }
            ids += [.stOpen, .stURL, .stTaille, .stDecalage, .fermer]
            return ids
        case .browse, .none:
            return []
        }
    }

    private func deplacerFocus(_ direction: MoveCommandDirection) {
        // Le sélecteur deux colonnes du direct gère ses propres flèches.
        if panel == .browse { return }
        let ids = idsMenu()
        guard !ids.isEmpty else { return }
        let courant = focusMenu.flatMap { ids.firstIndex(of: $0) } ?? 0
        var suivant = courant
        switch direction {
        case .left, .up: suivant = max(0, courant - 1)
        case .right, .down: suivant = min(ids.count - 1, courant + 1)
        default: break
        }
        focusMenu = ids[suivant]
        let nom: String
        switch direction {
        case .up: nom = "haut"
        case .down: nom = "bas"
        case .left: nom = "gauche"
        default: nom = "droite"
        }
        Diagnostics.shared.menu("focus \(suivant + 1)/\(ids.count) · touche \(nom) · audio \(model.audioTracks.count) · sous-titres \(model.subtitleTracks.count)")
        relancerFermetureAuto()
    }

    /// 4a/4c : ouvre le menu, donne le focus au premier bouton et arme la
    /// fermeture automatique de 8 s.
    private func ouvrirMenu(_ p: Panel) {
        if p == .browse {
            preparerSelection()
            // Le sélecteur deux colonnes prend le focus à lui seul.
            focusMenu = nil
        }
        panel = p
        Diagnostics.shared.menu("ouvert \(p.rawValue) · audio \(model.audioTracks.count) · sous-titres \(model.subtitleTracks.count)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            guard panel == p else { return }
            switch p {
            case .controls:
                focusMenu = .lecture
            case .info:
                focusMenu = .timeshift
            case .audio:
                focusMenu = .piste(0)
            case .subtitles:
                focusMenu = extActif ? .piste(-2) : .piste(-1)
            case .browse:
                break
            }
            relancerFermetureAuto()
        }
        relancerFermetureAuto()
    }

    /// Ferme le panneau courant et rend le focus a l'image. Sans cela, un
    /// focus restait accroche a un bouton disparu et les fleches ne faisaient
    /// plus rien (c'etait le cas du petit menu des films / series).
    private func fermerPanneau() {
        menuTask?.cancel()
        menuTask = nil
        focusMenu = nil
        panel = nil
    }

    /// Fermeture automatique apres 8 s sans action. La minuterie etait
    /// tombee a 0,3 s : le petit menu des films / series disparaissait des
    /// qu'il s'ouvrait, impossible d'atteindre audio ou sous-titres.
    private func relancerFermetureAuto() {
        menuTask?.cancel()
        guard panel != nil else { return }
        menuTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            guard !Task.isCancelled, self.panel != nil else { return }
            self.fermerPanneau()
        }
    }

    // MARK: Sélecteur deux colonnes du direct (catégories / chaînes)

    /// Prépare les données du sélecteur à l'ouverture : les chaînes du direct
    /// sont rangées une seule fois par catégorie, ce qui rend ensuite le
    /// changement de catégorie instantané dans DirectBrowserView.
    private func preparerSelection() {
        let base = app.filtered(kind: .live,
                                sort: settings.settings.sortMode,
                                radio: settings.settings.tvRadio)
            .filter { !library.isHidden($0.category) && !library.isItemHidden($0.id) }
        let favorisListe = base.filter { library.isFavorite($0.id) }
        var groupes: [String: [MediaItem]] = [:]
        groupes["__ALL__"] = base
        groupes["__FAV__"] = favorisListe
        for chaine in base {
            groupes[chaine.category, default: []].append(chaine)
        }
        browseGroupes = groupes
        browseFavoris = Set(favorisListe.map(\.id))
        browseCategories = computeBrowseCategories()
    }

    private func computeBrowseCategories() -> [BrowseCategorie] {
        var liste: [BrowseCategorie] = [
            BrowseCategorie(id: "__ALL__", label: "Toutes les chaînes", count: browseGroupes["__ALL__"]?.count),
            BrowseCategorie(id: "__FAV__", label: "Favoris", count: browseGroupes["__FAV__"]?.count)
        ]
        let categories = library.ordered(app.categories(kind: .live,
                                                        hidden: library.data.hiddenCategories,
                                                        sort: settings.settings.sortMode,
                                                        radio: settings.settings.tvRadio))
        for categorie in categories {
            liste.append(BrowseCategorie(id: categorie.name,
                                         label: library.title(for: categorie.name),
                                         count: browseGroupes[categorie.name]?.count ?? categorie.count))
        }
        return liste
    }

    private func panelButton(_ label: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.system(size: 22))
                Text(label).font(.system(size: 24, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 12).padding(.horizontal, 18)
        }
        .buttonStyle(.card)
    }

    /// Tuile carree de la rangee 1 : largeur fixe, texte jamais coupe.
    private func tuile(_ label: String, _ symbol: String, id: MenuID, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 28, weight: .semibold))
                Text(label).font(.system(size: 21, weight: .semibold)).lineLimit(1)
            }
            .frame(width: 184, height: 108)
        }
        .buttonStyle(.card)
        .focused($focusMenu, equals: id)
    }

    /// Tuile large de la rangee 2 : « Sous-titres : desactives », « Audio : FR ».
    private func tuileLarge(_ label: String, _ symbol: String, _ width: CGFloat, id: MenuID,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 24, weight: .semibold))
                Text(label).font(.system(size: 21, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .frame(width: width, height: 84)
        }
        .buttonStyle(.card)
        .focused($focusMenu, equals: id)
    }

    /// Ligne d'option compacte (téléchargement, taille, décalage).
    private func ligneOption(_ label: String, _ symbol: String, id: MenuID, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Palette.focusCyan)
                Text(label).font(.system(size: 21, weight: .medium)).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.4))
            }
            .padding(.horizontal, 20)
            .frame(height: 56)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.card)
        .focused($focusMenu, equals: id)
    }

    /// Ligne de choix (piste audio / sous-titre) avec la coche a droite.
    private func lignePiste(_ label: String, actif: Bool, id: MenuID, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Text(label).font(.system(size: 23, weight: .medium)).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: actif ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22))
            }
            .padding(.horizontal, 20)
            .frame(height: 68)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.card)
        .focused($focusMenu, equals: id)
    }

    private func errorOverlay(_ message: String) -> some View {
        VStack(spacing: 18) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 54)).foregroundStyle(.orange)
            Text(model.title.isEmpty ? "Lecture impossible" : model.title)
                .font(.system(size: 32, weight: .bold))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 900)
            if model.isBuffering, model.isLive {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Nouvelle tentative…")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
            Text(message)
                .font(.system(size: 20))
                .foregroundStyle(.white.opacity(0.75))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 820)
            HStack(spacing: 20) {
                Button("Réessayer") { model.reload() }.buttonStyle(.card)
                Button("Retour") { onClose() }.buttonStyle(.card)
            }
        }
        .padding(46)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26))
    }

    // MARK: Divers

    private func timeString(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// 2.50i : plus aucune question a l'ouverture. Le film repart directement
    /// au point enregistre, 5 s avant, avec un simple bandeau « Reprise a … ».
    private func preparerReprise() {
        // 5d : reprise seulement au-dela de 30 s et avant 95 % de la duree.
        guard item.kind != .live, resumeAt > 30 else {
            repriseCible = 0
            startPlayback()
            return
        }
        repriseCible = max(0, resumeAt - 5)
        startPlayback()
        // 5d : bandeau 5 s avec le choix « Depuis le debut ».
        bandeauReprise = repriseCible
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            bandeauReprise = nil
        }
        verifierReprise(essai: 1)
    }

    private func validerReprise(reprendre: Bool) {
        repriseTache?.cancel()
        repriseDialog = false
        if !reprendre {
            library.clearProgress(for: item.id)
            repriseCible = 0
        }
        startPlayback()
        verifierReprise(essai: 1)
    }

    /// F6 : trois secondes plus tard, la position relue doit correspondre.
    /// Un seul nouvel essai, puis on le dit a l'ecran.
    private func verifierReprise(essai: Int) {
        let cible = repriseCible
        guard item.kind != .live, cible > 5 else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            let obtenue = model.position
            if abs(obtenue - cible) < 10 {
                Diagnostics.shared.resume("cle \(item.id) · demandee \(Int(cible)) s · obtenue \(Int(obtenue)) s · seek oui")
                return
            }
            if essai == 1 {
                model.seek(to: cible)
                verifierReprise(essai: 2)
            } else {
                Diagnostics.shared.resume("cle \(item.id) · demandee \(Int(cible)) s · obtenue \(Int(obtenue)) s · seek non")
                model.notice = "Reprise impossible a \(horodatage(cible)) : lecture depuis le debut."
            }
        }
    }

    private var reprisePanel: some View {
        VStack(spacing: 30) {
            Text("Reprendre la lecture ?").font(.system(size: 38, weight: .bold))
            Text(item.name).font(.system(size: 24)).foregroundColor(.secondary).lineLimit(2)
            HStack(spacing: 40) {
                Button {
                    validerReprise(reprendre: true)
                } label: {
                    Text("Reprendre a \(horodatage(repriseCible))")
                        .font(.system(size: 26, weight: .semibold))
                        .padding(.horizontal, 30).padding(.vertical, 16)
                }
                Button {
                    validerReprise(reprendre: false)
                } label: {
                    Text("Depuis le debut")
                        .font(.system(size: 26, weight: .semibold))
                        .padding(.horizontal, 30).padding(.vertical, 16)
                }
            }
        }
        .padding(56)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26))
    }

    private func horodatage(_ secondes: Double) -> String {
        let t = Int(max(0, secondes))
        let h = t / 3600, m = (t % 3600) / 60, s = t % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }

    private func startPlayback() {
        // Les en-têtes du portail doivent être posés avant la création de
        // l'élément à lire, sinon le lecteur part avec l'agent d'Apple.
        model.requestHeaders = headers.isEmpty ? nil : headers
        model.load(
            title: item.name,
            subtitle: item.currentProgram.isEmpty ? item.category : item.currentProgram,
            urls: urls,
            resumeAt: repriseCible,
            isLive: item.kind == .live,
            autoFailover: settings.settings.autoFailover,
            aspect: model.aspect,
            vlc: useVLC
        )
        startPortalWatchdog()
    }

    /// Entretient la session « watchdog » du portail pendant la lecture du
    /// direct, comme le fait une box MAG (`init=0` toutes les 25 s). Sans cet
    /// entretien, certains CDN coupent le flux au bout d'une trentaine de
    /// secondes. Rien à faire pour les playlists M3U ou Xtream.
    private func startPortalWatchdog() {
        watchdogTask?.cancel()
        guard item.kind == .live,
              let source = SettingsStoreRef.source(for: item.sourceID),
              source.kind == .stalker else { return }
        watchdogTask = Task {
            let service = StalkerService(source: source)
            while !Task.isCancelled {
                await service.watchdog(init: false)
                try? await Task.sleep(nanoseconds: 25_000_000_000)
            }
        }
    }

    /// EPG du direct : chargé à l'ouverture puis rafraîchi toutes les 90 s.
    /// EPG du direct : une seule requete, 10 s apres l'ouverture du flux,
    /// sans handshake (il remplacerait le jeton du lecteur) et sans boucle
    /// ni tache stockee : rien a annuler, donc rien qui puisse faire tomber
    /// l'application au changement de chaine.
    private func chargerEPG() async {
        await Diagnostics.shared.epg("demarrage · type \(item.kind.rawValue) · id \(item.id)")
        guard item.kind == .live else {
            await Diagnostics.shared.epg("ignore : contenu \(item.kind.rawValue), pas de guide")
            return
        }
        epgCurrent = item.currentProgram
        epgNext = item.nextProgram
        epgStart = item.epgStart
        epgEnd = item.epgEnd
        guard !Task.isCancelled else { return }
        guard let source = SettingsStoreRef.source(for: item.sourceID) else {
            await Diagnostics.shared.epg("source \(item.sourceID) introuvable")
            return
        }
        if source.kind == .stalker {
            let channelID = item.id.hasPrefix("stk-") ? String(item.id.dropFirst(4)) : item.id
            // 2.51 : une seule requete pour TOUTES les chaines (get_epg_info),
            // puis lecture locale : le guide existe aussi sur les chaines
            // ou get_short_epg repond vide.
            let info = await EpgStore.maintenant(source: source, canal: channelID)
            guard !Task.isCancelled else { return }
            // Garde les valeurs courantes des que la requete repond, meme si
            // « courant » est vide : on ne garde pas d'anciennes valeurs.
            if !info.courant.isEmpty { epgCurrent = info.courant }
            if !info.suivant.isEmpty { epgNext = info.suivant }
            if info.debut != nil { epgStart = info.debut }
            if info.fin != nil { epgEnd = info.fin }
        } else if source.kind == .xtream, item.xtreamID > 0 {
            let info = await XtreamService(source: source).epg(streamID: item.xtreamID)
            guard !Task.isCancelled else { return }
            if !info.current.isEmpty { epgCurrent = info.current }
            if !info.next.isEmpty { epgNext = info.next }
            if info.start != nil { epgStart = info.start }
            if info.end != nil { epgEnd = info.end }
        }
    }
    private func saveProgress() {
        // F2 : on n'écrit pas dans les 5 premières secondes.
        guard item.kind != .live, model.position > 5 else { return }
        // libVLC ne donne pas toujours la durée d'un TS : on enregistre
        // quand même la position, sinon un film n'est jamais repris.
        library.saveProgress(model.position, for: item.id, duration: max(0, model.duration))
        let duree = model.duration > 0 ? String(format: "%.0f s", model.duration) : "—"
        Diagnostics.shared.resume("cle \(item.id) · pos \(Int(model.position)) s · duree \(duree) · demandee \(Int(resumeAt)) s · obtenue \(Int(model.position)) s · seek \(model.duration > 0 && abs(model.position - resumeAt) < 10 ? "oui" : "non")")
    }

    private func startSleepTimerIfNeeded() {
        let minutes = settings.settings.sleepTimer.rawValue
        guard minutes > 0 else { return }
        sleepTask?.cancel()
        sleepTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(minutes) * 60 * 1_000_000_000)
            if !Task.isCancelled {
                await MainActor.run {
                    model.pause()
                    onClose()
                }
            }
        }
    }
}
