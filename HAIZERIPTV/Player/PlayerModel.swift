import AVFoundation
import Combine
import Foundation

@MainActor
final class PlayerModel: ObservableObject {

    let player = AVPlayer()

    @Published var channel: Channel?
    @Published var osdVisible = true
    @Published var busy = false
    @Published var errorText: String?
    @Published var isPlaying = false
    @Published var isMuted = false

    private(set) var channels: [Channel] = []
    private(set) var index = 0
    private var source: SourceConfig?
    private var hideTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()
    private var lastVolume: Float = 1

    init() {
        player.actionAtItemEnd = .pause
        player.publisher(for: \.timeControlStatus)
            .receive(on: RunLoop.main)
            .sink { [weak self] status in
                self?.isPlaying = (status == .playing)
            }
            .store(in: &cancellables)
    }

    // MARK: Cycle de vie

    func start(channels: [Channel], index startIndex: Int, source: SourceConfig?) {
        self.channels = channels
        self.source = source
        guard !channels.isEmpty else {
            errorText = "Aucune chaîne à lire."
            return
        }
        let safe = max(0, min(startIndex, channels.count - 1))
        Task { await load(safe) }
    }

    func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        hideTask?.cancel()
    }

    // MARK: Lecture

    func load(_ newIndex: Int) async {
        guard channels.indices.contains(newIndex) else { return }
        index = newIndex
        let item = channels[newIndex]
        channel = item
        busy = true
        errorText = nil

        var playURL = item.url
        if item.needsResolve {
            guard let source else {
                errorText = "Source Stalker introuvable pour résoudre le flux."
                busy = false
                return
            }
            do {
                playURL = try await StalkerService.resolve(source: source, cmd: item.resolveCmd ?? "")
            } catch {
                errorText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                busy = false
                return
            }
        }

        guard let url = URL(string: playURL) else {
            errorText = "Adresse de flux invalide."
            busy = false
            return
        }

        let playerItem = AVPlayerItem(url: url)
        watch(playerItem)
        player.replaceCurrentItem(with: playerItem)
        player.play()
        busy = false
        flashOSD()
    }

    private func watch(_ item: AVPlayerItem) {
        item.publisher(for: \.status)
            .receive(on: RunLoop.main)
            .sink { [weak self] status in
                guard let self, status == .failed else { return }
                self.errorText = item.error?.localizedDescription ?? "Le flux n'a pas pu être lu (format ou réseau)."
                self.busy = false
            }
            .store(in: &cancellables)
    }

    func next() {
        guard !channels.isEmpty else { return }
        Task { await load((index + 1) % channels.count) }
    }

    func previous() {
        guard !channels.isEmpty else { return }
        Task { await load((index - 1 + channels.count) % channels.count) }
    }

    func play(channel target: Channel) {
        guard let position = channels.firstIndex(where: { $0.id == target.id }) else { return }
        Task { await load(position) }
    }

    func reload() {
        Task { await load(index) }
    }

    func togglePlayPause() {
        if player.timeControlStatus == .playing {
            player.pause()
            osdVisible = true
        } else {
            player.play()
            flashOSD()
        }
    }

    func seek(_ delta: Double) {
        guard player.currentItem != nil else { return }
        let now = CMTimeGetSeconds(player.currentTime())
        guard now.isFinite else { return }
        let target = max(0, now + delta)
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
        flashOSD()
    }

    func changeVolume(_ delta: Float) {
        let value = min(1, max(0, player.volume + delta))
        player.volume = value
        isMuted = value <= 0.001
        flashOSD()
    }

    func toggleMute() {
        if player.volume > 0.001 {
            lastVolume = player.volume
            player.volume = 0
            isMuted = true
        } else {
            player.volume = lastVolume > 0 ? lastVolume : 1
            isMuted = false
        }
        flashOSD()
    }

    // MARK: OSD

    func flashOSD(duration: Double = 4) {
        osdVisible = true
        hideTask?.cancel()
        let seconds = max(1, duration)
        hideTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.osdVisible = false
        }
    }

    func toggleOSD() {
        if osdVisible {
            hideTask?.cancel()
            osdVisible = false
        } else {
            flashOSD()
        }
    }
}
