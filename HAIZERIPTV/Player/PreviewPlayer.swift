import AVFoundation
import SwiftUI

/// Petit lecteur d'aperçu : dès qu'une chaîne reçoit le focus, elle démarre ici
/// **avec le son** (l'utilisateur doit entendre la chaîne avant de passer en
/// plein écran). Un second appui (OK) bascule en plein écran : l'aperçu est
/// alors coupé pour éviter deux bandes-son simultanées.
@MainActor
final class PreviewPlayer: ObservableObject {

    let player = AVPlayer()
    @Published private(set) var currentURL: String = ""

    private var audioReady = false

    init() {
        // Le son est actif dès l'aperçu : plus besoin d'attendre le plein écran.
        player.isMuted = false
        player.volume = 1.0
        player.automaticallyWaitsToMinimizeStalling = true
        activateAudioSession()
    }

    /// tvOS coupe le son si la session audio n'est pas en `.playback` :
    /// sans elle, l'aperçu reste muet même avec `isMuted = false`.
    private func activateAudioSession() {
        guard !audioReady else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .moviePlayback, options: [])
            try session.setActive(true)
            audioReady = true
        } catch {
            // Non bloquant : la lecture continue, simplement sans garantie de son.
        }
    }

    func play(url: String, muted: Bool = false) {
        guard !url.isEmpty, url != currentURL else {
            player.isMuted = muted
            return
        }
        guard let link = URL(string: url) else { return }
        activateAudioSession()
        currentURL = url
        player.isMuted = muted
        player.replaceCurrentItem(with: AVPlayerItem(url: link))
        player.play()
    }

    /// Coupe le son de l'aperçu (utilisé avant d'ouvrir le plein écran).
    func mute() {
        player.isMuted = true
    }

    /// Remet le son de l'aperçu (retour depuis le plein écran).
    func unmute() {
        activateAudioSession()
        player.isMuted = false
    }

    func stop() {
        currentURL = ""
        player.pause()
        player.replaceCurrentItem(with: nil)
    }
}

extension Notification.Name {
    /// Émis par `PlayerScreen` à la fermeture du plein écran : l'aperçu peut
    /// reprendre le son (sinon il resterait muet après un retour).
    static let haizerPlayerClosed = Notification.Name("haizer.player.closed")
}

/// Surface d'aperçu, même rendu que le plein écran.
struct PreviewSurface: View {
    let player: AVPlayer

    var body: some View {
        PlayerSurface(player: player, aspect: .fill)
    }
}
