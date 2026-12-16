import SwiftUI

/// Accueil — disposition de la maquette Android TV :
/// barre haute, trois cartes (reprendre / en direct / source) puis 6 tuiles.
struct HomeHubView: View {

    @ObservedObject var model: AppModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore

    var onNavigate: (Route) -> Void
    var onPlay: (MediaItem) -> Void

    @FocusState private var focusedTile: String?
    @State private var showStreamInfo = false

    private var live: [MediaItem] {
        model.filtered(kind: .live, sort: settings.settings.sortMode, radio: settings.settings.tvRadio)
    }
    private var films: [MediaItem] { model.filtered(kind: .vod) }
    private var series: [MediaItem] { model.filtered(kind: .series) }

    private var resumeItem: MediaItem? {
        if let id = settings.settings.lastChannelID, let item = model.item(id: id) { return item }
        if let first = library.data.recents.first, let item = model.item(id: first.id) { return item }
        return live.first
    }

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()

            GeometryReader { geo in
                let h = geo.size.height
                VStack(alignment: .leading, spacing: 0) {
                    topBar
                    Spacer(minLength: 8)

                    HStack(spacing: 18) {
                        resumeCard
                        nowPlayingCard
                        sourceCard
                    }
                    .frame(height: max(250, h * 0.40))

                    Spacer(minLength: 12)

                    HStack(spacing: 16) {
                        tile("live", "LIVE TV", "tv.fill", Palette.focusCyan) { onNavigate(.live) }
                        tile("vod", "VOD", "play.fill", Palette.textPrimary) { onNavigate(.vod) }
                        tile("series", "SÉRIES", "film.fill", Palette.textPrimary) { onNavigate(.series) }
                        tile("fav", "FAVORIS &\nRÉCENTS", "star.fill", Palette.textPrimary) { onNavigate(.favorites) }
                        tile("sources", "SOURCES", "chevron.left.forwardslash.chevron.right", Palette.textPrimary) { onNavigate(.sources) }
                        tile("settings", "RÉGLAGES", "gearshape.fill", Palette.textPrimary) { onNavigate(.settings) }
                    }
                    .frame(height: max(160, h * 0.235))

                    Spacer(minLength: 6)
                    footer
                }
                .padding(.horizontal, 54)
                .padding(.top, 32)
                .padding(.bottom, 18)
            }

