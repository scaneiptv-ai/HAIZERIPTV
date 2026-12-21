import AVFoundation
import AVKit
import Combine
import Foundation
import SwiftUI

struct TrackChoice: Identifiable, Hashable {
    let id: String
    let label: String
    let language: String
}

/// Deux lecteurs alternés.
///
/// Pendant un zapping, la chaîne suivante démarre sur le lecteur qui n'est PAS
/// affiché : l'image et le son de l'ancienne chaîne restent à l'écran jusqu'à ce
/// que la nouvelle soit réellement prête. On bascule alors d'un seul coup.
/// Résultat : plus aucun écran noir entre deux chaînes live.
@MainActor
final class PlayerModel: ObservableObject {

    let primary = AVPlayer()
    let secondary = AVPlayer()

    /// 0 = `primary` affiché, 1 = `secondary` affiché.
    @Published private(set) var activeSlot: Int = 0

    var activePlayer: AVPlayer { activeSlot == 0 ? primary : secondary }
    /// Alias historique.
    var player: AVPlayer { activePlayer }

    @Published var title: String = ""
    @Published var subtitle: String = ""
    @Published var isPlaying: Bool = false
    @Published var isBuffering: Bool = false
    /// Vrai pendant une bascule : l'ancienne chaîne reste à l'écran.
    @Published var isSwitching: Bool = false
    @Published var errorText: String? = nil
    @Published var notice: String? = nil
    @Published var aspect: VideoAspectMode = .fit
    @Published var showOSD: Bool = true
    @Published var position: Double = 0
    @Published var duration: Double = 0
    @Published var bufferAhead: Double = 0
    /// D1 : remplissage du tampon en pourcentage (0-100). -1 = le lecteur
    /// ne publie pas cette valeur (libVLC ne l'expose pas).
    @Published var bufferPct: Int = -1
    @Published var audioTracks: [TrackChoice] = []
    @Published var subtitleTracks: [TrackChoice] = []
    @Published var selectedAudioID: String = "auto"
    @Published var selectedSubtitleID: String = "off"
    @Published var isLive: Bool = true
    @Published var candidateCount: Int = 1
    @Published var activeIndex: Int = 0
    @Published var lastEvent: String = "Lecture"
    /// Bandeau « -30 s » / « +30 s » affiché brièvement après un saut.
    @Published var seekHint: String? = nil
    /// Position de reprise réellement appliquée (affichée dans l'OSD).
    @Published var resumePoint: Double = 0
    /// 2.84 : force du signal (0 à 4 barres) déduite de l'avance du tampon
    /// et de la capacité du lecteur à tenir la cadence.
    @Published var signalBars: Int = 4
    /// 2.84 : retard accumulé sur le direct (time-shift), en secondes.
    @Published var liveDelay: Double = 0
    /// 2.84 : le flux direct expose une fenêtre de navigation (> 2 s).
    @Published var liveSeekable: Bool = false
    /// Vrai quand le contenu est confié à libVLC au lieu d'AVPlayer :
    /// conteneurs Matroska (.mkv), AVI, DIVX, WMV… qu'Apple ne décode pas.
    @Published private(set) var useVLC = false

    private var vlcBag = Set<AnyCancellable>()
    private var vlcBound = false

    private var candidates: [String] = []
    private var autoFailover = true
    private var started = false
    private var token = 0
    /// Change à chaque demande de contenu (zapping, ouverture, fermeture).
    /// La relance automatique s'arrête dès que ce numéro change.
    private var generation = 0
    private var retryTask: Task<Void, Never>?
    private var timeObserverPrimary: Any?
    private var timeObserverSecondary: Any?
    private var readinessTask: Task<Void, Never>?
    private var stallWatchdog: Task<Void, Never>?
    private var readyWatchdog: Task<Void, Never>?
    private var osdTask: Task<Void, Never>?
    private var hintTask: Task<Void, Never>?
    /// 2.84 : bornes de la fenêtre seekable du direct (time-shift).
    private var liveEdge: Double? = nil
    private var liveWindowStart: Double? = nil
    var osdDuration: Double = 4
    var onContentEnded: (() -> Void)?
    /// Journal technique : on garde la trace de l'adresse réellement refusée.
    weak var log: LogStore?
    /// Redemande au modèle applicatif une liste d'adresses fraîche pour le
    /// contenu courant (utilisé par la relance automatique du direct).
    var resolveFresh: (() async -> [String])?

    /// En-têtes envoyés au serveur, identiques à ceux de la sonde.
    ///
    /// Beaucoup de panneaux IPTV refusent un lecteur qui n'envoie pas d'agent
    /// « VLC » : la sonde passait, puis le lecteur échouait avec « Cannot Open ».
    static let streamHeaders: [String: String] = StreamProbe.headers

