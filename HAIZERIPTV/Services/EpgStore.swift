import Foundation

/// Guide des programmes, charge **en entier** une seule fois puis servi
/// instantanement pour chaque chaine.
///
/// Mesures sur ce portail (18/12) : `get_epg_info&period=6` renvoie 5,98 Mo,
/// 1 059 chaines, 8 417 programmes, en 1,19 s. `get_short_epg`, lui, ne repond
/// que pour une partie des chaines — d'ou l'impression que « l'EPG ne marche
/// pas ».
///
/// Le guide complet est donc mis en cache SUR DISQUE (Caches) pendant 3 h :
/// au deuxieme lancement il n'y a plus aucune requete, et le portail n'est
/// jamais derange pendant l'ouverture d'un flux.
enum EpgStore {

    struct Programme {
        let titre: String
        let debut: Date
        let fin: Date
    }

    private static var tables: [UUID: [String: [Programme]]] = [:]
    private static var dates: [UUID: Date] = [:]
    private static var enCours: Set<UUID> = []

    private static let validite: TimeInterval = 3 * 3600

    /// Programme en cours et suivant pour une chaine.
    static func maintenant(source: SourceConfig, canal: String) async -> (courant: String, suivant: String, debut: Date?, fin: Date?) {
        let table = await table(source: source)
        guard let liste = table[canal], !liste.isEmpty else {
            // 2.51 : certaines chaines sont absentes du guide global. On tente
            // alors le guide de la chaine seule (get_short_epg avec ch_id,
            // puis get_simple_data_table avec date et p, comme le middleware).
            let seul = await StalkerService(source: source).epg(channelID: canal)
            if !seul.current.isEmpty {
                await Diagnostics.shared.epg("canal \(canal) : \(seul.current) (requete unitaire, absent du guide global)")
                return (seul.current, seul.next, seul.start, seul.end)
            }
            await Diagnostics.shared.epg("canal \(canal) : absent du guide (\(table.count) chaines) et requete unitaire vide")
            return ("", "", nil, nil)
        }
        let instant = Date()
        if let index = liste.firstIndex(where: { $0.debut <= instant && instant < $0.fin }) {
            let suivant = index + 1 < liste.count ? liste[index + 1].titre : ""
            await Diagnostics.shared.epg("canal \(canal) : \(liste[index].titre) · suivant \(suivant)")
            return (liste[index].titre, suivant, liste[index].debut, liste[index].fin)
        }
        if let prochain = liste.first(where: { $0.debut > instant }) {
            await Diagnostics.shared.epg("canal \(canal) : rien en cours, prochain \(prochain.titre)")
            return (prochain.titre, "", prochain.debut, prochain.fin)
        }
        let dernier = liste[liste.count - 1]
        await Diagnostics.shared.epg("canal \(canal) : guide termine (\(liste.count) programmes)")
        return (dernier.titre, "", dernier.debut, dernier.fin)
    }

    // MARK: Cache disque du corps brut

    private static func fichier(_ source: SourceConfig) -> URL? {
        guard let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let dossier = base.appendingPathComponent("EPG", isDirectory: true)
        try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        return dossier.appendingPathComponent("\(source.id.uuidString).json")
    }

    static func enregistrerCorps(_ corps: String, source: SourceConfig) {
        guard let url = fichier(source) else { return }
        try? corps.data(using: .utf8)?.write(to: url, options: .atomic)
    }

    private static func corpsEnCache(_ source: SourceConfig) -> String? {
        guard let url = fichier(source),
              let attributs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let date = attributs[.modificationDate] as? Date,
              Date().timeIntervalSince(date) < validite,
              let data = try? Data(contentsOf: url) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func table(source: SourceConfig) async -> [String: [Programme]] {
        if let connue = tables[source.id],
           let chargee = dates[source.id],
           Date().timeIntervalSince(chargee) < validite {
            return connue
        }
        // 1) cache disque : aucune requete.
        if let corps = corpsEnCache(source) {
            let brut = StalkerService.parseEpg(corps)
            if !brut.isEmpty {
                let propre = convertir(brut)
                tables[source.id] = propre
                dates[source.id] = Date()
                await Diagnostics.shared.epg("guide lu du disque · \(propre.count) chaines")
                return propre
            }
        }
        // 2) une seule requete a la fois par source.
        if enCours.contains(source.id) {
            for _ in 0 ..< 40 {
                try? await Task.sleep(nanoseconds: 250_000_000)
                if let connue = tables[source.id] { return connue }
            }
            return tables[source.id] ?? [:]
        }
        enCours.insert(source.id)
        defer { enCours.remove(source.id) }

        let debut = Date()
        let brut = await StalkerService(source: source).epgAll(period: 6)
        if brut.isEmpty {
            await Diagnostics.shared.epg("guide vide · \(Int(Date().timeIntervalSince(debut) * 1000)) ms · session portail absente ?")
            return [:]
        }
        let propre = convertir(brut)
        tables[source.id] = propre
        dates[source.id] = Date()
        return propre
    }

    private static func convertir(_ brut: [String: [(titre: String, debut: Date, fin: Date)]]) -> [String: [Programme]] {
        var propre: [String: [Programme]] = [:]
        propre.reserveCapacity(brut.count)
        for (canal, liste) in brut {
            propre[canal] = liste.map { Programme(titre: $0.titre, debut: $0.debut, fin: $0.fin) }
        }
        return propre
    }
}
