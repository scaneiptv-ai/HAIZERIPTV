import AVFoundation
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
        uiView.playerLayer.player = player
        uiView.apply(aspect)
    }
}

final class PlayerUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
    }

    required init?(coder: NSCoder) { fatalError() }

    func apply(_ aspect: VideoAspectMode) {
        switch aspect {
        case .fit: playerLayer.videoGravity = .resizeAspect
        case .fill: playerLayer.videoGravity = .resizeAspectFill
        case .zoom: playerLayer.videoGravity = .resizeAspectFill
        }
    }
}

// MARK: - Écran de lecture

struct PlayerScreen: View {

    @ObservedObject var model: PlayerModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore

    let item: MediaItem
    let urls: [String]
    let resumeAt: Double
    var onClose: () -> Void
    var onPrevChannel: () -> Void
    var onNextChannel: () -> Void
    var onLastChannel: () -> Void
    var onJumpToNumber: (Int) -> Void

    @State private var panel: Panel? = nil
    @State private var showKeypad = false
    @State private var sleepTask: Task<Void, Never>? = nil

    enum Panel: String, Identifiable {
        case controls, audio, subtitles
        var id: String { rawValue }
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            PlayerSurface(player: model.player, aspect: model.aspect)
                .ignoresSafeArea()

            if model.showOSD, panel == nil {
                osd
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
        .animation(.easeInOut(duration: 0.18), value: panel)
        .focusable(true)
        .onAppear {
            model.osdDuration = settings.settings.osdDuration
            startPlayback()
            startSleepTimerIfNeeded()
        }
        .onChange(of: item.id) { _, _ in
            startPlayback()
        }
        .onDisappear {
            sleepTask?.cancel()
            saveProgress()
            model.stop()
            NotificationCenter.default.post(name: .haizerPlayerClosed, object: nil)
        }
        .onExitCommand {
            if panel != nil { panel = nil } else { onClose() }
        }
        .onPlayPauseCommand {
            model.togglePlayPause()
            model.bumpOSD()
        }
        .onMoveCommand { direction in
            guard panel == nil else { return }
            var button: RemoteButton? = nil
            switch direction {
            case .up: button = .up
            case .down: button = .down
            case .left: button = .left
            case .right: button = .right
            default: button = nil
            }
            guard let button else { return }
            switch settings.action(for: button) {
            case .channelUp: onNextChannel()
            case .channelDown: onPrevChannel()
            case .lastChannel: onLastChannel()
            case .openKeypad: showKeypad = true
            case .seekForward: model.seek(by: 30)
            case .seekBackward: model.seek(by: -30)
            default: model.bumpOSD()
            }
        }
        .onLongPressGesture(minimumDuration: 0.7) {
            panel = .controls
        }
    }

    // MARK: OSD

