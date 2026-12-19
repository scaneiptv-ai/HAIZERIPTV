import SwiftUI

/// Accueil HAIZER IPTV 2 — disposition MAG.
///
/// Trois zones, de haut en bas : barre de menu (SOURCES / RECHERCHE),
/// contenu (liste de categories sur 7 lignes, panneau INFO ou gestion des
/// sources), puis la rangee de 4 tuiles photo. Le contenu reste toujours
/// **au-dessus** des onglets. Le curseur ne descend jamais dans les tuiles :
/// ← → changent d'onglet, ↑ monte sur la barre du haut.
struct Accueil2: View {

    @ObservedObject var model: AppModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore
    var onNavigate: (Route) -> Void
    var onPlay: (MediaItem) -> Void

    @State private var onglet = 1                // 0 INFO, 1 TV, 2 VOD, 3 SERIES
    @State private var curseur = 1               // 0 FAVORITE, 1 ALL, 2... categories
    @State private var surBarre = false
    @State private var curseurBarre = 0          // 0 SOURCES, 1 RECHERCHE
    @State private var afficherSources = false
    @FocusState private var focus: Bool

    private let onglets: [(titre: String, image: String)] = [
        ("INFO", "AccueilInfo"),
        ("TV", "AccueilTV"),
        ("VOD", "AccueilVOD"),
        ("SERIES", "AccueilSeries")
    ]

    private let margeLaterale: CGFloat = 28
    private let ecartTuiles: CGFloat = 18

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

    private var aucuneSource: Bool {
        settings.sources.isEmpty || settings.activeSource == nil
    }

    var body: some View {
        ZStack {
            fond
            GeometryReader { geo in
                VStack(spacing: 0) {
                    barre
                    Spacer(minLength: 8)
                    zoneContenu
                    Spacer(minLength: 8)
                    rangee(largeur: geo.size.width, hauteur: geo.size.height)
                        .padding(.bottom, 22)
                }
                .padding(.horizontal, margeLaterale)
                .padding(.top, 18)
            }
            if !afficherSources {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { ouvrir() }
            }
        }
        .focusable()
        .focused($focus)
        .onAppear { focus = true }
        .onChange(of: afficherSources) { _, ouvert in
            focus = !ouvert
        }
        .onMoveCommand { direction in
            guard !afficherSources else { return }
            switch direction {
            case .up:
                if surBarre { return }
                if curseur == 0 {
                    surBarre = true
                    curseurBarre = 0
                } else {
                    curseur -= 1
                }
            case .down:
                if surBarre {
                    surBarre = false
                    curseur = 0
                } else if !lignes.isEmpty {
                    curseur = min(lignes.count - 1, curseur + 1)
                }
            case .left:
                if surBarre {
                    curseurBarre = max(0, curseurBarre - 1)
                } else {
                    changerOnglet(-1)
                }
            case .right:
                if surBarre {
                    curseurBarre = min(1, curseurBarre + 1)
                } else {
                    changerOnglet(1)
                }
            default:
                break
            }
        }
        .onPlayPauseCommand { ouvrir() }
        .onExitCommand {
            if afficherSources {
                afficherSources = false
            } else if surBarre {
                surBarre = false
            } else {
                onNavigate(.settings)
            }
        }
    }

    private var fond: some View {
        LinearGradient(colors: [Color(hex: 0x10328C), Color(hex: 0x1747C4), Color(hex: 0x0A1F5C)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
        .overlay(
            RadialGradient(colors: [.white.opacity(0.12), .clear],
                           center: .topTrailing, startRadius: 30, endRadius: 1000)
        )
        .ignoresSafeArea()
    }

    // MARK: - Barre du haut

    private var barre: some View {
        HStack(spacing: 12) {
            boutonBarre("SOURCES", symbole: "externaldrive.connected.to.line.below", index: 0) {
                afficherSources = true
            }
            boutonBarre("RECHERCHE", symbole: "magnifyingglass", index: 1) {
                onNavigate(.search)
            }
            Spacer()
            TimelineView(.periodic(from: .now, by: 20)) { ctx in
                Text(ctx.date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)))
                    .font(.system(size: 16, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.9))
            }
        }
        .frame(height: 40)
    }

