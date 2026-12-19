import SwiftUI

/// Accueil HAIZER IPTV 2 — reproduction de la reference MAG.
///
/// Regles appliquees :
///  - trois onglets visibles en bas, celui du milieu est l'actif (plus grand) ;
///  - le curseur ne descend JAMAIS sur les onglets : il reste dans la liste ;
///  - <- -> changent d'onglet, haut/bas parcourent la liste, OK ouvre ;
///  - a chaque changement d'onglet, le curseur revient sur « All ».
struct Accueil2: View {

    @ObservedObject var model: AppModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore
    var onNavigate: (Route) -> Void
    var onPlay: (MediaItem) -> Void

    @State private var onglet = 1          // 0 INFO, 1 TV, 2 VOD, 3 SERIES, 4 SOURCE, 5 FAVORITE
    @State private var curseur = 1         // 0 = FAVORITE, 1 = ALL, 2... = categories
    @FocusState private var focus: Bool

    private let onglets: [(titre: String, image: String?, symbole: String?)] = [
        ("INFO", "AccueilInfo", nil),
        ("TV", "AccueilTV", nil),
        ("VOD", "AccueilVOD", nil),
        ("SERIES", "AccueilSeries", nil),
        ("SOURCE", nil, "externaldrive.connected.to.line.below"),
        ("FAVORITE", nil, "star.fill")
    ]

    private var kind: ContentKind? {
        switch onglet {
        case 1: return .live
        case 2: return .vod
        case 3: return .series
        default: return nil
        }
    }

    private var categories: [Category] {
        guard let k = kind else { return [] }
        return library.ordered(model.categories(
            kind: k,
            hidden: library.data.hiddenCategories,
            sort: settings.settings.sortMode,
            radio: .all
        ))
    }

    private var lignes: [String] {
        guard kind != nil else { return [] }
        return ["FAVORITE", "ALL"] + categories.map { $0.name }
    }

