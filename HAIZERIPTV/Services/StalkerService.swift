import Foundation
import CryptoKit

/// Portail Stalker / Ministra (MAG).
///
/// Les portails ne se ressemblent pas : certains répondent sur `portal.php`,
/// d'autres seulement sur `server/load.php` ; certains acceptent
/// `get_all_channels`, d'autres uniquement `get_ordered_list` page par page ;
/// certains exigent le jeton dans l'URL en plus de l'en-tête `Authorization`.
/// On essaie donc les combinaisons jusqu'à ce qu'une réponde, et on garde
/// celle qui a marché pour la suite.
struct StalkerService {

    let source: SourceConfig

    private static var lienHeures: [Date] = []

    /// Nombre de create_link envoyés dans les 60 dernières secondes (D3).
    static var linksLast60: Int {
        let now = Date()
        lienHeures.removeAll { now.timeIntervalSince($0) > 60 }
        return lienHeures.count
    }

    static func noteLink() { lienHeures.append(Date()) }

    /// Requetes HTTP en cours, pour la ligne « live ouverture » du diag.
    static var requetesEnCours = 0

    static var tokenCache: [UUID: String] = [:]
    static var endpointCache: [UUID: String] = [:]

    // MARK: Session conservée entre deux lancements

    /// Le jeton expire vite, le point d'entrée non. Les garder sur le disque
    /// évite de réessayer cinq adresses — et d'attendre un échec à chacune — à
    /// chaque démarrage de l'application.
    private static func storedString(_ key: String, for id: UUID) -> String? {
        UserDefaults.standard.string(forKey: "haizer.stalker.\(key).\(id.uuidString)")
    }

    private static func store(_ value: String, as key: String, for id: UUID) {
        UserDefaults.standard.set(value, forKey: "haizer.stalker.\(key).\(id.uuidString)")
    }

    static func knownEndpoint(for id: UUID) -> String? {
        endpointCache[id] ?? storedString("endpoint", for: id)
    }

    /// Un jeton utilisable. Certains portails répondent `UDONTHAVEACCESS`
    /// avec un HTTP 200 : ce n'est pas un jeton, et le réenregistrer bloquait
    /// la session pour de bon (chaque handshake le renvoyait tel quel).
    static func tokenValide(_ token: String) -> Bool {
        let propre = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !propre.isEmpty else { return false }
        let majuscules = propre.uppercased()
        return !majuscules.contains("DONTHAVE")
            && !majuscules.contains("ACCESSDENIED")
            && !majuscules.contains("NOTAUTHORIZED")
            && majuscules != "NULL"
    }

    /// Oublie la session courante (mémoire + disque). Le prochain `session()`
    /// refait un handshake propre, sans renvoyer le jeton mort au portail.
    static func invaliderSession(pour id: UUID) {
        tokenCache[id] = nil
        UserDefaults.standard.removeObject(forKey: "haizer.stalker.token.\(id.uuidString)")
        UserDefaults.standard.removeObject(forKey: "haizer.stalker.tokenAt.\(id.uuidString)")
    }

    private static func remember(token: String, endpoint: String, for id: UUID) {
        guard tokenValide(token) else {
            invaliderSession(pour: id)
            return
        }
        tokenCache[id] = token
        endpointCache[id] = endpoint
        store(token, as: "token", for: id)
        store(endpoint, as: "endpoint", for: id)
        UserDefaults.standard.set(Date().timeIntervalSince1970,
                                  forKey: "haizer.stalker.tokenAt.\(id.uuidString)")
    }

    // MARK: Adresses du portail

    /// Base nettoyée, sans `/c` ni nom de fichier.
    private var base: String {
        var url = source.portalURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !url.lowercased().hasPrefix("http") { url = "http://" + url }
        while url.hasSuffix("/") { url.removeLast() }
        // On retire un éventuel fichier final (portal.php, load.php…) ou « /c ».
        let lower = url.lowercased()
        for tail in ["/portal.php", "/load.php", "/c"] where lower.hasSuffix(tail) {
            url = String(url.dropLast(tail.count))
            break
        }
        return url
    }

    /// Points d'entrée essayés dans l'ordre.
    private var endpoints: [String] {
        let base = self.base
        // Les cinq chemins connus, dans l'ordre où les box MAG les essaient.
        // « /c/portal.php » est la route du portail de cet abonnement : elle
        // passe en second, juste après la disposition Ministra classique.
        var list = [
            "\(base)/stalker_portal/server/load.php",
            "\(base)/c/portal.php",
            "\(base)/portal.php",
            "\(base)/server/load.php",
            "\(base)/magaccess/portal.php"
        ]
        // Évite les doublons en gardant l'ordre.
        var unique: [String] = []
        for item in list where !unique.contains(item) { unique.append(item) }
        if let cached = Self.knownEndpoint(for: source.id), unique.contains(cached) {
            unique.removeAll { $0 == cached }
            unique.insert(cached, at: 0)
        }
        return unique
    }

    private var macAddress: String {
        source.mac.trimmingCharacters(in: .whitespaces).uppercased()
    }

    private var baseHeaders: [String: String] {
        [
            "User-Agent": "Mozilla/5.0 (QtEmbedded; U; Linux; C) AppleWebKit/533.3 (KHTML, like Gecko) MAG200 stbapp ver: 2 rev: 250 Safari/533.3",
            "X-User-Agent": "Model: MAG270; Link: WiFi",
            "Referer": "\(base)/c/",
            "Accept": "*/*",
            "Cookie": "mac=\(macAddress.replacingOccurrences(of: ":", with: "%3A")); stb_lang=fr; timezone=Europe/Paris; adid=328121453f12d30681f6beb6692575d5",
            // Le portail est derrière un proxy qui met les réponses en cache
            // (« Cache-Control: public, max-age=1200 » côté serveur). Une réponse
            // vide mise en cache est ensuite resservie à tout le monde, ce qui
            // faisait passer un lien existant pour un « lien vide ». On interdit
            // donc le cache sur chaque appel.
            "Cache-Control": "no-cache, no-store, max-age=0",
            "Pragma": "no-cache"
        ]
    }

    /// Numéro de série dérivé de la MAC, comme le fait une vraie box MAG.
    private var serialNumber: String {
        let hex = macAddress.replacingOccurrences(of: ":", with: "").uppercased()
        return hex.isEmpty ? "0123456789ABCDEF" : hex + "0A1B2C3D"
    }

    /// Empreinte demandée par les portails stricts (métrique « signature »).
    /// Sans elle, certains refusent la connexion au profil.
    private var signature: String {
        let graine = serialNumber + macAddress
        guard let data = graine.data(using: .utf8) else { return "" }
        let digest = Insecure.SHA1.hash(data: data)
        return digest.map { String(format: "%02X", $0) }.joined()
    }

    /// Horodatage en millisecondes : rend chaque adresse unique pour le proxy.
    private var stamp: String {
        String(Int(Date().timeIntervalSince1970 * 1000))
    }

    /// Ajoute un paramètre unique à l'adresse. Sans lui, le proxy peut resservir
    /// une réponse vide déjà en cache au lieu d'interroger le portail.
    func fresh(_ url: String) -> String {
        url + (url.contains("?") ? "&" : "?") + "_=" + stamp
    }

    // MARK: Chargement

    func load() async throws -> [MediaItem] {
        var failures: [String] = []
        for endpoint in endpoints {
            do {
                let token = try await handshake(endpoint: endpoint)
                let items = try await channels(token: token, endpoint: endpoint)
                if !items.isEmpty {
                    Self.endpointCache[source.id] = endpoint
                    return items
                }
                failures.append("\(endpoint) : aucune chaîne")
            } catch {
                let text = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                failures.append("\(shortName(endpoint)) : \(text)")
            }
        }
        // Message utile : on montre les deux premières causes, pas la liste entière.
        let head = failures.prefix(2).joined(separator: " · ")
        throw LoadError("Portail Stalker injoignable. \(head)")
    }

    private func shortName(_ endpoint: String) -> String {
        guard let url = URL(string: endpoint) else { return endpoint }
        let parts = url.pathComponents.filter { $0 != "/" }
        return [url.host ?? "", parts.suffix(2).joined(separator: "/")]
            .filter { !$0.isEmpty }.joined(separator: "/")
    }

    func handshake(endpoint: String? = nil) async throws -> String {
        guard !macAddress.isEmpty else {
            throw LoadError("Adresse MAC Stalker requise (ex: 00:1A:79:XX:XX:XX)")
        }
        let target = endpoint ?? Self.endpointCache[source.id] ?? endpoints[0]
        // 2.87 : ne jamais réutiliser un jeton mort. Un portail peut répondre
        // « UDONTHAVEACCESS » à un handshake fait avec un ancien jeton ; en le
        // réenregistrant, l'application restait bloquée sur cette session.
        // On essaie donc le jeton en cache s'il est valide, puis SANS jeton.
        var jetons: [String?] = []
        if let cached = Self.tokenCache[source.id], Self.tokenValide(cached) {
            jetons.append(cached)
        }
        jetons.append(nil)
        for jeton in jetons {
            var url = "\(target)?type=stb&action=handshake&JsHttpRequest=1-xml"
            if let valeur = jeton, !valeur.isEmpty { url += "&token=\(enc(valeur))" }
            // Certains portails n'acceptent le handshake qu'avec le paramètre
            // « prehash ». On essaie sans, puis avec, plutôt que d'échouer.
            var body = ""
            for suffixe in ["", "&prehash=0"] {
                // 2.56 : 20 s maximum par tentative de handshake. Au-dela, on
                // passe a la suivante puis au cache, au lieu de bloquer a 45 %.
                if let reponse = try? await Http.text(fresh(url + suffixe), headers: baseHeaders, timeout: 20) {
                    body = reponse
                    if reponse.contains("token") { break }
                }
            }
            if let json = parse(body) {
                // Certains portails renvoient le jeton à la racine.
                if let js = json["js"] as? [String: Any],
                   let token = js["token"] as? String, Self.tokenValide(token) {
                    Self.remember(token: token, endpoint: target, for: source.id)
                    await activerProfil(token: token, endpoint: target)
                    return token
                }
                if let token = json["token"] as? String, Self.tokenValide(token) {
                    Self.remember(token: token, endpoint: target, for: source.id)
                    await activerProfil(token: token, endpoint: target)
                    return token
                }
            }
            // Réponse inutilisable (jeton mort, portail en cache, MAC refusée) :
            // on efface le jeton et on retente sans lui.
            Self.invaliderSession(pour: source.id)
        }
        throw LoadError("jeton refusé par le portail (MAC non autorisée ?)")
    }

