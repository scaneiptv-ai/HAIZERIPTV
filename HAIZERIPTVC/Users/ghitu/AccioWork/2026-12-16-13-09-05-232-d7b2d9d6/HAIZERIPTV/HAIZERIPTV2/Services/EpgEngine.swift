import Foundation

/// Resultat detaille d'une demande de guide, avec tout ce qu'il faut pour
/// expliquer une absence de programme dans le diag.
struct EpgDetail {
    var canal = ""
    var numero = 0
    var chID = ""
    var xmltv = ""
    var methode = "aucune"
    var action = ""
    var http = 0
    var octets = 0
    var ms = 0
    var count = 0
    var premierDebut = ""
    var premierFin = ""
    var decalage = ""
    var courant = ""
    var suivant = ""
    var debut: Date? = nil
    var fin: Date? = nil
    var suivantDebut: Date? = nil
    var echec = ""

    /// Ligne de diagnostic complete (point 1 de la specification).
    var diag: String {
        if !echec.isEmpty {
            return "epg : id \(canal) · num \(numero) · ch_id \(chID) · xmltv \(xmltv.isEmpty ? "—" : xmltv) · \(methode) · \(action) · HTTP \(http) · \(octets) o · \(ms) ms · \(count) prog · ECHEC : \(echec)"
        }
        return "epg : id \(canal) · num \(numero) · ch_id \(chID) · xmltv \(xmltv.isEmpty ? "—" : xmltv) · \(methode) · \(action) · HTTP \(http) · \(octets) o · \(ms) ms · \(count) prog · 1er \(premierDebut) -> \(premierFin) (\(decalage)) · \(courant.isEmpty ? "aucun programme en cours" : "maintenant \(courant)") · ensuite \(suivant.isEmpty ? "—" : suivant)"
    }
}

struct EpgProgramme {
    let titre: String
    let debut: Date
    let fin: Date
    let brutDebut: String
    let brutFin: String
}

extension StalkerService {

    /// Methode a : get_short_epg&ch_id=ID&size=10.
    /// Methode b : get_epg_info&period=6, garde 15 min en memoire, lu par id.
    /// On s'arrete a la premiere qui renvoie des programmes pour CETTE chaine.
    func epgDetail(channelID: String, numero: Int, xmltv: String = "") async -> EpgDetail {
        var d = EpgDetail()
        d.canal = channelID
        d.numero = numero
        d.chID = channelID
        d.xmltv = xmltv
        guard !channelID.isEmpty else { d.echec = "id de chaine vide"; return d }
        let token = Self.tokenCache[source.id] ?? ""
        let endpoint = Self.endpointCache[source.id] ?? ""
        guard !token.isEmpty, !endpoint.isEmpty else { d.echec = "session portail absente (aucun jeton)"; return d }
        let entetes = authHeaders(token, endpoint: endpoint)

        // (a) guide court de la chaine
        d.methode = EpgStore.methodeMemorisee(source) == "get_epg_info" ? "get_epg_info" : "get_short_epg"
        if d.methode == "get_short_epg" {
            d.action = "get_short_epg&ch_id=\(channelID)&size=10"
            let url = "\(endpoint)?type=itv&action=get_short_epg&ch_id=\(enc(channelID))&size=10&JsHttpRequest=1-xml&token=\(enc(token))"
            let debut = Date()
            if let r = await Self.telecharger(fresh(url), entetes: entetes) {
                d.http = r.status
                d.octets = r.body.utf8.count
                d.ms = Int(Date().timeIntervalSince(debut) * 1000)
                var decalage = ""
                let prog = Self.programmes(r.body, decalage: &decalage)
                d.decalage = decalage
                d.count = prog.count
                if let p = prog.first {
                    d.premierDebut = p.brutDebut
                    d.premierFin = p.brutFin
                }
                if !prog.isEmpty {
                    Self.remplir(&d, prog)
                    EpgStore.memoriserMethode(source, "get_short_epg")
                    return d
                }
            } else {
                d.ms = Int(Date().timeIntervalSince(debut) * 1000)
            }
        }

        // (b) guide global (beaucoup de chaines d'un coup), garde 15 minutes
        d.methode = "get_epg_info"
        d.action = "get_epg_info&period=6"
        let debut = Date()
        let table = await EpgStore.guideGlobal(source: source)
        d.ms = Int(Date().timeIntervalSince(debut) * 1000)
        d.http = table.ok ? 200 : 0
        d.octets = table.octets
        d.count = table.programmes[channelID]?.count ?? 0
        if let liste = table.programmes[channelID], !liste.isEmpty {
            d.decalage = table.decalage
            d.premierDebut = liste[0].brutDebut
            d.premierFin = liste[0].brutFin
            Self.remplir(&d, liste)
            EpgStore.memoriserMethode(source, "get_epg_info")
            return d
        }
        d.echec = table.ok ? "aucun guide fourni par le portail pour cette chaine" : "guide global indisponible"
        return d
    }

