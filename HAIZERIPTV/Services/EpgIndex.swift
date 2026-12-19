import Foundation

/// 2.53 : guide charge comme STBEmu — UNE requete globale
/// `get_epg_info&period=5`, decodee hors du thread principal, indexee par
/// ch_id du portail, gardee 30 minutes sur disque.
///
/// Mesure du 18/12 sur ce portail : period=6 renvoie 5,98 Mo pour
/// 1 059 chaines. period=5 est demande d'abord, period=6 en secours.
enum EpgIndex {

    struct Mesures {
        var ok = false
        var period = 5
        var octets = 0
        var reseauMs = 0
        var decodageMs = 0
        var chaines = 0
        var programmes = 0
        var premieresCles = "—"
        var decalage = ""
        var raison = ""
        var depuisCache = false
    }

    private static let validite: TimeInterval = 30 * 60
    private static var derniere: [UUID: Date] = [:]
    private static let verrou = NSLock()

    // MARK: Fichier

    private static func fichier(_ source: SourceConfig) -> URL? {
        guard let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let dossier = base.appendingPathComponent("EPG", isDirectory: true)
        try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        return dossier.appendingPathComponent("index-\(source.id.uuidString).json")
    }

    private static func lireDisque(_ source: SourceConfig) -> ([String: [EpgProgramme]], Mesures)? {
        guard let url = fichier(source),
              let attributs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let date = attributs[.modificationDate] as? Date,
              Date().timeIntervalSince(date) < validite,
              let data = try? Data(contentsOf: url),
              let racine = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let canaux = racine["data"] as? [String: [[Any]]] else { return nil }
        var index: [String: [EpgProgramme]] = [:]
        var total = 0
        for (canal, lignes) in canaux {
            var liste: [EpgProgramme] = []
            for ligne in lignes where ligne.count >= 3 {
                guard let titre = ligne[0] as? String,
                      let debut = (ligne[1] as? Double) ?? (ligne[1] as? NSNumber)?.doubleValue,
                      let fin = (ligne[2] as? Double) ?? (ligne[2] as? NSNumber)?.doubleValue else { continue }
                liste.append(EpgProgramme(titre: titre,
                                          debut: Date(timeIntervalSince1970: debut),
                                          fin: Date(timeIntervalSince1970: fin),
                                          brutDebut: "", brutFin: ""))
            }
            if !liste.isEmpty {
                index[canal] = liste.sorted { $0.debut < $1.debut }
                total += liste.count
            }
        }
        var mesures = Mesures()
        mesures.ok = !index.isEmpty
        mesures.chaines = index.count
        mesures.programmes = total
        mesures.depuisCache = true
        mesures.raison = "cache disque < 30 min"
        return index.isEmpty ? nil : (index, mesures)
    }

    private static func ecrireDisque(_ index: [String: [EpgProgramme]], source: SourceConfig, period: Int) {
        guard let url = fichier(source) else { return }
        var canaux: [String: [[Any]]] = [:]
        for (canal, liste) in index {
            canaux[canal] = liste.map { [$0.titre, $0.debut.timeIntervalSince1970, $0.fin.timeIntervalSince1970] }
        }
        let racine: [String: Any] = ["t": Date().timeIntervalSince1970, "period": period, "data": canaux]
        if let data = try? JSONSerialization.data(withJSONObject: racine) {
            try? data.write(to: url, options: .atomic)
        }
    }

    // MARK: Chargement

    /// Charge l'index : disque d'abord, puis reseau en arriere-plan.
    static func charger(source: SourceConfig, forcer: Bool = false) async -> ([String: [EpgProgramme]], Mesures) {
        verrou.lock()
        let dernier = derniere[source.id]
        let deja = dernier.map { Date().timeIntervalSince($0) < validite } ?? false
        verrou.unlock()
        if !forcer, deja, let connu = await EpgLive.shared.indexExistant() {
            return (connu, await EpgLive.shared.mesuresIndex)
        }
        if !forcer, let (index, mesures) = lireDisque(source) {
            return (index, mesures)
        }

        var mesures = Mesures()
        let token = StalkerService.tokenCache[source.id] ?? ""
        let endpoint = StalkerService.endpointCache[source.id] ?? ""
        guard !token.isEmpty, !endpoint.isEmpty else {
            mesures.raison = "session portail absente"
            return ([:], mesures)
        }
        let service = StalkerService(source: source)
        for period in [5, 6] {
            let debut = Date()
            let url = "\(endpoint)?type=itv&action=get_epg_info&period=\(period)&JsHttpRequest=1-xml&token=\(enc(token))"
            guard let reponse = await StalkerService.telecharger(service.fresh(url), entetes: service.authHeaders(token, endpoint: endpoint)) else {
                mesures.raison = "pas de reponse (period \(period))"
                continue
            }
            mesures.reseauMs = Int(Date().timeIntervalSince(debut) * 1000)
            mesures.octets = reponse.body.utf8.count
            mesures.period = period
            guard reponse.status == 200, mesures.octets > 100 else {
                mesures.raison = "HTTP \(reponse.status) · \(mesures.octets) o"
                continue
            }
            let corps = reponse.body
            let debutDecodage = Date()
            let analyse = await Task.detached(priority: .utility) { analyser(corps) }.value
            mesures.decodageMs = Int(Date().timeIntervalSince(debutDecodage) * 1000)
            mesures.premieresCles = analyse.cles
            mesures.decalage = analyse.decalage
            if analyse.index.isEmpty {
                mesures.raison = "decodage vide · cles \(analyse.cles)"
                continue
            }
            mesures.ok = true
            mesures.chaines = analyse.index.count
            mesures.programmes = analyse.index.values.reduce(0) { $0 + $1.count }
            mesures.raison = "ok"
            ecrireDisque(analyse.index, source: source, period: period)
            verrou.lock(); derniere[source.id] = Date(); verrou.unlock()
            return (analyse.index, mesures)
        }
        return ([:], mesures)
    }