    /// Active la session côté portail. Sans ce `get_profile`, plusieurs
    /// panneaux renvoient des listes vides. Un refus ici n'est pas fatal : le
    /// jeton du handshake reste utilisable (certains portails répondent
    /// « UDONTHAVEACCESS » à cette seule route).
    private func activerProfil(token: String, endpoint: String) async {
        _ = try? await Http.text(
            fresh("\(endpoint)?type=stb&action=get_profile&hd=1&ver=ImageDescription%3A%200.2.18-r23-250&num_banks=2&sn=\(serialNumber)&stb_type=MAG270&client_type=STB&image_version=218&video_out=hdmi&device_id=\(serialNumber)&device_id2=\(serialNumber)&signature=\(signature)&auth_second_step=1&hw_version=1.7-BD-00&hw_version_2=1.7-BD-00&api_signature=262&timestamp=\(Int(Date().timeIntervalSince1970))&not_valid_before=2014-11-11%2000%3A00%3A00&not_valid_after=2029-12-31%2000%3A00%3A00&metrics=%7B%22mac%22%3A%22\(macAddress)%22%2C%22sn%22%3A%22\(serialNumber)%22%2C%22model%22%3A%22MAG270%22%2C%22type%22%3A%22STB%22%2C%22uid%22%3A%22%22%2C%22random%22%3A%22%22%7D&prehash=0&JsHttpRequest=1-xml"),
            headers: authHeaders(token, endpoint: endpoint))
    }

    func authHeaders(_ token: String, endpoint: String) -> [String: String] {
        var result = baseHeaders
        result["Authorization"] = "Bearer \(token)"
        result["Cookie"] = "mac=\(macAddress.replacingOccurrences(of: ":", with: "%3A")); stb_lang=fr; timezone=Europe/Paris; token=\(token)"
        return result
    }

    /// Dernier `watchdog init=1` réussi, par playlist.
    ///
    /// Pendant quelques secondes après un démarrage, la session de lecture est
    /// déjà ouverte côté portail. Le zapping n'a alors plus besoin d'attendre
    /// cet aller-retour avant `create_link` : le lien part tout de suite et le
    /// réveil de session suit en parallèle.
    private static var lastInit: [UUID: Date] = [:]

    static func recentInit(for sourceID: UUID, within seconds: Double = 45) -> Bool {
        guard let date = lastInit[sourceID] else { return false }
        return Date().timeIntervalSince(date) < seconds
    }

    /// Jeton de la session en cours, s'il y en a une.
    ///
    /// Le jeton en mémoire est prioritaire ; à défaut on relit celui du dernier
    /// lancement, s'il a moins de dix minutes (au-delà, le portail l'a oublié).
    static func cachedToken(for sourceID: UUID, within seconds: Double = 600) -> String {
        if let live = tokenCache[sourceID], tokenValide(live) { return live }
        tokenCache[sourceID] = nil
        guard let stored = storedString("token", for: sourceID), tokenValide(stored) else {
            invaliderSession(pour: sourceID)
            return ""
        }
        let at = UserDefaults.standard.double(forKey: "haizer.stalker.tokenAt.\(sourceID.uuidString)")
        guard at > 0, Date().timeIntervalSince1970 - at < seconds else {
            invaliderSession(pour: sourceID)
            return ""
        }
        tokenCache[sourceID] = stored
        return stored
    }

    /// En-têtes à envoyer au **lecteur** pour une adresse de flux Stalker.
    ///
    /// Un portail MAG contrôle la MAC et le jeton aussi sur l'adresse finale du
    /// flux. Le lecteur d'Apple, qui n'envoyait que son propre agent, recevait
    /// donc une page d'erreur du portail et affichait « Cannot Open » — alors
    /// que la même adresse fonctionne dans VLC ou sur une box.
    static func playbackHeaders(for source: SourceConfig, token: String) -> [String: String] {
        var headers = StalkerService(source: source).baseHeaders
        if !token.isEmpty {
            headers["Authorization"] = "Bearer \(token)"
            headers["Cookie"] = "mac=\(source.mac.trimmingCharacters(in: .whitespaces).uppercased().replacingOccurrences(of: ":", with: "%3A")); stb_lang=fr; timezone=Europe/Paris; adid=328121453f12d30681f6beb6692575d5; token=\(token)"
        }
        return headers
    }

    /// Réveille la session de lecture du portail, comme le fait une box MAG.
    ///
    /// Une vraie box envoie `watchdog` avec `init=1` juste avant `create_link`,
    /// puis `init=0` pendant la lecture. Sans cet appel, plusieurs CDN refusent
    /// le flux (403, « Operation Stopped ») alors que le lien rendu est valide.
    /// Appel au meilleur effort : un échec ici ne doit jamais bloquer la lecture.
    func watchdog(init starting: Bool) async {
        let endpoint = Self.endpointCache[source.id] ?? endpoints[0]
        var token = Self.tokenCache[source.id] ?? ""
        if !Self.tokenValide(token) {
            Self.invaliderSession(pour: source.id)
            token = ""
        }
        if token.isEmpty {
            token = (try? await handshake(endpoint: endpoint)) ?? ""
        }
        guard Self.tokenValide(token) else { return }
        let url = "\(endpoint)?type=watchdog&action=get_events"
            + "&event_active_id=0&cur_play_type=0&init=\(starting ? 1 : 0)"
            + "&JsHttpRequest=1-xml&token=\(enc(token))"
        if (try? await Http.text(fresh(url), headers: authHeaders(token, endpoint: endpoint))) != nil,
           starting {
            Self.lastInit[source.id] = Date()
        }
    }

    private func call(_ action: String, token: String, endpoint: String) async throws -> [String: Any] {
        let url = "\(endpoint)?type=itv&action=\(action)&JsHttpRequest=1-xml&token=\(enc(token))"
        let body = try await Http.text(fresh(url), headers: authHeaders(token, endpoint: endpoint))
        guard let json = parse(body) else {
            throw LoadError("réponse illisible pour \(action)")
        }
        return (json["js"] as? [String: Any]) ?? json
    }

    /// 2.51 : EPG du direct sur portail Stalker. L'application ne le
    /// demandait QUE pour les sources Xtream, donc un abonnement MAG
    /// n'affichait jamais rien. On interroge le portail, avec deux actions
    /// differentes selon ce qu'il accepte.
    struct EpgInfo {
        var current = ""
        var next = ""
        var start: Date? = nil
        var end: Date? = nil
    }

    /// 2.51 : guide COMPLET du portail en une seule requete.
    /// `get_epg_info` renvoie toutes les chaines d'un coup (≈5 Mo), ce que
    /// `get_short_epg` ne fait pas : sur ce portail il ne repond que pour
    /// certaines chaines, d'ou « zero EPG » sur les autres.
    /// Analyse du guide complet. Statique pour pouvoir rejouer la reponse
    /// mise en cache disque sans refaire la requete.
    static func parseEpg(_ body: String) -> [String: [(titre: String, debut: Date, fin: Date)]] {
        guard let json = StalkerService.object(from: body) else { return [:] }
        let js = (json["js"] as? [String: Any]) ?? json
        let data = (js["data"] as? [String: Any]) ?? [:]
        var resultat: [String: [(titre: String, debut: Date, fin: Date)]] = [:]
        resultat.reserveCapacity(data.count)
        for (canal, brut) in data {
            guard let lignes = brut as? [[String: Any]] else { continue }
            var programmes: [(titre: String, debut: Date, fin: Date)] = []
            for ligne in lignes {
                let nom = cleanName(ligne.string("name"))
                guard !nom.isEmpty else { continue }
                guard let debut = Self.dateEpg(ligne.string("time")),
                      let fin = Self.dateEpg(ligne.string("time_to")) else { continue }
                programmes.append((nom, debut, fin))
            }
            if !programmes.isEmpty {
                programmes.sort { $0.debut < $1.debut }
                resultat[canal] = programmes
            }
        }
        return resultat
    }

    func epg(channelID: String) async -> EpgInfo {
        var info = EpgInfo()
        guard !channelID.isEmpty else { return info }
        // 2.51 : l'EPG ne doit JAMAIS refaire un handshake. Un nouveau jeton
        // remplace celui du lecteur : le create_link suivant echouait, devait
        // refaire un handshake, et l'ouverture affichait « Preparation du
        // flux… ». On reutilise donc la session deja ouverte, ou on ne
        // demande rien du tout.
        let token = Self.tokenCache[source.id] ?? ""
        let endpoint = Self.endpointCache[source.id] ?? ""
        guard !token.isEmpty, !endpoint.isEmpty else { return info }
        let headers = authHeaders(token, endpoint: endpoint)
        // 2.51 : d'apres le middleware Stalker (epg.class.php), l'action
        // get_simple_data_table exige `date` (yyyy-MM-dd) et `p`, et les deux
        // actions utilisent `ch_id`. Sans ces parametres la reponse est vide.
        let jour = DateFormatter()
        jour.locale = Locale(identifier: "en_US_POSIX")
        jour.dateFormat = "yyyy-MM-dd"
        let date = jour.string(from: Date())
        let essais = [
            "\(endpoint)?type=itv&action=get_short_epg&ch_id=\(enc(channelID))&limit=4&JsHttpRequest=1-xml&token=\(enc(token))",
            "\(endpoint)?type=itv&action=get_short_epg&channel_id=\(enc(channelID))&limit=4&JsHttpRequest=1-xml&token=\(enc(token))",
            "\(endpoint)?type=itv&action=get_simple_data_table&ch_id=\(enc(channelID))&date=\(date)&p=1&JsHttpRequest=1-xml&token=\(enc(token))"
        ]
        for url in essais {
            guard let body = try? await Http.text(fresh(url), headers: headers),
                  let json = parse(body) else { continue }
            let js = (json["js"] as? [String: Any]) ?? json
            let rows = (js["data"] as? [[String: Any]]) ?? (js["js"] as? [[String: Any]]) ?? []
            guard !rows.isEmpty else { continue }
            // 2.51 : le portail repond « js » sous forme de TABLEAU, avec
            // « time » / « time_to » en texte. On choisit l'emission dont
            // l'horaire encadre l'instant present, sinon la premiere.
            let maintenant = Date()
            var choisie: [String: Any] = rows[0]
            for ligne in rows {
                let debut = Self.dateEpg(ligne.string("time")) ?? Self.dateEpg(ligne.string("start_timestamp"))
                let fin = Self.dateEpg(ligne.string("time_to")) ?? Self.dateEpg(ligne.string("stop_timestamp"))
                if let debut, let fin, debut <= maintenant, maintenant < fin {
                    choisie = ligne
                    break
                }
            }
            info.current = cleanName(choisie.string("name"))
            info.start = Self.dateEpg(choisie.string("time")) ?? Self.dateEpg(choisie.string("start_timestamp"))
            info.end = Self.dateEpg(choisie.string("time_to")) ?? Self.dateEpg(choisie.string("stop_timestamp"))
            if let index = rows.firstIndex(where: { ($0["id"] as? String) == (choisie["id"] as? String) }),
               index + 1 < rows.count {
                info.next = cleanName(rows[index + 1].string("name"))
            } else if rows.count > 1 {
                info.next = cleanName(rows[1].string("name"))
            }
            if !info.current.isEmpty {
                await Diagnostics.shared.epg("canal \(channelID) : \(info.current) (direct portail)")
                return info
            }
        }
        return info
    }

