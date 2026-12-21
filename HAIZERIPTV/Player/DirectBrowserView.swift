import SwiftUI

/// Une ligne de la colonne « catégories » du sélecteur de direct.
struct BrowseCategorie: Identifiable, Hashable {
    let id: String
    let label: String
    let count: Int?
}

/// Sélecteur à deux colonnes du direct : catégories à gauche, chaînes à droite.
///
/// Particularité importante : le panneau garde LUI-MÊME le focus et traite les
/// quatre flèches. Aucun bouton natif n'intercepte les touches, donc :
///   • GAUCHE / DROITE passent toujours d'une colonne à l'autre ;
///   • HAUT / BAS défilent dans la colonne active, sans attendre le moteur de
///     focus de tvOS (c'était la cause du blocage dans la colonne des chaînes) ;
///   • OK valide la ligne en surbrillance.
///
/// Les listes sont indexées par catégorie une seule fois à l'ouverture : le
/// changement de catégorie est un simple accès au dictionnaire, donc instantané.
struct DirectBrowserView: View {
    let categories: [BrowseCategorie]
    /// Chaînes déjà triées, rangées par catégorie, plus deux entrées spéciales
    /// `__ALL__` et `__FAV__`.
    let groupes: [String: [MediaItem]]
    let favoris: Set<String>
    let identifiantCourant: String
    var onActivity: () -> Void
    var onSelect: (MediaItem) -> Void
    var onClose: () -> Void

    @State private var catIndex: Int
    @State private var chanIndex: Int
    @State private var colonne: Colonne
    @State private var chaines: [MediaItem]
    @State private var categorieActive: String
    @FocusState private var focused: Bool

    private enum Colonne { case categories, chaines }

    init(currentID: String,
         currentCategory: String,
         categories: [BrowseCategorie],
         groupes: [String: [MediaItem]],
         favoris: Set<String>,
         onActivity: @escaping () -> Void,
         onSelect: @escaping (MediaItem) -> Void,
         onClose: @escaping () -> Void) {
        self.categories = categories
        self.groupes = groupes
        self.favoris = favoris
        self.identifiantCourant = currentID
        self.onActivity = onActivity
        self.onSelect = onSelect
        self.onClose = onClose

        // Ouverture sur la catégorie de la chaîne en cours, focus sur cette
        // chaîne : on retrouve tout de suite là où on en est.
        let categorie = categories.contains(where: { $0.id == currentCategory }) ? currentCategory : "__ALL__"
        let liste = groupes[categorie] ?? []
        let position = liste.firstIndex(where: { $0.id == currentID }) ?? 0
        _catIndex = State(initialValue: categories.firstIndex(where: { $0.id == categorie }) ?? 0)
        _chanIndex = State(initialValue: position)
        _colonne = State(initialValue: .chaines)
        _chaines = State(initialValue: liste)
        _categorieActive = State(initialValue: categorie)
    }

