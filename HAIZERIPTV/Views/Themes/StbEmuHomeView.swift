import SwiftUI

/// Accueil du thème STBEmu, calqué sur les photos de l'application d'origine :
/// - une grande colonne en verre bleu au centre, en HAUT, avec le contenu de
///   l'onglet actif (FAVORITE / ALL / catégories…), qui défile ;
/// - en BAS, un carrousel de grandes tuiles photos (TV · VOD · SÉRIES ·
///   FAVORIS · RECHERCHE · SOURCE · RÉGLAGES) : la tuile active est au
///   centre avec un liseré cyan, ses voisines à gauche et à droite ;
/// - la colonne est collée au-dessus de la tuile active ;
/// - le curseur reste TOUJOURS dans la liste (les tuiles ne prennent pas le
///   focus) : haut/bas parcourt les catégories, et gauche/droite passe à la
///   colonne voisine — les 7 colonnes sont côte à côte dans une vue
///   défilante de la largeur d'une colonne, donc le moteur de focus tvOS
///   fait le déplacement nativement, même quand le curseur est sur une
///   catégorie ; la colonne qui prend le focus vient au centre et le
///   carrousel de tuiles tourne ;
/// - horloge en haut à droite, version en bas à droite.
struct StbEmuHomeView: View {

    @ObservedObject var model: AppModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore

    var onNavigate: (Route) -> Void
    var onPlay: (MediaItem) -> Void

    private struct Ligne: Identifiable {
        let id: String
        let titre: String
        var route: Route? = nil
        var icone: String = "tv"
        var etoile: Bool = true
        /// Affiche le séparateur « | » entre l'icône et le titre, comme STBEmu.
        var separateur: Bool = false
    }

    private struct Onglet {
        let titre: String
        let art: String
        var asset: String? = nil
    }

    /// Ordre du carrousel : TV → VOD → SÉRIES → FAVORIS → RECHERCHE → SOURCE → RÉGLAGES.
    private let onglets: [Onglet] = [
        Onglet(titre: "TV",
               art: "https://sc02.alicdn.com/kf/Aa9e92f87af5446b8bb7e36545d23d057o.png"),
        Onglet(titre: "VOD",
               art: "https://sc02.alicdn.com/kf/A352cb8a0f9bd4b89a1ae212d9552bcf5z.png"),
        Onglet(titre: "SÉRIES",
               art: "https://sc02.alicdn.com/kf/A49d27b7743a54fa791e7c910f5d990ees.png"),
        Onglet(titre: "FAVORIS", art: "", asset: "FavoritesArt"),
        Onglet(titre: "RECHERCHE", art: "", asset: "SearchArt"),
        Onglet(titre: "SOURCE",
               art: "https://sc02.alicdn.com/kf/A541338d2c4104a168d4ccee57424f594t.png"),
        Onglet(titre: "RÉGLAGES",
               art: "https://sc02.alicdn.com/kf/A315db2ccd3a042de9304cf60dda805ffE.png")
    ]

    // MARK: - Géométrie (écran Apple TV 1920 x 1080, proportions des photos)

    private let tileW: CGFloat = 420
    private let tileH: CGFloat = 190
    private let tileGap: CGFloat = 34
    private let tileTop: CGFloat = 748
    private let colW: CGFloat = 560
    private let colH: CGFloat = 604
    private let colTop: CGFloat = 100

    @State private var actif: Int = 0
    @FocusState private var focusLigne: String?

    /// Cache du contenu des sept colonnes. Sans lui, chaque déplacement du
    /// curseur reconstruisait les sept listes complètes (plusieurs centaines
    /// de lignes à chaque appui sur la télécommande) : c'est la cause
    /// principale du manque de fluidité de cet accueil.
    @State private var memoLignes: [Int: [Ligne]] = [:]
    @State private var memoCle: String = ""

    /// Catégories du portail (Stalker) : elles ne sont pas dans AppModel,
    /// il faut les demander comme le fait l'écran VOD / Séries.
    @StateObject private var genresVod = GenreStore()
    @StateObject private var genresSeries = GenreStore()

