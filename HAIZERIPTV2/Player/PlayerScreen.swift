import AVFoundation
import Combine
import SwiftUI

import UIKit

#if canImport(TVVLCKit)
import TVVLCKit
#endif

/// Moteur de lecture de secours : libVLC (framework TVVLCKit).
///
/// AVFoundation, le lecteur d'Apple, ne décode **que** MP4/MOV, HLS et
/// MPEG-TS. Il ignore complètement Matroska (.mkv), AVI, DIVX, WMV, FLV — ce
/// n'est pas une limite du matériel mais du lecteur : ses décodeurs sont
/// figés, et aucune version de tvOS ne les élargit.
///
/// libVLC, lui, embarque ses propres décodeurs et ses propres démultiplexeurs
/// dans l'application. C'est exactement ce que font les autres lecteurs tvOS
/// qui ouvrent les mêmes films du même abonnement. On s'en sert donc pour
/// tout ce qu'AVPlayer refuse : le fichier est lu par l'application
/// elle-même, sans rien reconvertir et sans serveur intermédiaire.
///
/// Le framework est ajouté par CocoaPods (pod TVVLCKit). Si un jour il manque,
/// le code ci-dessous reste compilable : l'application fonctionne alors en
/// AVPlayer seul et l'écran de lecture affiche une raison claire au lieu de
/// rester noir.
#if canImport(TVVLCKit)
final class VLCEngine: NSObject, ObservableObject, VLCMediaPlayerDelegate {

    /// Tampon réseau du direct, en millisecondes. Une seule valeur, affichée
    /// par le bandeau de diagnostic : on peut donc la comparer au compteur de
    /// mises en tampon d'une session à l'autre.
    /// C2 : aucun tampon ne compte avant la premiere image.
    static var premierJeu = false

    static private(set) var liveCaching = 500
    private static var tampons: [Date] = []
    /// D6 : raison du dernier changement de palier.
    static private(set) var raison = "depart 500 ms"

    /// 2.50 : nombre de blocages reels du direct (position figee alors que
    /// VLC se croit en lecture). Le modele s'en sert pour relancer.
    @Published private(set) var stalls = 0

    /// 2.50l : pistes audio et sous-titres du fichier lu par libVLC.
    /// AVPlayer les exposait deja ; pour un MKV c'est VLC qui les connait,
    /// et sans cela le menu Audio / Sous-titres restait vide sur les films.
    struct Piste: Identifiable, Hashable {
        let id: Int32
        let nom: String
    }

    @Published private(set) var pistesAudio: [Piste] = []
    @Published private(set) var pistesSousTitres: [Piste] = []
    @Published private(set) var audioActif: Int32 = 0
    @Published private(set) var sousTitreActif: Int32 = -1

    func rafraichirPistes() {
        let nomsA = (player.audioTrackNames as? [Any])?.compactMap { $0 as? String } ?? []
        let idxA = (player.audioTrackIndexes as? [Any])?.compactMap { ($0 as? NSNumber)?.int32Value } ?? []
        var listeA: [Piste] = []
        for (i, nom) in nomsA.enumerated() where i < idxA.count {
            listeA.append(Piste(id: idxA[i], nom: nom))
        }
        if !listeA.isEmpty { pistesAudio = listeA }

        let nomsS = (player.videoSubTitlesNames as? [Any])?.compactMap { $0 as? String } ?? []
        let idxS = (player.videoSubTitlesIndexes as? [Any])?.compactMap { ($0 as? NSNumber)?.int32Value } ?? []
        var listeS: [Piste] = []
        for (i, nom) in nomsS.enumerated() where i < idxS.count {
            listeS.append(Piste(id: idxS[i], nom: nom))
        }
        if !listeS.isEmpty { pistesSousTitres = listeS }

        audioActif = player.currentAudioTrackIndex
        sousTitreActif = player.currentVideoSubTitleIndex
    }