    private static func remplir(_ d: inout EpgDetail, _ prog: [EpgProgramme]) {
        let maintenant = Date()
        if let index = prog.firstIndex(where: { $0.debut <= maintenant && maintenant < $0.fin }) {
            d.courant = prog[index].titre
            d.debut = prog[index].debut
            d.fin = prog[index].fin
            if index + 1 < prog.count {
                d.suivant = prog[index + 1].titre
                d.suivantDebut = prog[index + 1].debut
            }
            return
        }
        if let prochain = prog.first(where: { $0.debut > maintenant }) {
            d.suivant = prochain.titre
            d.suivantDebut = prochain.debut
            d.echec = ""    // pas d'erreur : simplement rien en cours
            return
        }
        d.courant = prog[prog.count - 1].titre
        d.debut = prog[prog.count - 1].debut
        d.fin = prog[prog.count - 1].fin
    }

    struct Reponse {
        let status: Int
        let body: String
    }

    static func telecharger(_ url: String, entetes: [String: String]) async -> Reponse? {
        guard let lien = URL(string: url) else { return nil }
        var requete = URLRequest(url: lien)
        requete.timeoutInterval = 25
        for (cle, valeur) in entetes { requete.setValue(valeur, forHTTPHeaderField: cle) }
        StalkerService.requetesEnCours += 1
        defer { StalkerService.requetesEnCours -= 1 }
        guard let (data, reponse) = try? await URLSession.shared.data(for: requete) else { return nil }
        let status = (reponse as? HTTPURLResponse)?.statusCode ?? 0
        return Reponse(status: status, body: String(data: data, encoding: .utf8) ?? "")
    }

    /// Programmes d'une reponse de guide. Unix d'abord, texte ensuite.
    static func programmes(_ corps: String, decalage: inout String) -> [EpgProgramme] {
        guard let data = corps.data(using: .utf8),
              let racine = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        var lignes: [[String: Any]] = []
        if let liste = racine["js"] as? [[String: Any]] {
            lignes = liste
        } else if let js = racine["js"] as? [String: Any], let liste = js["data"] as? [[String: Any]] {
            lignes = liste
        } else if let liste = racine["data"] as? [[String: Any]] {
            lignes = liste
        }
        let formateur = DateFormatter()
        formateur.locale = Locale(identifier: "en_US_POSIX")
        formateur.timeZone = TimeZone.current
        var resultat: [EpgProgramme] = []
        for ligne in lignes {
            let titre = nettoyer(ligne.string("name"))
            guard !titre.isEmpty else { continue }
            let brutDebut = ligne.string("start_timestamp").isEmpty ? ligne.string("time") : ligne.string("start_timestamp")
            let brutFin = ligne.string("stop_timestamp").isEmpty ? ligne.string("time_to") : ligne.string("stop_timestamp")
            var debut: Date? = nil
            var fin: Date? = nil
            if let secondes = Double(brutDebut), secondes > 1_000_000_000 {
                debut = Date(timeIntervalSince1970: secondes)
                decalage = "unix"
            }
            if let secondes = Double(brutFin), secondes > 1_000_000_000 {
                fin = Date(timeIntervalSince1970: secondes)
            }
            if debut == nil || fin == nil {
                for modele in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ssZ", "dd.MM.yyyy HH:mm"] {
                    formateur.dateFormat = modele
                    if debut == nil, let d = formateur.date(from: brutDebut) { debut = d }
                    if fin == nil, let f = formateur.date(from: brutFin) { fin = f }
                    if debut != nil, fin != nil { break }
                }
                let heures = TimeZone.current.secondsFromGMT() / 3600
                decalage = String(format: "texte UTC%+d", heures)
            }
            guard let debut, let fin, fin > debut else { continue }
            resultat.append(EpgProgramme(titre: titre, debut: debut, fin: fin, brutDebut: brutDebut, brutFin: brutFin))
        }
        return resultat.sorted { $0.debut < $1.debut }
    }

    /// Accents et entites HTML decodees.
    static func nettoyer(_ texte: String) -> String {
        var t = texte
        let entites = ["&amp;": "&", "&quot;": "\"", "&#039;": "'", "&apos;": "'", "&lt;": "<", "&gt;": ">", "&nbsp;": " "]
        for (cle, valeur) in entites { t = t.replacingOccurrences(of: cle, with: valeur) }
        if t.contains("&#") {
            var sortie = ""
            var reste = Substring(t)
            while let debut = reste.range(of: "&#") {
                sortie += reste[reste.startIndex..<debut.lowerBound]
                let apres = reste[debut.upperBound...]
                if let fin = apres.firstIndex(of: ";"), let code = Int(apres[apres.startIndex..<fin]) {
                    sortie += String(UnicodeScalar(code) ?? " ")
                    reste = apres[apres.index(after: fin)...]
                } else {
                    sortie += "&#"
                    reste = apres
                }
            }
            sortie += reste
            t = sortie
        }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
