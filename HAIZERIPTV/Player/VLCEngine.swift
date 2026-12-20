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

    /// 2.54 : 300 ms au depart. Le commentaire d'ouverture parlait deja de
    /// 300-450 ms mesures, mais la constante etait restee a 500 : chaque zap
    /// payait 100 ms de trop avant la premiere image. La valeur est relevée
    /// ensuite selon besoin.
    static private(set) var liveCaching = 300
    private static var tampons: [Date] = []
    /// D6 : raison du dernier changement de palier.
    static private(set) var raison = "depart 300 ms"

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
        // 2.54 : plafond abaisse de 2000 a 1200 ms. Au-dela, chaque zap paie
        // plus d'une seconde de tampon avant la premiere image. Le palier vit
        // le temps de la session et n'est plus ecrit sur disque : la cle
        // « vlcCacheMs » n'etait lue par personne.
        // 2.55 : palier FIXE. La montee progressive jusqu'a 1200 ms ajoutait
        // jusqu'a une seconde d'attente avant la premiere image apres
        // plusieurs zaps, vecue comme un blocage. On ne monte plus jamais.
        if tampons.count > 2, premierJeu {
            Self.raison = "fixe a \(Self.liveCaching) ms (\(tampons.count) tampons/30 s)"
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
        // 2.55 : palier fixe a 300 ms, sans montee progressive.
        Self.liveCaching = 300
        Self.raison = "fixe 300 ms"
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
        // Réinitialise les paramètres de tamponnage pour chaque nouveau canal :
        // le palier repart à 300 ms et les compteurs de blocage sont remis à zéro,
        // afin que la première lecture sur un nouveau serveur soit fluide et que
        // le blocage ne vienne pas d'une session précédente.
        Self.liveCaching = 300
        Self.raison = "reinitialise sur nouveau canal"
        stalls = 0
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
        // Réinitialise les paramètres de tamponnage pour la reprise de lecture.
        Self.liveCaching = 300
        Self.raison = "reprise de lecture"
        stalls = 0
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
                    // Reprise de lecture : on se replace une fois la première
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
/// Remplacant minimal quand le framework libVLC n'est pas dans la compilation :
/// aucune erreur de compilation, et un message explicite a l'ecran.
final class VLCEngine: NSObject, ObservableObject {

    static let shared = VLCEngine()

    struct Piste: Identifiable, Hashable {
        let id: Int32
        let nom: String
    }

    static var premierJeu = false
    static private(set) var liveCaching = 500
    static private(set) var raison = "libVLC absent"
    static func noteBuffering() {}

    @Published private(set) var stalls = 0
    @Published private(set) var pistesAudio: [Piste] = []
    @Published private(set) var pistesSousTitres: [Piste] = []
    @Published private(set) var audioActif: Int32 = 0
    @Published private(set) var sousTitreActif: Int32 = -1

    @Published var isPlaying = false
    @Published var isBuffering = false
    @Published var position: Double = 0
    @Published var duration: Double = 0
    @Published var started = false
    @Published var failure: String? = nil

    func open(url: String, headers: [String: String], startAt: Double, live: Bool = false) {
        isBuffering = false
        isPlaying = false
        started = false
        failure = "Ce format necessite libVLC, qui n'a pas pu etre embarque dans cette compilation. Installe la version complete."
    }

    func replay() {}
    func playNow() {}
    func pauseNow() {}
    func toggle() {}
    func seek(to seconds: Double) {}
    func seek(by seconds: Double) {}
    func stop() {}
    func detachDrawable() {}
    func rafraichirPistes() {}
    func choisirAudio(_ index: Int32) {}
    func choisirSousTitre(_ index: Int32) {}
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