    func choisirAudio(_ index: Int32) {
        player.currentAudioTrackIndex = index
        rafraichirPistes()
    }

    func choisirSousTitre(_ index: Int32) {
        player.currentVideoSubTitleIndex = index
        rafraichirPistes()
    }
    private var dernierTick: (pos: Double, at: Date) = (0, Date())
    private var direct = false
    /// Reprise de lecture : un MKV en HTTP refuse souvent le premier saut,
    /// on retente deux fois avant d'abandonner.
    private var seekReprises = 0
    private var seekDepuis = Date()

    /// D2 : plus de 2 mises en tampon en 30 s et le cache réseau monte de
    /// 300 ms, jusqu'à 1 500 ms. Valeur mémorisée par appareil.
    static func noteBuffering() {
        let now = Date()
        tampons = tampons.filter { now.timeIntervalSince($0) < 30 }
        tampons.append(now)
        if tampons.count > 2, premierJeu, liveCaching < 2000 {
            liveCaching = min(2000, liveCaching + 500)
            raison = "montee a \(liveCaching) ms (\(tampons.count) tampons/30 s)"
            UserDefaults.standard.set(liveCaching, forKey: "vlcCacheMs")
        }
    }

    static let shared = VLCEngine()

    let player = VLCMediaPlayer()

    @Published var isPlaying = false
    @Published var isBuffering = false
    @Published var position: Double = 0
    @Published var duration: Double = 0
    /// Première image réellement affichée : distingue « ça charge » de « ça joue ».
    @Published var started = false
    @Published var failure: String? = nil

    private var ticker: Timer?
    private var startAt: Double = 0
    private var currentAddress = ""
    private var currentHeaders: [String: String] = [:]

    override init() {
        super.init()
        player.delegate = self
        // C1 : le palier repart TOUJOURS de 700 ms au lancement.
        Self.liveCaching = 700
        Self.raison = "depart 700 ms (plafond 2000)"
    }

    // MARK: Ouverture

    func open(url: String, headers: [String: String], startAt: Double, live: Bool = false) {
        // libVLC lit http(s), udp, rtsp et rtmp : le nettoyage suffit, il ne
        // faut surtout pas restreindre aux schémas d'AVPlayer.
        let propre = StreamAddress.normalize(url) ?? url
        guard let address = URL(string: propre) else {
            failure = "Adresse de flux invalide."
            return
        }
        currentAddress = propre
        currentHeaders = headers
        direct = live
        dernierTick = (0, Date())
        pistesAudio = []
        pistesSousTitres = []
        sousTitreActif = -1
        seekReprises = 0
        seekDepuis = Date()
        self.startAt = max(0, startAt)
        started = false
        failure = nil
        duration = 0
        position = self.startAt
        isBuffering = true

        let media = VLCMedia(url: address)
        // Même identité que la sonde et qu'AVPlayer : beaucoup de panneaux
        // refusent un client qui ne s'annonce pas comme VLC.
        let agent = headers["User-Agent"] ?? "VLC/3.0.20 LibVLC/3.0.20"
        media.addOption(":http-user-agent=\(agent)")

        // 5e : reprise par l'option de demarrage de VLC (plus fiable qu'un
        // seek apres la premiere image sur un MKV en HTTP).
        if !live, startAt > 3 {
            media.addOption(":start-time=\(Int(startAt))")
        }
        if let referer = headers["Referer"] {
            media.addOption(":http-referrer=\(referer)")
        }
        // Direct : 450 ms de tampon réseau. Mesuré à 700 ms au départ ; la
        // valeur basse de la plage utile (400-500) est retenue, et le compteur
        // « mise(s) en tampon » du bandeau permet de revenir en arrière si le
        // flux se coupe.
        // Un film se met en tampon une fois : inutile de le retenir longtemps
        // pour un direct, indispensable pour un MKV de plusieurs gigaoctets.
        // Sur le direct, 1,5 s de tampon s'ajoutaient à CHAQUE zapping : c'est
        // une des causes du « ça rame quand je change de chaîne ». 700 ms
        // suffisent sur un flux continu, et l'image arrive deux fois plus vite.
        media.addOption(":network-caching=\(live ? Self.liveCaching : 1500)")
        media.addOption(":file-caching=1500")
        // 2.52 : reprise automatique de la connexion quand le direct coupe.
        media.addOption(":http-reconnect")
        media.addOption(":no-sub-autodetect-file")

        player.stop()
        player.media = media
        player.play()
        startTicker()
    }