    private var osd: some View {
        VStack {
            if !model.isLive {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(model.title)
                        .font(.system(size: 38, weight: .bold))
                        .foregroundStyle(.white)
                    if !model.subtitle.isEmpty {
                        Text(model.subtitle)
                            .font(.system(size: 24))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    HStack(spacing: 12) {
                        if model.isLive {
                            Text("DIRECT")
                                .font(.system(size: 18, weight: .heavy))
                                .padding(.horizontal, 10).padding(.vertical, 4)
                                .background(Color.red.opacity(0.85), in: Capsule())
                        }
                        if model.candidateCount > 1 {
                            Label("\(model.activeIndex + 1)/\(model.candidateCount) flux", systemImage: "antenna.radiowaves.left.and.right")
                                .font(.system(size: 18, weight: .medium))
                                .foregroundStyle(.white.opacity(0.75))
                        }
                        if model.isBuffering {
                            Label("Mise en tampon", systemImage: "clock.arrow.circlepath")
                                .font(.system(size: 18, weight: .medium))
                                .foregroundStyle(.orange)
                        }
                        if model.bufferAhead > 0 {
                            Text("Tampon \(Int(model.bufferAhead)) s")
                                .font(.system(size: 18, weight: .medium))
                                .foregroundStyle(.white.opacity(0.6))
                        }
                    }
                }
                Spacer()
                if library.isFavorite(item.id) {
                    Image(systemName: "star.fill").font(.system(size: 30)).foregroundStyle(.yellow)
                }
            }
            .padding(.horizontal, 70)
            .padding(.top, 50)
            }

            Spacer()

            if model.isLive {
                liveInfoBar
                    .padding(.horizontal, 64)
                    .padding(.bottom, 44)
            } else {
            VStack(spacing: 10) {
                if !model.isLive, model.duration > 0 {
                    VStack(spacing: 6) {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(.white.opacity(0.25)).frame(height: 8)
                                Capsule().fill(.white)
                                    .frame(width: max(0, min(geo.size.width, geo.size.width * model.position / max(model.duration, 1))), height: 8)
                            }
                        }
                        .frame(height: 8)
                        HStack {
                            Text(timeString(model.position))
                            Spacer()
                            Text("-" + timeString(max(0, model.duration - model.position)))
                        }
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(.white.opacity(0.8))
                    }
                    .padding(.bottom, 6)
                }
                HStack(spacing: 28) {
                    hint("▲▼", "Zapper")
                    hint("◀ ▶", model.isLive ? "Info" : "± 30 s")
                    hint("OK", model.isPlaying ? "Pause" : "Lecture")
                    hint("Maintenir OK", "Options")
                    hint("Menu", "Retour")
                }
            }
            .padding(.horizontal, 70)
            .padding(.bottom, 46)
            }
        }
        .background(
            LinearGradient(colors: [.black.opacity(0.65), .clear, .clear, .black.opacity(0.7)],
                           startPoint: .top, endPoint: .bottom)
        )
    }

    /// Bordure basse du plein écran : toutes les infos de la chaîne et l'EPG.
    /// Elle suit la temporisation de l'OSD et disparaît donc toute seule.
    private var liveInfoBar: some View {
        HStack(alignment: .center, spacing: 24) {
            MediaLogo(url: item.logo, name: item.name, size: CGSize(width: 104, height: 70))

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 12) {
                    if !item.displayNumber.isEmpty {
                        Text(item.displayNumber)
                            .font(.system(size: 28, weight: .heavy))
                            .foregroundStyle(Palette.focusCyan)
                    }
                    Text(item.name)
                        .font(.system(size: 38, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text("DIRECT")
                        .font(.system(size: 17, weight: .heavy))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Color.red.opacity(0.9), in: Capsule())
                }
                HStack(spacing: 12) {
                    if !item.category.isEmpty {
                        Text(item.category)
                            .font(.system(size: 21))
                            .foregroundStyle(.white.opacity(0.75))
                            .lineLimit(1)
                    }
                    if model.candidateCount > 1 {
                        Text("flux \(model.activeIndex + 1)/\(model.candidateCount)")
                            .font(.system(size: 19))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    if model.isBuffering {
                        Text("mise en tampon")
                            .font(.system(size: 19))
                            .foregroundStyle(.orange)
                    }
                }
            }

            Spacer(minLength: 20)

            VStack(alignment: .leading, spacing: 6) {
                Text("MAINTENANT")
                    .font(.system(size: 15, weight: .heavy))
                    .foregroundStyle(.white.opacity(0.55))
                Text(item.currentProgram.isEmpty ? "Programme non communiqué" : item.currentProgram)
                    .font(.system(size: 25, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if let start = item.epgStart, let end = item.epgEnd, end > start {
                    TVProgressBar(value: min(1, max(0, Date().timeIntervalSince(start) / end.timeIntervalSince(start))),
                                  height: 7)
                    Text("\(clockText(start)) – \(clockText(end))")
                        .font(.system(size: 18))
                        .foregroundStyle(.white.opacity(0.7))
                }
                if !item.nextProgram.isEmpty {
                    Text("À suivre : \(item.nextProgram)")
                        .font(.system(size: 19))
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                }
            }
            .frame(width: 560, alignment: .leading)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 20)
        .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(.white.opacity(0.14), lineWidth: 1))
    }

    private func clockText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    private func hint(_ keys: String, _ label: String) -> some View {
        HStack(spacing: 8) {
            Text(keys)
                .font(.system(size: 18, weight: .bold))
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 8))
            Text(label)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(.white.opacity(0.75))
        }
    }

    // MARK: Panneaux

    @ViewBuilder
    private func panelOverlay(_ panel: Panel) -> some View {
        ZStack {
            Color.black.opacity(0.72).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 24) {
                Text(title(for: panel))
                    .font(.system(size: 34, weight: .bold))

                switch panel {
                case .controls:
                    VStack(spacing: 14) {
                        panelButton("Format : \(model.aspect.title)", "rectangle.on.rectangle") {
                            model.cycleAspect()
                        }
                        panelButton("Piste audio", "speaker.wave.2") { self.panel = .audio }
                        panelButton("Sous-titres", "captions.bubble") { self.panel = .subtitles }
                        panelButton(library.isFavorite(item.id) ? "Retirer des favoris" : "Ajouter aux favoris", "star") {
                            library.toggleFavorite(item)
                        }
                        if model.candidateCount > 1 {
                            panelButton("Flux de secours", "antenna.radiowaves.left.and.right") {
                                model.switchToNextCandidate()
                            }
                        }
                        panelButton("Pavé numérique", "square.grid.3x3.topleft.filled") {
                            self.panel = nil
                            self.showKeypad = true
                        }
                        panelButton("Dernière chaîne", "arrow.uturn.backward.circle") {
                            self.panel = nil
                            onLastChannel()
                        }
                        panelButton("Recharger le flux", "arrow.clockwise") { model.reload() }
                        panelButton("Fermer", "xmark") { self.panel = nil }
                    }
                case .audio:
                    ForEach(model.audioTracks) { track in
                        panelButton(track.label + (track.language.isEmpty ? "" : " · \(track.language)"),
                                    track.id == model.selectedAudioID ? "checkmark.circle.fill" : "circle") {
                            model.selectAudio(track)
                        }
                    }
                case .subtitles:
                    ForEach(model.subtitleTracks) { track in
                        panelButton(track.label + (track.language.isEmpty ? "" : " · \(track.language)"),
                                    track.id == model.selectedSubtitleID ? "checkmark.circle.fill" : "circle") {
                            model.selectSubtitle(track)
                        }
                    }
                }
            }
            .padding(50)
            .frame(width: 760, alignment: .leading)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26))
        }
    }

    private func title(for panel: Panel) -> String {
        switch panel {
        case .controls: return "Options de lecture"
        case .audio: return "Piste audio"
        case .subtitles: return "Sous-titres"
        }
    }

    private func panelButton(_ label: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.system(size: 22))
                Text(label).font(.system(size: 24, weight: .medium))
                Spacer()
            }
            .padding(.vertical, 12).padding(.horizontal, 18)
        }
        .buttonStyle(.card)
    }

    private func errorOverlay(_ message: String) -> some View {
        VStack(spacing: 18) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 54)).foregroundStyle(.orange)
            Text("Lecture impossible").font(.system(size: 32, weight: .bold))
            Text(message)
                .font(.system(size: 20))
                .foregroundStyle(.white.opacity(0.75))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 800)
            HStack(spacing: 20) {
                Button("Réessayer") { model.reload() }.buttonStyle(.card)
                if model.candidateCount > 1 {
                    Button("Flux de secours") { model.switchToNextCandidate() }.buttonStyle(.card)
                }
                Button("Retour") { onClose() }.buttonStyle(.card)
            }
        }
        .padding(50)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26))
    }

    // MARK: Divers

    private func timeString(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    private func startPlayback() {
        model.load(
            title: item.name,
            subtitle: item.currentProgram.isEmpty ? item.category : item.currentProgram,
            urls: urls,
            resumeAt: resumeAt,
            isLive: item.kind == .live,
            autoFailover: settings.settings.autoFailover,
            aspect: model.aspect
        )
    }

    private func saveProgress() {
        guard item.kind != .live, model.duration > 0 else { return }
        library.saveProgress(model.position, for: item.id, duration: model.duration)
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
