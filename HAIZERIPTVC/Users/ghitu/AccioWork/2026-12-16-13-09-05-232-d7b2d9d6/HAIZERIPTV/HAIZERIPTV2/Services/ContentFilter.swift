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
        "jordan", "yemen", "palestine", "mauritanie", "soudan", "sudan", "mbc",
        // 2.45 : bouquets arabes dont le nom ne dit pas le pays.
        "ar", "arab", "bein", "osn", "shahid", "rotana", "jazeera", "arabiya",
        "alkass", "ssc", "ad sport", "dubai", "abu dhabi", "lbc", "otv",
        "al manar", "mayadeen", "ennahar", "echorouk", "nessma", "hannibal",
        "watania", "samira", "tamazight", "canal algerie", "elhiwar", "chada",
        "zitouna", "mosaique", "telvza", "assadissa", "aflam", "cinema ar"
    ]

    /// Marqueurs français (langue, pays, bouquets).
    static let frenchMarkers = [
        "francais", "français", "french", "france", "fr", "belgique", "belgium", "suisse",
        "switzerland", "swiss", "canada", "quebec", "québec", "luxembourg", "monaco",
        "cote d ivoire", "côte d ivoire", "senegal", "sénégal", "cameroun", "congo", "madagascar",
        "togo", "benin", "bénin", "burkina", "mali", "guinee", "guinée", "niger", "tchad",
        "gabon", "burundi", "rwanda", "djibouti", "haiti", "haïti", "canal plus",
        // 2.45 : chaînes françaises reconnaissables sans le mot « France ».
        "tf1", "france 2", "france 3", "france 4", "france 5", "franceinfo",
        "m6", "rmc", "bfm", "cnews", "lci", "arte", "tmc", "w9", "cstar",
        "gulli", "tv5", "francetv", "canal plus", "canal+", "rtl9", "paris premiere",
        "serie club", "ushuaia", "rmc story", "rmc decouverte"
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
        // 2.50k : continents et zones encore affiches en categories.
        "asia", "asie", "australia", "australe", "oceania", "oceanie", "pacific", "pacifique",
        "austria", "autriche", "sweden", "suede",
         "latvia", "estonia",
        // 2.50i : Espagne et Amerique latine, tres presents en direct.
        "espana", "españa", "espanol", "español", "castellano", "hispano", "latino",
        "salvador", "honduras", "guatemala", "nicaragua", "costa rica", "panama",
        "panamá", "dominicana", "dominican", "puerto rico", "cuba", "mexico", "méxico",
        "colombia", "peru", "perú", "chile", "argentina", "venezuela", "ecuador",
        "bolivia", "paraguay", "uruguay", "ex yu", "ex-yu", "yugoslavia", "oslava",
        "jugoslav", "balkan", "adria",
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

    /// Marqueurs pré-triés et indexés une seule fois au chargement.
    ///
    /// Mesures à l'origine : 9 051 ms pour 71 368 contenus (`filtres : 9051 ms`
    /// à l'écran). Deux causes : une chaîne reconstruite caractère par caractère
    /// pour chaque nom ET chaque catégorie, puis ~200 marqueurs comparés un par
    /// un à chaque contenu.
    ///
    /// Ici : les marqueurs courts deviennent un `Set` (comparaison O(1) sur les
    /// mots du contenu) et les marqueurs longs sont **indexés par leur premier
    /// mot**. Pour un contenu, on ne teste donc que les rares marqueurs dont le
    /// premier mot est présent (« abu » → « abu dhabi »), au lieu de balayer
    /// tout le vocabulaire.
    private struct Markers {
        let single: Set<String>
        let byFirstWord: [String: [String]]

        init(_ list: [String]) {
            var courts = Set<String>()
            var index: [String: [String]] = [:]
            for marker in list {
                if marker.count <= 4 {
                    courts.insert(marker)
                } else {
                    let premier = marker.split(separator: " ").first.map(String.init) ?? marker
                    index[premier, default: []].append(marker)
                }
            }
            single = courts
            byFirstWord = index
        }

        func match(words: Set<String>, flat: String) -> Bool {
            if !single.isDisjoint(with: words) { return true }
            for word in words {
                guard let candidats = byFirstWord[word] else { continue }
                for phrase in candidats where flat.contains(phrase) { return true }
            }
            return false
        }
    }

    private static let arabic = Markers(arabicMarkers)
    private static let french = Markers(frenchMarkers)
    private static let language = Markers(foreignLanguageWords)
    private static let countries = Markers(foreignCountries)

    static func keep(_ item: MediaItem) -> Bool {
        let lower = (item.name + " " + item.category).lowercased()
        if containsArabic(lower) { return true }

        // Trait d'union et souligné séparent des mots pour un bouquet
        // (« EX-YU », « CANAL_PLUS ») : ramenés à des espaces une seule fois.
        let flat = lower.replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ")
        let words = Set(flat.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))

        if french.match(words: words, flat: flat) { return true }
        if arabic.match(words: words, flat: flat) { return true }
        // Allemagne, Albanie, pays de l'Est… : écartés même quand le pays n'est
        // écrit que dans le nom de la chaîne (le portail ne range pas toujours
        // ces bouquets dans une catégorie explicite).
        if language.match(words: words, flat: flat) { return false }
        if countries.match(words: words, flat: flat) { return false }

        // Aucun indice : on garde la chaîne.
        return true
    }

    /// 2.45 : liste **blanche** pour le direct, à la demande.
    ///
    /// On ne garde que le monde arabe et les bouquets français ; tout le reste
    /// est écarté, y compris les chaînes sans aucun indice de pays (c''est le
    /// but : « supprime tous les autres pays »). Les films et séries ne
    /// passent pas par ici : leur nom ne dit presque jamais le pays.
    static func keepStrict(_ item: MediaItem) -> Bool {
        let lower = (item.name + " " + item.category).lowercased()
        if containsArabic(lower) { return true }

        let flat = lower.replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ")
        let words = Set(flat.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))

        if french.match(words: words, flat: flat) { return true }
        if arabic.match(words: words, flat: flat) { return true }
        return false
    }
}
