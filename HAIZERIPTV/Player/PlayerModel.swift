import AVFoundation
import Foundation
import SwiftUI

struct TrackChoice: Identifiable, Hashable {
    let id: String
    let label: String
    let language: String
}

@MainActor
final class PlayerModel: ObservableObject {

    let player = AVPlayer()

    @Published var title: String = ""
    @Published var subtitle: String = ""
    @Published var isPlaying: Bool = false
    @Published var isBuffering: Bool = false
    @Published var errorText: String? = nil
    @Published var aspect: VideoAspectMode = .fit
    @Published var showOSD: Bool = true
    @Published var position: Double = 0
    @Published var duration: Double = 0
    @Published var bufferAhead: Double = 0
    @Published var audioTracks: [TrackChoice] = []
    @Published var subtitleTracks: [TrackChoice] = []
    @Published var selectedAudioID: String = "auto"
    @Published var selectedSubtitleID: String = "off"
    @Published var isLive: Bool = true
    @Published var candidateCount: Int = 1
    @Published var activeIndex: Int = 0
    @Published var lastEvent: String = "Lecture"

    private var candidates: [String] = []
    private var autoFailover = true
    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var bufferObservation: NSKeyValueObservation?
    private var stallWatchdog: Task<Void, Never>?
    private var osdTask: Task<Void, Never>?
    var osdDuration: Double = 4
    var onContentEnded: (() -> Void)?

    init() {
        player.actionAtItemEnd = .pause
        addTimeObserver()
    }

    // MARK: Lecture

    func load(title: String, subtitle: String, urls: [String], resumeAt: Double, isLive: Bool, autoFailover: Bool, aspect: VideoAspectMode) {
        self.title = title
        self.subtitle = subtitle
        self.candidates = urls.filter { !$0.isEmpty }
        self.activeIndex = 0
        self.candidateCount = max(candidates.count, 1)
        self.autoFailover = autoFailover
        self.isLive = isLive
        self.aspect = aspect
        self.errorText = nil
        self.position = resumeAt
        self.duration = 0

        guard let first = candidates.first, let url = URL(string: first) else {
            errorText = "Adresse de flux invalide."
            return
        }
        start(url: url, resumeAt: resumeAt)
    }

    private func start(url: URL, resumeAt: Double) {
        statusObservation = nil
        bufferObservation = nil
        let asset = AVURLAsset(url: url, options: [
            "AVURLAssetHTTPHeaderFieldsKey": ["User-Agent": "HAIZER/2.0"]
        ])
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = 6
        player.replaceCurrentItem(with: item)

        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            Task { @MainActor in
                guard let self else { return }
                switch item.status {
                case .readyToPlay:
                    self.isBuffering = false
                    self.lastEvent = "Lecture"
                    if resumeAt > 5, !self.isLive {
                        await self.player.seek(to: CMTime(seconds: resumeAt, preferredTimescale: 600))
                    }
                    self.player.play()
                    self.isPlaying = true
                    self.loadTracks(from: item)
                    self.startStallWatchdog()
                case .failed:
                    self.handleFailure(item.error?.localizedDescription ?? "Flux indisponible")
                default:
                    self.isBuffering = true
                }
            }
        }

        bufferObservation = item.observe(\.isPlaybackLikelyToKeepUp, options: [.new]) { [weak self] item, _ in
            Task { @MainActor in
                self?.isBuffering = !item.isPlaybackLikelyToKeepUp
            }
        }

        isBuffering = true
        play()
        scheduleOSDHide()
    }

    func play() {
        player.play()
        isPlaying = true
        lastEvent = "Lecture"
    }

    func pause() {
        player.pause()
        isPlaying = false
        lastEvent = "En pause"
        showOSD = true
    }

    func togglePlayPause() {
        if isPlaying { pause() } else { play() }
    }

    func seek(by seconds: Double) {
        guard !isLive else { return }
        let target = max(0, position + seconds)
        showOSD = true
        Task { await player.seek(to: CMTime(seconds: target, preferredTimescale: 600)) }
    }

    func seek(to seconds: Double) {
        guard !isLive else { return }
        Task { await player.seek(to: CMTime(seconds: max(0, seconds), preferredTimescale: 600)) }
    }

    // MARK: Bascule de source (anti-coupure)

    func switchToNextCandidate() {
        guard candidates.count > 1 else {
            lastEvent = "Aucun flux de secours"
            return
        }
        activeIndex = (activeIndex + 1) % candidates.count
        guard let url = URL(string: candidates[activeIndex]) else { return }
        lastEvent = "Secours \(activeIndex + 1)/\(candidates.count)"
        errorText = nil
        start(url: url, resumeAt: position)
    }

    func reload() {
        guard let url = URL(string: candidates[max(0, min(activeIndex, candidates.count - 1))]) else { return }
        lastEvent = "Rechargement"
        errorText = nil
        start(url: url, resumeAt: position)
    }

    private func handleFailure(_ message: String) {
        if autoFailover, candidates.count > 1, activeIndex < candidates.count - 1 {
            activeIndex += 1
            if let url = URL(string: candidates[activeIndex]) {
                lastEvent = "Bascule secours \(activeIndex + 1)/\(candidates.count)"
                start(url: url, resumeAt: position)
                return
            }
        }
        isBuffering = false
        isPlaying = false
        errorText = message
        lastEvent = "Erreur"
    }

    private func startStallWatchdog() {
        stallWatchdog?.cancel()
        stallWatchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                guard let self else { return }
                if self.isBuffering, self.autoFailover, self.candidates.count > 1 {
                    self.switchToNextCandidate()
                }
            }
        }
    }

    // MARK: Suivi du temps

    private func addTimeObserver() {
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 1, preferredTimescale: 600), queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self else { return }
                self.position = time.seconds
                if let item = self.player.currentItem {
                    self.duration = item.duration.seconds
                    let ahead = item.loadedTimeRanges
                        .map { $0.timeRangeValue }
                        .map { CMTimeGetSeconds($0.start) + CMTimeGetSeconds($0.duration) - time.seconds }
                        .max() ?? 0
                    self.bufferAhead = max(0, ahead)
                }
                if self.showOSD { self.scheduleOSDHide() }
            }
        }
        NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.isPlaying = false
                self?.lastEvent = "Fin de lecture"
                self?.onContentEnded?()
            }
        }
    }

    // MARK: OSD

    func scheduleOSDHide() {
        osdTask?.cancel()
        osdTask = Task { [weak self] in
            let delay = UInt64(max(2, self?.osdDuration ?? 4) * 1_000_000_000)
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
        var subs: [TrackChoice] = [TrackChoice(id: "off", label: "Désactivés", language: "")]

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
        guard let item = player.currentItem,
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
        guard let item = player.currentItem,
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

    func stop() {
        stallWatchdog?.cancel()
        player.pause()
        player.replaceCurrentItem(with: nil)
    }
}
