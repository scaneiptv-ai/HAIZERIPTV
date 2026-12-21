import Foundation

/// Date d'ajout d'un titre, telle que le portail la donne.
///
/// Formats acceptés : `AAAA-MM-JJ HH:MM:SS`, `AAAA-MM-JJ`, et un horodatage
/// Unix en secondes ou en millisecondes. Tout le reste est illisible : on ne
/// pose alors aucun badge.
enum AddedDate {

    /// Champs que les portails utilisent pour la date d'ajout.
    static let keys = ["added", "added_at", "date", "created_at"]

    private static let formats = [
        "yyyy-MM-dd HH:mm:ss",
        "yyyy-MM-dd'T'HH:mm:ss",
        "yyyy-MM-dd",
        "dd/MM/yyyy"
    ]

    static func parse(_ raw: String?) -> Date? {
        guard let brut = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !brut.isEmpty else { return nil }

        if let nombre = Double(brut), nombre > 0 {
            // Millisecondes si la valeur dépasse l'an 2001 en secondes.
            let secondes = nombre > 1_000_000_000_000 ? nombre / 1000 : nombre
            guard secondes > 1_000_000_000 else { return nil }
            return Date(timeIntervalSince1970: secondes)
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        for format in formats {
            formatter.dateFormat = format
            if let date = formatter.date(from: brut) { return date }
        }
        return nil
    }
}

extension MediaItem {

    /// Badge calculé **à l'affichage**, jamais stocké : une page mise en cache
    /// hier ne doit plus annoncer « AUJOURD'HUI » aujourd'hui.
    var newBadge: String? {
        guard let date = AddedDate.parse(addedRaw) else { return nil }
        if Calendar.current.isDateInToday(date) { return "AUJOURD'HUI" }
        if Calendar.current.isDateInYesterday(date) { return "HIER" }
        return nil
    }
}
