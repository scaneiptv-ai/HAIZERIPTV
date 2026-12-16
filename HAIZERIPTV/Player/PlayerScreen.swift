import AVKit
import SwiftUI

// MARK: - Surface vidéo (AVPlayerLayer, sans contrôles système)

final class PlayerUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

struct PlayerSurface: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerUIView {
        let view = PlayerUIView()
        view.backgroundColor = .black
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ uiView: PlayerUIView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
    }
}

// MARK: - Écran de lecture

struct PlayerScreen: View {
    let channels: [Channel]
    let startIndex: Int
    let source: SourceConfig?

    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = PlayerModel()
    @State private var showZapping = false

    var body: some View {
        let errorText = model.errorText

        ZStack {
            Color.black.ignoresSafeArea()
            PlayerSurface(player: model.player).ignoresSafeArea()

            if model.busy && errorText == nil {
                VStack(spacing: 18) {
                    ProgressView()
                    Text("Connexion au flux…").font(.caption)
                }
                .padding(44)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26))
            }

            if let errorText {
                VStack(spacing: 18) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 42))
                        .foregroundStyle(.orange)
                    Text(errorText)
                        .font(.callout)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 820)
                    Text("Haut / bas : zapping · Menu : retour · Relancer avec la touche Lecture")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(44)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28))
            }

            if model.osdVisible && errorText == nil {
                osd
            }

            if showZapping {
                ZappingOverlay(
                    channels: model.channels,
                    currentID: model.channel?.id,
                    onSelect: { channel in
                        showZapping = false
                        model.play(channel: channel)
                    },
                    onClose: { showZapping = false }
                )
                .transition(.opacity)
            }
        }
        .focusable()
        .onMoveCommand { direction in handleMove(direction) }
        .onPlayPauseCommand { perform(settings.action(for: .playPause)) }
        .onExitCommand { perform(settings.action(for: .menu)) }
        .onTapGesture { perform(settings.action(for: .select)) }
        .onLongPressGesture(minimumDuration: 0.7) { perform(settings.action(for: .selectLong)) }
        .onAppear {
            model.start(channels: channels, index: startIndex, source: source)
            model.flashOSD(duration: settings.settings.osdDuration)
        }
        .onDisappear { model.stop() }
    }

    // MARK: OSD

    private var osd: some View {
        VStack {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("HAIZER IPTV")
                        .font(.caption2.bold())
                        .tracking(3)
                        .foregroundStyle(.green)
                    Text(model.channel?.name ?? "—")
                        .font(.title3.bold())
                        .lineLimit(1)
                    Text(model.channel?.group ?? "")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))

                Spacer()

                Text("\(model.index + 1) / \(model.channels.count)")
                    .font(.caption.monospacedDigit())
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(.ultraThinMaterial, in: Capsule())
            }
            Spacer()
            HStack(spacing: 26) {
                Label(model.isPlaying ? "Lecture" : "Pause", systemImage: model.isPlaying ? "play.fill" : "pause.fill")
                Label(model.isMuted ? "Muet" : "Son", systemImage: model.isMuted ? "speaker.slash" : "speaker.wave.2")
                Spacer()
                Text("Flèches : zapping / avance · Menu : retour")
                    .foregroundStyle(.secondary)
            }
            .font(.caption)
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
        }
        .padding(48)
        .allowsHitTesting(false)
    }

    // MARK: Télécommande

    private func handleMove(_ direction: MoveCommandDirection) {
        switch direction {
        case .up: perform(settings.action(for: .up))
        case .down: perform(settings.action(for: .down))
        case .left: perform(settings.action(for: .left))
        case .right: perform(settings.action(for: .right))
        default: break
        }
    }

    private func perform(_ action: RemoteAction) {
        switch action {
        case .none:
            break
        case .channelUp:
            model.next()
        case .channelDown:
            model.previous()
        case .seekForward:
            model.seek(30)
        case .seekBackward:
            model.seek(-30)
        case .volumeUp:
            model.changeVolume(0.1)
        case .volumeDown:
            model.changeVolume(-0.1)
        case .togglePlayPause:
            model.togglePlayPause()
        case .toggleMute:
            model.toggleMute()
        case .toggleOSD, .showInfo:
            model.toggleOSD()
        case .reload:
            model.reload()
        case .openZapping, .openGuide, .openFavorites, .openSearch:
            showZapping = true
        case .openSources, .openSettings, .openRemote, .back:
            dismiss()
        }
    }
}

// MARK: - Zapping

struct ZappingOverlay: View {
    let channels: [Channel]
    let currentID: String?
    let onSelect: (Channel) -> Void
    let onClose: () -> Void

    private let columns = [GridItem(.adaptive(minimum: 300), spacing: 18)]

    var body: some View {
        ZStack {
            Color.black.opacity(0.92).ignoresSafeArea()

            VStack(alignment: .leading, spacing: 22) {
                HStack {
                    Text("Zapping")
                        .font(.title2.bold())
                    Spacer()
                    Text("\(channels.count) chaînes")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 70)

                ScrollView {
                    LazyVGrid(columns: columns, spacing: 18) {
                        ForEach(channels) { channel in
                            Button {
                                onSelect(channel)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "tv")
                                        .font(.system(size: 20))
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(channel.name)
                                            .font(.callout)
                                            .lineLimit(1)
                                        Text(channel.group)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                    if channel.id == currentID {
                                        Image(systemName: "dot.radiowaves.left.and.right")
                                    }
                                }
                                .padding(14)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.card)
                        }
                    }
                    .padding(.horizontal, 60)
                    .padding(.vertical, 10)
                }
            }
            .padding(.vertical, 50)
        }
        .onExitCommand { onClose() }
    }
}