    var body: some View {
        ZStack {
            // Voile dégradé : lisible sans masquer complètement le direct.
            LinearGradient(colors: [.black.opacity(0.68), .black.opacity(0.30), .black.opacity(0.74)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            HStack(alignment: .top, spacing: 36) {
                colonneCategories
                    .frame(width: 480)
                colonneChaines
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 68)
            .padding(.top, 56)
            .padding(.bottom, 44)
        }
        .contentShape(Rectangle())
        .focusable()
        .focused($focused)
        .onAppear {
            // Le panneau prend le focus immédiatement : les flèches lui
            // arrivent directement, sans passer par le moteur de focus tvOS.
            // async : laisse le temps à la vue d'entrer dans la hiérarchie,
            // sinon l'affectation est perdue à l'ouverture.
            DispatchQueue.main.async { focused = true }
        }
        .onMoveCommand(perform: deplacer)
        .onTapGesture(perform: valider)
        .onExitCommand(perform: onClose)
    }

    // MARK: Navigation

    private func deplacer(_ direction: MoveCommandDirection) {
        switch direction {
        case .left:
            guard colonne == .chaines else { return }
            colonne = .categories
        case .right:
            guard colonne == .categories else { return }
            guard !chaines.isEmpty else { return }
            colonne = .chaines
            chanIndex = min(chanIndex, chaines.count - 1)
        case .up:
            if colonne == .categories {
                guard catIndex > 0 else { return }
                catIndex -= 1
                appliquerCategorie()
            } else {
                guard chanIndex > 0 else { return }
                chanIndex -= 1
            }
        case .down:
            if colonne == .categories {
                guard catIndex < categories.count - 1 else { return }
                catIndex += 1
                appliquerCategorie()
            } else {
                guard chanIndex < chaines.count - 1 else { return }
                chanIndex += 1
            }
        @unknown default:
            return
        }
        onActivity()
    }

    /// OK : sur une catégorie on passe aux chaînes, sur une chaîne on la lance.
    private func valider() {
        if colonne == .categories {
            appliquerCategorie()
            guard !chaines.isEmpty else { return }
            colonne = .chaines
            chanIndex = 0
            onActivity()
            return
        }
        guard chaines.indices.contains(chanIndex) else { return }
        onSelect(chaines[chanIndex])
    }

    private func appliquerCategorie() {
        guard categories.indices.contains(catIndex) else { return }
        categorieActive = categories[catIndex].id
        chaines = groupes[categorieActive] ?? []
        chanIndex = 0
    }

    // MARK: Colonnes

    private var colonneCategories: some View {
        VStack(alignment: .leading, spacing: 10) {
            entete("square.grid.2x2.fill", "CATÉGORIES", detail: nil, nombre: nil)

            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(categories.indices, id: \.self) { index in
                            ligneCategorie(index)
                                .id(categories[index].id)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .onChange(of: catIndex) { _, index in
                    guard categories.indices.contains(index) else { return }
                    proxy.scrollTo(categories[index].id, anchor: .center)
                }
                .onAppear {
                    guard categories.indices.contains(catIndex) else { return }
                    let cible = categories[catIndex].id
                    DispatchQueue.main.async { proxy.scrollTo(cible, anchor: .center) }
                }
            }
        }
    }

    private func ligneCategorie(_ index: Int) -> some View {
        let categorie = categories[index]
        let selectionnee = index == catIndex
        let active = selectionnee && colonne == .categories
        return HStack(spacing: 10) {
            Text(categorie.label)
                .font(.system(size: 25, weight: active ? .bold : .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 6)
            if let compte = categorie.count, compte > 0 {
                Text("\(compte)")
                    .font(.system(size: 19, weight: .semibold))
                    .monospacedDigit()
                    .opacity(active ? 0.9 : 0.65)
            }
        }
        .foregroundStyle(.white.opacity(active ? 1 : (selectionnee ? 0.9 : 0.72)))
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(active ? Color.white.opacity(0.30)
                             : (selectionnee ? Color.white.opacity(0.13) : Color.clear))
        )
    }

    private var colonneChaines: some View {
        VStack(alignment: .leading, spacing: 10) {
            entete("tv.fill", "CHAÎNES", detail: libelleCategorieActive, nombre: chaines.count)

            if chaines.isEmpty {
                Text("Aucune chaîne dans cette catégorie")
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(.top, 46)
                    .padding(.leading, 12)
                Spacer(minLength: 0)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: 6) {
                            ForEach(chaines.indices, id: \.self) { index in
                                ligneChaine(index)
                                    .id(chaines[index].id)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .onChange(of: chanIndex) { _, index in
                        guard chaines.indices.contains(index) else { return }
                        proxy.scrollTo(chaines[index].id, anchor: .center)
                    }
                    .onChange(of: categorieActive) { _, _ in
                        // Nouvelle catégorie : on repart du haut de la liste.
                        DispatchQueue.main.async {
                            guard let premiere = chaines.first else { return }
                            proxy.scrollTo(premiere.id, anchor: .top)
                        }
                    }
                    .onAppear {
                        let cible = chaines.indices.contains(chanIndex) ? chaines[chanIndex].id : chaines.first?.id
                        DispatchQueue.main.async {
                            guard let cible else { return }
                            proxy.scrollTo(cible, anchor: .center)
                        }
                    }
                }
            }
        }
    }

    private func ligneChaine(_ index: Int) -> some View {
        let chaine = chaines[index]
        let enCours = chaine.id == identifiantCourant
        let selectionnee = index == chanIndex
        let active = selectionnee && colonne == .chaines
        return HStack(spacing: 14) {
            if !chaine.displayNumber.isEmpty {
                Text(chaine.displayNumber)
                    .font(.system(size: 20, weight: .heavy))
                    .foregroundStyle(Palette.focusCyan)
                    .frame(minWidth: 56, alignment: .trailing)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(chaine.name)
                    .font(.system(size: 25, weight: active || enCours ? .bold : .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if !chaine.currentProgram.isEmpty {
                    Text(chaine.currentProgram)
                        .font(.system(size: 17))
                        .foregroundStyle(.white.opacity(0.65))
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if favoris.contains(chaine.id) {
                Image(systemName: "star.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(.yellow)
            }
            if enCours {
                Text("EN COURS")
                    .font(.system(size: 14, weight: .heavy))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Palette.focusCyan, in: Capsule())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(active ? Color.white.opacity(0.30)
                             : (selectionnee ? Color.white.opacity(0.13) : Color.clear))
        )
    }

    private var libelleCategorieActive: String {
        categories.first(where: { $0.id == categorieActive })?.label ?? "Toutes les chaînes"
    }

    private func entete(_ symbole: String, _ titre: String, detail: String?, nombre: Int?) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbole)
                .font(.system(size: 20))
            Text(titre)
                .font(.system(size: 23, weight: .heavy))
            if let detail {
                Text(detail)
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if let nombre {
                Text("\(nombre)")
                    .font(.system(size: 19, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
        .foregroundStyle(.white.opacity(0.88))
        .padding(.horizontal, 6)
    }
}