    /// Decodage hors thread principal : objet range par ch_id, ou tableau
    /// contenant un champ ch_id par programme.
    nonisolated static func analyser(_ corps: String) -> (index: [String: [EpgProgramme]], cles: String, decalage: String) {
        guard let data = corps.data(using: .utf8),
              let racine = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return ([:], "illisible", "")
        }
        let js = (racine["js"] as? [String: Any]) ?? racine
        var index: [String: [EpgProgramme]] = [:]
        var cles = "—"
        var decalage = ""

        func ajouter(_ canal: String, _ ligne: [String: Any]) {
            let titre = StalkerService.nettoyer(ligne.string("name"))
            guard !titre.isEmpty else { return }
            var debut: Date? = nil
            var fin: Date? = nil
            let brutDebut = ligne.string("start_timestamp").isEmpty ? ligne.string("time") : ligne.string("start_timestamp")
            let brutFin = ligne.string("stop_timestamp").isEmpty ? ligne.string("time_to") : ligne.string("stop_timestamp")
            if let s = Double(brutDebut), s > 1_000_000_000 { debut = Date(timeIntervalSince1970: s); decalage = "unix" }
            if let s = Double(brutFin), s > 1_000_000_000 { fin = Date(timeIntervalSince1970: s) }
            if debut == nil || fin == nil {
                let f = DateFormatter()
                f.locale = Locale(identifier: "en_US_POSIX")
                f.timeZone = TimeZone.current
                for modele in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ssZ", "dd.MM.yyyy HH:mm"] {
                    f.dateFormat = modele
                    if debut == nil, let d = f.date(from: brutDebut) { debut = d }
                    if fin == nil, let x = f.date(from: brutFin) { fin = x }
                    if debut != nil, fin != nil { break }
                }
                let h = TimeZone.current.secondsFromGMT() / 3600
                decalage = String(format: "texte UTC%+d", h)
            }
            guard let debut, let fin, fin > debut else { return }
            index[canal, default: []].append(EpgProgramme(titre: titre, debut: debut, fin: fin, brutDebut: brutDebut, brutFin: brutFin))
        }

        let maintenant = Date()
        let limiteBasse = maintenant.addingTimeInterval(-3600)
        let limiteHaute = maintenant.addingTimeInterval(5 * 3600)

        if let canaux = js["data"] as? [String: Any] {
            let noms = canaux.keys.prefix(3).joined(separator: ", ")
            cles = "objet · \(canaux.count) cles · \(noms)"
            for (canal, brut) in canaux {
                guard let lignes = brut as? [[String: Any]] else { continue }
                for ligne in lignes { ajouter(canal, ligne) }
            }
        } else if let lignes = js["data"] as? [[String: Any]] {
            let premier = lignes.first?.keys.prefix(6).joined(separator: ", ") ?? "—"
            cles = "tableau · \(lignes.count) lignes · champs \(premier)"
            for ligne in lignes {
                let canal = ligne.string("ch_id").isEmpty ? ligne.string("id") : ligne.string("ch_id")
                guard !canal.isEmpty else { continue }
                ajouter(canal, ligne)
            }
        } else {
            cles = "forme inconnue · cles racine \(racine.keys.prefix(6).joined(separator: ", "))"
        }

        // Fenetre demandee : fin apres maintenant - 1 h, debut avant + 5 h.
        var filtre: [String: [EpgProgramme]] = [:]
        for (canal, liste) in index {
            let gardes = liste.filter { $0.fin > limiteBasse && $0.debut < limiteHaute }
            if !gardes.isEmpty { filtre[canal] = gardes.sorted { $0.debut < $1.debut } }
        }
        return (filtre, cles, decalage)
    }
}
