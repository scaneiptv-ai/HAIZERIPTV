import Foundation

/// Filtre pays par catégorie (2.48).
///
/// Seul endroit à modifier pour changer la règle. Un préfixe de deux lettres
/// n'est reconnu que suivi d'un séparateur : « MA | MAROC » oui, « MAD » non.
enum CountryFilter {

    /// Codes gardés : monde arabe + France.
    static let keepCodes = ["AR", "FR", "DZ", "MA", "TN", "EG", "SA", "AE", "QA",
                            "KW", "BH", "OM", "IQ", "JO", "LB", "SY", "LY", "SD",
                            "YE", "MR", "PS"]

    /// Mots gardés, sans accents ni casse.
    static let keepWords = ["arab", "arabes", "arabic", "maghreb", "algerie",
                            "maroc", "tunisie", "egypt", "egypte", "saudi",
                            "emirates", "qatar", "kuwait", "france", "francais"]

    /// Codes explicitement écartés, même s'ils apparaissent en préfixe.
    static let dropCodes = ["TR", "PT", "UK", "AF", "ES", "IT", "DE", "NL", "BE",
                            "CH", "PL", "RO", "BG", "GR", "RU", "UA", "IN", "PK",
                            "CN", "JP", "KR", "BR", "MX", "AR_", "US"]

    /// Mots écartés.
    static let dropWords = ["turkey", "turquie", "turc", "portugal", "espagne",
                            "spain", "italie", "italy", "allemagne", "germany",
                            "deutsch", "england", "anglais", "english", "holland",
                            "netherlands", "belgique", "belgium", "suisse",
                            "switzerland", "pologne", "poland", "roumanie",
                            "bulgarie", "grece", "greece", "russie", "russia",
                            "ukraine", "inde", "india", "pakistan", "chine",
                            "china", "japon", "japan", "coree", "korea", "bresil",
                            "brazil", "mexique", "mexico", "albanie", "albania",
                            "serbie", "croatia", "slovenie", "bosnie", "kosovo",
                            "roumain", "hongrie", "hungary", "tcheque", "czech",
                            // B3 : hors zone, meme s'ils parlent francais.
                            "canada", "quebec", "québec", "dom tom", "dom-tom",
                            "guadeloupe", "martinique", "guyane", "reunion", "réunion",
                            "mayotte", "nouvelle caledonie", "nouvelle-calédonie",
                            "antilles", "st pierre", "saint pierre",
                            // 2.50i : Espagne / Amerique latine / ex-Yougoslavie
                            // encore visibles dans les bouquets.
                            "espana", "españa", "espagnol", "espanol", "hispanique",
                            "hispano", "latino", "latina", "castellano", "salvador",
                            "honduras", "guatemala", "nicaragua", "costa rica", "panama",
                            "panamá", "dominicana", "dominicain", "puerto rico", "cuba",
                            "mexico", "méxico", "colombia", "perou", "peru", "chili",
                            "argentine", "argentina", "venezuela", "equateur", "ecuador",
                            "bolivie", "bolivia", "paraguay", "uruguay", "ex you",
                            "ex yu", "ex-yu", "yugoslavia", "yougoslavie", "oslava",
                            "jugoslav", "balkans", "balkan", "adria", "baltique"]

    /// Réglage mémorisé : filtre actif par défaut.
    static var isEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: "countryFilterOn") == nil { return true }
            return UserDefaults.standard.bool(forKey: "countryFilterOn")
        }
        set { UserDefaults.standard.set(newValue, forKey: "countryFilterOn") }
    }

    nonisolated static func normalized(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
            .replacingOccurrences(of: "|", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "/", with: " ")
    }

    /// Vrai si la catégorie appartient au monde arabe ou à la France, ou si
    /// elle ne dit rien d'un pays (neutre : « SPORT », « CINEMA »).
    /// B1 : « TOUT », « FAVORIS »… toujours gardes, quel que soit le filtre.
    static let neutralWords = ["all", "tout", "tous", "toutes", "favoris", "favorites",
                               "favourite", "favourites", "fav", "accueil", "home"]

    /// Resultat du filtre pour une categorie.
    enum Verdict {
        case garde        // monde arabe ou France
        case ecarte       // autre pays, ou DOM-TOM / Canada
        case inconnu      // la categorie ne dit rien d'un pays
    }

    /// B2 : « AR » et « FR » sont acceptes comme mots isoles n'importe ou,
    /// pas seulement en prefixe (« BEIN | AR », « FR | CINEMA »).
    nonisolated static func verdict(_ category: String) -> Verdict {
        let texte = normalized(category)
        let lower = texte.lowercased()
        let jetons = lower.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        let premiers = texte.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map { $0.uppercased() }

        if jetons.contains(where: { neutralWords.contains($0) }) { return .garde }
        if let code = premiers.first, code.count == 2 || code.count == 3, keepCodes.contains(code) {
            return .garde
        }
        if dropCodes.contains(where: { $0.count > 2 && lower.hasPrefix($0.lowercased()) }) { return .ecarte }
        if jetons.contains(where: { dropCodes.contains($0.uppercased()) }) { return .ecarte }
        if jetons.contains(where: { keepCodes.contains($0.uppercased()) }) { return .garde }
        if keepWords.contains(where: { lower.contains($0) }) { return .garde }
        if dropWords.contains(where: { lower.contains($0) }) { return .ecarte }
        // 2.50k : « AUSTRALIA », « AUSTRIA », « ASIA CHANNELS »… sont dans la
        // liste des pays du direct, on la reutilise telle quelle.
        if foreignWords.contains(where: { $0.count > 2 && lower.contains($0) }) { return .ecarte }
        return .inconnu
    }

    nonisolated static func keep(category: String) -> Bool {
        guard isEnabled else { return true }
        switch verdict(category) {
        case .garde: return true
        case .ecarte: return false
        // Les categories muettes restent affichees : les masquer vidait les
        // bouquets « SPORT », « CINEMA », « NETFLIX ». Elles sont listees
        // dans le diag pour etre traitees une par une.
        case .inconnu: return true
        }
    }

    /// 2.50k : tous les mots « pays / langue etrangere » deja utilises pour le
    /// direct. Une categorie qui en contient un est ecartee, sans liste a
    /// maintenir en double.
    static var foreignWords: [String] {
        LiveLanguageFilter.foreignCountries + LiveLanguageFilter.foreignLanguageWords
    }

    /// B8 : une ligne de diag qui dit ce que le filtre a vraiment fait.
    nonisolated static func report(_ categories: [String]) -> String {
        guard isEnabled else { return "inactif (tout affiche)" }
        var gardees: [String] = []
        var ecartees: [String] = []
        var inconnues: [String] = []
        for nom in Set(categories) {
            switch verdict(nom) {
            case .garde: gardees.append(nom)
            case .ecarte: ecartees.append(nom)
            case .inconnu: inconnues.append(nom)
            }
        }
        gardees.sort()
        ecartees.sort()
        inconnues.sort()
        let tete = { (liste: [String]) in liste.prefix(10).joined(separator: ", ") }
        return "actif · gardees \(gardees.count) (\(tete(gardees))) · ecartees \(ecartees.count) (\(tete(ecartees))) · inconnues \(inconnues.count) (\(tete(inconnues)))"
    }

    static func keepAnyChannel(_ item: MediaItem) -> Bool {
        keep(category: item.category) && keep(category: item.name)
    }
}
