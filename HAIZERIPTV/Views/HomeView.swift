import SwiftUI
import Combine

/// Accueil — reproduction de la maquette « iptv » (Android TV) :
/// logo `iptv ›` + chevron ambre, horloge à droite, puis une rangée de grandes
/// vignettes photographiques (LIVE TV · VOD · SÉRIES · SOURCE · RÉGLAGE).
/// Chaque vignette = photo plein cadre + bandeau sombre avec le titre.
/// La vignette sélectionnée reçoit un cadre blanc et son titre passe en ambre.
struct HomeHubView: View {

    @ObservedObject var model: AppModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore

    var onNavigate: (Route) -> Void
    var onPlay: (MediaItem) -> Void

    @State private var now = Date()
    @FocusState private var focusedTile: String?

    private let clock = Timer.publish(every: 20, on: .main, in: .common).autoconnect()

    // MARK: - Géométrie (maquette 1920 x 1080)

    private let tileWidth: CGFloat = 690
    private let artHeight: CGFloat = 460
    private let bandHeight: CGFloat = 80
    private let gap: CGFloat = 80
    private let sideInset: CGFloat = 64

    // MARK: - Vignettes

    private struct Tile: Identifiable {
        let id: String
        let title: String
        let art: String
        /// Image embarquée dans Assets.xcassets (prioritaire sur l'URL).
        var asset: String? = nil
        let route: Route
    }

    private var tiles: [Tile] {
        [
            Tile(id: "live", title: "LIVE TV",
                 art: "https://sc02.alicdn.com/kf/Aa9e92f87af5446b8bb7e36545d23d057o.png",
                 route: .liveAt("")),
            Tile(id: "vod", title: "VOD",
                 art: "https://sc02.alicdn.com/kf/A352cb8a0f9bd4b89a1ae212d9552bcf5z.png",
                 route: .vod),
            Tile(id: "series", title: "SÉRIES",
                 art: "https://sc02.alicdn.com/kf/A49d27b7743a54fa791e7c910f5d990ees.png",
                 route: .series),
            Tile(id: "favorites", title: "FAVORIS",
                 art: "",
                 asset: "FavoritesArt",
                 route: .favorites),
            Tile(id: "search", title: "RECHERCHE",
                 art: "",
                 asset: "SearchArt",
                 route: .search),
            Tile(id: "sources", title: "SOURCE",
                 art: "https://sc02.alicdn.com/kf/A541338d2c4104a168d4ccee57424f594t.png",
                 route: .sources),
            Tile(id: "settings", title: "RÉGLAGE",
                 art: "https://sc02.alicdn.com/kf/A315db2ccd3a042de9304cf60dda805ffE.png",
                 route: .settings)
        ]
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            background

            VStack(alignment: .leading, spacing: 0) {
                header
                    .padding(.top, 34)
                    .padding(.horizontal, sideInset + 6)

                Spacer(minLength: 0).frame(height: 34)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: gap) {
                        ForEach(tiles) { tile in
                            tileView(tile)
                        }
                    }
                    .padding(.horizontal, sideInset + 6)
                    .padding(.vertical, 18)
                }
                .scrollClipDisabled()
                .focusSection()

                Spacer(minLength: 0)