    private var sourceStalker: SourceConfig? {
        guard let s = settings.activeSource, s.kind == .stalker else { return nil }
        return s
    }

    // MARK: - Catégories

    private func nomsCategories(kind: ContentKind) -> [String] {
        if sourceStalker != nil {
            let store = kind == .vod ? genresVod : genresSeries
            return store.genres.map { $0.name }
                .filter { !library.data.hiddenCategories.contains($0) }
        }
        return library.ordered(model.categories(kind: kind,
                                                hidden: library.data.hiddenCategories,
                                                sort: settings.settings.sortMode,
                                                radio: .all))
            .map { $0.name }
    }

    private func categoriesEnCours(kind: ContentKind) -> Bool {
        guard sourceStalker != nil else { return false }
        let store = kind == .vod ? genresVod : genresSeries
        return !store.ready
    }

    // MARK: - Contenu de la colonne, onglet par onglet

    /// Signature légère de tout ce qui peut modifier le contenu des colonnes.
    /// Elle ne lit que quelques propriétés, alors que le calcul complet des
    /// sept listes parcourt toutes les catégories.
    private var signature: String {
        [
            settings.activeSource?.id.uuidString ?? "-",
            settings.activeSource?.displayName ?? "-",
            String(settings.settings.sortMode.rawValue),
            String(library.data.hiddenCategories.count),
            library.data.hiddenCategories.joined(separator: ","),
            String(library.data.categoryOrder.count),
            String(model.items.count),
            String(genresVod.genres.count),
            String(genresSeries.genres.count),
            genresVod.ready ? "1" : "0",
            genresSeries.ready ? "1" : "0"
        ].joined(separator: "|")
    }

    private func lignes(pour index: Int) -> [Ligne] {
        // Cache valide : on renvoie la liste déjà construite, sans rien
        // recalculer (c'est ce qui rend les déplacements instantanés).
        if memoCle == signature, let cache = memoLignes[index] { return cache }
        return lignesCalculees(pour: index)
    }

    private func lignesCalculees(pour index: Int) -> [Ligne] {
        // Identifiants préfixés par le numéro d'onglet : unique entre les
        // colonnes (le focus ne peut être que sur une seule ligne).
        lignesBrutes(pour: index).map { l in
            Ligne(id: "\(index)|\(l.id)", titre: l.titre, route: l.route,
                  icone: l.icone, etoile: l.etoile, separateur: l.separateur)
        }
    }

    /// Reconstruit le cache des sept colonnes d'un seul coup, hors du corps
    /// de la vue (l'état ne doit jamais être modifié pendant un rendu).
    private func rafraichirMemo() {
        var table: [Int: [Ligne]] = [:]
        table.reserveCapacity(onglets.count)
        for index in 0..<onglets.count {
            table[index] = lignesCalculees(pour: index)
        }
        memoLignes = table
        memoCle = signature
    }