    /// En-têtes propres au contenu en cours (portail Stalker : MAC + jeton).
    /// Nil = on garde l'identité « VLC » par défaut.
    var requestHeaders: [String: String]? = nil

    /// En-têtes réellement envoyés au serveur.
    private var effectiveHeaders: [String: String] {
        PlayerModel.streamHeaders.merging(requestHeaders ?? [:]) { _, new in new }
    }

    init() {
        for player in [primary, secondary] {
            player.actionAtItemEnd = .pause
            player.automaticallyWaitsToMinimizeStalling = true
            // Empêche la mise en veille pendant un film : plus de coupure au milieu.
            player.preventsDisplaySleepDuringVideoPlayback = true
        }
        addTimeObservers()
        observeEnd()
        activateAudioSession()
    }

    /// Sans session audio en `.playback`, tvOS peut couper le son du flux.
    private func activateAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .moviePlayback, options: [])
            try session.setActive(true)
        } catch {
            // Non bloquant : la lecture continue.
        }
    }

    // MARK: Lecture

    func load(title: String, subtitle: String, urls: [String], resumeAt: Double, isLive: Bool, autoFailover: Bool, aspect: VideoAspectMode, vlc: Bool = false) {
        lienCree = Date()
        lienHote = URL(string: urls.first ?? "")?.host ?? ""
        bufferPct = -1
        playStart = nil
        pauseUtilisateur = false
        Diagnostics.shared.logPlayback("Opening \(title.prefix(18))")
        // Nouveau contenu demandé : la relance en cours sur l'ancien s'arrête ici.
        generation += 1
        retryTask?.cancel()
        retryTask = nil
        self.title = title
        self.subtitle = subtitle
        // Dernier verrou avant le lecteur : seules des adresses complètes et
        // supportées passent (une commande de portail ou une valeur mal
        // encodée ressortait en NSURLErrorUnsupportedURL -1002).
        self.candidates = urls.compactMap { StreamAddress.normalize($0) }
        self.activeIndex = 0
        self.candidateCount = max(candidates.count, 1)
        self.autoFailover = autoFailover
        self.isLive = isLive
        self.aspect = aspect
        self.errorText = nil
        self.notice = nil
        // Le bandeau se remontre à chaque changement de chaîne, puis se masque seul.
        self.showOSD = true
        self.position = isLive ? 0 : max(0, resumeAt)
        self.duration = 0
        self.bufferAhead = 0
        self.resumePoint = isLive ? 0 : max(0, resumeAt)
        self.liveDelay = 0
        self.liveSeekable = false
        self.liveEdge = nil
        self.liveWindowStart = nil
        self.signalBars = 1

        // udp/rtsp/rtmp : AVPlayer ne sait pas les ouvrir, libVLC oui.
        let engineVLC = vlc || (candidates.first.map(StreamAddress.requiresVLC) ?? false)
        useVLC = engineVLC
        guard let first = candidates.first else {
            errorText = "Le portail n'a pas renvoyé d'adresse de lecture exploitable."
            return
        }
        log?.info("LECTURE", "flux \(StreamAddress.masked(first))")

        // Conteneur qu'AVFoundation ne sait pas ouvrir (MKV, AVI, WMV…) :
        // on confie le fichier à libVLC, qui décode le fichier lui-même.
        if engineVLC {
            bindVLC()
            // Nouveau contenu dans le même moteur libVLC : on remet l'état de
            // bascule AVPlayer à zéro. Sans cela `started` restait vrai après
            // la première chaîne et masquait la mise en tampon des suivantes.
            started = false
            activeSlot = 0
            for player in [primary, secondary] {
                player.pause()
                player.replaceCurrentItem(with: nil)
            }
            VLCEngine.shared.open(url: first, headers: effectiveHeaders,
                                  startAt: max(0, resumeAt), live: isLive)
            isBuffering = true
            isSwitching = false
            showOSD = true
            scheduleOSDHide()
            return
        }

        guard let url = URL(string: first) else {
            errorText = "Adresse de flux invalide."
            return
        }
        start(url: url, resumeAt: max(0, resumeAt))
    }

    /// Recopie l'état de libVLC dans le modèle, pour que l'OSD, la barre de
    /// progression et les touches de la télécommande fonctionnent à l'identique.
    private func bindVLC() {
        guard !vlcBound else { return }
        vlcBound = true
        let engine = VLCEngine.shared
        engine.$position.sink { [weak self] value in
            Task { @MainActor in
                guard let self, self.useVLC else { return }
                self.position = value
            }
        }.store(in: &vlcBag)
        engine.$duration.sink { [weak self] value in
            Task { @MainActor in
                guard let self, self.useVLC else { return }
                self.duration = value
            }
        }.store(in: &vlcBag)
        engine.$isPlaying.sink { [weak self] value in
            Task { @MainActor in
                guard let self, self.useVLC else { return }
                self.isPlaying = value
            }
        }.store(in: &vlcBag)
        engine.$isBuffering.sink { [weak self] value in
            Task { @MainActor in
                guard let self, self.useVLC else { return }
                if value { VLCEngine.noteBuffering(); Diagnostics.shared.logPlayback("Buffering") }
            if !value { Diagnostics.shared.logPlayback("Playing") }
            self.isBuffering = value && !self.started
            self.signalBars = value ? 1 : (self.isPlaying ? 4 : 2)
            }
        }.store(in: &vlcBag)
        engine.$started.sink { [weak self] value in
            Task { @MainActor in
                guard let self, self.useVLC, value else { return }
                self.started = true
                self.isBuffering = false
                self.isSwitching = false
                self.isPlaying = true
                self.errorText = nil
                self.notice = nil
                self.lastEvent = "Lecture"
                self.reprisesVLC = 0
                self.signalBars = 4
                self.scheduleOSDHide()
            }
        }.store(in: &vlcBag)
        engine.$pistesAudio.sink { [weak self] liste in
            Task { @MainActor in
                guard let self, self.useVLC else { return }
                self.audioTracks = liste.map { TrackChoice(id: "vlc:\($0.id)", label: $0.nom, language: "") }
            }
        }.store(in: &vlcBag)
        engine.$pistesSousTitres.sink { [weak self] liste in
            Task { @MainActor in
                guard let self, self.useVLC else { return }
                self.subtitleTracks = liste.map { TrackChoice(id: "vlc:\($0.id)", label: $0.nom, language: "") }
                if VLCEngine.shared.sousTitreActif < 0 { self.selectedSubtitleID = "off" }
            }
        }.store(in: &vlcBag)
        engine.$stalls.sink { [weak self] value in
            Task { @MainActor in
                guard let self, self.useVLC, value > 0 else { return }
                self.recoverVLC()
            }
        }.store(in: &vlcBag)
        engine.$failure.sink { [weak self] value in
            Task { @MainActor in
                guard let self, self.useVLC, let message = value, !message.isEmpty else { return }
                self.errorText = message
                self.isPlaying = false
                self.isBuffering = false
                self.lastEvent = "Erreur"
            }
        }.store(in: &vlcBag)
    }

    /// Charge l'URL dans le lecteur masqué, puis bascule quand elle est prête.
    private func start(url: URL, resumeAt: Double) {
        token += 1
        let currentToken = token
        let targetSlot = started ? 1 - activeSlot : 0
        let target = targetSlot == 0 ? primary : secondary
        let previous = targetSlot == 0 ? secondary : primary

        // L'agent « VLC » est envoyé ici aussi : un serveur qui refuse le
        // lecteur d'Apple renvoie sinon « Cannot Open » sur les films.
        let asset = AVURLAsset(url: url, options: [
            "AVURLAssetHTTPHeaderFieldsKey": effectiveHeaders,
            AVURLAssetPreferPreciseDurationAndTimingKey: true
        ])
        let item = AVPlayerItem(asset: asset)

        // Qualité d'image maximale : on autorise l'UHD et on ne plafonne pas le
        // débit. Sur une playlist multi-qualités, le lecteur prend donc la
        // meilleure piste que la connexion peut tenir, au lieu de la plus sûre.
        item.preferredMaximumResolution = CGSize(width: 3840, height: 2160)
        item.preferredPeakBitRate = 0
        item.preferredPeakBitRateForExpensiveNetworks = 0
        // Marge de mémoire tampon : assez large pour éviter les saccades, assez
        // courte pour que le direct démarre vite. Une valeur trop grande
        // retardait le premier rendu sur les connexions moyennes.
        item.preferredForwardBufferDuration = isLive ? 4 : 6

        target.replaceCurrentItem(with: item)

        log?.info("LECTURE", "essai \(activeIndex + 1)/\(candidates.count) · \(shortAddress(url.absoluteString))")
        // Le son reste sur l'ancienne chaîne jusqu'à la bascule.
        target.isMuted = started
        target.play()
        signalBars = 1

        if !started { isBuffering = true } else { isSwitching = true }

        watchReadiness(item: item, target: target, targetSlot: targetSlot,
                       previous: previous, token: currentToken, resumeAt: resumeAt)

        armReadyWatchdog(token: currentToken)
        if !started {
            isBuffering = true
            scheduleOSDHide()
        }
    }

    /// Surveille la préparation du nouveau flux par interrogation régulière.
    /// Plus robuste que l'observation KVO, dont l'inférence de keypath échoue
    /// sur certains SDK récents.
    private func watchReadiness(item: AVPlayerItem,
                                target: AVPlayer,
                                targetSlot: Int,
                                previous: AVPlayer,
                                token currentToken: Int,
                                resumeAt: Double) {
        readinessTask?.cancel()
        readinessTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 200_000_000)
                guard let self, !Task.isCancelled, currentToken == self.token else { return }

                switch item.status {
                case .readyToPlay:
                    if resumeAt > 5, !self.isLive {
                        await target.seek(to: CMTime(seconds: resumeAt, preferredTimescale: 600),
                                          toleranceBefore: CMTime(seconds: 2, preferredTimescale: 600),
                                          toleranceAfter: CMTime(seconds: 2, preferredTimescale: 600))
                    }
                    guard currentToken == self.token else { return }
                    self.activate(slot: targetSlot, previous: previous, token: currentToken)
                    return
                case .failed:
                    self.handleFailure(item.error?.localizedDescription ?? "Flux indisponible")
                    return
                default:
                    if item.isPlaybackLikelyToKeepUp, self.isBuffering {
                        self.isBuffering = false
                    }
                }
            }
        }
    }

    private func activate(slot: Int, previous: AVPlayer, token currentToken: Int) {
        guard currentToken == token else { return }
        readyWatchdog?.cancel()
        // Ça joue : plus besoin de relancer.
        retryTask?.cancel()
        retryTask = nil
        started = true

        let target = slot == 0 ? primary : secondary
        target.isMuted = false
        if isLive {
            target.playImmediately(atRate: 1.0)
        } else {
            target.play()
        }

        previous.isMuted = true
        if activeSlot != slot { activeSlot = slot }

        isBuffering = false
        isSwitching = false
        isPlaying = true
        signalBars = 4
        errorText = nil
        notice = nil
        lastEvent = "Lecture"
        if let item = target.currentItem {
            loadTracks(from: item)
            let total = item.duration.seconds
            if total.isFinite, total > 0, !isLive { duration = total }
            // Stabilisation VOD : le manifest HLS peut annoncer les pistes
            // audio / sous-titres un peu apres le readyToPlay. On relit les
            // pistes une deuxieme fois apres 2,5 s pour que le menu les ait
            // toujours quand il s'ouvre.
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                guard let self, self.activeSlot == slot, self.token == currentToken else { return }
                if !self.useVLC, let it = target.currentItem { self.loadTracks(from: it) }
            }
        }
        startStallWatchdog()
        scheduleOSDHide()

        // L'ancien flux s'efface seulement une fois la nouvelle image affichée.
        //
        // Le jeton est vérifié AVANT d'éteindre l'ancien lecteur : sans cela un
        // zapping rapide (ou une bascule automatique) voyait ce nettoyage
        // différé couper le flux tout juste lancé — d'où les coupures et les
        // « Operation Stopped » pendant le changement de chaîne.
        guard previous !== target else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard let self, self.activeSlot == slot, self.token == currentToken else { return }
            previous.pause()
            previous.replaceCurrentItem(with: nil)
        }
    }

    /// Si le nouveau flux ne démarre pas, on tente le candidat suivant sans
    /// jamais couper l'ancienne chaîne. Un film peut demander plus de temps
    /// qu'une chaîne de direct : le délai est donc plus large pour la VOD.
    private func armReadyWatchdog(token currentToken: Int) {
        readyWatchdog?.cancel()
        let limit: UInt64 = isLive ? 14_000_000_000 : 32_000_000_000
        readyWatchdog = Task { [weak self] in
            try? await Task.sleep(nanoseconds: limit)
            guard let self, !Task.isCancelled, currentToken == self.token else { return }
            // Rien ne s'est affiché : on passe à l'adresse suivante. On ne se
            // fie pas au seul drapeau « mise en tampon », qui peut retomber
            // alors que l'image n'est jamais arrivée.
            if !self.started || self.isBuffering || self.isSwitching {
                self.handleFailure("Délai dépassé")
            }
        }
    }

    func play() {
        pauseUtilisateur = false
        if playStart == nil { playStart = Date() }
        if useVLC {
            VLCEngine.shared.playNow()
            isPlaying = true
            lastEvent = "Lecture"
            scheduleOSDHide()
            return
        }
        activePlayer.play()
        isPlaying = true
        lastEvent = "Lecture"
    }

    func pause(raison: String = "utilisateur") {
        if raison == "utilisateur" { pauseUtilisateur = true }
        if let debut = playStart {
            derniereDureeLecture = Date().timeIntervalSince(debut)
            playStart = nil
        }
        Diagnostics.shared.logPlayback("Paused (\(raison)) \(Int(position)) s")
        Diagnostics.shared.link(age: lienCree.map { Date().timeIntervalSince($0) }, host: lienHote)

        if useVLC {
            VLCEngine.shared.pauseNow()
            isPlaying = false
            lastEvent = "En pause"
            showOSD = true
            scheduleOSDHide()
            return
        }
        activePlayer.pause()
        isPlaying = false
        lastEvent = "En pause"
        showOSD = true
        scheduleOSDHide()
    }

    func togglePlayPause() {
        if isPlaying { pause() } else { play() }
    }

    // MARK: Time-shift du direct (2.84)

    /// Pause / reprise du direct : le flux reste en mémoire dans la fenêtre
    /// seekable du manifest. Au-delà, le lecteur repart du bord disponible.
    func toggleLivePlayPause() {
        if isLive {
            if isPlaying { pauseLive() } else { reprendreLive() }
        } else {
            togglePlayPause()
        }
    }

    func pauseLive() {
        guard isLive else { pause(); return }
        pause(raison: "utilisateur")
        lastEvent = "Direct en pause"
        showOSD = true
        scheduleOSDHide()
    }

    func reprendreLive() {
        guard isLive else { play(); return }
        let retard = liveDelay
        play()
        lastEvent = "Reprise du direct"
        showOSD = true
        scheduleOSDHide()
        guard !useVLC, retard > 1.5 else { return }
        let bord = liveEdge ?? (position + retard)
        seekLive(to: bord - retard)
    }

    /// Retour immédiat au bord du direct (ou rechargement si le flux n'est
    /// pas navigable).
    func retourAuDirect() {
        guard isLive else { return }
        errorText = nil
        liveDelay = 0
        if useVLC {
            reload()
        } else if let fin = liveEdge, liveSeekable {
            seekLive(to: max(0, fin - 1.2))
            if !isPlaying { play() }
        } else {
            reload()
        }
        showOSD = true
        scheduleOSDHide()
    }

    private func seekLive(to seconds: Double) {
        guard !useVLC else { return }
        var cible = max(0, seconds)
        if let fin = liveEdge, fin > 0 { cible = min(cible, max(0, fin - 0.5)) }
        if let debut = liveWindowStart { cible = max(cible, debut) }
        position = cible
        let player = activePlayer
        Task { await player.seek(to: CMTime(seconds: cible, preferredTimescale: 600),
                                 toleranceBefore: .zero,
                                 toleranceAfter: CMTime(seconds: 1, preferredTimescale: 600)) }
    }

    // MARK: Sauts de 30 secondes

    func seek(by seconds: Double) {
        guard !isLive else {
            // En direct, ◀ ▶ sert à rappeler le bandeau d'informations.
            bumpOSD()
            return
        }
        var target = position + seconds
        if duration > 0 { target = min(target, max(0, duration - 1)) }
        target = max(0, target)
        position = target
        showOSD = true
        scheduleOSDHide()
        flashSeekHint(seconds)
        if useVLC {
            VLCEngine.shared.seek(to: target)
            return
        }
        let player = activePlayer
        Task { await player.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                                 toleranceBefore: .zero, toleranceAfter: .zero) }
    }

    func seek(to seconds: Double) {
        guard !isLive else { return }
        let target = max(0, seconds)
        position = target
        if useVLC {
            VLCEngine.shared.seek(to: target)
            return
        }
        let player = activePlayer
        Task { await player.seek(to: CMTime(seconds: target, preferredTimescale: 600)) }
    }

    private func flashSeekHint(_ seconds: Double) {
        let sign = seconds >= 0 ? "+" : "-"
        seekHint = "\(sign) \(Int(abs(seconds))) s"
        hintTask?.cancel()
        hintTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard let self, !Task.isCancelled else { return }
            self.seekHint = nil
        }
    }

    // MARK: Bascule de source (anti-coupure)

    func switchToNextCandidate() {
        // Une seule adresse connue : on retente simplement la même, sans rien
        // annoncer à l'écran (plus de « flux de secours »).
        guard candidates.count > 1 else {
            reload()
            return
        }
        activeIndex = (activeIndex + 1) % candidates.count
        guard let url = URL(string: candidates[activeIndex]) else { return }
        lastEvent = "Nouvelle tentative \(activeIndex + 1)/\(candidates.count)"
        errorText = nil
        notice = nil
        start(url: url, resumeAt: position)
    }

    func reload() {
        guard candidates.indices.contains(activeIndex),
              let url = URL(string: candidates[activeIndex]) else { return }
        lastEvent = "Rechargement"
        errorText = nil
        notice = nil
        if useVLC {
            started = false
            activeSlot = 0
            VLCEngine.shared.open(url: url.absoluteString, headers: effectiveHeaders,
                                  startAt: position)
            isBuffering = true
            return
        }
        start(url: url, resumeAt: position)
    }

    private var lienCree: Date? = nil
    private var lienHote: String = ""
    /// D1 : début de la lecture en cours et durée de la précédente.
    private var playStart: Date? = nil
    private var derniereDureeLecture: Double = 0
    /// D5 : vrai après une pause demandée par l'utilisateur.
    private var pauseUtilisateur = false

    /// 2.50 : le direct s'est fige (ou le serveur a coupe). On redemande un
    /// lien neuf et on relance, trois fois au maximum, jamais pendant une
    /// pause demandee par l'utilisateur.
    private var reprisesVLC = 0

    private func recoverVLC() {
        guard useVLC, isLive, !pauseUtilisateur else { return }
        reprisesVLC += 1
        Diagnostics.shared.autoResume(min(reprisesVLC, 3), max: 3)
        Diagnostics.shared.logPlayback("Stalled \(reprisesVLC)/3")
        guard reprisesVLC <= 3 else {
            isBuffering = false
            errorText = "Chaine indisponible apres 3 relances."
            lastEvent = "Abandon"
            return
        }
        isBuffering = true
        errorText = nil
        let generationCourante = generation
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard generationCourante == self.generation, !self.pauseUtilisateur else { return }
            if let fournisseur = self.resolveFresh {
                let frais = await fournisseur()
                guard generationCourante == self.generation else { return }
                if !frais.isEmpty {
                    self.candidates = frais
                    self.candidateCount = frais.count
                    self.activeIndex = 0
                }
            }
            guard let adresse = self.candidates.first else { return }
            VLCEngine.shared.open(url: adresse, headers: self.effectiveHeaders,
                                  startAt: 0, live: true)
        }
    }

    private func handleFailure(_ message: String) {
        Diagnostics.shared.logPlayback("Error (lecteur) \(message.prefix(24))")
        Diagnostics.shared.link(age: lienCree.map { Date().timeIntervalSince($0) }, host: lienHote)

        let readable = friendly(message)
        let failed = candidates.indices.contains(activeIndex) ? candidates[activeIndex] : ""
        log?.error("LECTURE", "\(title) : \(readable) [\(shortAddress(failed))]")

        // 2.75 : en direct, on ne s'acharne plus sur toutes les adresses.
        // Chaque essai coutait 14 s d'ecran noir, et il y en avait parfois
        // cinq ou six : l'utilisateur attendait des minutes sans explication.
        // Deux essais suffisent ; ensuite on annonce clairement l'echec.
        let essaisMax = isLive ? 2 : candidates.count

        // On épuise d'abord les adresses connues, sans rien changer à l'écran.
        if autoFailover, essaisMax > 1, activeIndex < min(essaisMax, candidates.count) - 1 {
            activeIndex += 1
            if let url = URL(string: candidates[activeIndex]) {
                lastEvent = "Essai \(activeIndex + 1)/\(candidates.count)"
                start(url: url, resumeAt: position)
                return
            }
        }

        if isLive {
            // En direct, l'utilisateur a demandé CETTE chaîne : on la relance
            // tant qu'il ne change pas. Mais on ANNONCE desormais la raison
            // tout de suite : avant, l'ecran restait noir et muet, et rien ne
            // distinguait « serveur lent » de « chaine morte ».
            errorText = readable
            lastEvent = "Aucune image — \(readable)"
            startChannelRetry(reason: readable)
            return
        }

        readyWatchdog?.cancel()
        stallWatchdog?.cancel()
        isBuffering = false
        isSwitching = false
        isPlaying = false
        errorText = readable
        lastEvent = "Erreur"
    }

    /// Affiche la chaîne demandée avec la raison de l'échec, puis retente la
    /// même chaîne toute les secondes jusqu'à ce qu'elle réponde ou que
    /// l'utilisateur zappe.
    private func startChannelRetry(reason: String) {
        readyWatchdog?.cancel()
        stallWatchdog?.cancel()
        retryTask?.cancel()
        // On quitte franchement l'ancienne chaîne : rester dessus donnait
        // l'impression que le zapping n'avait pas eu lieu.
        for player in [primary, secondary] {
            player.pause()
            player.replaceCurrentItem(with: nil)
        }
        started = false
        activeSlot = 0
        // Reprendre au meilleur candidat, pas sur le dernier essayé : après
        // une série d'échecs `activeIndex` pointait sur la variante la moins
        // sûre (souvent un `.ts` ajouté qui répond vide) et chaque nouvelle
        // tentative restait bloquée dessus, même après une résolution fraîche.
        activeIndex = 0
        isBuffering = true
        isSwitching = false
        isPlaying = false
        errorText = "\(reason)\nNouvelle tentative toutes les secondes…"
        lastEvent = "Nouvelle tentative"
        showOSD = false

        let currentGeneration = generation
        retryTask = Task { [weak self] in
            var attempt = 0
            // D5 : trois essais seulement, une seconde d'écart, et jamais
            // par-dessus une pause demandée par l'utilisateur.
            while !Task.isCancelled, attempt < 3 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self, !Task.isCancelled, currentGeneration == self.generation else { return }
                attempt += 1
                Diagnostics.shared.autoResume(attempt, max: 3)
                if self.pauseUtilisateur { return }
                // Une adresse fraîche toutes les 5 secondes : le fournisseur a pu
                // changer de serveur, mais sonder à chaque essai saturerait le réseau.
                if attempt % 5 == 1, let provider = self.resolveFresh {
                    let fresh = await provider()
                    guard !Task.isCancelled, currentGeneration == self.generation else { return }
                    if !fresh.isEmpty {
                        self.candidates = fresh
                        self.candidateCount = fresh.count
                        self.activeIndex = 0
                    }
                }
                guard currentGeneration == self.generation else { return }
                if !self.candidates.indices.contains(self.activeIndex) { self.activeIndex = 0 }
                guard self.candidates.indices.contains(self.activeIndex),
                      let url = URL(string: self.candidates[self.activeIndex]) else { continue }
                self.start(url: url, resumeAt: self.position)
            }
            guard let self, !Task.isCancelled, currentGeneration == self.generation else { return }
            if !self.pauseUtilisateur {
                self.isBuffering = false
                self.errorText = "Chaine indisponible apres 3 essais."
                self.lastEvent = "Abandon"
            }
        }
    }

    /// Traduit les messages d'AVFoundation en une phrase compréhensible.
    private func friendly(_ message: String) -> String {
        let lower = message.lowercased()
        if lower.contains("operation stopped") { return "le serveur a interrompu le flux" }
        if lower.contains("timed out") || lower.contains("délai") { return "le serveur ne répond pas" }
        if lower.contains("unsupported") || lower.contains("format") { return "format vidéo non pris en charge" }
        if lower.contains("401") || lower.contains("403") || lower.contains("not authorized") {
            return "accès refusé par le serveur"
        }
        if lower.contains("404") || lower.contains("not found") { return "adresse introuvable chez le serveur" }
        if lower.contains("-11800") || lower.contains("unknown") { return "le serveur a renvoyé un flux illisible" }
        return message
    }

    /// Adresse sans identifiants, pour le journal.
    private func shortAddress(_ raw: String) -> String {
        guard let url = URL(string: raw) else { return "" }
        let parts = url.pathComponents.filter { $0 != "/" }
        let tail = parts.suffix(2).joined(separator: "/")
        return "\(url.host ?? "")/…/\(tail)"
    }

    private func startStallWatchdog() {
        stallWatchdog?.cancel()
        stallWatchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                guard let self, !Task.isCancelled else { return }
                if self.isBuffering, self.autoFailover, self.candidates.count > 1 {
                    self.switchToNextCandidate()
                }
            }
        }
    }

    // MARK: Suivi du temps

    private func addTimeObservers() {
        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserverPrimary = primary.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in self?.tick(slot: 0, time: time) }
        }
        timeObserverSecondary = secondary.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in self?.tick(slot: 1, time: time) }
        }
    }

    private func tick(slot: Int, time: CMTime) {
        // En mode libVLC, ce sont les éditeurs de VLCEngine qui donnent la
        // position et l'état de lecture. Sans ce garde, l'observateur AVPlayer
        // (qui n'a plus d'élément) remettait isPlaying à faux toutes les 0,5 s.
        guard !useVLC, started, slot == activeSlot else { return }
        let seconds = time.seconds
        if seconds.isFinite, seconds >= 0 { position = seconds }

        if let item = activePlayer.currentItem {
            let total = item.duration.seconds
            duration = total.isFinite && total > 0 ? total : (isLive ? 0 : duration)
            let ahead = item.loadedTimeRanges
                .map { $0.timeRangeValue }
                .map { CMTimeGetSeconds($0.start) + CMTimeGetSeconds($0.duration) - seconds }
                .max() ?? 0
            bufferAhead = max(0, ahead)
            // D1 : pourcentage de tampon, cible 10 s d'avance.
            bufferPct = min(100, Int((max(0, ahead) / 10.0) * 100))
            if item.isPlaybackLikelyToKeepUp { isBuffering = false }
            // 2.84 : time-shift du direct — fenêtre seekable du manifest HLS.
            if isLive {
                if let last = item.seekableTimeRanges.last?.timeRangeValue {
                    let debut = last.start.seconds
                    let fin = debut + last.duration.seconds
                    if debut.isFinite, fin.isFinite, fin > debut {
                        liveWindowStart = debut
                        liveEdge = fin
                        liveSeekable = (fin - debut) > 2
                        liveDelay = max(0, fin - seconds)
                    }
                } else {
                    liveSeekable = false
                }
            } else {
                liveDelay = 0
            }
            // 2.84 : barres de force du signal en temps réel.
            if isSwitching || isBuffering {
                signalBars = 1
            } else if ahead >= 6 {
                signalBars = 4
            } else if ahead >= 2.5 {
                signalBars = 3
            } else if ahead >= 0.8 {
                signalBars = 2
            } else {
                signalBars = (item.isPlaybackLikelyToKeepUp && isPlaying) ? 3 : 1
            }
        }
        isPlaying = activePlayer.rate > 0
    }

    private func observeEnd() {
        NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] note in
            Task { @MainActor in
                guard let self else { return }
                guard let ended = note.object as? AVPlayerItem,
                      ended === self.activePlayer.currentItem else { return }
                self.isPlaying = false
                self.lastEvent = "Fin de lecture"
                Diagnostics.shared.logPlayback(String(format: "EndReached %.0f s", self.position))
                self.onContentEnded?()
            }
        }
    }

    // MARK: OSD

    func scheduleOSDHide() {
        osdTask?.cancel()
        osdTask = Task { [weak self] in
            let delay = UInt64(max(3, self?.osdDuration ?? 4) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: delay)
            guard let self, !Task.isCancelled else { return }
            if self.isPlaying { self.showOSD = false }
        }
    }

    func bumpOSD() {
        showOSD = true
        scheduleOSDHide()
    }

    // MARK: Pistes

    private func loadTracks(from item: AVPlayerItem) {
        var audio: [TrackChoice] = [TrackChoice(id: "auto", label: "Automatique", language: "")]
        // Pas de ligne « off » ici : le panneau Sous-titres ajoute lui-meme
        // « Desactives » en tete. En mettre une deuxieme creait un doublon.
        var subs: [TrackChoice] = []

        if let group = item.asset.mediaSelectionGroup(forMediaCharacteristic: .audible) {
            for option in group.options {
                audio.append(TrackChoice(id: option.displayName, label: option.displayName, language: option.extendedLanguageTag ?? ""))
            }
        }
        if let group = item.asset.mediaSelectionGroup(forMediaCharacteristic: .legible) {
            for option in group.options {
                subs.append(TrackChoice(id: option.displayName, label: option.displayName, language: option.extendedLanguageTag ?? ""))
            }
        }
        audioTracks = audio
        subtitleTracks = subs
    }

    func selectAudio(_ choice: TrackChoice) {
        selectedAudioID = choice.id
        // Piste d'un fichier lu par libVLC (« vlc:2 »).
        if useVLC, choice.id.hasPrefix("vlc:"), let index = Int32(choice.id.dropFirst(4)) {
            VLCEngine.shared.choisirAudio(index)
            bumpOSD()
            return
        }
        guard let item = activePlayer.currentItem,
              let group = item.asset.mediaSelectionGroup(forMediaCharacteristic: .audible) else { return }
        if choice.id == "auto" {
            item.select(nil, in: group)
        } else if let option = group.options.first(where: { $0.displayName == choice.id }) {
            item.select(option, in: group)
        }
        bumpOSD()
    }

    func selectSubtitle(_ choice: TrackChoice) {
        selectedSubtitleID = choice.id
        if useVLC {
            if choice.id == "off" {
                VLCEngine.shared.choisirSousTitre(-1)
            } else if choice.id.hasPrefix("vlc:"), let index = Int32(choice.id.dropFirst(4)) {
                VLCEngine.shared.choisirSousTitre(index)
            }
            bumpOSD()
            return
        }
        guard let item = activePlayer.currentItem,
              let group = item.asset.mediaSelectionGroup(forMediaCharacteristic: .legible) else { return }
        if choice.id == "off" {
            item.select(nil, in: group)
        } else if let option = group.options.first(where: { $0.displayName == choice.id }) {
            item.select(option, in: group)
        }
        bumpOSD()
    }

    func cycleAspect() {
        switch aspect {
        case .fit: aspect = .fill
        case .fill: aspect = .zoom
        case .zoom: aspect = .fit
        }
        bumpOSD()
    }

    func stop(raison: String = "app") {

        // D1/D4 : dernier événement du journal, durée réellement lue et âge
        // du lien au moment de l'arrêt.
        let duree = playStart.map { Date().timeIntervalSince($0) } ?? derniereDureeLecture
        if duree > 0 { derniereDureeLecture = duree }
        playStart = nil
        Diagnostics.shared.logPlayback(String(format: "Stopped (%@) %.0f s", raison, duree))
        Diagnostics.shared.link(age: lienCree.map { Date().timeIntervalSince($0) }, host: lienHote)
        // Invalide toute préparation encore en vol : sans cela une bascule
        // lancée juste avant la fermeture continuait en arrière-plan.
        token += 1
        generation += 1
        retryTask?.cancel()
        retryTask = nil
        stallWatchdog?.cancel()
        readyWatchdog?.cancel()
        osdTask?.cancel()
        hintTask?.cancel()
        readinessTask?.cancel()
        readinessTask = nil
        if useVLC {
            VLCEngine.shared.stop()
            useVLC = false
        }
        for player in [primary, secondary] {
            player.pause()
            player.replaceCurrentItem(with: nil)
        }
        started = false
        activeSlot = 0
        isPlaying = false
        isBuffering = false
        isSwitching = false
        seekHint = nil
        liveDelay = 0
        liveSeekable = false
        liveEdge = nil
        liveWindowStart = nil
        signalBars = 4
    }
}