    /// Horodatages EPG : secondes Unix chez la plupart des portails, parfois
    /// une chaine « yyyy-MM-dd HH:mm:ss ».
    static func dateEpg(_ brut: String) -> Date? {
        guard !brut.isEmpty else { return nil }
        if let secondes = Double(brut), secondes > 1_000_000_000 {
            return Date(timeIntervalSince1970: secondes)
        }
        let formats = ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ssZ", "dd.MM.yyyy HH:mm"]
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        for f in formats {
            df.dateFormat = f
            if let d = df.date(from: brut) { return d }
        }
        return nil
    }

    /// 2.66 : test detaille, endpoint par endpoint. Affiche pour chacun le
    /// code HTTP, la taille et le debut de la reponse au handshake.
    func testerPortail() async -> String {
        let mac = source.mac.trimmingCharacters(in: .whitespaces).uppercased()
        let ck = "mac=" + mac.replacingOccurrences(of: ":", with: "%3A") + "; stb_lang=fr; timezone=Europe%2FParis; adid=328121453f12d30681f6beb6692575d5"
        var lignes: [String] = ["MAC \(mac)"]
        for ep in endpoints {
            guard var comp = URLComponents(string: ep + "?type=stb&action=handshake&prehash=0&JsHttpRequest=1-xml") else { continue }
            comp.percentEncodedQuery = comp.percentEncodedQuery
            guard let url = comp.url else { continue }
            var req = URLRequest(url: url)
            req.timeoutInterval = 12
            req.setValue("Mozilla/5.0 (QtEmbedded; U; Linux; C) AppleWebKit/533.3 (KHTML, like Gecko) MAG200 stbapp ver: 2 rev: 250 Safari/533.3", forHTTPHeaderField: "User-Agent")
            req.setValue("Model: MAG270; Link: WiFi", forHTTPHeaderField: "X-User-Agent")
            req.setValue(ck, forHTTPHeaderField: "Cookie")
            req.setValue("gzip", forHTTPHeaderField: "Accept-Encoding")
            let d0 = Date()
            var code = 0; var texte = ""; var err = ""
            do {
                let (data, rep) = try await URLSession.shared.data(for: req)
                code = (rep as? HTTPURLResponse)?.statusCode ?? 0
                texte = String(data: data, encoding: .utf8) ?? ""
                if texte.isEmpty { texte = "\(data.count) octets non texte" }
            } catch { err = error.localizedDescription }
            let ms = Int(Date().timeIntervalSince(d0) * 1000)
            let court = ep.replacingOccurrences(of: "http://", with: "")
            if code == 200 {
                lignes.append("\(court) · HTTP 200 · \(texte.count) o · \(ms) ms · \(texte.prefix(70))")
            } else if !err.isEmpty {
                lignes.append("\(court) · ERREUR · \(err.prefix(60))")
            } else {
                lignes.append("\(court) · HTTP \(code) · \(texte.count) o · \(ms) ms")
            }
        }
        return lignes.joined(separator: "\n")
    }
    private func channels(token: String, endpoint: String) async throws -> [MediaItem] {
        var genres: [String: String] = [:]
        if let js = try? await call("get_genres", token: token, endpoint: endpoint) {
            let list = (js["js"] as? [[String: Any]]) ?? (js as? [[String: Any]]) ?? []
            for entry in list {
                let id = entry.string("id")
                let title = entry.string("title")
                if !id.isEmpty, !title.isEmpty { genres[id] = cleanName(title).uppercased() }
            }
        }

        // 1) La liste complète, quand le portail l'autorise.
        var rows: [[String: Any]] = []
        if let js = try? await call("get_all_channels", token: token, endpoint: endpoint),
           let data = js["data"] as? [[String: Any]] {
            rows = data
        }

        // 2) Sinon la liste paginée, genre par genre (méthode des box MAG).
        if rows.isEmpty {
            rows = await pagedChannelsParallel(token: token, endpoint: endpoint)
        }

        guard !rows.isEmpty else {
            throw LoadError("liste des chaînes vide (portail fermé ou MAC non autorisée)")
        }

        var items: [MediaItem] = []
        for (index, entry) in rows.enumerated() {
            let cmd = entry.string("cmd")
            guard !cmd.isEmpty else { continue }
            let channelID = entry.string("id").isEmpty ? String(index + 1) : entry.string("id")
            let name = cleanName(entry.string("name"))
            let genre = genres[entry.string("tv_genre_id")] ?? "STALKER LIVE"
            var item = MediaItem(
                id: "stk-\(channelID)",
                sourceID: source.id,
                kind: .live,
                name: name.isEmpty ? "Chaîne \(channelID)" : name,
                category: genre,
                logo: artwork(entry),
                url: cmd.replacingOccurrences(of: "ffmpeg ", with: "").trimmingCharacters(in: .whitespaces)
            )
            let number = entry.int("number")
            if number > 0 { item.number = number }
            item.resolveCmd = cmd
            items.append(item)
        }
        return items
    }

    /// `get_ordered_list` page par page. On s'arrête quand une page est vide.
    /// Une page de chaînes (`get_ordered_list` type `itv`).
    private func itvPage(_ page: Int, token: String, endpoint: String) async -> PageRows {
        var resultat = PageRows()
        resultat.page = page
        let url = "\(endpoint)?type=itv&action=get_ordered_list&genre=*&p=\(page)&JsHttpRequest=1-xml&token=\(enc(token))"
        guard let body = try? await Http.text(fresh(url), headers: authHeaders(token, endpoint: endpoint)),
              let json = parse(body),
              let js = json["js"] as? [String: Any],
              let data = js["data"] as? [[String: Any]] else { return resultat }
        resultat.rows = data
        resultat.total = js.int("total_items")
        resultat.perPage = js.int("max_page_items")
        return resultat
    }

    /// Chaînes page par page, huit requêtes à la fois : le direct s'affiche
    /// beaucoup plus vite quand le portail refuse `get_all_channels`.
    private func pagedChannelsParallel(token: String, endpoint: String) async -> [[String: Any]] {
        var rows: [[String: Any]] = []
        var seen = Set<String>()
        var pageCount = 400
        var page = 1
        while page <= pageCount {
            // Une playlist plus récente a été demandée : on s'arrête au lieu de
            // finir un import devenu inutile (c'est ce qui bloquait l'écran).
            if Task.isCancelled { break }
            let derniere = min(page + 7, pageCount)
            let paquet = await withTaskGroup(of: PageRows.self) { group in
                for numero in page...derniere {
                    group.addTask { await self.itvPage(numero, token: token, endpoint: endpoint) }
                }
                var sortie: [PageRows] = []
                for await resultat in group { sortie.append(resultat) }
                return sortie
            }
            if paquet.allSatisfy({ $0.rows.isEmpty }) { break }
            var ajoutes = 0
            for resultat in paquet.sorted(by: { $0.page < $1.page }) {
                for entry in resultat.rows {
                    let key = entry.string("id").isEmpty ? entry.string("cmd") : entry.string("id")
                    if key.isEmpty || seen.contains(key) { continue }
                    seen.insert(key)
                    rows.append(entry)
                    ajoutes += 1
                }
            }
            if let annonce = paquet.first(where: { $0.total > 0 && $0.perPage > 0 }) {
                let necessaires = Int((Double(annonce.total) / Double(annonce.perPage)).rounded(.up))
                pageCount = min(max(necessaires, 1), 2000)
            }
            if ajoutes == 0 { break }
            page = derniere + 1
        }
        return rows
    }

    private func pagedChannels(token: String, endpoint: String) async -> [[String: Any]] {
        var rows: [[String: Any]] = []
        var seen = Set<String>()
        for page in 1...40 {
            let url = "\(endpoint)?type=itv&action=get_ordered_list&genre=*&p=\(page)&JsHttpRequest=1-xml&token=\(enc(token))"
            guard let body = try? await Http.text(fresh(url), headers: authHeaders(token, endpoint: endpoint)),
                  let json = parse(body),
                  let js = json["js"] as? [String: Any],
                  let data = js["data"] as? [[String: Any]],
                  !data.isEmpty else { break }
            var added = 0
            for entry in data {
                let key = entry.string("id").isEmpty ? entry.string("cmd") : entry.string("id")
                if key.isEmpty || seen.contains(key) { continue }
                seen.insert(key)
                rows.append(entry)
                added += 1
            }
            if added == 0 { break }
        }
        return rows
    }

    /// Demande au portail l'adresse réelle du flux.
    ///
    /// Un `create_link` peut répondre vide pour trois raisons très différentes :
    /// le portail attend le `cmd` complet (« ffmpeg http://… »), il attend
    /// seulement l'adresse, ou la session a expiré. On essaie donc les deux
    /// formes, deux actions (`create_link` puis `get_link`), et on refait un
    /// handshake avant le second passage.
    ///
    /// Cas particulier du DIRECT : beaucoup de portails écrivent déjà l'adresse
    /// complète du flux dans le `cmd` de la chaîne
    /// (« ffmpeg http://serveur/…/12345 ») et répondent pourtant
    /// `{"cmd":null}` à `create_link` : ils ne fabriquent un lien que pour la
    /// VOD. L'absence de réponse n'est alors pas une erreur, la commande
    /// elle-même EST le flux (MPEG-TS). Sans ce repli, toutes les chaînes
    /// finissaient sur « le portail ne renvoie aucun lien de lecture ».
    func resolve(cmd: String, type: String = "itv") async throws -> String {
        // La forme « propre » envoyée au portail : l'URL seule quand le `cmd`
        // est une commande ffmpeg, sinon le `cmd` tel quel (chemin relatif VOD).
        let clean = StreamAddress.normalize(cmd)
            ?? cmd.replacingOccurrences(of: "ffmpeg", with: "")
                .trimmingCharacters(in: .whitespaces)
        var trace: [String] = []

        // DIRECT dont la commande est déjà une adresse de flux complète :
        // on demande le lien une dernière fois (certains portails le signent),
        // puis on garde l'adresse du `cmd` si le portail ne fabrique rien.
        if type == "itv", let direct = StreamAddress.normalize(clean) {
            // Le cmd porte parfois une vraie adresse signée
            // (.../play/live.php?...stream=ID&play_token=...) : elle se joue
            // directement, sans create_link. Seule la forme locale
            // « http://localhost/ch/ID_ » doit être échangée contre un lien.
            if !clean.contains("localhost/ch/") {
                return direct
            }
            var endpoint = Self.endpointCache[source.id] ?? endpoints[0]
            var token = Self.tokenCache[source.id] ?? ""
            if token.isEmpty {
                do {
                    token = try await handshake(endpoint: endpoint)
                    endpoint = Self.endpointCache[source.id] ?? endpoint
                } catch {
                    trace.append("handshake : \((error as? LocalizedError)?.errorDescription ?? "échec")")
                }
            }
            if !token.isEmpty {
                for form in [cmd, clean] where !form.isEmpty {
                    Self.noteLink()
                    let reply = await ask(action: "create_link", cmd: form, id: "",
                                          token: token, endpoint: endpoint, type: type)
                    if !reply.url.isEmpty { return reply.url }
                    if !reply.id.isEmpty {
                        let second = await ask(action: "get_link", cmd: "", id: reply.id,
                                               token: token, endpoint: endpoint, type: type)
                        if !second.url.isEmpty { return second.url }
                    }
                    if !reply.error.isEmpty {
                        trace.append("create_link : " + reply.error)
                    }
                }
            }
            return direct
        }

        for pass in 0..<2 {
            let endpoint = Self.endpointCache[source.id] ?? endpoints[0]
            var token = Self.tokenCache[source.id] ?? ""
            if pass == 1 || token.isEmpty {
                Self.tokenCache.removeValue(forKey: source.id)
                do {
                    token = try await handshake(endpoint: endpoint)
                } catch {
                    trace.append("handshake : \((error as? LocalizedError)?.errorDescription ?? "échec")")
                    continue
                }
            }
            for form in [cmd, clean] where !form.isEmpty {
                for action in ["create_link", "get_link"] {
                    let reply = await ask(action: action, cmd: form, id: "", token: token, endpoint: endpoint, type: type)
                    if !reply.url.isEmpty { return reply.url }
                    // Le portail répond souvent par un identifiant au lieu du
                    // lien : la box MAG redemande alors le lien AVEC cet
                    // identifiant. Sans cette seconde demande, la réponse reste
                    // vide alors que le flux existe.
                    if !reply.id.isEmpty {
                        let second = await ask(action: "get_link", cmd: "", id: reply.id,
                                               token: token, endpoint: endpoint, type: type)
                        if !second.url.isEmpty { return second.url }
                        if !second.error.isEmpty { trace.append("get_link(id) : " + second.error) }
                    }
                    if reply.error.isEmpty {
                        trace.append("passage \(pass + 1) · \(action) : vide")
                    } else {
                        trace.append("\(action) : " + reply.error)
                    }
                }
            }
        }
        throw LoadError("le portail ne renvoie aucun lien de lecture. \(trace.prefix(3).joined(separator: " · "))")
    }

