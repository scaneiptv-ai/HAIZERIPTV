import AVFoundation
import SwiftUI

/// Petit lecteur d'aperçu : dès qu'une chaîne reçoit le focus, elle démarre ici
/// en silence. Un second appui (OK) bascule en plein écran.
@MainActor
final class PreviewPlayer: ObservableObject {

    let player = AVPlayer()
    @Published private(set) var currentURL: String = ""

    init() {
        player.isMuted = true
        player.automaticallyWaitsToMinimizeStalling = true
    }

    func play(url: String) {
        guard !url.isEmpty, url != currentURL else { return }
        guard let link = URL(string: url) else { return }
        currentURL = url
        player.replaceCurrentItem(with: AVPlayerItem(url: link))
        player.play()
    }

    func stop() {
        currentURL = ""
        player.pause()
        player.replaceCurrentItem(with: nil)
    }
}

/// Surface d'aperçu, même rendu que le plein écran.
struct PreviewSurface: View {
    let player: AVPlayer

    var body: some View {
        PlayerSurface(player: player, aspect: .fill)
    }
}
