import Foundation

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

    private static var tokenCache: [UUID: String] = [:]
    private static var endpointCache: [UUID: String] = [:]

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
        var list = ["\(base)/portal.php", "\(base)/server/load.php"]
        if base.lowercased().contains("/stalker_portal") {
            list.append("\(base)/portal.php")
        } else {
            list.append("\(base)/stalker_portal/server/load.php")
        }
        list.append("\(base)/c/portal.php")
        // Évite les doublons en gardant l'ordre.
        var unique: [String] = []
        for item in list where !unique.contains(item) { unique.append(item) }
        if let cached = Self.endpointCache[source.id], unique.contains(cached) {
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
            "X-User-Agent": "Model: MAG250; Link: WiFi",
            "Referer": "\(base)/c/",
            "Accept": "*/*",
            "Cookie": "mac=\(macAddress); stb_lang=fr; timezone=Europe/Paris"
        ]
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
        var url = "\(target)?type=stb&action=handshake&JsHttpRequest=1-xml"
        if let cached = Self.tokenCache[source.id], !cached.isEmpty {
            url += "&token=\(enc(cached))"
        }
        let body = try await Http.text(url, headers: baseHeaders)
        guard let json = parse(body), let js = json["js"] as? [String: Any] else {
            // Certains portails renvoient le jeton à la racine.
            if let json = parse(body), let root = json["token"] as? String, !root.isEmpty {
                Self.tokenCache[source.id] = root
                return root
            }
            throw LoadError("réponse de handshake illisible (portail ou MAC refusé)")
        }
        let token = (js["token"] as? String) ?? Self.tokenCache[source.id] ?? ""
        guard !token.isEmpty else {
            throw LoadError("jeton refusé par le portail (MAC non autorisée ?)")
        }
        Self.tokenCache[source.id] = token
        Self.endpointCache[source.id] = target
        // Le profil active la session : sans lui, la liste peut rester vide.
        _ = try? await Http.text(
            "\(target)?type=stb&action=get_profile&hd=1&ver=ImageDescription%3A%200.2.18-r23-250&num_banks=2&sn=0123456789ABCDEF&stb_type=MAG250&client_type=STB&image_version=218&video_out=hdmi&device_id=&device_id2=&signature=&auth_second_step=1&hw_version=1.7-BD-00&not_valid_before=2014-11-11%2000%3A00%3A00&not_valid_after=2029-12-31%2000%3A00%3A00&JsHttpRequest=1-xml",
            headers: authHeaders(token, endpoint: target))
        return token
    }

    private func authHeaders(_ token: String, endpoint: String) -> [String: String] {
        var result = baseHeaders
        result["Authorization"] = "Bearer \(token)"
        result["Cookie"] = "mac=\(macAddress); stb_lang=fr; timezone=Europe/Paris; token=\(token)"
        return result
    }

    private func call(_ action: String, token: String, endpoint: String) async throws -> [String: Any] {
        let url = "\(endpoint)?type=itv&action=\(action)&JsHttpRequest=1-xml&token=\(enc(token))"
        let body = try await Http.text(url, headers: authHeaders(token, endpoint: endpoint))
        guard let json = parse(body) else {
            throw LoadError("réponse illisible pour \(action)")
        }
        return (json["js"] as? [String: Any]) ?? json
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
            rows = await pagedChannels(token: token, endpoint: endpoint)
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
                logo: entry.string("logo"),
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
    private func pagedChannels(token: String, endpoint: String) async -> [[String: Any]] {
        var rows: [[String: Any]] = []
        var seen = Set<String>()
        for page in 1...40 {
            let url = "\(endpoint)?type=itv&action=get_ordered_list&genre=*&p=\(page)&JsHttpRequest=1-xml&token=\(enc(token))"
            guard let body = try? await Http.text(url, headers: authHeaders(token, endpoint: endpoint)),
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

    func resolve(cmd: String) async throws -> String {
        let endpoint = Self.endpointCache[source.id] ?? endpoints[0]
        let token: String
        if let cached = Self.tokenCache[source.id], !cached.isEmpty {
            token = cached
        } else {
            token = try await handshake(endpoint: endpoint)
        }
        let url = "\(endpoint)?type=itv&action=create_link&cmd=\(enc(cmd))&JsHttpRequest=1-xml&token=\(enc(token))"
        let body = try await Http.text(url, headers: authHeaders(token, endpoint: endpoint))
        guard let json = parse(body), let js = json["js"] as? [String: Any] else {
            throw LoadError("Impossible de résoudre le lien Stalker (create_link).")
        }
        let resolved = js.string("cmd").replacingOccurrences(of: "ffmpeg ", with: "")
            .trimmingCharacters(in: .whitespaces)
        guard !resolved.isEmpty else { throw LoadError("URL de lecture vide renvoyée par le portail.") }
        return resolved
    }

    // MARK: Outils

    /// Certains portails encadrent leur JSON de parenthèses (JSONP).
    private func parse(_ body: String) -> [String: Any]? {
        var text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("(") { text.removeFirst() }
        if text.hasSuffix(")") { text.removeLast() }
        guard let data = text.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])) as? [String: Any]
    }
}
