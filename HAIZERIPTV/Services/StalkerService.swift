import Foundation

/// Portail Stalker / Ministra (MAG).
struct StalkerService {

    let source: SourceConfig

    private static var tokenCache: [UUID: String] = [:]

    private var portalURL: String {
        var url = source.portalURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while url.hasSuffix("/") { url.removeLast() }
        if !url.lowercased().hasPrefix("http") { url = "http://" + url }
        if url.hasSuffix("portal.php") || url.hasSuffix("load.php") { return url }
        if url.hasSuffix("/c") { return String(url.dropLast(2)) + "/portal.php" }
        if url.contains("/stalker_portal") {
            if let range = url.range(of: "/c") { return String(url[..<range.lowerBound]) + "/server/load.php" }
        }
        return url + "/portal.php"
    }

    private var headers: [String: String] {
        let mac = source.mac.trimmingCharacters(in: .whitespaces).uppercased()
        return [
            "User-Agent": "Mozilla/5.0 (QtEmbedded; U; Linux; C) AppleWebKit/533.3 (KHTML, like Gecko) MAG200 stbapp ver: 2 rev: 250 Safari/533.3",
            "X-User-Agent": "Model: MAG250; Link: WiFi",
            "Cookie": "mac=\(mac); stb_lang=fr; timezone=Europe/Paris"
        ]
    }

    // MARK: Chargement

    func load() async throws -> [MediaItem] {
        let token = try await handshake()
        return try await channels(token: token)
    }

    func handshake() async throws -> String {
        let mac = source.mac.trimmingCharacters(in: .whitespaces).uppercased()
        guard !mac.isEmpty else { throw LoadError("Adresse MAC Stalker requise (ex: 00:1A:79:XX:XX:XX)") }

        var url = "\(portalURL)?type=stb&action=handshake"
        if let cached = Self.tokenCache[source.id], !cached.isEmpty {
            url += "&token=\(enc(cached))"
        }
        url += "&JsHttpRequest=1-xml"

        let body = try await Http.text(url, headers: headers)
        guard let json = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any],
              let js = json["js"] as? [String: Any] else {
            throw LoadError("Handshake Stalker invalide. Vérifie le portail et l'adresse MAC.")
        }
        let token = (js["token"] as? String) ?? Self.tokenCache[source.id] ?? ""
        guard !token.isEmpty else { throw LoadError("Jeton Stalker non reçu (portail ou MAC refusé).") }
        Self.tokenCache[source.id] = token

        _ = try? await profile(token: token)
        return token
    }

    private func profile(token: String) async throws -> String {
        try await Http.text("\(portalURL)?type=stb&action=get_profile&hd=1&JsHttpRequest=1-xml", headers: authHeaders(token))
    }

    private func channels(token: String) async throws -> [MediaItem] {
        var genres: [String: String] = [:]
        if let body = try? await Http.text("\(portalURL)?type=itv&action=get_genres&JsHttpRequest=1-xml", headers: authHeaders(token)),
           let json = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any],
           let list = json["js"] as? [[String: Any]] {
            for entry in list {
                let id = entry.string("id")
                let title = entry.string("title")
                if !id.isEmpty, !title.isEmpty { genres[id] = cleanName(title).uppercased() }
            }
        }

        let body = try await Http.text("\(portalURL)?type=itv&action=get_all_channels&JsHttpRequest=1-xml", headers: authHeaders(token))
        guard let json = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any],
              let js = json["js"] as? [String: Any],
              let data = js["data"] as? [[String: Any]] else {
            throw LoadError("Liste des chaînes Stalker invalide.")
        }

        var items: [MediaItem] = []
        for (index, entry) in data.enumerated() {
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
            item.number = entry.int("number")
            item.resolveCmd = cmd
            items.append(item)
        }
        if items.isEmpty { throw LoadError("Aucune chaîne Stalker reçue.") }
        return items
    }

    func resolve(cmd: String) async throws -> String {
        let token: String
        if let cached = Self.tokenCache[source.id], !cached.isEmpty {
            token = cached
        } else {
            token = try await handshake()
        }
        let url = "\(portalURL)?type=itv&action=create_link&cmd=\(enc(cmd))&JsHttpRequest=1-xml"
        let body = try await Http.text(url, headers: authHeaders(token))
        guard let json = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any],
              let js = json["js"] as? [String: Any] else {
            throw LoadError("Impossible de résoudre le lien Stalker (create_link).")
        }
        let resolved = js.string("cmd").replacingOccurrences(of: "ffmpeg ", with: "").trimmingCharacters(in: .whitespaces)
        guard !resolved.isEmpty else { throw LoadError("URL de lecture vide renvoyée par le portail.") }
        return resolved
    }

    private func authHeaders(_ token: String) -> [String: String] {
        var result = headers
        result["Authorization"] = "Bearer \(token)"
        return result
    }
}