    /// Réponse d'un appel de résolution : soit un lien, soit un identifiant à
    /// redemander, soit le motif de refus du portail.
    private struct LinkReply {
        var url = ""
        var id = ""
        var error = ""
    }

    /// Un appel de résolution, avec la forme exacte utilisée par les box MAG.
    ///
    /// Sans identifiant : `create_link` / `get_link` avec le `cmd` de la chaîne.
    /// Avec identifiant : `get_link` sur cet identifiant, comme le fait une box.
    private func ask(action: String, cmd: String, id: String, token: String, endpoint: String,
                     type: String = "itv") async -> LinkReply {
        var reply = LinkReply()
        var url: String
        if id.isEmpty {
            url = "\(endpoint)?type=\(type)&action=\(action)&cmd=\(enc(cmd))"
                + "&series=0&forced_storage=&disable_ad=0&download=0&force_ch_link_check="
        } else {
            url = "\(endpoint)?type=\(type)&action=\(action)&id=\(enc(id))"
                + "&cat_id=&series=&forced_storage=&disable_ad=0&download=0&force_ch_link_check="
        }
        url += "&JsHttpRequest=1-xml&token=\(enc(token))"

        guard let body = try? await Http.text(fresh(url), headers: authHeaders(token, endpoint: endpoint)),
              let json = parse(body) else {
            reply.error = "réponse illisible"
            return reply
        }
        let js = (json["js"] as? [String: Any]) ?? json

        for key in ["cmd", "link", "url"] {
            let brut = js.string(key)
            // « ffmpeg http://… », « ffmpeg -i http://… », guillemets, entités
            // HTML, espaces : la valeur est nettoyée avant d'être rendue. Un
            // portail qui répond en `udp://` ou `rtsp://` est accepté aussi :
            // c'est libVLC qui le lira, AVPlayer le refuserait (-1002).
            if let propre = StreamAddress.normalize(brut) {
                reply.url = propre
                return reply
            }
            let value = brut.trimmingCharacters(in: .whitespaces)
            // Beaucoup de portails répondent par un chemin relatif
            // (« /vod4/... », « media/12345.mpg ») : il faut le compléter avec
            // la base du portail, sinon le lecteur n'a rien d'exploitable.
            if value.hasPrefix("/") && value.count > 1 {
                reply.url = base + value
                return reply
            }
            if value.lowercased().hasPrefix("media/") || value.lowercased().hasPrefix("vod/") {
                reply.url = base + "/" + value
                return reply
            }
        }

        reply.id = js.string("id")
        if reply.id.isEmpty, let number = js["id"] as? Int { reply.id = String(number) }

        // Le portail explique souvent son refus : « lien expiré », « trop de
        // connexions », « abonnement terminé ». On garde sa phrase plutôt que
        // d'afficher un vague « réponse vide ».
        for key in ["error", "msg", "message", "denied"] {
            let value = js.string(key).trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty {
                reply.error = String(value.prefix(90))
                break
            }
        }

        if reply.error.isEmpty, reply.id.isEmpty {
            // Parfois le lien arrive à la racine de la réponse.
            if let root = StreamAddress.normalize(json.string("cmd")) { reply.url = root }
        }
        return reply
    }

    // MARK: Outils

    /// Certains portails encadrent leur JSON de parenthèses (JSONP).
    private func parse(_ body: String) -> [String: Any]? {
        Self.object(from: body)
    }

