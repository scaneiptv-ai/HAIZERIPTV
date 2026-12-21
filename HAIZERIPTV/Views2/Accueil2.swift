import SwiftUI

/// Accueil HAIZER IPTV 2 — habillage MAG, moteur v1 inchangé.
///
/// Disposition : barre de menu (SOURCES / RECHERCHE), contenu (7 lignes de
/// categories, panneau INFO ou gestion des sources), puis les 4 tuiles photo.
/// Le contenu reste toujours AU-DESSUS des tuiles ; les tuiles ne prennent
/// jamais le focus (le curseur reste dans la liste et sur la barre du haut).
///
/// Toutes les commandes sont de vrais `Button` : sur tvOS le bouton OK est
/// traite par le systeme, sans bricolage de geste. ← → changent d'onglet,
/// ↑ monte sur la barre du haut, OK ouvre l'ecran choisi.
struct Accueil2: View {

    @ObservedObject var model: AppModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore
    var onNavigate: (Route) -> Void
    var onPlay: (MediaItem) -> Void

    private enum Cible: Hashable {
        case barre(Int)
        case ligne(Int)
    }

    @State private var onglet = 1                // 0 INFO, 1 TV, 2 VOD, 3 SERIES
    @State private var afficherSources = false
    @FocusState private var cible: Cible?

    private let onglets: [(titre: String, image: String)] = [
        ("INFO", "AccueilInfo"),
        ("TV", "AccueilTV"),
        ("VOD", "AccueilVOD"),
        ("SERIES", "AccueilSeries")
    ]

    private let margeLaterale: CGFloat = 28
    private let ecartTuiles: CGFloat = 18

    // MARK: - Donnees (moteur v1)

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
        settings.activeSource == nil
    }

    // MARK: - Corps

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
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                if cible == nil { cible = .ligne(1) }
            }
        }
        .onChange(of: afficherSources) { _, ouvert in
            if !ouvert {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    cible = .ligne(1)
                }
            }
        }
        .onExitCommand {
            if afficherSources {
                afficherSources = false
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
            if model.isLoading, !model.status.isEmpty {
                Text(model.status)
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(1)
            }
            TimelineView(.periodic(from: .now, by: 20)) { ctx in
                Text(ctx.date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)))
                    .font(.system(size: 16, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.9))
            }
        }
        .frame(height: 40)
    }

    private func boutonBarre(_ titre: String, symbole: String, index: Int, action: @escaping () -> Void) -> some View {
        let actif = (cible == .barre(index))
        return Button(action: action) {
            HStack(spacing: 8) {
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
        }
        .buttonStyle(.plain)
        .focused($cible, equals: .barre(index))
    }

    // MARK: - Zone de contenu (toujours au-dessus des tuiles)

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
                    ligne(nom, index: i)
                }
            }
            if categories.isEmpty {
                Text(model.isLoading && !model.status.isEmpty
                     ? model.status
                     : "Aucune catégorie renvoyée par cette source")
                    .font(.system(size: 15))
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(.top, 4)
                    .padding(.leading, 6)
                    .lineLimit(1)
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

    private func ligne(_ nom: String, index: Int) -> some View {
        let actif = (cible == .ligne(index))
        return Button {
            ouvrir(index: index, nom: nom)
        } label: {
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
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(actif ? Color.white : Color(hex: 0x2A5AD8).opacity(0.42))
            )
        }
        .buttonStyle(.plain)
        .focused($cible, equals: .ligne(index))
        .onMoveCommand { direction in
            switch direction {
            case .left: changerOnglet(-1)
            case .right: changerOnglet(1)
            default: break
            }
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
            Text(model.errorMessage ?? "Cette application a son propre stockage : la source se rajoute une seule fois.")
                .font(.system(size: 16))
                .foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 620)
            Button {
                afficherSources = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "externaldrive.connected.to.line.below")
                    Text("Sources")
                }
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.black)
                .padding(.horizontal, 24)
                .frame(height: 46)
                .background(Capsule().fill(.white))
            }
            .buttonStyle(.plain)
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
                if model.isLoading, !model.status.isEmpty {
                    Text(model.status)
                        .font(.system(size: 15))
                        .foregroundStyle(.white.opacity(0.75))
                } else if let erreur = model.errorMessage {
                    Text(erreur)
                        .font(.system(size: 15))
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(2)
                }
            } else {
                Text("Aucune source active — ouvre SOURCES en haut")
                    .font(.system(size: 19))
                    .foregroundStyle(.white.opacity(0.85))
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

    // MARK: - Tuiles (25 % de largeur, 20 % de hauteur) — jamais focusables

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
    }

    // MARK: - Actions

    private func changerOnglet(_ d: Int) {
        onglet = (onglet + d + 4) % 4
        if onglet == 0 {
            cible = .barre(0)
        } else {
            cible = .ligne(1)
        }
    }

    private func ouvrir(index: Int, nom: String) {
        switch onglet {
        case 1:
            if nom == "FAVORITE" {
                onNavigate(.favorites)
            } else if nom == "ALL" {
                onNavigate(.live)
            } else {
                onNavigate(.liveAt(nom))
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
