import Foundation

/// Filtre « Adulte (-18) » appliqué à l'import et à l'affichage.
extension SettingsStore {

    static let adultKeywords = [
        "adult", "adulte", "xxx", "xxl-x", "porn", "porno", "erotic", "érotique", "erotique",
        "18+", "+18", "-18", "x-rated", "brazzers", "hentai", "sexy", "hot video", "night club"
    ]

    static func matchesAdult(_ item: MediaItem, keywords: [String] = SettingsStore.adultKeywords) -> Bool {
        let haystack = (item.name + " " + item.category).lowercased()
        return keywords.contains { haystack.contains($0) }
    }

    static func matchesAdult(category: String, keywords: [String] = SettingsStore.adultKeywords) -> Bool {
        let haystack = category.lowercased()
        return keywords.contains { haystack.contains($0) }
    }
}

// MARK: - Filtre de langue à l'import (arabe + français uniquement)

/// Ne conserve que le contenu français (France) et le monde arabe.
///
/// Appliqué au direct, aux films ET aux séries. Un contenu n'est retiré que si
/// son nom ou sa catégorie désigne clairement une autre langue (mots de langue)
/// ou un pays hors zone (Allemagne, Albanie, pays de l'Est, Amérique latine…).
/// Sans indice, il est conservé : le but est d'écarter les bouquets étrangers,
/// pas de vider la playlist quand les noms sont peu bavards.
enum LiveLanguageFilter {

    /// Marqueurs arabes (langue, pays, bouquets).
    static let arabicMarkers = [
        "arabe", "arabic", "arab", "arabia", "arabie", "maroc", "morocco", "maghreb", "maghrib",
        "algerie", "algeria", "tunisie", "tunisia", "egypte", "egypt", "saoudi", "saudi", "ksa",
        "emirat", "emirates", "uae", "dubai", "abu dhabi", "qatar", "koweit", "kuwait", "bahrein",
        "bahrain", "oman", "liban", "lebanon", "syrie", "syria", "irak", "iraq", "jordanie",
        "jordan", "yemen", "palestine", "mauritanie", "soudan", "sudan", "mbc"
    ]

    /// Marqueurs français (langue, pays, bouquets).
    static let frenchMarkers = [
        "francais", "français", "french", "france", "fr", "belgique", "belgium", "suisse",
        "switzerland", "swiss", "canada", "quebec", "québec", "luxembourg", "monaco",
        "cote d ivoire", "côte d ivoire", "senegal", "sénégal", "cameroun", "congo", "madagascar",
        "togo", "benin", "bénin", "burkina", "mali", "guinee", "guinée", "niger", "tchad",
        "gabon", "burundi", "rwanda", "djibouti", "haiti", "haïti", "canal plus"
    ]

    /// Mots de langue étrangère : appliqués au nom ET à la catégorie.
    static let foreignLanguageWords = [
        "anglais", "english", "allemand", "german", "deutsch", "espagnol", "spanish", "españa",
        "italien", "italian", "italiano", "portugais", "portuguese", "turc", "turkish", "turkiye",
        "russe", "russian", "hindi", "urdu", "tagalog", "thai", "chinese", "japanese", "korean",
        "hebrew", "kurde", "kurdish", "persian", "farsi", "dutch", "polonais", "polish", "roumain",
        "bulgare", "grec", "greek", "tcheque", "hongrois", "serbe", "croate", "albanais",
        "suedois", "danois", "norvegien", "finnois", "latin", "latino", "nordic"
    ]

