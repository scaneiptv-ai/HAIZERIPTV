import Foundation

/// Filtre « pays » : ne garde que les bouquets du monde arabe et français.
///
/// 2.51 : toute la décision se prend sur des **mots entiers**. L'ancienne
/// version cherchait « fr » ou « ar » à l'intérieur des mots : « AFRICA »
/// contenait « fr », « U.S.A » contenait « sa ». Désormais :
///   1. normalisation (minuscules, sans accents, « U.S.A » → « usa »,
///      tout caractère non alphanumérique → espace) ;
///   2. découpage en mots entiers ;
///   3. exclusion PRIORITAIRE (même si un mot arabe/français est présent) ;
///   4. inclusion si un mot entier appartient à la liste des mots gardés ;
///   5. sinon : catégorie « non reconnue » (masquée, mais listée au diag).
///
/// Les deux listes sont ici et nulle part ailleurs.
enum CountryFilter {

    // MARK: Les deux listes

    /// 1b : exclusion prioritaire. Un seul de ces mots entiers suffit à
    /// écarter la catégorie, même si elle contient aussi « fr » ou « ar ».
    static let excludeWords: Set<String> = [
        "africa", "afrique", "usa", "us", "uk", "canada", "quebec", "espana",
        "spain", "italia", "germany", "turkish", "turk", "portugal", "latino",
        "romania", "scandinavia", "international", "dom", "tom", "yougoslavia",
        // Compléments mesurés sur le portail (continents et pays voisins).
        "asia", "asie", "australia", "australie", "austria", "autriche",
        "sweden", "suede", "belgium", "belgique", "luxembourg", "suisse",
        "switzerland", "netherlands", "hollande", "poland", "pologne",
        "russia", "russie", "ukraine", "albania", "albanie", "greece", "grece",
        "bulgaria", "bulgarie", "serbia", "serbie", "croatia", "croatie",
        "bosnia", "bosnie", "macedonia", "slovenia", "slovaquie", "hongrie",
        "hungary", "roumanie", "moldova", "baltics", "balkan", "balkans",
        "adria", "caucasus", "israel", "iran", "india", "pakistan", "china",
        "japan", "korea", "vietnam", "thailand", "indonesia", "malaysia",
        "philippines", "mexico", "mexique", "argentina", "colombia", "chile",
        "peru", "venezuela", "ecuador", "bolivia", "paraguay", "uruguay",
        "cuba", "brasil", "brazil", "bresil", "nigeria", "ghana", "kenya",
        "ethiopia", "senegal", "cameroun", "congo", "madagascar", "mali",
        "guinee", "niger", "tchad", "gabon", "burundi", "rwanda", "haiti",
        "oceanie", "oceania", "pacific", "pacifique", "exyu", "yugoslavia"
    ]

    /// 1c : inclusion. La catégorie est gardée si **au moins un** mot entier
    /// est présent dans cette liste.
    static let includeWords: Set<String> = [
        "fr", "france", "francais", "ar", "arab", "arabe", "arabes", "arabic",
        "arabia", "ksa", "saudi", "maghreb", "dz", "algerie", "ma", "maroc",
        "tn", "tunisie", "eg", "egypt", "egypte", "ae", "uae", "emirates",
        "qa", "qatar", "kw", "kuwait", "bh", "bahrain", "om", "oman", "iq",
        "iraq", "jo", "jordan", "lb", "lebanon", "sy", "syria", "ly", "libya",
        "sd", "sudan", "ye", "yemen", "mr", "mauritanie", "ps", "palestine",
        "shahid", "osn", "mbc", "alwan",
        // Mots de bouquets arabes fréquents sur ce portail (mesurés).
        "beinsport", "bein", "rotana", "jazeera", "arabiya", "alkass", "ssc",
        "lbc", "otv", "nessma", "elhiwar", "echorouk", "ennahar", "watania",
        "samira", "tamazight", "aflam", "canal", "canalplus", "tf1", "m6",
        "rmc", "bfm", "cnews", "lci", "arte", "tmc", "w9", "cstar", "gulli",
        "tv5", "francetv", "ushuaia", "paris", "comedy", "serieclub"
    ]