    var body: some View {
        ZStack {
            fond
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                if !lignes.isEmpty {
                    liste
                }
                Spacer(minLength: 0)
                carrousel
                    .padding(.bottom, 34)
            }
            .padding(.top, 20)

            VStack {
                HStack {
                    Spacer()
                    horloge
                }
                Spacer()
                HStack {
                    Spacer()
                    Text("30702.3.18")
                        .font(.system(size: 15, weight: .regular, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.55))
                }
            }
            .padding(.horizontal, 26)
            .padding(.vertical, 16)
        }
        .focusable()
        .focused($focus)
        .onAppear { focus = true }
        .onMoveCommand { direction in
            switch direction {
            case .left:  changerOnglet(-1)
            case .right: changerOnglet(+1)
            case .up:    curseur = max(0, curseur - 1)
            case .down:  curseur = min(lignes.count - 1, curseur + 1)
            default: break
            }
        }
        .onPlayPauseCommand { ouvrir() }
        .onExitCommand { onNavigate(.settings) }
    }

    // MARK: fond

    private var fond: some View {
        LinearGradient(
            colors: [Color(hex: 0x0B2A86), Color(hex: 0x1646C8), Color(hex: 0x0A2470)],
            startPoint: .topTrailing,
            endPoint: .bottomLeading
        )
        .overlay(
            RadialGradient(colors: [Color.white.opacity(0.10), .clear],
                           center: .topTrailing, startRadius: 40, endRadius: 900)
        )
        .ignoresSafeArea()
    }

    private var horloge: some View {
        TimelineView(.periodic(from: .now, by: 20)) { ctx in
            Text(ctx.date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)))
                .font(.system(size: 17, weight: .regular, design: .monospaced))
                .foregroundStyle(.white)
        }
    }

    // MARK: liste

    private var liste: some View {
        let h = CGFloat(52)
        return VStack(spacing: 7) {
            ForEach(Array(lignes.enumerated()), id: \.offset) { i, nom in
                ligne(nom, actif: i == curseur)
            }
        }
        .padding(12)
        .frame(width: 780)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(hex: 0x1A44B4).opacity(0.88))
        )
        .mask(
            LinearGradient(stops: [
                .init(color: .clear, location: 0.0),
                .init(color: .black, location: 0.06),
                .init(color: .black, location: 0.94),
                .init(color: .clear, location: 1.0)
            ], startPoint: .top, endPoint: .bottom)
        )
        .frame(maxHeight: h * 7 + 7 * 8 + 24)
        .clipped()
    }

    private func ligne(_ nom: String, actif: Bool) -> some View {
        let speciale = (nom == "FAVORITE" || nom == "ALL")
        return HStack(spacing: 12) {
            if !speciale {
                HStack(spacing: 4) {
                    Circle().strokeBorder(.white.opacity(0.85), lineWidth: 1.4).frame(width: 11, height: 11)
                    Circle().strokeBorder(.white.opacity(0.85), lineWidth: 1.4).frame(width: 11, height: 11)
                }
                Text("|").font(.system(size: 15)).foregroundStyle(.white.opacity(0.7))
            }
            Text(nom)
                .font(.system(size: 20, weight: actif ? .regular : .semibold))
                .foregroundStyle(actif ? Color.black : .white)
                .lineLimit(1)
            Spacer(minLength: 8)
            Image(systemName: "star")
                .font(.system(size: 14))
                .foregroundStyle(actif ? Color.gray.opacity(0.8) : .white.opacity(0.85))
        }
        .padding(.horizontal, 14)
        .frame(height: actif ? 58 : 52)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(actif ? Color.white : Color(hex: 0x2A5AD8).opacity(0.55))
        )
    }

    // MARK: carrousel d'onglets

    private var carrousel: some View {
        HStack(alignment: .bottom, spacing: 18) {
            ongletVue(index: (onglet + onglets.count - 1) % onglets.count, actif: false)
            ongletVue(index: onglet, actif: true)
            ongletVue(index: (onglet + 1) % onglets.count, actif: false)
        }
    }

    private func ongletVue(index: Int, actif: Bool) -> some View {
        let o = onglets[index]
        let w: CGFloat = actif ? 470 : 400
        let h: CGFloat = actif ? 190 : 160
        return ZStack {
            if let img = o.image {
                Image(img).resizable().scaledToFill()
            } else {
                LinearGradient(colors: [Color(hex: 0x123A9E), Color(hex: 0x0A2266)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                if let sym = o.symbole {
                    Image(systemName: sym)
                        .font(.system(size: 54, weight: .regular))
                        .foregroundStyle(.white.opacity(0.35))
                }
            }
            LinearGradient(colors: [.clear, .black.opacity(0.45)], startPoint: .center, endPoint: .bottom)
            Text(o.titre)
                .font(.system(size: actif ? 32 : 26, weight: .bold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.6), radius: 4, y: 2)
        }
        .frame(width: w, height: h)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(actif ? Color(hex: 0x8FD0FF) : Color.white.opacity(0.18), lineWidth: actif ? 2 : 1)
        )
        .shadow(color: .black.opacity(0.45), radius: actif ? 16 : 10, y: actif ? 10 : 6)
        .padding(.bottom, actif ? 0 : 10)
    }

    // MARK: actions

    private func changerOnglet(_ delta: Int) {
        onglet = (onglet + delta + onglets.count) % onglets.count
        curseur = 1
    }

    private func ouvrir() {
        switch onglet {
        case 0: onNavigate(.settings)
        case 1, 2, 3:
            if curseur == 0 {
                onNavigate(.favorites)
            } else if curseur == 1 {
                onNavigate(onglet == 1 ? .live : (onglet == 2 ? .vod : .series))
            } else if curseur - 2 < categories.count {
                onNavigate(.liveAt(categories[curseur - 2].name))
            }
        case 4: onNavigate(.sources)
        default: onNavigate(.favorites)
        }
    }
}