    private func lignesBrutes(pour index: Int) -> [Ligne] {
        switch index {
        case 0: // TV
            var l: [Ligne] = [
                Ligne(id: "l-fav", titre: "FAVORITE", route: .favorites, icone: "tv", etoile: true),
                Ligne(id: "l-all", titre: "ALL", route: .liveAt(""), icone: "tv", etoile: true)
            ]
            for (i, nom) in nomsCategories(kind: .live).enumerated() {
                l.append(Ligne(id: "l-\(i)-\(nom)", titre: nom, route: .liveAt(nom),
                               icone: "tv", etoile: true, separateur: true))
            }
            return l

        case 1: // VOD
            var l: [Ligne] = [
                Ligne(id: "v-fav", titre: "FAVORITE", route: .favorites, icone: "film", etoile: true),
                Ligne(id: "v-all", titre: "ALL", route: .vod, icone: "film", etoile: true)
            ]
            let cats = nomsCategories(kind: .vod)
            if cats.isEmpty && categoriesEnCours(kind: .vod) {
                l.append(Ligne(id: "v-load", titre: "CHARGEMENT DES CATÉGORIES…",
                               icone: "arrow.triangle.2.circlepath", etoile: false))
            }
            for (i, nom) in cats.enumerated() {
                l.append(Ligne(id: "v-\(i)-\(nom)", titre: nom, route: .vodAt(nom),
                               icone: "tv", etoile: true, separateur: true))
            }
            l.append(Ligne(id: "v-search", titre: "RECHERCHER UN FILM", route: .search,
                           icone: "magnifyingglass", etoile: false))
            return l

        case 2: // SÉRIES
            var l: [Ligne] = [
                Ligne(id: "s-fav", titre: "FAVORITE", route: .favorites, icone: "tv", etoile: true),
                Ligne(id: "s-all", titre: "ALL", route: .series, icone: "tv", etoile: true)
            ]
            let cats = nomsCategories(kind: .series)
            if cats.isEmpty && categoriesEnCours(kind: .series) {
                l.append(Ligne(id: "s-load", titre: "CHARGEMENT DES CATÉGORIES…",
                               icone: "arrow.triangle.2.circlepath", etoile: false))
            }
            for (i, nom) in cats.enumerated() {
                l.append(Ligne(id: "s-\(i)-\(nom)", titre: nom, route: .seriesAt(nom),
                               icone: "tv", etoile: true, separateur: true))
            }
            l.append(Ligne(id: "s-search", titre: "RECHERCHER UNE SÉRIE", route: .search,
                           icone: "magnifyingglass", etoile: false))
            return l

        case 3: // FAVORIS
            return [
                Ligne(id: "f-all", titre: "TOUS LES FAVORIS", route: .favorites, icone: "tv", etoile: true),
                Ligne(id: "f-live", titre: "CHAÎNES FAVORITES", route: .favorites, icone: "tv", etoile: true, separateur: true),
                Ligne(id: "f-vod", titre: "FILMS FAVORIS", route: .favorites, icone: "tv", etoile: true, separateur: true),
                Ligne(id: "f-series", titre: "SÉRIES FAVORITES", route: .favorites, icone: "tv", etoile: true, separateur: true)
            ]

        case 4: // RECHERCHE
            return [
                Ligne(id: "r-all", titre: "RECHERCHER", route: .search, icone: "magnifyingglass", etoile: false),
                Ligne(id: "r-film", titre: "UN FILM", route: .search, icone: "magnifyingglass", etoile: false),
                Ligne(id: "r-serie", titre: "UNE SÉRIE", route: .search, icone: "magnifyingglass", etoile: false),
                Ligne(id: "r-chaine", titre: "UNE CHAÎNE", route: .search, icone: "magnifyingglass", etoile: false)
            ]

        case 5: // SOURCE
            let nom = settings.activeSource?.displayName ?? "Aucune source"
            return [
                Ligne(id: "src-list", titre: "MES SOURCES", route: .sources, icone: "tv", etoile: true, separateur: true),
                Ligne(id: "src-add", titre: "AJOUTER UNE SOURCE", route: .sources, icone: "plus.circle.fill", etoile: false),
                Ligne(id: "src-cur", titre: "ACTIVE : \(nom)", route: .sources, icone: "dot.radiowaves.left.and.right", etoile: false)
            ]

        default: // RÉGLAGES
            return [
                Ligne(id: "p-gen", titre: "RÉGLAGES GÉNÉRAUX", route: .settings, icone: "gearshape", etoile: false),
                Ligne(id: "p-theme", titre: "THÈME", route: .theme, icone: "paintpalette.fill", etoile: false),
                Ligne(id: "p-remote", titre: "TÉLÉCOMMANDE", route: .remote, icone: "appletvremote.gen1", etoile: false),
                Ligne(id: "p-logs", titre: "JOURNAL", route: .logs, icone: "doc.text.fill", etoile: false)
            ]
        }
    }

    /// Horloge isolée dans sa propre vue : sinon le rafraîchissement toutes
    /// les 20 s reconstruisait toute la page d'accueil. Le formateur est créé
    /// une seule fois, au lieu d'un `DateFormatter` par rendu.
    private struct HorlogeSTB: View {

        @State private var maintenant = Date()

        private static let format: DateFormatter = {
            let formateur = DateFormatter()
            formateur.dateFormat = "HH:mm"
            return formateur
        }()

