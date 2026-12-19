import SwiftUI

/// Accueil de HAIZER IPTV 2 : nouveau design, **toutes** les fonctions de la
/// v1 restent accessibles (listes, reglages, recherche) via les routes
/// existantes de RootView.
struct Accueil2: View {

    @ObservedObject var model: AppModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore
    var onNavigate: (Route) -> Void
    var onPlay: (MediaItem) -> Void

    @State private var section: Section = .live
    @State private var survol: Section = .live
    @State private var panneauOuvert = true
    @FocusState private var focus: String?

    enum Section: String, CaseIterable {
        case live, vod, series, reglages
        var titre: String {
            switch self {
            case .live: return "TV"
            case .vod: return "VOD"
            case .series: return "SERIES"
            case .reglages: return "RÉGLAGES"
            }
        }
        var image: String {
            switch self {
            case .live: return "AccueilTV"
            case .vod: return "AccueilVOD"
            case .series: return "AccueilSeries"
            case .reglages: return "AccueilReglages"
            }
        }
        var kind: ContentKind? {
            switch self {
            case .live: return .live
            case .vod: return .vod
            case .series: return .series
            case .reglages: return nil
            }
        }
    }

    private var categories: [Category] {
        guard let k = survol.kind else { return [] }
        return library.ordered(model.categories(
            kind: k,
            hidden: library.data.hiddenCategories,
            sort: settings.settings.sortMode,
            radio: .all
        ))
    }

    var body: some View {
        ZStack {
            Theme2.fond
            VStack(spacing: 0) {
                marque
                Spacer(minLength: 0)
                if panneauOuvert, survol.kind != nil {
                    panneau
                }
                Spacer().frame(height: 24)
                tuiles
            }
            .padding(.horizontal, 54)
            .padding(.top, 24)
            .padding(.bottom, 30)
        }
        .onExitCommand {
            if panneauOuvert { panneauOuvert = false } else { onNavigate(.settings) }
        }
    }

    private var marque: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("HAIZER").font(.system(size: 48, weight: .bold)).foregroundStyle(.white)
            Text("IPTV").font(.system(size: 20)).foregroundStyle(Theme2.texteSecondaire)
            Spacer()
        }
    }

    // MARK: panneau (contenu de la tuile survolee)

    private var panneau: some View {
        VStack(spacing: Theme2.ecartLigne) {
            ligne("FAVORITE", symbole: "star.fill", id: "fav", or: true) { onNavigate(.favorites) }
            ligne("ALL", symbole: "square.grid.2x2.fill", id: "all", or: false) {
                entrer(survol)
            }
            ForEach(categories.prefix(7)) { cat in
                ligne(cat.name, symbole: "film", id: "cat-\(cat.name)", or: false) {
                    entrer(survol, categorie: cat.name)
                }
            }
        }
        .padding(Theme2.margePanneau)
        .frame(width: Theme2.largeurPanneau)
        .background(
            RoundedRectangle(cornerRadius: Theme2.rayonPanneau)
                .fill(LinearGradient(colors: [Theme2.panneauHaut, Theme2.panneauBas],
                                     startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: Theme2.rayonPanneau)
                    .strokeBorder(Theme2.bordPanneau, lineWidth: 2))
        )
        .shadow(color: .black.opacity(0.5), radius: 22, y: 12)
    }

    private func ligne(_ titre: String, symbole: String, id: String, or: Bool, action: @escaping () -> Void) -> some View {
        let actif = focus == id
        return Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbole)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(actif && or ? Theme2.accentOr : (actif ? .white : Theme2.texteSecondaire))
                    .frame(width: 20)
                Text(titre)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 10)
                Image(systemName: actif ? "star.fill" : "star")
                    .font(.system(size: 13))
                    .foregroundStyle(actif ? Theme2.accentOr : Theme2.texteSecondaire.opacity(0.7))
            }
            .padding(.horizontal, 14)
            .frame(height: 52)
            .background(RoundedRectangle(cornerRadius: 10)
                .fill(actif ? Theme2.ligneActiveFond : Color.white.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 10)
                .strokeBorder(actif ? Theme2.curseurCyan : Theme2.ligneBord, lineWidth: actif ? 2 : 1))
            .overlay(RoundedRectangle(cornerRadius: 9)
                .strokeBorder(actif ? Theme2.curseurViolet.opacity(0.6) : .clear, lineWidth: 1)
                .padding(2))
            .shadow(color: actif ? Theme2.curseurCyan.opacity(0.5) : .clear, radius: actif ? 9 : 0)
        }
        .buttonStyle(.plain)
        .focused($focus, equals: id)
    }

    // MARK: tuiles

    private var tuiles: some View {
        HStack(spacing: 24) {
            ForEach(Section.allCases, id: \.rawValue) { s in
                tuile(s)
            }
        }
    }

    private func tuile(_ s: Section) -> some View {
        let id = "t-\(s.rawValue)"
        let actif = focus == id
        return Button {
            entrer(s)
        } label: {
            ZStack(alignment: .bottomTrailing) {
                Image(s.image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 400, height: 150)
                    .clipped()
                LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
                Text(s.titre)
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.trailing, 18)
                    .padding(.bottom, 12)
            }
            .frame(width: 400, height: 150)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12)
                .strokeBorder(actif ? Theme2.curseurCyan : Color.white.opacity(0.16), lineWidth: actif ? 2 : 1))
            .shadow(color: .black.opacity(0.45), radius: 14, y: 8)
            .shadow(color: actif ? Theme2.curseurCyan.opacity(0.4) : .clear, radius: 14)
        }
        .buttonStyle(.plain)
        .focused($focus, equals: id)
        .onChange(of: actif) { _, nouveau in
            if nouveau { survol = s; section = s; panneauOuvert = true }
        }
    }

    // MARK: navigation

    private func entrer(_ s: Section, categorie: String? = nil) {
        switch s {
        case .live:
            if let c = categorie { onNavigate(.liveAt(c)) } else { onNavigate(.live) }
        case .vod: onNavigate(.vod)
        case .series: onNavigate(.series)
        case .reglages: onNavigate(.settings)
        }
    }
}
