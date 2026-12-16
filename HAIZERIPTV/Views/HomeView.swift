import SwiftUI
import Combine

/// Accueil — reproduction de la maquette « iptv » :
/// logo + date/heure, colonne de catégories, carte météo, trois grandes vignettes.
/// Tous les textes sont volontairement surdimensionnés (lisible de loin).
struct HomeHubView: View {

    @ObservedObject var model: AppModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore

    var onNavigate: (Route) -> Void
    var onPlay: (MediaItem) -> Void

    @State private var weather: WeatherNow? = nil
    @State private var now = Date()
    @State private var selectedCategory = ""
    @State private var scrollTick = 0
    @FocusState private var focusedAction: String?

    private let clock = Timer.publish(every: 20, on: .main, in: .common).autoconnect()

    private var categories: [Category] {
        library.ordered(model.categories(kind: .live,
                                        hidden: library.data.hiddenCategories,
                                        sort: settings.settings.sortMode,
                                        radio: settings.settings.tvRadio))
    }

    private var liveCount: Int {
        model.filtered(kind: .live, sort: settings.settings.sortMode, radio: settings.settings.tvRadio).count
    }
    private var filmCount: Int { model.filtered(kind: .vod).count }
    private var seriesCount: Int { model.filtered(kind: .series).count }

    var body: some View {
        ZStack {
            background
            VStack(spacing: 20) {
                header
                    .frame(height: 96)
                HStack(alignment: .top, spacing: 44) {
                    categoryPanel
                    Spacer(minLength: 20)
                    weatherCard
                    Spacer(minLength: 0)
                }
                .frame(height: 470)
                cardsRow
                    .frame(height: 300)
                footer
                    .frame(height: 44)
            }
            .padding(.horizontal, 48)
            .padding(.top, 38)
            .padding(.bottom, 38)
        }
        .navigationTitle("")
        .defaultFocus($focusedAction, "card|live")
        .task { weather = await WeatherService.load() }
        .onReceive(clock) { value in
            now = value
            if Int(value.timeIntervalSince1970) % 900 < 21 {
                Task { weather = await WeatherService.load() }
            }
        }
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
        HStack(spacing: 16) {
            HStack(spacing: 6) {
                Text("HAIZER")
                    .font(.system(size: 46, weight: .black))
                    .italic()
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.35), radius: 3, y: 2)
                Image(systemName: "chevron.right.2")
                    .font(.system(size: 40, weight: .black))
                    .foregroundStyle(Palette.amberBright)
                    .shadow(color: .black.opacity(0.3), radius: 3, y: 2)
            }

            Spacer()