    /// Décodage JSON pur, sans accès à l'état de la session : il part sur un
    /// thread « utility » pour ne jamais bloquer l'interface.
    nonisolated static func object(from body: String) -> [String: Any]? {
        var text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("(") { text.removeFirst() }
        if text.hasSuffix(")") { text.removeLast() }
        guard let data = text.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])) as? [String: Any]
    }

    // MARK: Catalogue : films et séries

    /// Charge le direct, puis les films, puis les séries.
    ///
    /// C'est ce qui manquait : seule la liste des chaînes était lue, donc les
    /// films et les séries du portail n'arrivaient jamais dans l'application,
    /// alors que le portail les sert. Chaque famille est chargée séparément :
    /// un portail qui refuse la VOD continue d'afficher le direct.
    func loadAll() async throws -> [MediaItem] {
        let chaines = try await liveCatalog()
        let catalogue = await vodAndSeries()
        return chaines + catalogue
    }

    /// Direct seul : poignée de main puis liste des chaînes.
    ///
    /// C'est la première étape affichée à l'écran. Attendre la fin du
    /// téléchargement des films et des séries avant d'afficher quoi que ce soit
    /// donnait l'impression que la connexion ne se terminait jamais.
    func liveCatalog() async throws -> [MediaItem] {
        var failures: [String] = []
        for endpoint in endpoints {
            do {
                let token = try await handshake(endpoint: endpoint)
                var chaines = try await channels(token: token, endpoint: endpoint)
        // 2.60 : ce portail ne sert PAS get_all_channels. Repli par genre,
        // exactement ce que fait StbEmu : get_ordered_list&genre=<id>&p=1.
        if chaines.isEmpty {
            let g = await liveGenres(token: token, endpoint: endpoint)
            chaines = await chainesParGenre(g.0, token: token, endpoint: endpoint)
        }
                if !chaines.isEmpty {
                    Self.endpointCache[source.id] = endpoint
                    // Affiche le portail réellement utilisé et la MAC : c'est ce
                    // qui permet de rejouer la même requête depuis un PC.
                    let host = source.portalURL
                        .replacingOccurrences(of: "http://", with: "")
                        .replacingOccurrences(of: "https://", with: "")
                    let mac = macAddress
                    await MainActor.run {
                        Diagnostics.shared.portal(host: host, mac: mac, endpoint: endpoint)
                    }
                    return chaines
                }
                failures.append("\(endpoint) : aucune chaîne")
            } catch {
                let text = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                failures.append("\(shortName(endpoint)) : \(text)")
            }
        }
        let head = failures.prefix(2).joined(separator: " · ")
        throw LoadError("Portail Stalker injoignable. \(head)")
    }

    /// Films et séries, chargés après le direct en réutilisant la session
    /// ouverte par `liveCatalog` (pas de seconde poignée de main).
    func vodAndSeries() async -> [MediaItem] {
        let endpoint = Self.endpointCache[source.id] ?? endpoints[0]
        var token = Self.tokenCache[source.id] ?? ""
        if token.isEmpty {
            token = (try? await handshake(endpoint: endpoint)) ?? ""
        }
        guard !token.isEmpty else { return [] }
        // Les deux listes partent ensemble : l'import dure le temps de la plus
        // longue au lieu de leur somme.
        async let films = vodItems(token: token, endpoint: endpoint)
        async let series = seriesItems(token: token, endpoint: endpoint)
        let (filmsCharges, seriesChargees) = await (films, series)
        return filmsCharges + seriesChargees
    }

    /// Films seuls, pour les afficher sans attendre les séries.
    ///
    /// L'application Android de référence écrit chaque type de média dans sa
    /// base séparément (`replaceCatalogForType`) : un onglet se remplit dès que
    /// SON import est fini, pas quand le plus lent a terminé. Ici, un import
    /// unique de plusieurs minutes laissait « 0 films · 0 séries » à l'écran
    /// alors que les films étaient déjà arrivés.
    func vodCatalog() async -> [MediaItem] {
        let endpoint = Self.endpointCache[source.id] ?? endpoints[0]
        var token = Self.tokenCache[source.id] ?? ""
        if token.isEmpty {
            token = (try? await handshake(endpoint: endpoint)) ?? ""
        }
        guard !token.isEmpty else { return [] }
        return await vodItems(token: token, endpoint: endpoint)
    }

    /// Séries seules, même principe que `vodCatalog`.
    func seriesCatalog() async -> [MediaItem] {
        let endpoint = Self.endpointCache[source.id] ?? endpoints[0]
        var token = Self.tokenCache[source.id] ?? ""
        if token.isEmpty {
            token = (try? await handshake(endpoint: endpoint)) ?? ""
        }
        guard !token.isEmpty else { return [] }
        return await seriesItems(token: token, endpoint: endpoint)
    }

    /// Résultat d'une page de `get_ordered_list`.
    private struct PageRows {
        var page = 0
        var rows: [[String: Any]] = []
        var total = 0
        var perPage = 0
    }

    /// Résultat d'un genre : même rôle que `PageRows`, mais pour une tâche
    /// parallèle par genre. Le dictionnaire `[String: Any]` ne peut pas servir
    /// directement de résultat de `TaskGroup` (l'inférence retombe alors sur
    /// `append(contentsOf:)` et la compilation échoue) : l'encapsuler dans une
    /// structure, comme pour les pages, est la forme qui compile.
    private struct GenreRows {
        var genre = ""
        var rows: [[String: Any]] = []
    }

    /// Plusieurs pages de `get_ordered_list` demandées en même temps.
    private func pagesInParallel(type: String, numbers: [Int],
                                 token: String, endpoint: String,
                                 genre: String = "*") async -> [PageRows] {
        await withTaskGroup(of: PageRows.self) { group in
            for numero in numbers {
                group.addTask {
                    let reponse = await self.orderedPage(type: type, genre: genre, page: numero,
                                                          token: token, endpoint: endpoint)
                    var resultat = PageRows()
                    resultat.page = numero
                    resultat.rows = reponse.rows
                    resultat.total = reponse.total
                    resultat.perPage = reponse.perPage
                    return resultat
                }
            }
            var sortie: [PageRows] = []
            for await resultat in group { sortie.append(resultat) }
            return sortie
        }
    }

    private func listOf(_ type: String, token: String, endpoint: String) async -> [[String: Any]] {
        var rows: [[String: Any]] = []
        var vus = Set<String>()
        // On va au bout du catalogue : le portail corrige ce nombre dès la
        // première page (total_items / max_page_items), et sans compteur on
        // s'arrête quand une page revient vide. L'ancien plafond de 40 pages
        // tronquait la liste des gros portails (films et séries manquants).
        var pages = 5000
        var page = 1
        while page <= pages {
            if Task.isCancelled { break }
            let reponse = await orderedPage(type: type, genre: "*", page: page,
                                            token: token, endpoint: endpoint)
            if reponse.rows.isEmpty { break }
            var ajoutes = 0
            for entry in reponse.rows {
                let cle = entry.string("id")
                if cle.isEmpty || vus.contains(cle) { continue }
                vus.insert(cle)
                rows.append(entry)
                ajoutes += 1
            }
            if ajoutes == 0 { break }
            // Le portail annonce lui-même le nombre de pages : on s'y tient
            // au lieu de deviner, avec un plafond pour ne pas boucler.
            if reponse.total > 0 && reponse.perPage > 0 {
                let necessaires = Int((Double(reponse.total) / Double(reponse.perPage)).rounded(.up))
                pages = min(max(necessaires, 1), 5000)
            }
            page += 1
        }
        return rows
    }

    /// Affiche (jaquette) d'un film ou d'une série.
    ///
    /// Le portail ne publie jamais le même champ : selon la version de Ministra
    /// c'est `screenshot`, `screenshot_uri`, `cover`, `cover_big`, `poster`,
    /// `movie_image`… Et la valeur est souvent un chemin relatif
    /// (« media/123.png », « screenshots/123.jpg ») ou échappé
    /// (« http:\/\/… »). Tant qu'elle n'est pas complétée par l'adresse du
    /// portail, l'image ne se charge jamais : c'est la raison des films et des
    /// séries affichés sans jaquette.
    private func artwork(_ entry: [String: Any]) -> String {
        // 2.52 : les affiches passent avant les captures d'ecran. Un
        // `screenshot` est un plan du film en 16:9 ; dans une grille de
        // vignettes il casse l'alignement avec les vraies affiches 2:3.
        let keys = ["poster", "poster_path", "cover_big", "cover_big_uri", "cover",
                    "movie_image", "pic", "screenshot_big", "screenshot_uri",
                    "screenshot", "logo", "icon", "image"]
        for key in keys {
            if let done = absoluteImage(entry.string(key)) { return done }
        }
        // Certains portails ne renseignent la jaquette que sur les saisons.
        if let saisons = entry["seasons"] as? [[String: Any]] {
            for saison in saisons {
                for key in keys {
                    if let done = absoluteImage(saison.string(key)) { return done }
                }
            }
        }
        return ""
    }

    /// Complète une adresse d'image relative avec la base du portail.
    private func absoluteImage(_ raw: String) -> String? {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty { return nil }
        value = value.replacingOccurrences(of: "\\/", with: "/")
        if value.lowercased().hasPrefix("http") { return value }
        if value.hasPrefix("//") { return "http:" + value }
        if value.hasPrefix("/") { return base + value }
        return base + "/" + value
    }

    /// Liste complète d'un type (`vod`, `series`) avec les pages demandées huit
    /// par huit.
    ///
    /// C'est la correction du « chargement interminable » : les pages étaient
    /// demandées une par une, donc un portail de 300 pages de films faisait 300
    /// allers-retours à la suite. Huit en parallèle divisent le temps par sept
    /// environ, et la liste reste complète (on va jusqu'à la dernière page
    /// annoncée par le portail). Le classement final est reconstitué dans
    /// l'ordre des pages.
    private func listOfParallel(_ type: String, token: String, endpoint: String,
                                genre: String = "*") async -> [[String: Any]] {
        var rows: [[String: Any]] = []
        var vus = Set<String>()
        let premiere = await orderedPage(type: type, genre: genre, page: 1,
                                         token: token, endpoint: endpoint)
        guard !premiere.rows.isEmpty else { return [] }
        for entry in premiere.rows {
            let cle = entry.string("id")
            if cle.isEmpty || vus.contains(cle) { continue }
            vus.insert(cle)
            rows.append(entry)
        }
        var pageCount = 5000
        if premiere.total > 0 && premiere.perPage > 0 {
            let necessaires = Int((Double(premiere.total) / Double(premiere.perPage)).rounded(.up))
            pageCount = min(max(necessaires, 1), 5000)
        }
        var page = 2
        // Fenêtre adaptative. Mesuré sur le portail réel : une page de films
        // coûte 0,5 s et le panneau ne rend que 14 lignes par page, soit
        // 1 939 pages pour 27 148 films. Huit requêtes simultanées tiennent
        // (0,5 s chacune) tant que le portail n'est pas saturé ; après une
        // rafale il s'effondre et chaque page met alors 57 s. On réduit donc la
        // fenêtre dès qu'un paquet traîne, au lieu de subir ce mur.
        var fenetre = 8
        while page <= pageCount {
            if Task.isCancelled { break }
            let derniere = min(page + fenetre - 1, pageCount)
            let debutPaquet = Date()
            let paquet = await pagesInParallel(type: type, numbers: Array(page...derniere),
                                                token: token, endpoint: endpoint, genre: genre)
            let dureePaquet = Date().timeIntervalSince(debutPaquet)
            // Portail saturé ou réponse lente : réduire la fenêtre pour éviter le timeout
            if dureePaquet > 8 {
                fenetre = max(1, fenetre / 4)
            } else if dureePaquet > 5 && fenetre > 2 {
                fenetre = max(2, fenetre / 2)
            } else if dureePaquet < 1.5, fenetre < 8 {
                fenetre += 1
            }
            if paquet.allSatisfy({ $0.rows.isEmpty }) { break }
            var ajoutes = 0
            for resultat in paquet.sorted(by: { $0.page < $1.page }) {
                for entry in resultat.rows {
                    let cle = entry.string("id")
                    if cle.isEmpty || vus.contains(cle) { continue }
                    vus.insert(cle)
                    rows.append(entry)
                    ajoutes += 1
                }
            }
            if let annonce = paquet.first(where: { $0.total > 0 && $0.perPage > 0 }) {
                let necessaires = Int((Double(annonce.total) / Double(annonce.perPage)).rounded(.up))
                pageCount = min(max(necessaires, 1), 5000)
            }
            if ajoutes == 0 { break }
            page = derniere + 1
            // Avancement de la liste complète (`genre=*`) : c'est le plus gros
            // téléchargement, une ligne figée ferait croire à un blocage.
            if genre == "*" {
                let lues = rows.count
                let courante = min(page - 1, pageCount)
                let parall = fenetre
                let secondeParPage = dureePaquet / Double(max(1, derniere - page + 1))
                let restant = Double(max(0, pageCount - courante)) * secondeParPage
                await MainActor.run {
                    Diagnostics.shared.vod(String(format: "%@ : %d lignes · page %d/%d · x%d · reste %.0fs",
                                                 type, lues, courante, pageCount, parall, restant))
                }
            }
        }
        return rows
    }

    /// Liste complète, genre par genre.
    ///
    /// Cause réelle du catalogue VOD vide : sur un portail Ministra, la liste
    /// des films et des séries n'accepte pas `genre=*`. Le panneau répond 200
    /// avec `js: []`, donc l'application enregistrait un catalogue « réussi »
    /// sans un seul film — et le direct, qui accepte `*`, donnait l'impression
    /// que le reste n'était jamais « uploadé ». On demande donc chaque genre
    /// séparément puis on fusionne, sans doublon et dans l'ordre du portail.
    private func rowsOfEveryGenre(_ type: String, token: String, endpoint: String,
                                  genres: [String: String]) async -> [[String: Any]] {
        var rows: [[String: Any]] = []
        var vus = Set<String>()
        // `genre=*` d'abord : sur les portails qui l'acceptent, une seule
        // requête suffit et on n'inflige pas des dizaines d'appels pour rien.
        //
        // Mais `*` n'est pas toujours la totalité : plusieurs panneaux le
        // plafonnent (ex. 10 000 lignes) ou n'y mettent qu'une partie des
        // genres. On lit donc le total annoncé par le portail sur la première
        // page et, si `*` en rend moins, on complète genre par genre. Sans ce
        // contrôle, des milliers de films restaient invisibles alors que le
        // portail les annonçait.
        let sonde = await orderedPage(type: type, genre: "*", page: 1,
                                      token: token, endpoint: endpoint)
        let annonce = sonde.total
        let tousGenres = await listOfParallel(type, token: token, endpoint: endpoint)
        for entry in tousGenres {
            let cle = entry.string("id")
            if cle.isEmpty || vus.contains(cle) { continue }
            vus.insert(cle)
            rows.append(entry)
        }
        if !rows.isEmpty, annonce <= 0 || rows.count >= annonce {
            let total = rows.count
            await MainActor.run {
                Diagnostics.shared.vod("\(type) : \(total) lignes (total annonce \(annonce)) · complet")
            }
            return rows
        }
        var liste = genres.keys.sorted()
        // Portail qui ne publie pas ses genres : on tente les identifiants
        // usuels, bornés, plutôt que de rendre un onglet vide.
        if liste.isEmpty { liste = (1...40).map { "\($0)" } }
        // Limite maximale de genres à interroger pour éviter les blocages.
        let maxGenres = min(liste.count, 50)
        var index = 0
        while index < maxGenres {
            if Task.isCancelled { break }
            // Total annoncé atteint : inutile d'interroger les genres restants.
            // Sans cette sortie, un portail qui annonce 26 000 films en faisait
            // parcourir 41 genres entiers alors que la liste était déjà
            // complète : plusieurs minutes pour rien, et la VOD n'apparaissait
            // jamais « instantanément ».
            if annonce > 0, rows.count >= annonce { break }
            // Tranche de six genres, demandée en parallèle. On garde la
            // découpe en tranches : un portail à 80 genres ne doit pas ouvrir
            // 80 connexions d'un coup.
            let tranche = Array(liste[index..<min(index + 6, maxGenres)])
            let paquets: [GenreRows] = await withTaskGroup(of: GenreRows.self) { group -> [GenreRows] in
                for genre in tranche {
                    group.addTask {
                        var paquet = GenreRows()
                        paquet.genre = genre
                        paquet.rows = await self.listOfParallel(type, token: token,
                                                                endpoint: endpoint, genre: genre)
                        return paquet
                    }
                }
                var sortie: [GenreRows] = []
                for await paquet in group { sortie.append(paquet) }
                return sortie
            }
            for paquet in paquets {
                for entry in paquet.rows {
                    let cle = entry.string("id")
                    if cle.isEmpty || vus.contains(cle) { continue }
                    vus.insert(cle)
                    rows.append(entry)
                }
            }
            index += tranche.count
            // Avancement visible à l'écran : la reprise genre par genre peut
            // durer plusieurs minutes sur un gros portail, et une ligne figée
            // donnerait l'impression que rien ne se passe.
            let faits = min(index, maxGenres)
            let partiel = rows.count
            await MainActor.run {
                Diagnostics.shared.vod("\(type) : \(faits)/\(maxGenres) genres · \(partiel) lignes · annonce \(annonce)")
            }
        }
        let total = rows.count
        await MainActor.run {
            Diagnostics.shared.vod("\(type) : \(total) lignes · \(liste.count) genres · total annonce \(annonce)")
        }
        return rows
    }

    private func vodItems(token: String, endpoint: String) async -> [MediaItem] {
        let genres = await categories(type: "vod", token: token, endpoint: endpoint)
        let rows = await rowsOfEveryGenre("vod", token: token, endpoint: endpoint, genres: genres)
        // Chiffres affichés à l'écran : nombre de genres annoncés et nombre de
        // lignes réellement rendues. « 0 » sur les deux désigne un portail qui
        // ne publie pas de VOD ; « genres 12 / lignes 0 » désigne une demande
        // mal formée, donc un bug de notre côté.
        let genreCount = genres.count
        let rowCount = rows.count
        await MainActor.run {
            Diagnostics.shared.vod("films : \(rowCount) lignes · \(genreCount) genres")
        }
        var result: [MediaItem] = []
        for entry in rows {
            // Un portail mélange souvent séries et films dans la liste VOD :
            // la marque « is_series » permet de les renvoyer vers l'onglet
            // Séries au lieu d'afficher une série comme un film.
            if entry.int("is_series") == 1 { continue }
            let name = cleanName(entry.string("name"))
            guard !name.isEmpty else { continue }
            let movieID = entry.string("id")
            let cmd = entry.string("cmd")
                .replacingOccurrences(of: "ffmpeg ", with: "")
                .trimmingCharacters(in: .whitespaces)
            var item = MediaItem(
                id: "stk-vod-\(movieID.isEmpty ? name : movieID)",
                sourceID: source.id,
                kind: .vod,
                name: name,
                category: genres[entry.string("category_id")] ?? "FILMS",
                logo: artwork(entry),
                url: ""
            )
            // Un film MAG se demande par sa commande « /media/<id>.mpg ». Quand
            // le portail n'en publie pas, on la reconstruit : create_link attend
            // cette forme, et sans elle la réponse est vide.
            item.resolveCmd = cmd.isEmpty ? "/media/\(movieID).mpg" : cmd
            item.plot = entry.string("description")
            item.year = entry.string("year")
            item.durationLabel = entry.string("time")
            item.extensionHint = entry.string("container_extension")
            item.xtreamID = Int(movieID) ?? 0
            result.append(item)
        }
        return result
    }

    private func seriesItems(token: String, endpoint: String) async -> [MediaItem] {
        var genres = await categories(type: "series", token: token, endpoint: endpoint)
        var rows = await rowsOfEveryGenre("series", token: token, endpoint: endpoint, genres: genres)
        if rows.isEmpty {
            // Ce portail ne sert pas `type=series` : ses séries sont rangées
            // dans la liste VOD avec la marque `is_series`. On les récupère là
            // plutôt que d'afficher un onglet Séries vide.
            genres = await categories(type: "vod", token: token, endpoint: endpoint)
            rows = await rowsOfEveryGenre("vod", token: token, endpoint: endpoint, genres: genres)
                .filter { $0.int("is_series") == 1 }
        }
        var result: [MediaItem] = []
        for entry in rows {
            let name = cleanName(entry.string("name"))
            let movieID = entry.string("id")
            guard !name.isEmpty, !movieID.isEmpty else { continue }
            var item = MediaItem(
                id: "stk-ser-\(movieID)",
                sourceID: source.id,
                kind: .series,
                name: name,
                category: genres[entry.string("category_id")] ?? "SÉRIES",
                logo: artwork(entry),
                url: ""
            )
            item.plot = entry.string("description")
            item.year = entry.string("year")
            item.seriesID = Int(movieID) ?? 0
            item.xtreamID = Int(movieID) ?? 0
            result.append(item)
        }
        return result
    }

    /// Saisons puis épisodes d'une série du portail.
    ///
    /// Le portail répond en deux temps : les saisons avec `movie_id=<id>` et
    /// `season_id=0`, puis les épisodes d'une saison avec `season_id=<id>`.
    /// Si aucune saison n'est renvoyée, le portail est « plat » : on garde la
    /// réponse telle quelle comme liste d'épisodes.
    func seasonsAndEpisodes(movieID: String) async -> MediaDetails {
        var details = MediaDetails()
        guard !movieID.isEmpty else { return details }
        guard let sessionCourante = await session() else { return details }
        var token = sessionCourante.token
        var endpoint = sessionCourante.endpoint

        func charger(_ extra: String, _ jeton: String, _ adresse: String) async -> [[String: Any]] {
            await orderedList(type: "series", genre: "", page: 1, token: jeton,
                              endpoint: adresse, extra: extra)
        }

        let demandeSaisons = "&movie_id=\(enc(movieID))&season_id=0&episode_id=0"
        var saisons = await charger(demandeSaisons, token, endpoint)
        if saisons.isEmpty {
            // Jeton mort : un handshake propre puis une seule nouvelle tentative.
            Self.invaliderSession(pour: source.id)
            guard let frais = await session() else { return details }
            token = frais.token
            endpoint = frais.endpoint
            saisons = await charger(demandeSaisons, token, endpoint)
        }
        var brut: [(entry: [String: Any], saison: Int)] = []

        if saisons.isEmpty || saisons.count > 60 {
            // Portail plat : la première réponse contient déjà les épisodes.
            let plats = await charger("&movie_id=\(enc(movieID))&season_id=&episode_id=0", token, endpoint)
            for entry in plats { brut.append((entry: entry, saison: 0)) }
        } else {
            for saison in saisons {
                let sid = saison.string("id")
                guard !sid.isEmpty else { continue }
                let numero = Self.numeroSaison(saison, sid: sid)
                // Un portail renvoie 14 épisodes par page : sans pagination,
                // une saison de 24 épisodes n'en montrait que 14.
                var page = 1
                var lus = 0
                var total = 0
                var perPage = 0
                var vide = false
                var vus = Set<String>()
                while page <= 12 {
                    let (rows, annonce, taille) = await orderedPage(
                        type: "series", genre: "", page: page, token: token, endpoint: endpoint,
                        extra: "&movie_id=\(enc(movieID))&season_id=\(enc(sid))&episode_id=0")
                    if page == 1 {
                        total = annonce
                        perPage = taille
                    }
                    if rows.isEmpty { vide = true; break }
                    var ajoutes = 0
                    for entry in rows {
                        guard vus.insert(Self.signatureEpisode(entry)).inserted else { continue }
                        brut.append((entry: entry, saison: numero))
                        ajoutes += 1
                    }
                    lus += rows.count
                    if total > 0, lus >= total { break }
                    if perPage > 0, rows.count < perPage { break }
                    // Page sans rien de neuf : le portail ignore `p`, on
                    // s'arrête au lieu d'afficher les mêmes épisodes en double.
                    if ajoutes == 0 { break }
                    page += 1
                }
                if vide, lus == 0 {
                    // Variante sans `episode_id` : quelques panneaux l'exigent.
                    let (rows, _, _) = await orderedPage(
                        type: "series", genre: "", page: 1, token: token, endpoint: endpoint,
                        extra: "&movie_id=\(enc(movieID))&season_id=\(enc(sid))")
                    for entry in rows { brut.append((entry: entry, saison: numero)) }
                }
            }
            // Portail qui renvoie directement des épisodes alors qu'on lui
            // demandait des saisons : on les prend tels quels plutôt que
            // d'afficher une série vide.
            if brut.isEmpty {
                for entry in saisons {
                    brut.append((entry: entry, saison: Self.numeroSaison(entry, sid: entry.string("id"))))
                }
            }
        }

        var episodes: [SeriesEpisode] = []
        for (index, paire) in brut.enumerated() {
            let entry = paire.entry
            let cmd = entry.string("cmd")
                .replacingOccurrences(of: "ffmpeg ", with: "")
                .trimmingCharacters(in: .whitespaces)
            let nom = entry.string("name")
            let decoupe = Self.decouperEpisode(nom)
            var saison = paire.saison
            if saison <= 0 { saison = decoupe.saison }
            if saison <= 0 { saison = entry.int("season_id") }
            if saison <= 0 { saison = entry.int("season_number") }
            if saison <= 0 { saison = 1 }
            var numero = entry.int("series_number")
            if numero == 0 { numero = entry.int("number") }
            if numero == 0 { numero = decoupe.numero }
            if numero == 0 { numero = index + 1 }
            let titre = Self.nettoyerTitreEpisode(nom, numero: numero)
            // 2.87 : sur plusieurs panneaux, TOUS les épisodes d'une saison
            // portent le même `id` (celui de la saison). ForEach dédupliquait
            // alors la liste et n'affichait qu'un seul épisode.
            episodes.append(SeriesEpisode(
                id: "stk-ep-\(movieID)-\(saison)-\(numero)-\(index)",
                title: titre,
                season: saison,
                episode: numero,
                url: "",
                durationLabel: entry.string("time"),
                plot: entry.string("description"),
                cmd: cmd,
                movieID: movieID,
                seasonID: entry.string("season_id")
            ))
        }
        details.episodes = episodes.sorted { ($0.season, $0.episode) < ($1.season, $1.episode) }
        details.plot = saisons.first?.string("description") ?? ""
        details.backdrop = saisons.first.map { artwork($0) } ?? ""
        return details
    }

    /// Signature d'un épisode : sa commande si elle existe, sinon son nom et
    /// sa saison. Sert à ne jamais afficher deux fois le même épisode quand un
    /// portail ignore la pagination.
    private static func signatureEpisode(_ entry: [String: Any]) -> String {
        let cmd = entry.string("cmd").trimmingCharacters(in: .whitespaces)
        if !cmd.isEmpty { return cmd }
        return "\(entry.string("season_id"))|\(entry.string("name"))"
    }

    /// Numéro de saison d'une ligne « saison » du portail.
    private static func numeroSaison(_ entry: [String: Any], sid: String) -> Int {
        var numero = entry.int("season_number")
        if numero <= 0 { numero = entry.int("season_id") }
        if numero <= 0, let suffixe = sid.split(separator: ":").last, let valeur = Int(suffixe) {
            numero = valeur
        }
        if numero <= 0 {
            // Dernier recours : « Season 2 », « Saison 2 », « S02 ».
            let nom = entry.string("name")
            let motif = "(?i)(?:saison|season|s)\\s*(\\d{1,2})"
            if let regex = try? NSRegularExpression(pattern: motif) {
                let ns = nom as NSString
                if let m = regex.firstMatch(in: nom, range: NSRange(location: 0, length: ns.length)) {
                    let r = m.range(at: 1)
                    if r.location != NSNotFound, let valeur = Int(ns.substring(with: r)) {
                        numero = valeur
                    }
                }
            }
        }
        return numero > 0 ? numero : 1
    }

    /// « 01x02 - Titre », « S01E02 : Titre » -> (1, 2).
    private static func decouperEpisode(_ nom: String) -> (saison: Int, numero: Int) {
        let texte = nom.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !texte.isEmpty else { return (0, 0) }
        let motif = "(?i)^\\s*(?:s(\\d{1,2})\\s*[._ -]?\\s*e(\\d{1,3})|(\\d{1,2})\\s*x\\s*(\\d{1,3}))"
        guard let regex = try? NSRegularExpression(pattern: motif) else { return (0, 0) }
        let ns = texte as NSString
        guard let m = regex.firstMatch(in: texte, range: NSRange(location: 0, length: ns.length)) else {
            return (0, 0)
        }
        func valeur(_ groupe: Int) -> Int? {
            let r = m.range(at: groupe)
            guard r.location != NSNotFound else { return nil }
            return Int(ns.substring(with: r))
        }
        if let s = valeur(1), let e = valeur(2) { return (s, e) }
        if let s = valeur(3), let e = valeur(4) { return (s, e) }
        return (0, 0)
    }

    /// Retire le préfixe « 01x02 - » du titre : l'écran affiche déjà S1E2.
    private static func nettoyerTitreEpisode(_ nom: String, numero: Int) -> String {
        let propre = nom.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !propre.isEmpty else { return "Épisode \(numero)" }
        let motif = "(?i)^\\s*(?:s\\d{1,2}\\s*[._ -]?\\s*e\\d{1,3}|\\d{1,2}\\s*x\\s*\\d{1,3})\\s*[-–—:.]\\s*"
        if let plage = propre.range(of: motif, options: .regularExpression) {
            let reste = String(propre[plage.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !reste.isEmpty { return reste }
        }
        return propre
    }

    /// Catégories d'un type (« vod », « series »), sous forme id -> nom.
    private func categories(type: String, token: String, endpoint: String) async -> [String: String] {
        var result: [String: String] = [:]
        let url = "\(endpoint)?type=\(type)&action=get_categories&JsHttpRequest=1-xml&token=\(enc(token))"
        guard let body = try? await Http.text(fresh(url), headers: authHeaders(token, endpoint: endpoint)),
              let json = parse(body) else { return result }
        let conteneur = (json["js"] as? [String: Any]) ?? json
        let liste = (conteneur["js"] as? [[String: Any]])
            ?? (conteneur["data"] as? [[String: Any]])
            ?? []
        for entry in liste {
            let id = entry.string("id")
            let titre = entry.string("title")
            if !id.isEmpty, !titre.isEmpty { result[id] = cleanName(titre).uppercased() }
        }
        return result
    }

    /// `get_ordered_list` d'un type donné, une page.
    /// `get_ordered_list` d'un type donné, une page, avec les compteurs du
    /// portail (`total_items` / `max_page_items`). Ils sont indispensables :
    /// sans eux on s'arrête à la première page vide et on perd la moitié du
    /// catalogue.
    private func orderedPage(type: String, genre: String, page: Int, token: String, endpoint: String,
                             extra: String = "") async -> (rows: [[String: Any]], total: Int, perPage: Int) {
        var url = "\(endpoint)?type=\(type)&action=get_ordered_list&p=\(page)"
        if !genre.isEmpty { url += "&genre=\(enc(genre))" }
        url += extra
        url += "&JsHttpRequest=1-xml&token=\(enc(token))"
        guard let body = try? await Http.text(fresh(url), headers: authHeaders(token, endpoint: endpoint)),
              let json = parse(body) else { return ([], 0, 0) }
        let conteneur = (json["js"] as? [String: Any]) ?? json
        var rows: [[String: Any]] = []
        if let liste = json["js"] as? [[String: Any]] {
            rows = liste
        } else if let data = conteneur["data"] as? [[String: Any]] {
            rows = data
        } else if let data = conteneur["js"] as? [[String: Any]] {
            rows = data
        }
        return (rows, conteneur.int("total_items"), conteneur.int("max_page_items"))
    }

    private func orderedList(type: String, genre: String, page: Int, token: String, endpoint: String,
                             extra: String = "") async -> [[String: Any]] {
        await orderedPage(type: type, genre: genre, page: page,
                          token: token, endpoint: endpoint, extra: extra).rows
    }

    // MARK: - Pagination à la demande (2.34)

    /// Résultat d'une page, avec les mesures affichées à l'écran.
    struct PageResult {
        var items: [MediaItem] = []
        var total: Int = 0
        var perPage: Int = 0
        var ms: Double = 0
        var bytes: Int = 0
        /// Nom du champ date trouvé (« added »…), vide si absent.
        var dateField: String = ""
        /// Valeur brute du premier titre, telle que reçue.
        var dateRaw: String = ""
        /// Tri réellement appliqué : added, ou number si refusé.
        var sortby: String = "added"
        /// category_id réellement demandée, pour vérifier la réponse (A4).
        var categoryID: String = ""
        var failed: Bool = false
    }

    /// Session utilisable tout de suite : le jeton déjà connu évite un
    /// handshake supplémentaire à chaque page.
    /// 2.67 : handshake brut par URLSession, identique a la requete qui
    /// renvoie {"js":{"token":"…"}}. Secours quand la couche Http echoue.
    func sessionBrute() async -> (String, String)? {
        let mac = source.mac.trimmingCharacters(in: .whitespaces).uppercased()
        guard !mac.isEmpty else { return nil }
        let ck = "mac=" + mac.replacingOccurrences(of: ":", with: "%3A") + "; stb_lang=fr; timezone=Europe%2FParis; adid=328121453f12d30681f6beb6692575d5"
        for ep in endpoints {
            guard let url = URL(string: ep + "?type=stb&action=handshake&prehash=0&JsHttpRequest=1-xml") else { continue }
            var req = URLRequest(url: url)
            req.timeoutInterval = 12
            req.setValue("Mozilla/5.0 (QtEmbedded; U; Linux; C) AppleWebKit/533.3 (KHTML, like Gecko) MAG200 stbapp ver: 2 rev: 250 Safari/533.3", forHTTPHeaderField: "User-Agent")
            req.setValue("Model: MAG270; Link: WiFi", forHTTPHeaderField: "X-User-Agent")
            req.setValue(ck, forHTTPHeaderField: "Cookie")
            guard let (data, rep) = try? await URLSession.shared.data(for: req),
                  (rep as? HTTPURLResponse)?.statusCode == 200,
                  let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let js = j["js"] as? [String: Any],
                  let tok = js["token"] as? String, Self.tokenValide(tok) else { continue }
            Self.remember(token: tok, endpoint: ep, for: source.id)
            return (tok, ep)
        }
        return nil
    }

    func session() async -> (token: String, endpoint: String)? {
        let endpoint = Self.endpointCache[source.id] ?? endpoints[0]
        var token = Self.tokenCache[source.id] ?? ""
        if !Self.tokenValide(token) {
            Self.invaliderSession(pour: source.id)
            token = ""
        }
        if token.isEmpty {
            token = (try? await handshake(endpoint: endpoint)) ?? ""
        }
        if !Self.tokenValide(token), let brute = await sessionBrute(), Self.tokenValide(brute.0) {
            return brute
        }
        guard Self.tokenValide(token) else { return nil }
        Self.endpointCache[source.id] = endpoint
        return (token, endpoint)
    }

    /// Identifiants et noms des genres d'un type (`get_categories`), dans
    /// l'ordre du portail. 50 genres = une seule requête de quelques Ko.
    func genreList(type: String) async -> [(id: String, name: String)] {
        guard let (token, endpoint) = await session() else { return [] }
        let url = "\(endpoint)?type=\(type)&action=get_categories&JsHttpRequest=1-xml&token=\(enc(token))"
        guard let body = try? await Http.text(fresh(url), headers: authHeaders(token, endpoint: endpoint)),
              let json = parse(body) else { return [] }
        let conteneur = (json["js"] as? [String: Any]) ?? json
        let liste = (conteneur["js"] as? [[String: Any]])
            ?? (conteneur["data"] as? [[String: Any]])
            ?? []
        var out: [(id: String, name: String)] = []
        var vus = Set<String>()
        for entry in liste {
            let id = entry.string("id")
            let titre = entry.string("title")
            guard !id.isEmpty, !titre.isEmpty, !vus.contains(id) else { continue }
            vus.insert(id)
            out.append((id, cleanName(titre).uppercased()))
        }
        return out
    }

    /// Une page de `get_ordered_list`, exactement comme STBEmu : `p=1` pour la
    /// première, `sortby=added`, et les compteurs `total_items` /
    /// `max_page_items` renvoyés par le portail.
    ///
    /// Seuls id, nom et affiche sont conservés : la description de chaque titre
    /// pèse l'essentiel de la réponse et n'est lue qu'à l'ouverture de la fiche.
    /// 2.60 : chargement des chaines genre par genre (get_ordered_list), pour
    /// les portails qui ne renvoient rien via get_all_channels.
    func chainesParGenre(_ genres: [String: String], token: String, endpoint: String) async -> [MediaItem] {
        var tous: [MediaItem] = []
        for (gid, gname) in genres {
            let p1 = await page(type: "itv", genre: gid, page: 1, genreName: gname)
            tous.append(contentsOf: p1.items)
            if p1.perPage > 0, p1.total > p1.perPage, p1.items.count >= p1.perPage {
                let p2 = await page(type: "itv", genre: gid, page: 2, genreName: gname)
                tous.append(contentsOf: p2.items)
            }
        }
        return tous
    }
    func page(type: String, genre: String, page: Int, genreName: String,
              search: String = "", forceNumber: Bool = false,
              allowFallback: Bool = true, sessionFraiche: Bool = false,
              authRetry: Bool = true) async -> PageResult {
        // 2.87 : une session peut être invalidée par le portail (une autre
        // box, un redémarrage, un jeton trop vieux). On repart alors d'un
        // handshake propre au lieu de servir éternellement un jeton mort.
        if sessionFraiche { Self.invaliderSession(pour: source.id) }
        var result = PageResult()
        let depart = Date()
        guard let (token, endpoint) = await session() else {
            result.failed = true
            return result
        }
        // 2.44 : toutes les listes, films comme séries, sont demandées avec
        // sortby=added (les plus récents d'abord) et l'ordre du portail est
        // conservé tel quel, sans retri local.
        let tri = forceNumber ? "number" : "added"
        result.categoryID = genre
        result.sortby = tri
        var url = "\(endpoint)?type=\(type)&action=get_ordered_list&p=\(page)"
        url += "&genre=\(enc(genre))&category=\(enc(genre))&sortby=\(tri)"
        url += "&movie_id=0&season_id=0&episode_id=0&fav=0&hd=0&not_ended=0"
        if !search.isEmpty { url += "&search=\(enc(search))" }
        url += "&JsHttpRequest=1-xml&token=\(enc(token))"
        guard let raw = try? await Http.data(fresh(url), headers: authHeaders(token, endpoint: endpoint)) else {
            result.failed = true
            return result
        }
        result.bytes = raw.count
        result.ms = Date().timeIntervalSince(depart) * 1000
        let body = String(data: raw, encoding: .utf8) ?? String(decoding: raw, as: UTF8.self)
        // Le portail répond 200 avec `{"js":{"token":"UDONTHAVEACCESS"}}`
        // quand la session n'est plus valide. Sans ce test, la recherche (et
        // les épisodes) restaient vides alors que le direct, déjà en cache,
        // continuait de fonctionner.
        if body.uppercased().contains("DONTHAVE") {
            Self.invaliderSession(pour: source.id)
            if authRetry {
                return await self.page(type: type, genre: genre, page: page,
                                       genreName: genreName, search: search,
                                       forceNumber: forceNumber, allowFallback: allowFallback,
                                       sessionFraiche: true, authRetry: false)
            }
            result.failed = true
            return result
        }
        guard let json = parse(body) else {
            result.failed = true
            return result
        }
        let conteneur = (json["js"] as? [String: Any]) ?? json
        var rows: [[String: Any]] = []
        if let liste = json["js"] as? [[String: Any]] {
            rows = liste
        } else if let data = conteneur["data"] as? [[String: Any]] {
            rows = data
        } else if let data = conteneur["js"] as? [[String: Any]] {
            rows = data
        }
        result.total = conteneur.int("total_items")
        result.perPage = conteneur.int("max_page_items")
        var bruts: [MediaItem] = []
        var films: [MediaItem] = []
        for entry in rows {
            guard var item = shortItem(entry: entry, type: type, genreName: genreName) else { continue }
            for cle in AddedDate.keys where item.addedRaw == nil {
                if let valeur = entry[cle] { item.addedRaw = "\(valeur)" }
            }
            bruts.append(item)
            // Un portail mélange souvent séries et films dans la liste VOD.
            if type == "vod", entry.int("is_series") == 1 { continue }
            films.append(item)
        }
        // Si le filtre is_series a tout écarté, on garde les lignes reçues :
        // mieux vaut afficher les titres que 54 000 vignettes « chargement… ».
        result.items = films.isEmpty ? bruts : films
        if let premier = rows.first {
            for cle in AddedDate.keys where result.dateField.isEmpty {
                if let valeur = premier[cle] {
                    result.dateField = cle
                    result.dateRaw = "\(valeur)"
                }
            }
        }
        // Page 1 vide alors que le portail annonce des titres : on retente avec
        // sortby=number, puis avec genre=* (certains portails ignorent un genre
        // vide). Sans ce secours, l'onglet restait bloqué sur « chargement… ».
        if result.items.isEmpty, page == 1, allowFallback {
            if !forceNumber {
                let nombre = await self.page(type: type, genre: genre, page: page,
                                             genreName: genreName, search: search,
                                             forceNumber: true, allowFallback: false,
                                             authRetry: authRetry)
                if !nombre.items.isEmpty { return nombre }
                // Pour les séries, on ne renvoie plus une page vide : on
                // laisse la chance au secours `genre=*` ci-dessous.
            }
            if genre != "*" {
                let etoile = await self.page(type: type, genre: "*", page: page,
                                             genreName: genreName, search: search,
                                             forceNumber: forceNumber, allowFallback: false,
                                             authRetry: authRetry)
                if !etoile.items.isEmpty { return etoile }
            }
        }
        return result
    }

    /// Fiche courte d'un titre : de quoi l'afficher et lancer la lecture.
    private func shortItem(entry: [String: Any], type: String, genreName: String) -> MediaItem? {
        let name = cleanName(entry.string("name"))
        guard !name.isEmpty else { return nil }
        let movieID = entry.string("id")
        if type == "series" {
            guard !movieID.isEmpty else { return nil }
            var item = MediaItem(id: "stk-ser-\(movieID)", sourceID: source.id, kind: .series,
                                 name: name, category: genreName, logo: artwork(entry), url: "")
            item.year = entry.string("year")
            item.seriesID = Int(movieID) ?? 0
            item.xtreamID = Int(movieID) ?? 0
            return item
        }
        let cmd = entry.string("cmd")
            .replacingOccurrences(of: "ffmpeg ", with: "")
            .trimmingCharacters(in: .whitespaces)
        var item = MediaItem(id: "stk-vod-\(movieID.isEmpty ? name : movieID)", sourceID: source.id,
                             kind: .vod, name: name, category: genreName, logo: artwork(entry), url: "")
        item.resolveCmd = cmd.isEmpty ? "/media/\(movieID).mpg" : cmd
        item.year = entry.string("year")
        item.durationLabel = entry.string("time")
        item.extensionHint = entry.string("container_extension")
        item.xtreamID = Int(movieID) ?? 0
        return item
    }

    // MARK: - Direct en une requête, mesuré et groupé (2.37)

    /// Mesures du chargement du direct, telles qu'affichées à l'écran.
    struct LiveLoad {
        var items: [MediaItem] = []
        /// tv_genre_id -> chaînes. Un seul passage, jamais un filtre global.
        var groups: [String: [MediaItem]] = [:]
        var genreNames: [String: String] = [:]
        /// 2.51 : noms des genres DANS L'ORDRE de la reponse du portail.
        var genreOrder: [String] = []
        var networkMs: Double = 0
        var decodeMs: Double = 0
        var groupMs: Double = 0
        var bytes: Int = 0
        /// Nom du champ date trouvé (« added »…), vide si absent.
        var dateField: String = ""
        /// Valeur brute du premier titre, telle que reçue.
        var dateRaw: String = ""
        /// Tri réellement appliqué : added, ou number si refusé.
        var sortby: String = "added"
        /// category_id réellement demandée, pour vérifier la réponse (A4).
        var categoryID: String = ""
        var gzip = false
        var totalAnnounced = 0
    }

    /// get_all_channels en une seule requête (≈ 545 Ko gzip, ≈ 1 s), puis
    /// décodage sur un thread « utility » et groupement par 	v_genre_id.
    func liveFast() async -> LiveLoad {
        var load = LiveLoad()
        guard let (token, endpoint) = await session() else { return load }
        let headers = authHeaders(token, endpoint: endpoint)
        // Les genres du direct partent EN PARALLÈLE de la liste des chaînes :
        // jamais l'un après l'autre.
        async let genresTask = liveGenres(token: token, endpoint: endpoint)
        let url = "\(endpoint)?type=itv&action=get_all_channels&force_ch_link_check=&JsHttpRequest=1-xml&token=\(enc(token))"
        // 2.55 : 15 s au lieu des 60 s de la session commune. Au-dela, on
        // repart du cache deja affiche au lieu de laisser la barre a 45 %.
        let probe = try? await Http.probe(fresh(url), headers: headers, timeout: 15)
        let (noms, ordreGenres) = await genresTask
        guard let probe else { return load }
        load.bytes = probe.data.count
        load.gzip = probe.gzip
        load.networkMs = probe.ms
        let body = String(data: probe.data, encoding: .utf8) ?? String(decoding: probe.data, as: UTF8.self)
        let t0 = Date()
        let json = await Task.detached(priority: .utility) { StalkerService.object(from: body) }.value
        load.decodeMs = Date().timeIntervalSince(t0) * 1000
        guard let json else { return load }
        let conteneur = (json["js"] as? [String: Any]) ?? json
        let rows = (conteneur["data"] as? [[String: Any]])
            ?? (conteneur["js"] as? [[String: Any]])
            ?? []
        load.totalAnnounced = conteneur.int("total_items")
        guard !rows.isEmpty else { return load }

        let t1 = Date()
        var vus = Set<String>()
        for (index, entry) in rows.enumerated() {
            let cmd = entry.string("cmd")
            guard !cmd.isEmpty else { continue }
            let channelID = entry.string("id").isEmpty ? String(index + 1) : entry.string("id")
            let name = cleanName(entry.string("name"))
            let gid = entry.string("tv_genre_id")
            let genre = noms[gid] ?? "LIVE"
            var item = MediaItem(
                id: "stk-\(channelID)",
                sourceID: source.id,
                kind: .live,
                name: name.isEmpty ? "Chaîne \(channelID)" : name,
                category: genre,
                logo: artwork(entry),
                url: cmd.replacingOccurrences(of: "ffmpeg ", with: "").trimmingCharacters(in: .whitespaces)
            )
            let number = entry.int("number")
            if number > 0 { item.number = number }
            item.resolveCmd = cmd
            guard vus.insert(item.id).inserted else { continue }
            load.items.append(item)
            load.groups[gid, default: []].append(item)
        }
        load.groupMs = Date().timeIntervalSince(t1) * 1000
        load.genreNames = noms
        load.genreOrder = ordreGenres
        return load
    }

    private func liveGenres(token: String, endpoint: String) async -> (noms: [String: String], ordre: [String]) {
        var noms: [String: String] = [:]
        var ordre: [String] = []
        if let js = try? await call("get_genres", token: token, endpoint: endpoint) {
            let list = (js["js"] as? [[String: Any]]) ?? (js as? [[String: Any]]) ?? []
            for entry in list {
                let id = entry.string("id")
                let title = entry.string("title")
                guard !id.isEmpty, !title.isEmpty else { continue }
                let nom = cleanName(title).uppercased()
                noms[id] = nom
                // 2.51 : ordre exact de get_genres, celui de la box.
                if !ordre.contains(nom) { ordre.append(nom) }
            }
        }
        return (noms, ordre)
    }

    /// Les trois requêtes d'accompagnement d'une catégorie VOD/séries,
    /// lancées **en parallèle** de la page 1 : années, lettres (abc) et
    /// genres par alias. Elles ne bloquent jamais l'affichage de la liste.
    func categoryAux(type: String, genre: String, genreName: String) async -> (years: Double, abc: Double, alias: Double, yearsCount: Int, abcCount: Int) {
        guard let (token, endpoint) = await session() else { return (0, 0, 0, 0, 0) }
        let headers = authHeaders(token, endpoint: endpoint)
        async let anneesTask = mesure("\(endpoint)?type=\(type)&action=get_years&category=\(enc(genre))&JsHttpRequest=1-xml&token=\(enc(token))", headers: headers)
        async let abcTask = mesure("\(endpoint)?type=\(type)&action=get_abc&JsHttpRequest=1-xml&token=\(enc(token))", headers: headers)
        async let aliasTask = mesure("\(endpoint)?type=\(type)&action=get_genres_by_category_alias&cat_alias=\(enc(genreName))&JsHttpRequest=1-xml&token=\(enc(token))", headers: headers)
        let annees = await anneesTask
        let abc = await abcTask
        let alias = await aliasTask
        return (annees.ms, abc.ms, alias.ms, annees.count, abc.count)
    }

    private func mesure(_ url: String, headers: [String: String]) async -> (ms: Double, count: Int) {
        let depart = Date()
        guard let body = try? await Http.text(fresh(url), headers: headers) else {
            return (Date().timeIntervalSince(depart) * 1000, 0)
        }
        let ms = Date().timeIntervalSince(depart) * 1000
        guard let json = StalkerService.object(from: body) else { return (ms, 0) }
        let conteneur = (json["js"] as? [String: Any]) ?? json
        let liste = (conteneur["js"] as? [[String: Any]])
            ?? (conteneur["data"] as? [[String: Any]])
            ?? (json["js"] as? [[String: Any]])
            ?? []
        return (ms, liste.count)
    }
}