                statusLine
                    .padding(.horizontal, sideInset + 6)
                    .padding(.bottom, 26)
            }
        }
        .navigationTitle("")
        .defaultFocus($focusedTile, "live")
        .onReceive(clock) { value in now = value }
    }

    // MARK: - Fond

    private var background: some View {
        ZStack {
            LinearGradient(
                stops: [
                    .init(color: Color(hex: 0x2E7BE8), location: 0.0),
                    .init(color: Color(hex: 0x1B5CC4), location: 0.38),
                    .init(color: Color(hex: 0x0D3A8C), location: 0.72),
                    .init(color: Color(hex: 0x082A6B), location: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(colors: [Color(hex: 0x8CC2FF).opacity(0.42), .clear],
                           center: .init(x: 0.10, y: -0.05), startRadius: 8, endRadius: 1100)
            RadialGradient(colors: [Color(hex: 0x041B4A).opacity(0.55), .clear],
                           center: .init(x: 0.95, y: 1.05), startRadius: 20, endRadius: 1000)
        }
        .ignoresSafeArea()
    }

    // MARK: - Barre haute

    private var header: some View {
        HStack(alignment: .center, spacing: 0) {
            HStack(spacing: 10) {
                Text("iptv")
                    .font(.system(size: 52, weight: .light))
                    .kerning(0.5)
                    .foregroundStyle(.white)
                Image(systemName: "chevron.right.2")
                    .font(.system(size: 40, weight: .black))
                    .foregroundStyle(Palette.amberBright)
                Text(versionTexte)
                    .font(.system(size: 22, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.78))
                    .padding(.leading, 10)
                    .padding(.top, 18)
            }

            Spacer(minLength: 0)

            Text(timeText)
                .font(.system(size: 52, weight: .light))
                .monospacedDigit()
                .foregroundStyle(.white)
        }
    }

    // MARK: - Vignette

    private func tileView(_ tile: Tile) -> some View {
        let isFocused = focusedTile == tile.id
        return Button {
            onNavigate(tile.route)
        } label: {
            VStack(spacing: 0) {
                artwork(tile)
                    .frame(width: tileWidth, height: artHeight)
                    .clipped()

                Rectangle()
                    .fill(Color.white.opacity(0.10))
                    .frame(width: tileWidth, height: 1)

                ZStack {
                    Color(hex: 0x0A1A34)
                    Text(tile.title)
                        .font(.system(size: 31, weight: .regular))
                        .kerning(2)
                        .foregroundStyle(isFocused ? Palette.amberBright : .white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 10)
                }
                .frame(width: tileWidth, height: bandHeight)
            }
            .frame(width: tileWidth, height: artHeight + bandHeight + 1)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(Color.white.opacity(isFocused ? 1.0 : 0.22),
                                  lineWidth: isFocused ? 5 : 1)
            )
            .animation(.easeOut(duration: 0.10), value: isFocused)
        }
        .buttonStyle(.plain)
        .focused($focusedTile, equals: tile.id)
    }

    @ViewBuilder
    private func artwork(_ tile: Tile) -> some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x1B63D6), Color(hex: 0x061530)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)

            if let asset = tile.asset {
                // Image locale embarquée : toujours disponible, même sans réseau.
                Image(asset)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                RemoteImage(url: tile.art, contentMode: .fill)
            }
        }
    }

    // MARK: - Ligne d'état

    @ViewBuilder
    private var statusLine: some View {
        if settings.activeSource == nil {
            Text("Ajoute une source : ouvre SOURCE")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(Palette.amberBright)
        } else if model.isLoading {
            HStack(spacing: 10) {
                ProgressView().scaleEffect(0.9)
                Text(model.status.isEmpty ? "Synchronisation…" : model.status)
                    .font(.system(size: 19))
                    .foregroundStyle(.white.opacity(0.9))
            }
        } else if let error = model.errorMessage {
            HStack(spacing: 10) {
                Text(error)
                    .font(.system(size: 18))
                    .foregroundStyle(Color(hex: 0xFF9BA6))
                    .lineLimit(1)
                Text("· \(settings.activeSource?.displayName ?? "")")
                    .font(.system(size: 18))
                    .foregroundStyle(.white.opacity(0.65))
            }
        } else {
            HStack(spacing: 12) {
                Text(settings.activeSource?.displayName ?? "")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
                Text("· \(liveCount) chaînes · \(filmsTexte) films · \(seriesTexte) séries")
                    .font(.system(size: 19))
                    .foregroundStyle(.white.opacity(0.72))
            }
        }
    }

    // MARK: - Compteurs et horloge

    private var liveCount: Int {
        model.filtered(kind: .live, sort: settings.settings.sortMode, radio: settings.settings.tvRadio).count
    }

    /// 3c : « ... » tant que le portail n'a pas repondu, jamais « 0 ».
    private var filmsTexte: String { totalTexte(model.vodTotal, kind: .vod) }

    private var seriesTexte: String { totalTexte(model.seriesTotal, kind: .series) }

    /// 3c : total du portail, puis total des categories gardees quand le
    /// filtre pays est actif.
    private func totalTexte(_ total: Int?, kind: ContentKind) -> String {
        guard let total else { return "…" }
        guard CountryFilter.isEnabled else { return "\(total)" }
        let gardees = model.categories(kind: kind, hidden: [], sort: .original, radio: .all)
            .reduce(0) { $0 + $1.count }
        return gardees > 0 ? "\(total) · \(gardees) (categories gardees)" : "\(total)"
    }

    private var filmCount: Int { model.filtered(kind: .vod).count }

    private var seriesCount: Int { model.filtered(kind: .series).count }

    /// Version + numero de build lus dans l'Info.plist : affiches sur
    /// l'accueil pour reconnaitre d'un coup d'oeil l'IPA installee.
    @MainActor private var versionTexte: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        let themeName = ThemeManager.shared.currentTheme.name
        let switches = UserDefaults.standard.integer(forKey: "haizer_theme_switch_count")
        return "v\(version) · build \(build) — Thème: \(themeName) · T\(switches)"
    }

    private static let formatterHeure: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private var timeText: String {
        Self.formatterHeure.string(from: now)
    }
}