    func replay() {
        guard !currentAddress.isEmpty else { return }
        open(url: currentAddress, headers: currentHeaders, startAt: position)
    }

    // MARK: Commandes

    func playNow() {
        player.play()
    }

    func pauseNow() {
        player.pause()
    }

    func toggle() {
        if player.isPlaying {
            player.pause()
            isPlaying = false
        } else {
            player.play()
            isPlaying = true
        }
    }

    func seek(to seconds: Double) {
        let target = max(0, seconds)
        player.time = VLCTime(int: Int32(min(target, 86_400) * 1000))
        position = target
    }

    func seek(by seconds: Double) {
        let current = Double(player.time.intValue) / 1000
        seek(to: current + seconds)
    }

    func stop() {
        ticker?.invalidate()
        ticker = nil
        player.stop()
        started = false
        isPlaying = false
        isBuffering = false
        position = 0
        duration = 0
        failure = nil
    }

    /// Libère la surface vidéo quand l'écran de lecture se ferme : sans cela
    /// le dernier plan reste affiché sous l'interface suivante.
    func detachDrawable() {
        player.drawable = nil
    }

    // MARK: Suivi de la position

    private func startTicker() {
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self else { return }
            let ms = Double(self.player.time.intValue)
            if ms.isFinite, ms >= 0 { self.position = ms / 1000 }
            // La durée n'est pas exposée de la même façon selon les versions de
            // libVLC (« length » n'existe pas sur VLCMediaPlayer en 3.7). On la
            // déduit de la position : temps écoulé / fraction du film = total.
            self.estimateDuration(ms: ms, fraction: Double(self.player.position))
            self.isPlaying = self.player.isPlaying
            if self.started, self.isBuffering, self.player.isPlaying {
                self.isBuffering = false
            }
            // Les pistes audio / sous-titres n'existent qu'une fois le fichier
            // ouvert : on relit la liste tant qu'elle est vide.
            if self.started, self.pistesAudio.isEmpty || self.pistesSousTitres.isEmpty {
                self.rafraichirPistes()
            }
            // Reprise : si la position reste loin du point demande, on refait
            // le saut (deux essais espaces de 2 s).
            if !self.direct, self.startAt > 5, self.started,
               self.seekReprises < 2,
               ms / 1000 < self.startAt - 10,
               Date().timeIntervalSince(self.seekDepuis) > 2 {
                self.seekReprises += 1
                self.seekDepuis = Date()
                self.player.time = VLCTime(int: Int32(min(self.startAt, 86_400) * 1000))
            }

            // 2.50 : position figee plus de 6 s alors que VLC joue -> blocage.
            let secondes = ms / 1000
            if self.player.isPlaying, self.started {
                if secondes > self.dernierTick.pos + 0.3 {
                    self.dernierTick = (secondes, Date())
                } else if Date().timeIntervalSince(self.dernierTick.at) > 6 {
                    self.dernierTick = (secondes, Date())
                    self.stalls += 1
                }
            }
        }
    }

    /// Durée totale déduite de la position, sans dépendre d'une propriété que
    /// toutes les versions de TVVLCKit n'exposent pas.
    private func estimateDuration(ms: Double, fraction: Double) {
        guard duration <= 0, ms > 5_000, fraction > 0.02 else { return }
        let total = ms / fraction / 1000
        if total.isFinite, total > 5, total < 86_400 { duration = total }
    }

    // MARK: VLCMediaPlayerDelegate

    func mediaPlayerStateChanged(_ aNotification: Notification) {
        Task { @MainActor in
            switch self.player.state {
            case .playing:
                self.isBuffering = false
                self.isPlaying = true
                if !self.started {
                    self.started = true
                        Self.premierJeu = true
                    // Reprise de lecture : on se place une fois la première
                    // image arrivée, sinon VLC ignore la position demandée.
                    if self.startAt > 3 {
                        self.player.time = VLCTime(int: Int32(self.startAt * 1000))
                    }
                }
            case .paused:
                self.isPlaying = false
            case .opening, .buffering:
                self.isBuffering = true
                Diagnostics.shared.bufferEvent()
            case .ended:
                self.isPlaying = false
                self.isBuffering = false
                // Un direct qui « se termine » ne finit jamais : c'est le
                // serveur qui a coupé. On le traite comme un blocage.
                if self.direct { self.stalls += 1 }
            case .error:
                self.isPlaying = false
                self.isBuffering = false
                self.failure = "libVLC n'a pas pu ouvrir ce fichier."
            case .stopped:
                self.isPlaying = false
                self.isBuffering = false
            default:
                break
            }
        }
    }
}
#else
/// Remplaçant minimal quand le framework libVLC n'est pas dans la compilation :
/// aucune erreur de compilation, et un message explicite à l'écran.
final class VLCEngine: NSObject, ObservableObject {

