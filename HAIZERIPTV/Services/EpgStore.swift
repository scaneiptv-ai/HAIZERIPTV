import Foundation

/// Guide des programmes, charge **en entier** une seule fois puis servi
/// instantanement pour chaque chaine.
///
/// Pourquoi ce fichier : `get_short_epg` ne repond que pour une partie des
/// chaines de ce portail (verifie : `13847` renvoie 4 Ko de programmes,
/// `79541` renvoie `{"js":[]}`). Le guide complet existe pourtant, dans
/// `get_epg_info`, qui renvoie toutes les chaines d'un coup. Une seule
/// requete, 30 minutes de validite, et plus aucune requete au zapping : le
/// portail ne traite qu'une chose a la fois, on ne le derange donc jamais
/// pendant l'ouverture d'un flux.
enum EpgStore {

    struct Programme {
        let titre: String
        let debut: Date
        let fin: Date
    }

    private static var tables: [UUID: [String: [Programme]]] = [:]
    private static var dates: [UUID: Date] = [:]
    private static var enCours: Set<UUID> = []

    private static let validite: TimeInterval = 30 * 60

    /// Programme en cours et suivant pour une chaine.
    static func maintenant(source: SourceConfig, canal: String) async -> (courant: String, suivant: String, debut: Date?, fin: Date?) {
        let table = await table(source: source)
        guard let liste = table[canal], !liste.isEmpty else { return ("", "", nil, nil) }
        let instant = Date()
        if let index = liste.firstIndex(where: { $0.debut <= instant && instant < $0.fin }) {
            let suivant = index + 1 < liste.count ? liste[index + 1].titre : ""
            return (liste[index].titre, suivant, liste[index].debut, liste[index].fin)
        }
        // Aucun programme ne couvre l'instant : on propose le plus proche a
        // venir, sinon le dernier connu.
        if let prochain = liste.first(where: { $0.debut > instant }) {
            return (prochain.titre, "", prochain.debut, prochain.fin)
        }
        let dernier = liste[liste.count - 1]
        return (dernier.titre, "", dernier.debut, dernier.fin)
    }

    private static func table(source: SourceConfig) async -> [String: [Programme]] {
        if let connue = tables[source.id],
           let chargee = dates[source.id],
           Date().timeIntervalSince(chargee) < validite {
            return connue
        }
        if enCours.contains(source.id) {
            // Une seule requete a la fois par source.
            for _ in 0 ..< 40 {
                try? await Task.sleep(nanoseconds: 250_000_000)
                if let connue = tables[source.id] { return connue }
            }
            return tables[source.id] ?? [:]
        }
        enCours.insert(source.id)
        defer { enCours.remove(source.id) }

        let brut = await StalkerService(source: source).epgAll(period: 6)
        var propre: [String: [Programme]] = [:]
        propre.reserveCapacity(brut.count)
        for (canal, liste) in brut {
            propre[canal] = liste.map { Programme(titre: $0.titre, debut: $0.debut, fin: $0.fin) }
        }
        if !propre.isEmpty {
            tables[source.id] = propre
            dates[source.id] = Date()
        }
        return propre
    }
}
