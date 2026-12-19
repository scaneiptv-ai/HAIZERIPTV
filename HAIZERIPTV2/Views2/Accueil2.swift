import SwiftUI

/// Ecran d'accueil du nouveau design.
///
/// Reproduction des photos de reference : fond bleu en degrade, panneau de
/// categories flottant au centre-gauche, tuiles INFO / TV / VOD / SERIES en
/// bas. Le panneau s'ouvre et se ferme au bouton Menu, comme sur la reference.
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

    @State private var kind: ContentKind = .live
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
                Spacer(minLength: 0)
                tuiles
                    .padding(.horizontal, 60)
                    .padding(.bottom, 40)
            }

            if panneauOuvert {
                panneau
                    .frame(width: Theme2.largeurPanneau, alignment: .leading)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(.leading, 470)
                    .padding(.top, 74)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .onMoveCommand { direction in
            if direction == .up, !panneauOuvert { panneauOuvert = true }
        }
        .onExitCommand {
            if panneauOuvert { panneauOuvert = false }
        }
        .animation(.easeInOut(duration: 0.18), value: panneauOuvert)
    }

    // MARK: panneau de categories

    private var panneau: some View {
        VStack(spacing: Theme2.ecartLigne) {
            ligne("FAVORITE", id: "fav", etoile: true) { }
            ligne("ALL", id: "all", etoile: true) { }
            ForEach(categories) { cat in
                ligne(cat.name, id: "cat-\(cat.name)", etoile: true, icone: "line.3.horizontal.decrease") {
                    // La navigation vers la liste vient avec l'ecran Live/VOD.
                }
            }
        }
        .padding(10)
        .background(Theme2.panneau)
        .clipShape(RoundedRectangle(cornerRadius: Theme2.rayonPanneau))
        .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
    }

    @ViewBuilder
    private func ligne(_ titre: String, id: String, etoile: Bool, icone: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                if let icone {
                    Image(systemName: icone)
                        .font(.system(size: 15, weight: .semibold))
                }
                Text(titre)
                    .font(.system(size: Theme2.policeLigne, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 12)
                if etoile {
                    Image(systemName: "star")
                        .font(.system(size: 16, weight: .regular))
                }
            }
            .padding(.horizontal, 16)
            .frame(height: Theme2.hauteurLigne)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(focus == id ? Theme2.ligneActive : Theme2.ligne)
            .foregroundStyle(focus == id ? Theme2.texteSurActive : Theme2.texte)
            .clipShape(RoundedRectangle(cornerRadius: Theme2.rayonLigne))
        }
        .buttonStyle(.plain)
        .focused($focus, equals: id)
    }

    // MARK: tuiles du bas

    private var tuiles: some View {
        HStack(spacing: 22) {
            tuile("INFO", "lock.shield", Color(hex: 0xDCE7F7), Color(hex: 0x123A9E)) { }
            tuile("TV", "tv", Color(hex: 0x1B3FA8), .white) { kind = .live; panneauOuvert = true }
            tuile("VOD", "film", Color(hex: 0x7A1220), .white) { kind = .vod; panneauOuvert = true }
            tuile("SERIES", "rectangle.stack", Color(hex: 0x2A6FD6), .white) { kind = .series; panneauOuvert = true }
        }
    }

    private func tuile(_ titre: String, _ symbole: String, _ fond: Color, _ texte: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack(alignment: .center) {
                LinearGradient(colors: [fond.opacity(0.95), fond.opacity(0.65)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: symbole)
                    .font(.system(size: 64, weight: .regular))
                    .foregroundStyle(texte.opacity(0.18))
                Text(titre)
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(texte)
            }
            .frame(width: 420, height: 220)
            .clipShape(RoundedRectangle(cornerRadius: Theme2.rayonTuile))
        }
        .buttonStyle(.card)
    }
}