    // 2.69 : membres attendus par PlayerModel quand libVLC est absent.
    struct Piste: Identifiable, Hashable {
        let id: Int32
        let nom: String
    }

    static private(set) var liveCaching = 700
    static private(set) var raison = "sans libVLC"
    static func noteBuffering() {}

    @Published private(set) var pistesAudio: [Piste] = []
    @Published private(set) var pistesSousTitres: [Piste] = []
    @Published private(set) var audioActif: Int32 = 0
    @Published private(set) var sousTitreActif: Int32 = -1
    @Published private(set) var stalls = 0

    func choisirAudio(_ index: Int32) {}
    func choisirSousTitre(_ index: Int32) {}

    static let shared = VLCEngine()

    @Published var isPlaying = false
    @Published var isBuffering = false
    @Published var position: Double = 0
    @Published var duration: Double = Double.nan
    @Published var started = false
    @Published var failure: String? = nil

    func open(url: String, headers: [String: String], startAt: Double, live: Bool = false) {
        isBuffering = false
        isPlaying = false
        started = false
        failure = "Ce film est en MKV, un format que l'Apple TV ne décode pas et que libVLC n'a pas pu être embarqué dans cette compilation. Signale-le pour qu'une version avec libVLC soit installée."
    }

    func replay() {}
    func playNow() {}
    func pauseNow() {}
    func toggle() {}
    func seek(to seconds: Double) {}
    func seek(by seconds: Double) {}
    func stop() {}
    func detachDrawable() {}
}
#endif

/// Surface vidéo de libVLC : le moteur dessine directement dans cette vue.
struct VLCSurface: UIViewRepresentable {

    /// Moteur à dessiner. `nil` = celui du plein écran. L'aperçu de la liste
    /// du direct possède son propre moteur : sans cela, ouvrir une chaîne en
    /// plein écran changerait la surface sous les pieds de l'aperçu.
    var engine: VLCEngine? = nil

    private var moteur: VLCEngine { engine ?? VLCEngine.shared }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .black
        #if canImport(TVVLCKit)
        moteur.player.drawable = view
        #endif
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        #if canImport(TVVLCKit)
        if (moteur.player.drawable as? UIView) !== uiView {
            moteur.player.drawable = uiView
        }
        #endif
    }
}

// MARK: - PlayerScreen

struct PlayerScreen: View {

    @ObservedObject var model: PlayerModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore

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