    /// 1d : toujours gardés, quel que soit le reste.
    static let neutralWords: Set<String> = [
        "tout", "toutes", "tous", "all", "favoris", "favorites", "favori",
        "fav", "accueil", "home"
    ]

    // MARK: Réglage

    /// Choix mémorisé, actif par défaut.
    static var isEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: "countryFilterOn") == nil { return true }
            return UserDefaults.standard.bool(forKey: "countryFilterOn")
        }
        set { UserDefaults.standard.set(newValue, forKey: "countryFilterOn") }
    }

    // MARK: Normalisation

    /// Minuscules, sans accents, points des sigles supprimés, puis tout
    /// caractère non alphanumérique remplacé par une espace.
    static func normalize(_ text: String) -> String {
        var t = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
        // « U.S.A » → « USA » : on retire le point entre deux lettres isolées.
        t = t.replacingOccurrences(of: "([a-z])\\.(?=[a-z])", with: "$1", options: .regularExpression)
        let autorises = CharacterSet.alphanumerics
        var sortie = ""
        for scalaire in t.unicodeScalars {
            sortie.append(autorises.contains(scalaire) ? Character(scalaire) : " ")
        }
        return sortie
    }

    /// Mots entiers d'un nom de catégorie.
    static func words(_ text: String) -> [String] {
        normalize(text).split(whereSeparator: { $0 == " " }).map(String.init).filter { !$0.isEmpty }
    }

    // MARK: Décision

    enum Decision: Equatable {
        case garde(String)      // mot qui a déclenché la garde
        case ecarte(String)     // mot qui a déclenché l'exclusion
        case inconnu            // aucun mot reconnu
    }

    /// 2.51 : memoisation. Le direct compte 12 196 chaines : sans cache, la
    /// normalisation regex etait refaite pour chaque chaine (≈ 10 s avant
    /// d'afficher les categories).
    private static var memo: [String: Decision] = [:]
    private static let verrou = NSLock()

    static func verdict(_ category: String) -> Decision {
        verrou.lock()
        if let connu = memo[category] { verrou.unlock(); return connu }
        verrou.unlock()
        let decision = calculer(category)
        verrou.lock()
        memo[category] = decision
        verrou.unlock()
        return decision
    }

    private static func calculer(_ category: String) -> Decision {
        let mots = words(category)
        guard !mots.isEmpty else { return .inconnu }
        if mots.contains(where: { neutralWords.contains($0) }) { return .garde("tout/favoris") }
        // 1b : l'exclusion passe AVANT l'inclusion.
        if let mot = mots.first(where: { excludeWords.contains($0) }) { return .ecarte(mot) }
        if let mot = mots.first(where: { includeWords.contains($0) }) { return .garde(mot) }
        return .inconnu
    }

    /// Vrai si la catégorie doit être affichée.
    static func keep(category: String) -> Bool {
        guard isEnabled else { return true }
        switch verdict(category) {
        case .garde: return true
        case .ecarte: return false
        case .inconnu: return false   // 1d : masquée, mais listée au diag
        }
    }

    // MARK: Rapport pour le diagnostic

    static func report(_ categories: [String]) -> String {
        var gardees: [(String, String)] = []
        var ecartees: [(String, String)] = []
        var inconnues: [String] = []
        var vues = Set<String>()
        for nom in categories where !vues.contains(nom) {
            vues.insert(nom)
            switch verdict(nom) {
            case .garde(let mot): gardees.append((nom, mot))
            case .ecarte(let mot): ecartees.append((nom, mot))
            case .inconnu: inconnues.append(nom)
            }
        }
        func tete(_ liste: [(String, String)]) -> String {
            liste.prefix(10).map { "\($0.0) [\($0.1)]" }.joined(separator: ", ")
        }
        return "filtre pays : \(isEnabled ? "actif" : "inactif") · \(gardees.count) gardees (\(tete(gardees))) · \(ecartees.count) ecartees (\(tete(ecartees))) · \(inconnues.count) non reconnues (\(inconnues.prefix(10).joined(separator: ", ")))"
    }
}
