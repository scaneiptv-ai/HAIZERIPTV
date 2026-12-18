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
                            "roumain", "hongrie", "hungary", "tcheque", "czech"]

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
    nonisolated static func keep(category: String) -> Bool {
        guard isEnabled else { return true }
        let texte = normalized(category)
        let lower = texte.lowercased()
        let jetons = lower.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        let premiers = texte.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map { $0.uppercased() }

        // Codes : le premier jeton de la catégorie (« DZ | ... »).
        if let code = premiers.first, code.count == 2 || code.count == 3 {
            if keepCodes.contains(code) { return true }
        }
        if dropCodes.contains(where: { $0.count > 2 && lower.hasPrefix($0.lowercased()) }) { return false }
        if jetons.contains(where: { dropCodes.contains($0.uppercased()) }) { return false }
        if jetons.contains(where: { keepCodes.contains($0.uppercased()) }) { return true }

        if keepWords.contains(where: { lower.contains($0) }) { return true }
        if dropWords.contains(where: { lower.contains($0) }) { return false }
        return true
    }

    static func keepAnyChannel(_ item: MediaItem) -> Bool {
        keep(category: item.category) && keep(category: item.name)
    }
}