    enum Panel: String, Identifiable {
        case controls, audio, subtitles
        var id: String { rawValue }
    }

    var body: some View {
        ZStack {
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

            if model.showOSD, panel == nil, !showKeypad {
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

            if let error = model.errorText {
                errorOverlay(error)
            }


        }
        .animation(.easeInOut(duration: 0.18), value: model.showOSD)
        .animation(.easeInOut(duration: 0.15), value: model.seekHint)
        .animation(.easeInOut(duration: 0.18), value: panel)
        .overlay(alignment: .topTrailing) {
            DebugOverlay(fontSize: 16)
        }
        // 2.50j : quand le menu est ouvert, c'est lui qui recoit le focus de la
        // telecommande. Avant, l'image gardait le focus et aucun bouton
        // n'etait atteignable.
        .focusable(panel == nil && !showKeypad)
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
            startSleepTimerIfNeeded()
        }
        .onChange(of: item.id) { _, _ in
            startPlayback()
        }
        .onReceive(Timer.publish(every: 15, on: .main, in: .common).autoconnect()) { value in
            now = value
        }
        // F2 : toutes les 10 s pendant la lecture, et a la mise en pause.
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
        .onExitCommand {
            if panel != nil { panel = nil } else { onClose() }
        }
        .onPlayPauseCommand {
            model.togglePlayPause()
            model.bumpOSD()
        }
        // 4b : quand le menu est ouvert, les fleches doivent aller au focus
        // des boutons. Un onMoveCommand laisse en place les CONSOMME : c'est
        // pour cela qu'on ne pouvait rien selectionner. Le modificateur
        // n'est donc pose que menu ferme.
        .onMoveCommand { direction in
            handleMove(direction)
        }
        // 2.50i : OK pendant un film ouvre la barre de lecture, Menu la ferme.
        .onTapGesture {
            guard panel == nil, !showKeypad else { return }
            model.showOSD = false
            panel = .controls
        }
        .onLongPressGesture(minimumDuration: 0.7) {
            model.showOSD = false
            panel = .controls
        }
    }

    // MARK: Télécommande

