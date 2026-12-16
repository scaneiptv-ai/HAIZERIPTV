import SwiftUI
import Combine

/// Accueil — reproduction de la maquette « iptv » (Android TV) :
/// logo + chevron ambre, horloge à droite, puis une rangée de grandes
/// vignettes (LIVE TV · VOD · SÉRIES · SOURCE · RÉGLAGE) que la télécommande
/// parcourt horizontalement. La vignette sélectionnée reçoit un cadre blanc.
struct HomeHubView: View {

    @ObservedObject var model: AppModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore

    var onNavigate: (Route) -> Void
    var onPlay: (MediaItem) -> Void

    @State private var now = Date()
    @FocusState private var focusedTile: String?

    private let clock = Timer.publish(every: 20, on: .main, in: .common).autoconnect()

    // MARK: Modèle de vignette

    private struct Tile: Identifiable {
        let id: String
        let title: String
        let symbol: String
        let route: Route
        let usesArtwork: Bool
    }

    private var tiles: [Tile] {
        [
            Tile(id: "live", title: "LIVE TV", symbol: "tv", route: .liveAt(""), usesArtwork: true),
            Tile(id: "vod", title: "VOD", symbol: "play.rectangle", route: .vod, usesArtwork: true),
            Tile(id: "series", title: "SÉRIES", symbol: "rectangle.stack", route: .series, usesArtwork: true),
            Tile(id: "sources", title: "SOURCE", symbol: "externaldrive.connected.to.line.below",
                 route: .sources, usesArtwork: false),
            Tile(id: "settings", title: "RÉGLAGE", symbol: "slider.horizontal.3",
                 route: .settings, usesArtwork: false)
        ]
    }

    var body: some View {
        ZStack {
            background

            VStack(alignment: .leading, spacing: 22) {
                header
                    .frame(height: 88)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 26) {
                        ForEach(tiles) { tile in
                            tileView(tile)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 14)
                }

                Spacer(minLength: 0)

                footer
                    .frame(height: 40)
            }
            .padding(.horizontal, 56)
            .padding(.top, 38)
            .padding(.bottom, 26)
        }
        .navigationTitle("")
        .defaultFocus($focusedTile, "live")
        .onReceive(clock) { value in now = value }
    }

    // MARK: Fond

    private var background: some View {
        ZStack {
            LinearGradient(
                stops: [
                    .init(color: Color(hex: 0x2A78E8), location: 0.0),
                    .init(color: Color(hex: 0x1150B4), location: 0.42),
                    .init(color: Color(hex: 0x0A2F76), location: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(colors: [Color(hex: 0x7FB6FF).opacity(0.55), .clear],
                           center: .init(x: 0.12, y: 0.05), startRadius: 10, endRadius: 950)
            RadialGradient(colors: [Color(hex: 0x0A2560).opacity(0.65), .clear],
                           center: .init(x: 0.92, y: 1.0), startRadius: 20, endRadius: 900)
        }
        .ignoresSafeArea()
    }

    // MARK: Barre haute

    private var header: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Text("iptv")
                    .font(.system(size: 42, weight: .semibold))
                    .foregroundStyle(.white)
                Image(systemName: "chevron.right.2")
                    .font(.system(size: 30, weight: .black))
                    .foregroundStyle(Palette.amberBright)
            }
            .shadow(color: .black.opacity(0.3), radius: 3, y: 2)

            Spacer()

            Text(timeText)
                .font(.system(size: 44, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 8)
    }

    // MARK: Vignettes

    private func tileView(_ tile: Tile) -> some View {
        let isFocused = focusedTile == tile.id
        return Button {
            onNavigate(tile.route)
        } label: {
            ZStack(alignment: .bottom) {
                artwork(for: tile)

                LinearGradient(colors: [.clear, Color(hex: 0x02091B).opacity(0.9)],
                               startPoint: .center, endPoint: .bottom)

                Text(tile.title)
                    .font(.system(size: 34, weight: .semibold))
                    .kerning(1.2)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 26)
                    .shadow(color: .black.opacity(0.55), radius: 6, y: 2)
            }
            .frame(width: 640, height: 420)
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .overlay(
                RoundedRectangle(cornerRadius: 18)
                    .strokeBorder(Color.white, lineWidth: isFocused ? 6 : 0)
            )
            .shadow(color: .black.opacity(0.45), radius: 14, y: 8)
            .scaleEffect(isFocused ? 1.03 : 1)
            .animation(.easeOut(duration: 0.12), value: isFocused)
        }
        .buttonStyle(.plain)
        .focused($focusedTile, equals: tile.id)
    }

    @ViewBuilder
    private func artwork(for tile: Tile) -> some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x1E6BF1), Color(hex: 0x061B47)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)

            if tile.usesArtwork, let url = artworkURL(for: tile.id), !url.isEmpty {
                RemoteImage(url: url, contentMode: .fill)
                    .opacity(0.95)
            } else {
                Image(systemName: tile.symbol)
                    .font(.system(size: 92, weight: .light))
                    .foregroundStyle(Color.white.opacity(0.92))
            }
        }
    }

    private func artworkURL(for key: String) -> String? {
        switch key {
        case "live":
            return model.filtered(kind: .live,
                                  sort: settings.settings.sortMode,
                                  radio: settings.settings.tvRadio).first?.logo
        case "vod":
            return model.filtered(kind: .vod).first?.logo
        case "series":
            return model.filtered(kind: .series).first?.logo
        default:
            return nil
        }
    }

    // MARK: Pied

    private var footer: some View {
        HStack {
            if settings.activeSource == nil {
                Text("Ajoute une source : OK sur SOURCE")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Palette.amberBright)
            } else if model.isLoading {
                HStack(spacing: 10) {
                    ProgressView().scaleEffect(0.9)
                    Text("Synchronisation…")
                        .font(.system(size: 20))
                        .foregroundStyle(.white.opacity(0.9))
                }
            } else if let error = model.errorMessage {
                Text(error)
                    .font(.system(size: 19))
                    .foregroundStyle(Palette.rose)
                    .lineLimit(1)
            } else {
                Text(settings.activeSource?.displayName ?? "")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)
            }

            Spacer()

            Text("\(liveCount) chaînes · \(filmCount) films · \(seriesCount) séries")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white.opacity(0.95))
        }
    }

    // MARK: Compteurs et horloge

    private var liveCount: Int {
        model.filtered(kind: .live, sort: settings.settings.sortMode, radio: settings.settings.tvRadio).count
    }

    private var filmCount: Int { model.filtered(kind: .vod).count }

    private var seriesCount: Int { model.filtered(kind: .series).count }

    private var timeText: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: now)
    }
}