        var body: some View {
            Text(Self.format.string(from: maintenant))
                .font(.system(size: 26, weight: .semibold))
                .foregroundColor(.white.opacity(0.95))
                .onReceive(Timer.publish(every: 20, on: .main, in: .common).autoconnect()) { valeur in
                    maintenant = valeur
                }
        }
    }

    @MainActor private var versionTexte: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        let themeName = ThemeManager.shared.currentTheme.name
        let switches = UserDefaults.standard.integer(forKey: "haizer_theme_switch_count")
        return "v\(version) · build \(build) — Thème: \(themeName) · T\(switches)"
    }

    // MARK: - Corps

    var body: some View {
        GeometryReader { geo in
            let largeur = geo.size.width
            let hauteur = geo.size.height

            ZStack(alignment: .topLeading) {
                fond

                // Horloge (haut droite)
                HorlogeSTB()
                    .padding(.trailing, 46)
                    .frame(width: largeur, alignment: .trailing)
                    .offset(y: 16)

                // Colonnes du contenu : les 7 colonnes sont côte à côte dans
                // une vue défilante large d'UNE colonne. Seule celle de
                // l'onglet actif est visible ; avec gauche/droite, le moteur
                // de focus tvOS passe nativement à la colonne voisine (même
                // mécanisme que la rangée de tuiles de l'accueil de base).
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 0) {
                            ForEach(0..<onglets.count, id: \.self) { idx in
                                colonne(idx)
                                    .frame(width: colW, height: colH)
                                    .id(idx)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .frame(width: colW, height: colH)
                    .scrollTargetBehavior(.viewAligned)
                    .offset(x: (largeur - colW) / 2, y: colTop)
                    .onChange(of: actif) { _, n in
                        // Recale la colonne active exactement au centre.
                        proxy.scrollTo(n, anchor: .center)
                    }
                }

                // Carrousel de tuiles, en bas
                tuiles(largeur: largeur)
                    .offset(y: tileTop)

                // Version (bas droite)
                Text(versionTexte)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundColor(.white.opacity(0.7))
                    .padding(.trailing, 34)
                    .frame(width: largeur, alignment: .trailing)
                    .offset(y: hauteur - 32)
            }
        }
        .onChange(of: focusLigne) { _, nouveau in
            // L'identifiant d'une ligne commence par « <onglet>| » : quand le
            // curseur passe dans une colonne voisine, on change d'onglet.
            guard let nouveau,
                  let barre = nouveau.firstIndex(of: "|"),
                  let idx = Int(nouveau[nouveau.startIndex..<barre]) else { return }
            if idx != actif {
                withAnimation(.easeInOut(duration: 0.18)) { actif = idx }
            }
        }
        .onAppear {
            rafraichirMemo()
            // Le curseur démarre dans la liste, comme sur les photos, et il
            // n'en sort jamais : les tuiles du bas ne prennent pas le focus.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                if focusLigne == nil {
                    focusLigne = lignes(pour: actif).first(where: { $0.route != nil })?.id
                }
            }
        }
        .task(id: settings.activeSource?.id) {
            // Catégories VOD et séries du portail Stalker.
            guard let src = sourceStalker else { return }
            await genresVod.load(source: src, kind: .vod)
            await genresSeries.load(source: src, kind: .series)
        }
        // Les catégories arrivent après le premier affichage (cache disque
        // puis portail) : le cache est reconstruit une fois, pas à chaque
        // déplacement du curseur.
        .onChange(of: signature) { _, _ in rafraichirMemo() }
    }

    // MARK: - Carrousel de tuiles (bas)

    private var vision: [Int] {
        let n = onglets.count
        return [(actif - 1 + n) % n, actif, (actif + 1) % n]
    }

    private func decalage(_ index: Int) -> Int {
        let n = onglets.count
        if index == actif { return 0 }
        if index == (actif - 1 + n) % n { return -1 }
        return 1
    }

    private func tuiles(largeur: CGFloat) -> some View {
        ZStack {
            ForEach(vision, id: \.self) { index in
                tuile(index)
                    .offset(x: CGFloat(decalage(index)) * (tileW + tileGap))
            }
        }
        .frame(width: largeur, height: tileH)
        .animation(.easeInOut(duration: 0.18), value: actif)
    }

    /// Tuile d'illustration : elle ne prend JAMAIS le focus (le curseur reste
    /// dans la liste) ; elle reflète seulement l'onglet actif.
    private func tuile(_ index: Int) -> some View {
        let estActif = actif == index
        let o = onglets[index]
        return ZStack {
            if let asset = o.asset {
                Image(asset)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                RemoteImage(url: o.art, contentMode: .fill)
            }
            Text(o.titre)
                .font(.system(size: 46, weight: .heavy, design: .rounded))
                .foregroundColor(.white)
                .shadow(color: .black.opacity(0.6), radius: 6, x: 0, y: 2)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .padding(.horizontal, 14)
        }
        .frame(width: tileW, height: tileH)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(estActif ? Color(hex: 0x67E8F9) : Color.white.opacity(0.22),
                        lineWidth: estActif ? 4 : 1)
        )
    }

    // MARK: - Colonnes du contenu

    // MARK: - Colonne du contenu

    private func colonne(_ index: Int) -> some View {
        let items = lignes(pour: index)
        return ScrollView {
            // Liste paresseuse : seules les lignes visibles sont construites.
            // Avant, les sept colonnes instanciaient toutes leurs centaines de
            // boutons à chaque rendu, ce qui saccadait la navigation.
            LazyVStack(spacing: 10) {
                ForEach(items) { ligne in
                    ligneView(ligne)
                }
            }
            .padding(14)
        }
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(LinearGradient(colors: [Color(hex: 0x1B4FB5).opacity(0.55),
                                              Color(hex: 0x10357E).opacity(0.55)],
                                     startPoint: .top, endPoint: .bottom))
        )
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(hex: 0x82B9FF).opacity(0.35), lineWidth: 1))
    }

    @ViewBuilder
    private func ligneView(_ ligne: Ligne) -> some View {
        let estFocus = focusLigne == ligne.id
        if let route = ligne.route {
            Button(action: { onNavigate(route) }) {
                contenuLigne(ligne, estFocus: estFocus)
            }
            .buttonStyle(.plain)
            .focused($focusLigne, equals: ligne.id)
        } else {
            contenuLigne(ligne, estFocus: false)
                .opacity(0.8)
        }
    }

    private func contenuLigne(_ ligne: Ligne, estFocus: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: ligne.icone)
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(estFocus ? Color(hex: 0x061E54) : Color(hex: 0x8FC2FF))
                .frame(width: 24)
            if ligne.separateur {
                Text("|")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(estFocus ? Color(hex: 0x061E54).opacity(0.6) : .white.opacity(0.45))
            }
            Text(ligne.titre)
                .font(.system(size: 27, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Spacer(minLength: 0)
            if ligne.route != nil {
                Image(systemName: ligne.etoile ? (estFocus ? "star.fill" : "star") : "chevron.right")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundColor(estFocus ? Color(hex: 0x1B4FB5) : .white.opacity(0.85))
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 66)
        .foregroundColor(estFocus ? Color(hex: 0x061E54) : .white)
        .background(
            RoundedRectangle(cornerRadius: 9)
                .fill(estFocus ? Color.white : Color.white.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .stroke(estFocus ? Color(hex: 0x67E8F9) : Color(hex: 0x96BEF5).opacity(0.30),
                        lineWidth: estFocus ? 2 : 1)
        )
        .animation(.easeOut(duration: 0.10), value: estFocus)
    }

    // MARK: - Fond

    private var fond: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x1C55C8), Color(hex: 0x0B2364)], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Color(hex: 0x2E7BE8).opacity(0.55), Color.clear],
                           center: .init(x: 0.5, y: 0.0), startRadius: 40, endRadius: 1200)
            RadialGradient(colors: [Color(hex: 0x051538).opacity(0.55), Color.clear],
                           center: .init(x: 0.5, y: 1.0), startRadius: 40, endRadius: 1000)
        }
        .ignoresSafeArea()
    }
}