            if showStreamInfo { streamInfoOverlay }
        }
        .navigationTitle("")
    }

    private var footer: some View {
        HStack {
            if settings.activeSource == nil {
                Text("Ajoute une source : OK sur SOURCES")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Palette.amberBright)
            } else if model.isLoading {
                HStack(spacing: 8) {
                    ProgressView().scaleEffect(0.6)
                    Text("Synchronisation…").font(.system(size: 13)).foregroundStyle(Palette.textMuted)
                }
            } else if let error = model.errorMessage {
                Text(error).font(.system(size: 13)).foregroundStyle(Palette.rose).lineLimit(1)
            }
            Spacer()
            Text("\(live.count) chaînes · \(films.count) films · \(series.count) séries")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Palette.textMuted)
        }
    }

    // MARK: Barre haute

    private var topBar: some View {
        HStack(spacing: 14) {
            HStack(spacing: 3) {
                Text("HAIZER").font(.system(size: 27, weight: .black)).foregroundStyle(Palette.textPrimary)
                Text("IPTV").font(.system(size: 27, weight: .black)).foregroundStyle(Palette.focusCyan)
            }

            Text("GOOGLE TV")
                .font(.system(size: 12, weight: .heavy))
                .foregroundStyle(Palette.focusPillText)
                .padding(.horizontal, 12).padding(.vertical, 5)
                .background(Palette.focusCyan, in: Capsule())

            antiCoupurePill

            Spacer()

            TVPillButton(icon: "magnifyingglass", title: "Recherche") { onNavigate(.search) }
            TVPillButton(icon: "gearshape", title: "Réglages") { onNavigate(.settings) }
            TVPillButton(icon: "info.circle", title: "Flux") { showStreamInfo = true }
            TVClock()
        }
    }

    private var antiCoupurePill: some View {
        Button {
            settings.settings.autoFailover.toggle()
        } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(settings.settings.autoFailover ? Palette.emerald : Palette.rose)
                    .frame(width: 9, height: 9)
                Text("Anti-Coupure").font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Palette.textPrimary)
                Text(settings.settings.autoFailover ? "ON" : "OFF")
                    .font(.system(size: 12, weight: .heavy))
                    .foregroundStyle(Palette.focusPillText)
                    .padding(.horizontal, 9).padding(.vertical, 3)
                    .background(Palette.focusCyan, in: Capsule())
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Color(hex: 0x0E1B2E).opacity(0.9), in: Capsule())
            .overlay(Capsule().stroke(Color(hex: 0x2A3F5C), lineWidth: 1))
        }
        .buttonStyle(.card)
    }

    // MARK: Cartes du haut

    private var resumeCard: some View {
        Button {
            if let item = resumeItem { onPlay(item) }
        } label: {
            VStack(spacing: 10) {
                Spacer(minLength: 0)
                Image(systemName: "play.fill")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(Palette.textPrimary)
                    .frame(width: 76, height: 76)
                    .background(Circle().fill(Color(hex: 0x14263F).opacity(0.95)))
                    .overlay(Circle().stroke(Palette.textMuted.opacity(0.35), lineWidth: 1.5))

                Text("REPRENDRE DIRECT")
                    .font(.system(size: 19, weight: .heavy))
                    .foregroundStyle(Palette.textPrimary)
                Text(resumeItem.map { "Continuez à regarder \($0.name)" } ?? "Aucune lecture en cours")
                    .font(.system(size: 14))
                    .foregroundStyle(Palette.textSecondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let item = resumeItem {
                    HStack {
                        Text(resumeTime(item))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Palette.textMuted)
                        Spacer()
                        Text(item.category)
                            .font(.system(size: 12))
                            .foregroundStyle(Palette.textMuted)
                            .lineLimit(1)
                    }
                    TVProgressBar(value: progressOf(item))
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(cardBackground)
        }
        .buttonStyle(.card)
    }

    private var nowPlayingCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            if live.isEmpty {
                Spacer()
                Text("Aucune chaîne chargée")
                    .font(.system(size: 14)).foregroundStyle(Palette.textMuted)
                    .frame(maxWidth: .infinity)
                Spacer()
            } else {
                ForEach(Array(live.prefix(4))) { item in
                    Button { onPlay(item) } label: {
                        HStack(spacing: 12) {
                            MediaLogo(url: item.logo, name: item.name, size: CGSize(width: 64, height: 44))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.name)
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(Palette.textPrimary)
                                    .lineLimit(1)
                                Text(item.currentProgram.isEmpty ? "now: en direct" : "now: \(item.currentProgram)")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Palette.textMuted)
                                    .lineLimit(1)
                                TVProgressBar(value: 0.35, height: 3)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 3)
                    }
                    .buttonStyle(.card)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(cardBackground)
    }

    private var sourceCard: some View {
        VStack(spacing: 9) {
            Spacer(minLength: 0)
            Text("X")
                .font(.system(size: 30, weight: .black))
                .foregroundStyle(Palette.textPrimary)
                .frame(width: 62, height: 62)
                .background(RoundedRectangle(cornerRadius: 15).fill(Color(hex: 0x14263F)))
            Text("XTREAM READY")
                .font(.system(size: 19, weight: .heavy))
                .foregroundStyle(Palette.textPrimary)
            HStack(spacing: 7) {
                Image(systemName: settings.activeSource == nil ? "xmark.circle.fill" : "checkmark.circle.fill")
                    .font(.system(size: 14, weight: .bold))
                Text(settings.activeSource == nil ? "Non connecté" : "Connecté")
                    .font(.system(size: 14, weight: .semibold))
            }
            .foregroundStyle(settings.activeSource == nil ? Palette.rose : Palette.emerald)

            Text("Source: \(settings.activeSource?.kind.title ?? "—")")
                .font(.system(size: 13)).foregroundStyle(Palette.textSecondary).lineLimit(1)
            Text("Playlist: \(live.count + films.count + series.count) ch")
                .font(.system(size: 13)).foregroundStyle(Palette.textMuted)
            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(cardBackground)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 20)
            .fill(Color(hex: 0x0A1626).opacity(0.96))
            .overlay(
                RoundedRectangle(cornerRadius: 20)
                    .fill(
                        RadialGradient(
                            colors: [Color(hex: 0xC2761B).opacity(0.22), .clear],
                            center: .init(x: 0.5, y: 0.0),
                            startRadius: 4,
                            endRadius: 220
                        )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20)
                    .stroke(Color(hex: 0x27405F).opacity(0.85), lineWidth: 1)
            )
    }

    // MARK: Tuiles

    private func tile(_ id: String, _ label: String, _ icon: String, _ iconColor: Color,
                      action: @escaping () -> Void) -> some View {
        let isFocused = focusedTile == id
        return Button(action: action) {
            VStack(spacing: 10) {
                Spacer(minLength: 0)
                Image(systemName: icon)
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(isFocused ? Palette.focusCyan : iconColor)
                Text(label)
                    .font(.system(size: 16, weight: .heavy))
                    .foregroundStyle(Palette.textPrimary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 18)
                    .fill(Color(hex: 0x0A1626).opacity(0.96))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18)
                            .fill(
                                RadialGradient(
                                    colors: [Color(hex: 0xC2761B).opacity(0.20), .clear],
                                    center: .init(x: 0.5, y: 0.0),
                                    startRadius: 2,
                                    endRadius: 150
                                )
                            )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18)
                    .stroke(isFocused ? Palette.focusCyan : Color(hex: 0x27405F).opacity(0.8),
                            lineWidth: isFocused ? 2 : 1)
            )
            .shadow(color: isFocused ? Palette.focusCyan.opacity(0.35) : .clear, radius: 12)
            .scaleEffect(isFocused ? 1.03 : 1)
            .animation(.easeOut(duration: 0.14), value: isFocused)
        }
        .buttonStyle(.plain)
        .focused($focusedTile, equals: id)
    }

    // MARK: Superposition infos flux

    private var streamInfoOverlay: some View {
        ZStack {
            Color.black.opacity(0.65).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 12) {
                Text("FLUX EN COURS")
                    .font(.system(size: 17, weight: .heavy)).foregroundStyle(Palette.focusCyan)
                Text(resumeItem?.name ?? "—")
                    .font(.system(size: 22, weight: .bold)).foregroundStyle(Palette.textPrimary)
                Text(resumeItem?.url ?? "Aucune URL")
                    .font(.system(size: 14, design: .monospaced))
                    .foregroundStyle(Palette.textSecondary)
                    .lineLimit(4)
                if let backups = resumeItem?.backups, !backups.isEmpty {
                    Text("\(backups.count) flux de secours disponibles")
                        .font(.system(size: 13)).foregroundStyle(Palette.textMuted)
                }
                Button("Fermer") { showStreamInfo = false }
                    .buttonStyle(.card)
                    .padding(.top, 4)
            }
            .padding(26)
            .frame(width: 760, alignment: .leading)
            .glassPanel(radius: 22, strong: true)
        }
    }

    // MARK: Aides

    private func progressOf(_ item: MediaItem) -> Double {
        if let ref = library.data.recents.first(where: { $0.id == item.id }), ref.progress > 0 {
            return ref.progress
        }
        let seconds = library.progress(for: item.id)
        return seconds > 0 ? min(1, seconds / 5400) : 0
    }

    private func resumeTime(_ item: MediaItem) -> String {
        let seconds = library.progress(for: item.id)
        guard seconds > 2 else { return "—" }
        let total = Int(seconds)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}