    private func boutonBarre(_ titre: String, symbole: String, index: Int, action: @escaping () -> Void) -> some View {
        let actif = surBarre && curseurBarre == index
        return HStack(spacing: 8) {
            Image(systemName: symbole).font(.system(size: 13, weight: .semibold))
            Text(titre).font(.system(size: 15, weight: .semibold))
        }
        .padding(.horizontal, 15)
        .frame(height: 38)
        .background(
            RoundedRectangle(cornerRadius: 9)
                .fill(actif ? Color.white : Color(hex: 0x1E4FD0).opacity(0.55))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(Color.white.opacity(actif ? 0.95 : 0.28), lineWidth: actif ? 2 : 1)
        )
        .foregroundStyle(actif ? Color.black : .white)
        .onTapGesture {
            surBarre = true
            curseurBarre = index
            action()
        }
    }

    // MARK: - Zone de contenu (toujours au-dessus des onglets)

    @ViewBuilder
    private var zoneContenu: some View {
        if afficherSources {
            Sources2(settings: settings, model: model) { afficherSources = false }
        } else if onglet == 0 {
            infos
        } else if aucuneSource {
            messageVide
        } else {
            liste
        }
    }

    private var liste: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(spacing: 7) {
                ForEach(Array(lignes.prefix(7).enumerated()), id: \.offset) { i, nom in
                    ligne(nom, actif: !surBarre && i == curseur)
                }
            }
            if categories.isEmpty {
                Text("Chargement des catégories…")
                    .font(.system(size: 15))
                    .foregroundStyle(.white.opacity(0.65))
                    .padding(.top, 4)
                    .padding(.leading, 6)
            }
        }
        .padding(12)
        .frame(width: 880)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(hex: 0x1640AE).opacity(0.80))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(Color(hex: 0x9CC2F7).opacity(0.30), lineWidth: 1)
        )
    }

    private func ligne(_ nom: String, actif: Bool) -> some View {
        HStack(spacing: 12) {
            pictogramme(nom, actif: actif)
            Text(nom)
                .font(.system(size: 20, weight: actif ? .regular : .semibold))
                .foregroundStyle(actif ? Color.black : .white)
                .lineLimit(1)
            Spacer(minLength: 8)
            Image(systemName: nom == "FAVORITE" ? "star.fill" : "star")
                .font(.system(size: 14))
                .foregroundStyle(nom == "FAVORITE"
                                 ? Theme2.accentOr
                                 : (actif ? Color.black.opacity(0.45) : .white.opacity(0.8)))
        }
        .padding(.horizontal, 14)
        .frame(height: 52)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(actif ? Color.white : Color(hex: 0x2A5AD8).opacity(0.42))
        )
        .contentShape(Rectangle())
        .onTapGesture {
            surBarre = false
            curseur = lignes.firstIndex(of: nom) ?? curseur
            ouvrir()
        }
    }

    private func pictogramme(_ nom: String, actif: Bool) -> some View {
        let teinte: Color = actif ? Color.black.opacity(0.75) : .white.opacity(0.9)
        let symbole: String
        switch nom {
        case "FAVORITE": symbole = "star.circle.fill"
        case "ALL": symbole = "square.grid.2x2.fill"
        default:
            switch onglet {
            case 1: symbole = "tv"
            case 2: symbole = "film"
            default: symbole = "rectangle.stack"
            }
        }
        return Image(systemName: symbole)
            .font(.system(size: 17))
            .foregroundStyle(nom == "FAVORITE" && !actif ? Theme2.accentOr : teinte)
            .frame(width: 24, alignment: .leading)
    }

    private var messageVide: some View {
        VStack(spacing: 14) {
            Text("Aucune source, ajoute-en une dans Sources")
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(.white)
            Text("Ouvre la barre du haut avec ↑ puis OK sur SOURCES")
                .font(.system(size: 16))
                .foregroundStyle(.white.opacity(0.7))
            HStack(spacing: 8) {
                Image(systemName: "externaldrive.connected.to.line.below")
                Text("Sources")
            }
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(.black)
            .padding(.horizontal, 22)
            .frame(height: 44)
            .background(Capsule().fill(.white))
            .onTapGesture { afficherSources = true }
        }
        .frame(width: 880, height: 360)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(hex: 0x1640AE).opacity(0.80))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(Color(hex: 0x9CC2F7).opacity(0.30), lineWidth: 1)
        )
    }

    private var infos: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("INFORMATIONS")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(.white)
            if let source = settings.activeSource {
                Text(source.displayName)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
                Text(source.detail)
                    .font(.system(size: 14, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
                HStack(spacing: 40) {
                    compteur("Chaînes", "\(model.filtered(kind: .live).count)")
                    compteur("Films", model.vodTotal.map { "\($0)" } ?? "…")
                    compteur("Séries", model.seriesTotal.map { "\($0)" } ?? "…")
                }
                .padding(.top, 6)
            } else {
                Text("Aucune source active")
                    .font(.system(size: 19))
                    .foregroundStyle(.white.opacity(0.8))
            }
        }
        .padding(24)
        .frame(width: 880, height: 360, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(hex: 0x1640AE).opacity(0.80))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(Color(hex: 0x9CC2F7).opacity(0.30), lineWidth: 1)
        )
    }

    private func compteur(_ titre: String, _ valeur: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(valeur)
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(Theme2.accentOr)
            Text(titre)
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.7))
        }
    }

    // MARK: - Rangee d'onglets (25 % de largeur, 20 % de hauteur)

    private func rangee(largeur: CGFloat, hauteur: CGFloat) -> some View {
        let dispo = largeur - 2 * margeLaterale
        let largeurTuile = (dispo - 3 * ecartTuiles) / 4
        let hauteurTuile = hauteur * 0.20
        return HStack(spacing: ecartTuiles) {
            ForEach(0..<4, id: \.self) { i in
                tuile(i, largeur: largeurTuile, hauteur: hauteurTuile)
            }
        }
        .frame(height: hauteurTuile)
    }

    private func tuile(_ i: Int, largeur: CGFloat, hauteur: CGFloat) -> some View {
        let actif = (i == onglet)
        return ZStack(alignment: .bottomTrailing) {
            Image(onglets[i].image)
                .resizable()
                .scaledToFill()
                .frame(width: largeur, height: hauteur)
                .clipped()
            LinearGradient(colors: [.clear, .black.opacity(0.5)],
                           startPoint: .center, endPoint: .bottom)
            Text(onglets[i].titre)
                .font(.system(size: max(26, hauteur * 0.19), weight: .bold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.5), radius: 4, y: 2)
                .padding(.trailing, 18)
                .padding(.bottom, 10)
        }
        .frame(width: largeur, height: hauteur)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .fill(Color(hex: 0x1E4FD0).opacity(actif ? 0.10 : 0.20))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(Color.white.opacity(actif ? 0.95 : 0.35), lineWidth: actif ? 3 : 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .onTapGesture {
            onglet = i
            curseur = (i == 0 ? 0 : 1)
            surBarre = false
        }
    }

    // MARK: - Actions

    private func changerOnglet(_ d: Int) {
        onglet = (onglet + d + 4) % 4
        curseur = (onglet == 0 ? 0 : 1)
        surBarre = false
    }

    private func ouvrir() {
        if afficherSources { return }
        if surBarre {
            if curseurBarre == 0 { afficherSources = true } else { onNavigate(.search) }
            return
        }
        switch onglet {
        case 0:
            onNavigate(.settings)
        case 1:
            if curseur == 0 {
                onNavigate(.favorites)
            } else if curseur == 1 {
                onNavigate(.live)
            } else if curseur - 2 < categories.count {
                onNavigate(.liveAt(categories[curseur - 2].name))
            } else {
                onNavigate(.live)
            }
        case 2:
            onNavigate(.vod)
        case 3:
            onNavigate(.series)
        default:
            break
        }
    }
}