    /// Pays étrangers : cherchés dans la catégorie ET dans le nom, pour écarter
    /// les bouquets que le portail ne range pas dans une catégorie explicite.
    static let foreignCountries = [
        "usa", "us", "uk", "united kingdom", "britain", "british", "germany", "allemagne",
        "austria", "autriche", "spain", "espagne", "italy", "italie", "portugal", "brasil",
        "brazil", "bresil", "turkey", "turquie", "poland", "polska", "pologne", "russia",
        "russie", "netherlands", "nederland", "pays bas", "holland", "india", "pakistan",
        "philippines", "albania", "albanie", "romania", "roumanie", "greece", "grece", "grèce",
        "bulgaria", "bulgarie", "czech", "hungary", "hongrie", "serbia", "serbie", "croatia",
        "croatie", "slovenia", "slovaquie", "slovakia", "china", "chine", "japan", "japon",
        "korea", "coree", "corée", "vietnam", "thailande", "thaïlande", "indonesia", "malaysia",
        "afrique du sud", "south africa", "nigeria", "ghana", "kenya", "ethiopia", "scandinavie",
        "scandinavia", "sweden", "suede", "suède", "denmark", "danemark", "norway", "norvege",
        "norvège", "finland", "finlande", "iceland", "islande", "ex yu", "ex-yu", "balkan",
        "balkans", "mexico", "mexique", "argentina", "argentine", "colombia", "colombie",
        "chile", "chili", "peru", "perou", "pérou", "venezuela", "ecuador", "bolivia",
        "paraguay", "uruguay", "cuba", "israel", "israël", "iran", "afghanistan", "sri lanka",
        "nepal", "myanmar", "cambodia", "mongolia", "armenia", "armenie", "georgia", "georgie",
        "azerbaijan", "kazakhstan", "uzbekistan", "belarus", "ukraine", "moldova", "lithuania",
        "latvia", "estonia",
        // Ajouts : pays et bouquets explicitement hors zone (France + monde arabe).
        "deutschland", "german tv", "shqip", "shqiptar", "kosovo", "kosova", "bosnia", "bosnie",
        "macedonia", "macédoine", "macedoine", "montenegro", "monténégro", "moldavie", "tchéquie",
        "tchequie", "slovénie", "hollande", "pays-bas", "baltique", "baltics", "caucasus",
        "caucase", "adriatique", "adria", "benelux", "nordiques", "nordic", "arabic latin",
        "latinoamerica", "latino america", "hispanic", "america latina"
    ]

    /// Vrai si le texte contient des caractères arabes.
    static func containsArabic(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x0600...0x06FF).contains($0.value) || (0x0750...0x077F).contains($0.value) }
    }

    static func keep(_ item: MediaItem) -> Bool {
        if containsArabic(item.name + " " + item.category) { return true }

        let nameTokens = normalize(item.name)
        let categoryTokens = normalize(item.category)

        if matches(frenchMarkers, categoryTokens) || matches(frenchMarkers, nameTokens) { return true }
        if matches(arabicMarkers, categoryTokens) || matches(arabicMarkers, nameTokens) { return true }
        // Allemagne, Albanie, pays de l'Est… : écartés même quand le pays n'est
        // écrit que dans le nom du contenu (le portail ne range pas toujours
        // ces bouquets dans une catégorie explicite).
        // Un film ou une série n'est pas un bouquet : seul son classement dit
        // de quelle zone il vient. Chercher « us » ou « uk » dans un TITRE
        // écartait des films entiers (« Us », « Between Us »…), ce qui vidait
        // aussi l'onglet Films. Pour le direct, le nom reste examiné.
        let nameForZone = item.kind == .live ? nameTokens : " "
        if matches(foreignLanguageWords, categoryTokens) || matches(foreignLanguageWords, nameForZone) { return false }
        if matches(foreignCountries, categoryTokens) || matches(foreignCountries, nameForZone) { return false }

        // Aucun indice : on garde le contenu.
        return true
    }

    /// Minuscules, ponctuation remplacée par des espaces, encadré d'espaces
    /// pour permettre la recherche de mots entiers.
    private static func normalize(_ text: String) -> String {
        var buffer = ""
        for scalar in text.lowercased().unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                buffer.unicodeScalars.append(scalar)
            } else {
                buffer.append(" ")
            }
        }
        let joined = buffer.components(separatedBy: .whitespaces)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return " " + joined + " "
    }

    private static func matches(_ markers: [String], _ haystack: String) -> Bool {
        for marker in markers {
            if haystack.contains(" " + marker + " ") { return true }
            if marker.count > 4, haystack.contains(marker) { return true }
        }
        return false
    }
}