    private func handleMove(_ direction: MoveCommandDirection) {
        // 4c : menu ouvert, on deplace NOUS-MEMES le focus d'un bouton a
        // l'autre. Le moteur de focus de tvOS ne suffisait pas : les fleches
        // restaient sans effet dans le panneau.
        if panel != nil {
            deplacerFocus(direction)
            return
        }
        guard !showKeypad else { return }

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

        // 2.50k : en mode lecture (film/series), les flèches HAUT/BAS doivent
        // contrôler le volume / pistes audio. On vérifie d'abord si on peut
        // accéder au menu audio/sous-titres.
        if model.isPlaying && !model.isLive {
            // Flèches haut/bas : changer de piste audio si disponibles,
            // sinon changer de sous-titre, sinon rien.
            switch direction {
            case .up:
                // Piste audio précédente ou rester sur la même
                if model.audioTracks.count > 1 {
                    let currentIdx = model.audioTracks.firstIndex(where: { $0.id == model.selectedAudioID }) ?? 0
                    let prevIdx = (currentIdx - 1 + model.audioTracks.count) % model.audioTracks.count
                    model.selectAudio(model.audioTracks[prevIdx])
                }
            case .down:
                // Piste audio suivante ou rester sur la même
                if model.audioTracks.count > 1 {
                    let currentIdx = model.audioTracks.firstIndex(where: { $0.id == model.selectedAudioID }) ?? 0
                    let nextIdx = (currentIdx + 1) % model.audioTracks.count
                    model.selectAudio(model.audioTracks[nextIdx])
                }
            // Si pas de piste audio multiple, on tente les sous-titres
            if model.audioTracks.count <= 1 && model.subtitleTracks.count > 1 {
                if direction == .up {
                    let currentIdx = model.subtitleTracks.firstIndex(where: { $0.id != "off" }) ?? -1
                    let prevIdx = (currentIdx - 1 + model.subtitleTracks.count) % model.subtitleTracks.count
                    if prevIdx == -1 { prevIdx = model.subtitleTracks.count - 1 }
                    model.selectSubtitle(model.subtitleTracks[prevIdx])
                } else if direction == .down {
                    let currentIdx = model.subtitleTracks.firstIndex(where: { $0.id != "off" }) ?? -1
                    let nextIdx = (currentIdx + 1) % model.subtitleTracks.count
                    model.selectSubtitle(model.subtitleTracks[nextIdx])
                }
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
            MediaLogo(url: item.logo, name: item.name, size: CGSize(width: 110, height: 74))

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
        // 2.50k : en mode non live, afficher la liste des chaines en transparence
        // lorsqu'on appuie sur HAUT, et garder la barre de controle OK visible.
        if !model.isLive, model.isPlaying {
            // Barre de controle audio/sous-titres qui persiste
            VStack(spacing: 12) {
                HStack(spacing: 24) {
                    HStack(spacing: 6) {
                        Text("◀").font(.system(size: 16, weight: .bold)).foregroundStyle(.white.opacity(0.7))
                        Text("▶").font(.system(size: 16, weight: .bold)).foregroundStyle(.white.opacity(0.7))
                    }
                    Text("± 30 s").font(.system(size: 17, weight: .medium)).foregroundStyle(.white.opacity(0.78))
                    Spacer()
                    HStack(spacing: 6) {
                        Image(systemName: "speaker.wave.2").font(.system(size: 14)).foregroundStyle(.white.opacity(0.7))
                        Text("Audio").font(.system(size: 17, weight: .medium)).foregroundStyle(.white.opacity(0.78))
                    }
                    HStack(spacing: 6) {
                        Image(systemName: "text.bubble").font(.system(size: 14)).foregroundStyle(.white.opacity(0.7))
                        Text("Sous-titres").font(.system(size: 17, weight: .medium)).foregroundStyle(.white.opacity(0.78))
                    }
                }
            }
            .padding(.horizontal, 30)
            .padding(.vertical, 16)
            .background(.black.opacity(0.3), in: RoundedRectangle(cornerRadius: 20))
            .transition(.opacity)
        }
    }

    /// Bandeau des films et séries : position, durée, reprise, raccourcis.
    private var playbackBar: some View {
        VStack(spacing: 12) {
            if model.duration > 0 {
                HStack(spacing: 20) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(timeString(model.position))
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                        Text("—").font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
                    }
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color(hex: 0x7DD3FC).opacity(0.30)).frame(height: 6)
                        Capsule().fill(Palette.amberBright)
                            .frame(width: max(0, min(model.duration > 0 ? model.duration : 1, model.position / max(model.duration, 1)) * 280),
                                   height: 6)
                    }
                    .frame(width: 280, height: 6)
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("-" + timeString(max(0, model.duration - model.position)))
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                        Text("—").font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
                    }
                }
                .padding(.bottom, 4)
            }
            HStack(spacing: 24) {
                HStack(spacing: 6) {
                    Text("◀").font(.system(size: 16, weight: .bold)).foregroundStyle(.white.opacity(0.7))
                    Text("▶").font(.system(size: 16, weight: .bold)).foregroundStyle(.white.opacity(0.7))
                }
                Text("± 30 s").font(.system(size: 17, weight: .medium)).foregroundStyle(.white.opacity(0.78))
                Spacer()
                HStack(spacing: 6) {
                    Image(systemName: "speaker.wave.2").font(.system(size: 14)).foregroundStyle(.white.opacity(0.7))
                    Text("Audio").font(.system(size: 17, weight: .medium)).foregroundStyle(.white.opacity(0.78))
                }
                HStack(spacing: 6) {
                    Image(systemName: "text.bubble").font(.system(size: 14)).foregroundStyle(.white.opacity(0.7))
                    Text("Sous-titres").font(.system(size: 17, weight: .medium)).foregroundStyle(.white.opacity(0.78))
                }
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
        HStack(spacing: 12) {
            ProgressView()
                .scaleEffect(0.9)
            Text("Bascule…")
                .font(.system(size: 20, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 22).padding(.vertical, 12)
            .background(.black.opacity(0.55), in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.18), lineWidth: 1))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .padding(38)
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
        // Menu en bas de l'ecran, comme sur les autres applications IPTV.
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.55).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 22) {
                Text(title(for: panel))
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(.white)

                switch panel {
                case .controls:
                    // 2.50j : deux rangees, boutons larges et lisibles.
                    // Rangee 1 : lecture. Rangee 2 : son, sous-titres, image.
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(spacing: 16) {
                            tuile(model.isPlaying ? "Pause" : "Lecture",
                                  model.isPlaying ? "pause.fill" : "play.fill", id: .lecture) {
                                model.togglePlayPause()
                            }
                            if !model.isLive {
                                tuile("− 30 s", "gobackward.30", id: .moins) { model.seek(by: -30) }
                                tuile("+ 30 s", "goforward.30", id: .plus) { model.seek(by: 30) }
                            }
                            tuile(library.isFavorite(item.id) ? "Favori ✓" : "Favori", "star", id: .favori) {
                                toggleFavorite()
                            }
                            tuile("Recharger", "arrow.clockwise", id: .recharger) { model.reload() }
                            tuile("Fermer", "xmark", id: .fermer) { self.panel = nil }
                        }
                        HStack(spacing: 16) {
                            tuileLarge(sousTitreLabel, "captions.bubble", 380, id: .st) { basculerSousTitres() }
                            tuileLarge(audioLabel, "speaker.wave.2", 380, id: .audio) { ouvrirMenu(.audio) }
                            tuileLarge("Format : \(model.aspect.title)", "rectangle.on.rectangle", 380, id: .format) {
                                model.cycleAspect()
                            }
                        }
                    }
                case .audio:
                    VStack(spacing: 12) {
                        ForEach(Array(model.audioTracks.enumerated()), id: \.element.id) { index, track in
                            lignePiste(track.label + (track.language.isEmpty ? "" : " · \(track.language)"),
                                       actif: track.id == model.selectedAudioID, id: .piste(index)) {
                                model.selectAudio(track)
                                self.panel = nil
                                model.bumpOSD()
                            }
                        }
                        lignePiste("Fermer", actif: false, id: .fermer) { self.panel = nil }
                    }
                    .frame(width: 720, alignment: .leading)
                case .subtitles:
                    VStack(spacing: 12) {
                        // Toujours proposer « Desactives » en tete, meme quand
                        // le fichier n'annonce aucune piste.
                        lignePiste("Desactives", actif: model.selectedSubtitleID == "off", id: .piste(-1)) {
                            model.selectSubtitle(TrackChoice(id: "off", label: "Desactives", language: ""))
                            self.panel = nil
                            model.bumpOSD()
                        }
                        ForEach(Array(model.subtitleTracks.enumerated()), id: \.element.id) { index, track in
                            lignePiste(track.label + (track.language.isEmpty ? "" : " · \(track.language)"),
                                       actif: track.id == model.selectedSubtitleID, id: .piste(index)) {
                                model.selectSubtitle(track)
                                self.panel = nil
                                model.bumpOSD()
                            }
                        }
                        lignePiste("Fermer", actif: false, id: .fermer) { self.panel = nil }
                    }
                    .frame(width: 720, alignment: .leading)
                }
            }
            .padding(panel == .controls ? 38 : 46)
            .frame(width: panel == .controls ? 1500 : 820, alignment: .leading)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26))
            .padding(.bottom, 46)
        }
    }

    /// « ST : desactives » / « ST : FR » : l'etat est lisible sans ouvrir.
    private var sousTitreLabel: String {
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

    private func basculerSousTitres() {
        if model.selectedSubtitleID != "off" {
            model.selectSubtitle(TrackChoice(id: "off", label: "Desactives", language: ""))
            model.bumpOSD()
            return
        }
        if let piste = model.subtitleTracks.first(where: { $0.id != "off" }) {
            model.selectSubtitle(piste)
            model.bumpOSD()
        } else {
            self.panel = .subtitles
        }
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
        case .controls: return "Options de lecture"
        case .audio: return "Piste audio"
        case .subtitles: return "Sous-titres"
        }
    }

    /// Identifiants de focus du menu : un par bouton.
    enum MenuID: Hashable {
        case lecture, moins, plus, favori, recharger, fermer, st, audio, format, piste(Int)
    }

    /// Ordre des boutons du menu courant (navigation lineaire).
    private func idsMenu() -> [MenuID] {
        switch panel {
        case .controls:
            var ids: [MenuID] = [.lecture]
            if !model.isLive { ids += [.moins, .plus] }
            ids += [.favori, .recharger, .fermer, .st, .audio, .format]
            return ids
        case .audio:
            return model.audioTracks.indices.map { MenuID.piste($0) } + [.fermer]
        case .subtitles:
            return [.piste(-1)] + model.subtitleTracks.indices.map { MenuID.piste($0) } + [.fermer]
        case .none:
            return []
        }
    }

    private func deplacerFocus(_ direction: MoveCommandDirection) {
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

    private func ouvrirMenu(_ p: Panel) {
        panel = p
        Diagnostics.shared.menu("ouvert · audio \(model.audioTracks.count) · sous-titres \(model.subtitleTracks.count)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            focusMenu = p == .controls ? .lecture : .piste(p == .subtitles ? -1 : 0)
        }
        relancerFermetureAuto()
    }

    private func relancerFermetureAuto() {
        menuTask?.cancel()
        menuTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            self.panel = nil
        }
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
                Image(systemName: symbol).font(.system(size: 30, weight: .semibold))
                Text(label).font(.system(size: 22, weight: .semibold)).lineLimit(1)
            }
            .frame(width: 210, height: 108)
        }
        .buttonStyle(.card)
        .focused($focusMenu, equals: id)
    }

    /// Tuile large de la rangee 2 : « Sous-titres : desactives », « Audio : FR ».
    private func tuileLarge(_ label: String, _ symbol: String, _ width: CGFloat, id: MenuID,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.system(size: 26, weight: .semibold))
                Text(label).font(.system(size: 23, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18)
            .frame(width: width, height: 84)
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
        // 2.52 : affichage instantané de l'EPG au changement de chaîne.
        // On fixe d'abord les valeurs du portail, puis on les affine lecture.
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
            // Met à jour TOUJOURS les valeurs depuis le portail,
            // même si courant est vide : cela force la mise à jour immediate.
            if !info.courant.isEmpty {
                epgCurrent = info.courant
            }
            if !info.suivant.isEmpty {
                epgNext = info.suivant
            }
            if info.debut != nil {
                epgStart = info.debut
            }
            if info.fin != nil {
                epgEnd = info.fin
            }
            // Force le rafraîchissement UI immediat
            Diagnostics.shared.epg("EPG mis a jour · courant=\(epgCurrent.isEmpty ? "vide" : epgCurrent) · suivant=\(epgNext.isEmpty ? "vide" : epgNext)")
        } else if source.kind == .xtream, item.xtreamID > 0 {
            let info = await XtreamService(source: source).epg(streamID: item.xtreamID)
            guard !Task.isCancelled else { return }
            if !info.current.isEmpty {
                epgCurrent = info.current
            }
            if !info.next.isEmpty {
                epgNext = info.next
            }
            if info.start != nil {
                epgStart = info.start
            }
            if info.end != nil {
                epgEnd = info.end
            }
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