            HStack(spacing: 22) {
                Text(dateText)
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(.white)
                Rectangle().fill(Color.white.opacity(0.55)).frame(width: 2, height: 38)
                Text(timeText)
                    .font(.system(size: 38, weight: .bold))
                    .foregroundStyle(.white)
            }
        }
        .frame(maxHeight: .infinity, alignment: .center)
    }

    // MARK: Catégories

    private var categoryPanel: some View {
        VStack(spacing: 8) {
            Button { scrollTick -= 1; cycleCategory(-1) } label: {
                Image(systemName: "chevron.up")
                    .font(.system(size: 28, weight: .heavy))
                    .foregroundStyle(.white)
                    .frame(width: 140, height: 28)
            }
            .buttonStyle(.plain)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 8) {
                        categoryRow("TOUTES", count: liveCount, value: "")
                            .id("row|top")
                        categoryRow("FAVORIS", count: library.data.favorites.count, value: "__FAV__")
                        ForEach(categories) { cat in
                            categoryRow(library.title(for: cat.name).uppercased(),
                                        count: cat.count, value: cat.name)
                        }
                        Color.clear.frame(height: 2).id("row|bottom")
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                }
                .frame(height: 376)
                .onChange(of: scrollTick) { _, tick in
                    withAnimation(.easeOut(duration: 0.25)) {
                        proxy.scrollTo(tick > 0 ? "row|bottom" : "row|top", anchor: .top)
                    }
                }
            }

            Button { scrollTick += 1; cycleCategory(1) } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 28, weight: .heavy))
                    .foregroundStyle(.white)
                    .frame(width: 140, height: 28)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 12)
        .frame(width: 520, height: 470)
        .background(
            RoundedRectangle(cornerRadius: 20).fill(Color(hex: 0x0B3E92).opacity(0.55))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.32), lineWidth: 2)
        )
    }

    private func categoryRow(_ label: String, count: Int, value: String) -> some View {
        let isSelected = selectedCategory == value
        let isFocused = focusedAction == "cat|" + value
        return Button {
            selectedCategory = value
            onNavigate(.liveAt(value))
        } label: {
            HStack(spacing: 12) {
                Text(label)
                    .font(.system(size: 30, weight: isFocused ? .heavy : .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .minimumScaleFactor(0.6)
                    .layoutPriority(1)
                Spacer(minLength: 10)
                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 21, weight: .semibold))
                        .monospacedDigit()
                        .opacity(0.8)
                        .layoutPriority(2)
                }
            }
            .foregroundStyle(isFocused || isSelected ? Color(hex: 0x0A2044) : .white)
            .padding(.horizontal, 16)
            .frame(height: 56)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(isFocused || isSelected
                          ? AnyShapeStyle(LinearGradient(colors: [Color(hex: 0xF7FAFF), Color(hex: 0xC9D9F0)],
                                                         startPoint: .top, endPoint: .bottom))
                          : AnyShapeStyle(Color(hex: 0x11479B).opacity(0.55)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.white.opacity(isFocused || isSelected ? 0.85 : 0.22),
                            lineWidth: isFocused ? 3 : (isSelected ? 2 : 1))
            )
        }
        .buttonStyle(.plain)
        .focused($focusedAction, equals: "cat|" + value)
    }

    /// Les chevrons de la maquette font défiler la liste de catégories.
    private func cycleCategory(_ direction: Int) {
        guard !categories.isEmpty else { return }
        let values = [""] + ["__FAV__"] + categories.map { $0.name }
        guard let index = values.firstIndex(of: selectedCategory) else {
            selectedCategory = values.first ?? ""
            return
        }
        let next = min(max(index + direction, 0), values.count - 1)
        selectedCategory = values[next]
    }

    // MARK: Météo

    private var weatherCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 16) {
                Image(systemName: weather?.symbol ?? "cloud.moon.fill")
                    .font(.system(size: 56, weight: .regular))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(Color(hex: 0xEAF3FF), Palette.amberBright)
                    .frame(width: 88, height: 74)
                VStack(alignment: .leading, spacing: 2) {
                    Text(weather?.city ?? "Paris")
                        .font(.system(size: 34, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("\(weather?.temperature ?? 12)°C")
                        .font(.system(size: 50, weight: .bold))
                        .foregroundStyle(.white)
                }
                Spacer(minLength: 0)
            }

            Text(weather?.label ?? "Ciel partiellement nuageux")
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text("Vent : \(weather?.wind ?? 10) km/h")
                .font(.system(size: 23))
                .foregroundStyle(.white.opacity(0.95))
            Text("Humidité : \(weather?.humidity ?? 78)%")
                .font(.system(size: 23))
                .foregroundStyle(.white.opacity(0.95))
        }
        .padding(22)
        .frame(width: 470, height: 240, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color(hex: 0x0B3E92).opacity(0.55)))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.32), lineWidth: 2))
    }

    // MARK: Vignettes

    private struct CardSpec: Identifiable {
        let id: String
        let title: String
        let icon: String
        let route: Route
    }

    /// Tous les onglets sur une seule rangée : la télécommande passe de l'un à l'autre
    /// directement, sans flèches intermédiaires.
    private var cards: [CardSpec] {
        [CardSpec(id: "live", title: "LIVE TV", icon: "tv.fill", route: .liveAt("")),
         CardSpec(id: "vod", title: "VOD", icon: "play.rectangle.fill", route: .vod),
         CardSpec(id: "series", title: "SÉRIES", icon: "rectangle.stack.fill", route: .series),
         CardSpec(id: "fav", title: "FAVORIS", icon: "star.fill", route: .favorites),
         CardSpec(id: "sources", title: "SOURCES", icon: "chevron.left.forwardslash.chevron.right", route: .sources),
         CardSpec(id: "settings", title: "RÉGLAGES", icon: "gearshape.fill", route: .settings),
         CardSpec(id: "search", title: "RECHERCHE", icon: "magnifyingglass", route: .search)]
    }

    private var cardsRow: some View {
        GeometryReader { geo in
            let spacing: CGFloat = 16
            let width = max(120, (geo.size.width - spacing * CGFloat(cards.count - 1)) / CGFloat(cards.count))
            HStack(spacing: spacing) {
                ForEach(cards) { entry in
                    card(title: entry.title, icon: entry.icon, key: entry.id, route: entry.route)
                        .frame(width: width)
                }
            }
        }
    }

    private func card(title: String, icon: String, key: String, route: Route) -> some View {
        let isFocused = focusedAction == "card|" + key
        return Button { onNavigate(route) } label: {
            ZStack(alignment: .bottom) {
                artwork(for: key)
                    .overlay(
                        LinearGradient(colors: [.clear, Color(hex: 0x04122E).opacity(0.92)],
                                       startPoint: .center, endPoint: .bottom)
                    )

                VStack(spacing: 10) {
                    Image(systemName: icon)
                        .font(.system(size: 34, weight: .semibold))
                        .foregroundStyle(Palette.focusCyan)
                    Text(title)
                        .font(.system(size: 25, weight: .heavy))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 24)
                .shadow(color: .black.opacity(0.6), radius: 6, y: 2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(isFocused ? Palette.focusCyan : Color.white.opacity(0.55),
                            lineWidth: isFocused ? 5 : 2)
            )
            .shadow(color: .black.opacity(0.45), radius: 10, y: 6)
            .scaleEffect(isFocused ? 1.035 : 1)
            .animation(.easeOut(duration: 0.12), value: isFocused)
        }
        .buttonStyle(.plain)
        .focused($focusedAction, equals: "card|" + key)
    }

    @ViewBuilder
    private func artwork(for key: String) -> some View {
        let url: String = {
            switch key {
            case "live":
                return model.filtered(kind: .live,
                                      sort: settings.settings.sortMode,
                                      radio: settings.settings.tvRadio).first?.logo ?? ""
            case "vod": return model.filtered(kind: .vod).first?.logo ?? ""
            case "series": return model.filtered(kind: .series).first?.logo ?? ""
            default: return ""
            }
        }()

        ZStack {
            LinearGradient(colors: [Color(hex: 0x1E6BF1), Color(hex: 0x071F4F)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            if !url.isEmpty {
                RemoteImage(url: url, contentMode: .fill)
                    .opacity(0.92)
            } else {
                Image(systemName: symbol(for: key))
                    .font(.system(size: 86, weight: .light))
                    .foregroundStyle(Color.white.opacity(0.35))
            }
        }
        .clipped()
    }

    private func symbol(for key: String) -> String {
        switch key {
        case "live": return "tv"
        case "vod": return "play.rectangle"
        case "series": return "rectangle.stack"
        case "fav": return "star"
        case "sources": return "chevron.left.forwardslash.chevron.right"
        case "settings": return "gearshape"
        default: return "magnifyingglass"
        }
    }

    // MARK: Pied

    private var footer: some View {
        HStack {
            if settings.activeSource == nil {
                Text("Ajoute une source : OK sur SOURCES")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Palette.amberBright)
            } else if model.isLoading {
                HStack(spacing: 10) {
                    ProgressView().scaleEffect(0.9)
                    Text("Synchronisation…")
                        .font(.system(size: 20)).foregroundStyle(.white.opacity(0.9))
                }
            } else if let error = model.errorMessage {
                Text(error)
                    .font(.system(size: 20)).foregroundStyle(Palette.rose).lineLimit(1)
            }
            Spacer()
            Text("\(liveCount) chaînes · \(filmCount) films · \(seriesCount) séries")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.white.opacity(0.95))
        }
    }

    // MARK: Textes

    private var dateText: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = "EEEE d MMMM yyyy"
        let raw = formatter.string(from: now)
        return raw.prefix(1).uppercased() + raw.dropFirst()
    }

    private var timeText: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: now)
    }
}
