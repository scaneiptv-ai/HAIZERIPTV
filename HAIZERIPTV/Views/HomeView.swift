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
    private var films: [MediaItem] { model.items(kind: .vod) }
    private var series: [MediaItem] { model.items(kind: .series) }

    private var resumeItem: MediaItem? {
        if let id = settings.settings.lastChannelID, let item = model.item(id: id) { return item }
        if let first = library.data.recents.first, let item = model.item(id: first.id) { return item }
        return live.first
    }

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()

            VStack(alignment: .leading, spacing: 24) {
                topBar

                HStack(spacing: 18) {
                    resumeCard.frame(maxWidth: .infinity)
                    nowPlayingCard.frame(maxWidth: .infinity)
                    sourceCard.frame(maxWidth: .infinity)
                }
                .frame(height: 292)

                HStack(spacing: 16) {
                    tile("live", "LIVE TV", "tv.fill", Palette.focusCyan) { onNavigate(.live) }
                    tile("vod", "VOD", "play.fill", Palette.textPrimary) { onNavigate(.vod) }
                    tile("series", "SÉRIES", "film.fill", Palette.textPrimary) { onNavigate(.series) }
                    tile("fav", "FAVORIS &\nRÉCENTS", "star.fill", Palette.textPrimary) { onNavigate(.favorites) }
                    tile("sources", "SOURCES", "chevron.left.forwardslash.chevron.right", Palette.textPrimary) { onNavigate(.sources) }
                    tile("settings", "RÉGLAGES", "gearshape.fill", Palette.textPrimary) { onNavigate(.settings) }
                }
                .frame(height: 186)

                Spacer(minLength: 0)

                HStack {
                    if settings.activeSource == nil {
                        Text("Ajoute une source : OK sur SOURCES")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Palette.amberBright)
                    } else if model.isLoading {
                        HStack(spacing: 8) {
                            ProgressView().scaleEffect(0.6)
                            Text("Synchronisation…").font(.system(size: 14)).foregroundStyle(Palette.textMuted)
                        }
                    } else if let error = model.errorMessage {
                        Text(error).font(.system(size: 14)).foregroundStyle(Palette.rose).lineLimit(1)
                    }
                    Spacer()
                    Text("\(live.count) chaînes · \(films.count) films · \(series.count) séries")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Palette.textMuted)
                }
            }
            .padding(.horizontal, 54)
            .padding(.top, 34)
            .padding(.bottom, 22)

            if showStreamInfo {
                streamInfoOverlay
            }
        }
        .navigationTitle("")
    }

    // MARK: Barre haute

    private var topBar: some View {
        HStack(spacing: 14) {
            HStack(spacing: 3) {
                Text("HAIZER").font(.system(size: 28, weight: .black)).foregroundStyle(Palette.textPrimary)
                Text("IPTV").font(.system(size: 28, weight: .black)).foregroundStyle(Palette.focusCyan)
            }

            Text("GOOGLE TV")
                .font(.system(size: 13, weight: .heavy))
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
                Text("Anti-Coupure").font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Palette.textPrimary)
                Text(settings.settings.autoFailover ? "ON" : "OFF")
                    .font(.system(size: 13, weight: .heavy))
                    .foregroundStyle(Palette.focusPillText)
                    .padding(.horizontal, 9).padding(.vertical, 3)
                    .background(Palette.focusCyan, in: Capsule())
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(Color(hex: 0x16243D).opacity(0.92), in: Capsule())
            .overlay(Capsule().stroke(Color(hex: 0x2E4568), lineWidth: 1))
        }
        .buttonStyle(.card)
    }

    // MARK: Cartes du haut

    private var resumeCard: some View {
        Button {
            if let item = resumeItem { onPlay(item) }
        } label: {
            VStack(spacing: 12) {
                Image(systemName: "play.fill")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(Palette.textPrimary)
                    .frame(width: 84, height: 84)
                    .background(Circle().fill(Color(hex: 0x1B2E4D).opacity(0.9)))
                    .overlay(Circle().stroke(Palette.textMuted.opacity(0.4), lineWidth: 2))

                Text("REPRENDRE DIRECT")
                    .font(.system(size: 20, weight: .heavy))
                    .foregroundStyle(Palette.textPrimary)
                Text(resumeItem.map { "Continuez à regarder \($0.name)" } ?? "Aucune lecture en cours")
                    .font(.system(size: 15))
                    .foregroundStyle(Palette.textSecondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let item = resumeItem {
                    Text(resumeTime(item))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Palette.textMuted)
                    TVProgressBar(value: progressOf(item))
                }
            }
            .padding(20)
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
                    .font(.system(size: 15)).foregroundStyle(Palette.textMuted)
                    .frame(maxWidth: .infinity)
                Spacer()
            } else {
                ForEach(Array(live.prefix(4))) { item in
                    Button { onPlay(item) } label: {
                        HStack(spacing: 12) {
                            MediaLogo(url: item.logo, name: item.name, size: CGSize(width: 62, height: 46))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.name)
                                    .font(.system(size: 17, weight: .bold))
                                    .foregroundStyle(Palette.textPrimary)
                                    .lineLimit(1)
                                Text(item.currentProgram.isEmpty ? "now: en direct" : "now: \(item.currentProgram)")
                                    .font(.system(size: 13))
                                    .foregroundStyle(Palette.textMuted)
                                    .lineLimit(1)
                                TVProgressBar(value: 0.35, height: 4)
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
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(cardBackground)
    }

    private var sourceCard: some View {
        VStack(spacing: 10) {
            Text("X")
                .font(.system(size: 32, weight: .black))
                .foregroundStyle(Palette.textPrimary)
                .frame(width: 64, height: 64)
                .background(RoundedRectangle(cornerRadius: 16).fill(Color(hex: 0x1B2E4D)))
            Text("XTREAM READY")
                .font(.system(size: 20, weight: .heavy))
                .foregroundStyle(Palette.textPrimary)
            HStack(spacing: 7) {
                Image(systemName: settings.activeSource == nil ? "xmark.circle.fill" : "checkmark.circle.fill")
                    .font(.system(size: 15, weight: .bold))
                Text(settings.activeSource == nil ? "Non connecté" : "Connecté")
                    .font(.system(size: 15, weight: .semibold))
            }
            .foregroundStyle(settings.activeSource == nil ? Palette.rose : Palette.emerald)

            Text("Source: \(settings.activeSource?.kind.title ?? "—")")
                .font(.system(size: 14)).foregroundStyle(Palette.textSecondary).lineLimit(1)
            Text("Playlist: \(live.count + films.count + series.count) ch")
                .font(.system(size: 14)).foregroundStyle(Palette.textMuted)
            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(cardBackground)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 20)
            .fill(
                LinearGradient(
                    colors: [Color(hex: 0x14304F).opacity(0.95), Color(hex: 0x0A1B33).opacity(0.95)],
                    startPoint: .top, endPoint: .bottom
                )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20)
                    .stroke(Color(hex: 0x2B4A73).opacity(0.7), lineWidth: 1)
            )
    }

    // MARK: Tuiles

    private func tile(_ id: String, _ label: String, _ icon: String, _ iconColor: Color,
                      action: @escaping () -> Void) -> some View {
        let isFocused = focusedTile == id
        return Button(action: action) {
            VStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(iconColor)
                Text(label)
                    .font(.system(size: 17, weight: .heavy))
                    .foregroundStyle(Palette.textPrimary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 22)
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: 0x1C3350).opacity(0.95), Color(hex: 0x0B1B33).opacity(0.95)],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 22)
                    .stroke(isFocused ? Palette.focusCyan : Color(hex: 0x2B4A73).opacity(0.6),
                            lineWidth: isFocused ? 3 : 1)
            )
            .shadow(color: isFocused ? Palette.focusCyan.opacity(0.45) : .clear, radius: 18)
        }
        .buttonStyle(.plain)
        .focused($focusedTile, equals: id)
    }

    // MARK: Superposition infos flux

    private var streamInfoOverlay: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14) {
                Text("FLUX EN COURS")
                    .font(.system(size: 18, weight: .heavy)).foregroundStyle(Palette.focusCyan)
                Text(resumeItem?.name ?? "—")
                    .font(.system(size: 24, weight: .bold)).foregroundStyle(Palette.textPrimary)
                Text(resumeItem?.url ?? "Aucune URL")
                    .font(.system(size: 15, design: .monospaced))
                    .foregroundStyle(Palette.textSecondary)
                    .lineLimit(4)
                if let backups = resumeItem?.backups, !backups.isEmpty {
                    Text("\(backups.count) flux de secours disponibles")
                        .font(.system(size: 14)).foregroundStyle(Palette.textMuted)
                }
                Button("Fermer") { showStreamInfo = false }
                    .buttonStyle(.card)
                    .padding(.top, 6)
            }
            .padding(28)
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
