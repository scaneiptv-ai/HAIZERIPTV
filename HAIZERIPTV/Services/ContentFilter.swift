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
