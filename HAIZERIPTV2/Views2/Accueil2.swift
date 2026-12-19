import SwiftUI

/// Ecran d'accueil de HAIZER IPTV 2.
///
/// Maquette validee : fond photographique, marque en haut a gauche,
/// panneau de verre pose juste au-dessus des tuiles, curseur cyan + violet,
/// accent or sur l'element focalise.
struct Accueil2Root: View {

    @StateObject private var settings = SettingsStore()
    @StateObject private var library = LibraryStore()
    @StateObject private var model = AppModel()

    var body: some View {
        Accueil2(model: model, settings: settings, library: library)
            .task {
                await model.load(source: settings.activeSource, settings: settings.settings)
            }
    }
}

struct Accueil2: View {

    @ObservedObject var model: AppModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore

    @State private var kind: ContentKind = .vod
    @State private var panneauOuvert = true
    @FocusState private var focus: String?

    private var categories: [Category] {
        library.ordered(model.categories(
            kind: kind,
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
                if panneauOuvert {
                    panneau
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
                Spacer().frame(height: Theme2.ecartPanneauTuiles)
                tuiles
            }
            .padding(.horizontal, 60)
            .padding(.vertical, 34)
        }
        .onExitCommand {
            if panneauOuvert { panneauOuvert = false }
        }
        .animation(.easeInOut(duration: 0.16), value: panneauOuvert)
    }

    // MARK: marque

    private var marque: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("HAIZER")
                .font(.system(size: 54, weight: .bold))
                .foregroundStyle(.white)
            Text("IPTV")
                .font(.system(size: 22, weight: .regular))
                .foregroundStyle(Theme2.texteSecondaire)
            Spacer()
        }
        .padding(.top, 6)
    }

    // MARK: panneau

    private var panneau: some View {
        VStack(spacing: Theme2.ecartLigne) {
            ligne("FAVORITE", symbole: "star.fill", id: "fav", or: true) { }
            ligne("ALL", symbole: "square.grid.2x2.fill", id: "all", or: false) { }
            ForEach(categories) { cat in
                ligne(cat.name, symbole: "film", id: "cat-\(cat.name)", or: false) { }
            }
        }
        .padding(Theme2.margePanneau)
        .frame(width: Theme2.largeurPanneau)
        .background(
            RoundedRectangle(cornerRadius: Theme2.rayonPanneau)
                .fill(
                    LinearGradient(colors: [Theme2.panneauHaut, Theme2.panneauBas],
                                   startPoint: .top, endPoint: .bottom)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Theme2.rayonPanneau)
                        .strokeBorder(Theme2.bordPanneau, lineWidth: 2)
                )
        )
        .shadow(color: .black.opacity(0.55), radius: 24, y: 14)
    }

    private func ligne(_ titre: String, symbole: String, id: String, or: Bool, action: @escaping () -> Void) -> some View {
        let actif = focus == id
        return Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: symbole)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(actif && or ? Theme2.accentOr : (actif ? .white : Theme2.texteSecondaire))
                    .frame(width: 22)
                Text(titre)
                    .font(.system(size: Theme2.policeLigne, weight: .semibold))
                    .foregroundStyle(actif ? .white : Theme2.texte)
                    .lineLimit(1)
                Spacer(minLength: 12)
                Image(systemName: actif ? "star.fill" : "star")
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(actif ? Theme2.accentOr : Theme2.texteSecondaire.opacity(0.75))
            }
            .padding(.horizontal, 16)
            .frame(height: Theme2.hauteurLigne)
            .background(
                RoundedRectangle(cornerRadius: Theme2.rayonLigne)
                    .fill(actif ? Theme2.ligneActiveFond : Theme2.ligneFond)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme2.rayonLigne)
                    .strokeBorder(actif ? Theme2.curseurCyan : Theme2.ligneBord, lineWidth: actif ? 2 : 1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme2.rayonLigne - 1)
                    .strokeBorder(actif ? Theme2.curseurViolet.opacity(0.65) : .clear, lineWidth: 1)
                    .padding(2)
            )
            .shadow(color: actif ? Theme2.curseurCyan.opacity(0.55) : .clear, radius: actif ? 10 : 0)
        }
        .buttonStyle(.plain)
        .focused($focus, equals: id)
    }

    // MARK: tuiles

    private var tuiles: some View {
        HStack(spacing: Theme2.ecartTuile) {
            tuile("AccueilTV", "TV", id: "t-tv") { kind = .live; panneauOuvert = true }
            tuile("AccueilVOD", "VOD", id: "t-vod") { kind = .vod; panneauOuvert = true }
            tuile("AccueilSeries", "SERIES", id: "t-series") { kind = .series; panneauOuvert = true }
        }
    }

    private func tuile(_ image: String, _ titre: String, id: String, action: @escaping () -> Void) -> some View {
        let actif = focus == id
        return Button(action: action) {
            ZStack(alignment: .bottomTrailing) {
                Image(image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: Theme2.largeurTuile, height: Theme2.hauteurTuile)
                    .clipped()
                LinearGradient(colors: [.clear, .black.opacity(0.55)],
                               startPoint: .center, endPoint: .bottom)
                Text(titre)
                    .font(.system(size: Theme2.policeTuile, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.trailing, 26)
                    .padding(.bottom, 16)
            }
            .frame(width: Theme2.largeurTuile, height: Theme2.hauteurTuile)
            .clipShape(RoundedRectangle(cornerRadius: Theme2.rayonTuile))
            .overlay(
                RoundedRectangle(cornerRadius: Theme2.rayonTuile)
                    .strokeBorder(actif ? Theme2.curseurCyan : Color.white.opacity(0.18), lineWidth: actif ? 2 : 1)
            )
            .shadow(color: .black.opacity(0.5), radius: 18, y: 10)
            .shadow(color: actif ? Theme2.curseurCyan.opacity(0.45) : .clear, radius: 16)
        }
        .buttonStyle(.plain)
        .focused($focus, equals: id)
    }
}
