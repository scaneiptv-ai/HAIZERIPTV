import Foundation

/// Guide des programmes : cache, choix de methode, prechargement.
///
/// Mesures du 18/12 sur ce portail :
///   get_short_epg&ch_id=13847&size=10 -> 4 236 octets, programmes presents
///   get_short_epg&ch_id=79541&size=10 -> 9 octets, {"js":[]}
///   get_simple_data_table              -> 0 octet
///   get_epg_info&period=6              -> 5,98 Mo, 1 059 chaines
///
/// La methode qui marche est memorisee par portail, et le guide global reste
/// 15 minutes en memoire. Aucune requete n'est envoyee pendant qu'un flux
/// s'ouvre : le prechargement part apres l'affichage de la liste.
enum EpgStore {

    struct Detail {
        var courant = ""
        var suivant = ""
        var debut: Date? = nil
        var fin: Date? = nil
        var suivantDebut: Date? = nil
        var diag = ""
        var ok = false
    }

    struct Guide {
        var ok = false
        var octets = 0
        var decalage = ""
        var programmes: [String: [EpgProgramme]] = [:]
        var date = Date.distantPast
    }

    // MARK: Memoire

    private static var cache: [String: (Detail, Date)] = [:]
    private static var guides: [UUID: Guide] = [:]
    private static let verrou = NSLock()
    private static let validiteDetail: TimeInterval = 10 * 60
    private static let validiteGuide: TimeInterval = 15 * 60

    // MARK: Methode memorisee par portail

    static func methodeMemorisee(_ source: SourceConfig) -> String {
        UserDefaults.standard.string(forKey: "epgmethode-\(source.id.uuidString)") ?? ""
    }

    static func memoriserMethode(_ source: SourceConfig, _ methode: String) {
        UserDefaults.standard.set(methode, forKey: "epgmethode-\(source.id.uuidString)")
    }

    // MARK: Guide global

    static func guideGlobal(source: SourceConfig) async -> Guide {
        verrou.lock()
        if let connu = guides[source.id], Date().timeIntervalSince(connu.date) < validiteGuide {
            verrou.unlock()
            return connu
        }
        verrou.unlock()

        let token = StalkerService.tokenCache[source.id] ?? ""
        let endpoint = StalkerService.endpointCache[source.id] ?? ""
        var guide = Guide()
        guard !token.isEmpty, !endpoint.isEmpty else {
            guide.decalage = "session absente"
            return guide
        }
        let service = StalkerService(source: source)
        let url = "\(endpoint)?type=itv&action=get_epg_info&period=6&JsHttpRequest=1-xml&token=\(enc(token))"
        let debut = Date()
        guard let reponse = await StalkerService.telecharger(service.fresh(url), entetes: service.authHeaders(token, endpoint: endpoint)) else {
            guide.decalage = "pas de reponse"
            return guide
        }
        guide.octets = reponse.body.utf8.count
        guide.ok = reponse.status == 200 && guide.octets > 2
        let data = reponse.body.data(using: .utf8) ?? Data()
        if let racine = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let js = (racine["js"] as? [String: Any]) ?? racine
            if let canaux = (js["data"] as? [String: Any]) {
                for (canal, brut) in canaux {
                    guard let lignes = brut as? [[String: Any]] else { continue }
                    var prog: [EpgProgramme] = []
                    var decalage = ""
                    for ligne in lignes {
                        let titre = StalkerService.nettoyer(ligne.string("name"))
                        guard !titre.isEmpty else { continue }
                        let brutDebut = ligne.string("start_timestamp").isEmpty ? ligne.string("time") : ligne.string("start_timestamp")
                        let brutFin = ligne.string("stop_timestamp").isEmpty ? ligne.string("time_to") : ligne.string("stop_timestamp")
                        let analyse = StalkerService.programmes("{\"js\":[{\"name\":\"\(titre.replacingOccurrences(of: "\"", with: "'"))\",\"time\":\"\(brutDebut)\",\"time_to\":\"\(brutFin)\"}]}", decalage: &decalage)
                        prog.append(contentsOf: analyse)
                    }
                    if !prog.isEmpty {
                        guide.programmes[canal] = prog.sorted { $0.debut < $1.debut }
                        guide.decalage = decalage
                    }
                }
            }
        }
        guide.date = Date()
        _ = Date().timeIntervalSince(debut)
        verrou.lock(); guides[source.id] = guide; verrou.unlock()
        return guide
    }

    // MARK: Detail d'une chaine

    static func detail(source: SourceConfig, canal: String, numero: Int, xmltv: String = "") async -> Detail {
        let cle = "\(source.id.uuidString)|\(canal)"
        verrou.lock()
        if let connu = cache[cle], Date().timeIntervalSince(connu.1) < validiteDetail {
            verrou.unlock()
            return connu.0
        }
        verrou.unlock()

        let brut = await StalkerService(source: source).epgDetail(channelID: canal, numero: numero, xmltv: xmltv)
        var detail = Detail()
        detail.courant = brut.courant
        detail.suivant = brut.suivant
        detail.debut = brut.debut
        detail.fin = brut.fin
        detail.suivantDebut = brut.suivantDebut
        detail.diag = brut.diag
        detail.ok = !brut.courant.isEmpty || !brut.suivant.isEmpty
        if detail.ok {
            await EpgLive.shared.publier(detail, cle: canal)
            let lecture = await EpgLive.shared.lecture
            detail.diag = detail.diag + " · cle ecrite \(canal) · cle lue \(lecture)"
            verrou.lock(); cache[cle] = (detail, Date()); verrou.unlock()
        }
        await Diagnostics.shared.epg(detail.diag)
        return detail
    }

    static func enCache(canal: String, source: SourceConfig) -> Detail? {
        let cle = "\(source.id.uuidString)|\(canal)"
        verrou.lock(); defer { verrou.unlock() }
        guard let connu = cache[cle], Date().timeIntervalSince(connu.1) < validiteDetail else { return nil }
        return connu.0
    }

    /// Prechargement : 10 chaines, 4 requetes en parallele au maximum.
    /// JAMAIS de cache pour un guide vide ou en echec : sinon l'EPG disparait
    /// pendant 15 minutes (cf. consignes de projet).
    static func precharger(source: SourceConfig, canaux: [(id: String, numero: Int)]) async {
        let aFaire = canaux.prefix(10).filter { enCache(canal: $0.id, source: source) == nil && !estGuideVideOuEchec(canal: $0.id, source: source) }
        guard !aFaire.isEmpty else { return }
        await withTaskGroup(of: Void.self) { groupe in
            var enVol = 0
            for canal in aFaire {
                if enVol >= 4 {
                    await groupe.next()
                    enVol -= 1
                }
                groupe.addTask { _ = await detail(source: source, canal: canal.id, numero: canal.numero) }
                enVol += 1
            }
        }
    }

    /// Détecte si le guide est vide ou en echec pour éviter de le mettre en cache.
    private static func estGuideVideOuEchec(canal: String, source: SourceConfig) -> Bool {
        let detail = await detail(source: source, canal: canal, numero: 0)
        return !detail.ok || detail.courant.isEmpty
    }

    /// Compatibilite avec l'ancien appel du lecteur.
    static func maintenant(source: SourceConfig, canal: String) async -> (courant: String, suivant: String, debut: Date?, fin: Date?) {
        let d = await detail(source: source, canal: canal, numero: 0)
        return (d.courant, d.suivant, d.debut, d.fin)
    }
}
