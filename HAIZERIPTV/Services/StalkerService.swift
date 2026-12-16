import Foundation

/// Client Stalker Portal (MAG / Ministra). Mode « best effort » :
/// gère le handshake, le token, les genres et la création de lien.
enum StalkerService {

    static let userAgent = "Mozilla/5.0 (QtEmbedded; U; Linux; C) AppleWebKit/533.3 (KHTML, like Gecko) MAG200 stbapp ver: 2.6.0 Safari/533.3"
    static let defaultMAC = "00:1A:79:00:00:00"

    // MARK: Normalisation

    static func normalizePortal(_ raw: String) -> String {
        var s = raw.normalizedServer
        guard !s.isEmpty else { return s }
        var keepGoing = true
        while keepGoing {
            keepGoing = false
            let lower = s.lowercased()
            for suffix in ["/c", "/stalker_portal/c", "/stalker_portal"] where lower.hasSuffix(suffix) {
                s = String(s.dropLast(suffix.count))
                while s.hasSuffix("/") { s.removeLast() }
                keepGoing = true
                break
            }
        }
        return s
    }

    static func normalizeMAC(_ raw: String) -> String {
        let hex = raw.uppercased().filter { "0123456789ABCDEF".contains($0) }
        guard hex.count == 12 else { return raw.uppercased().trimmed }
        var parts: [String] = []
        var index = hex.startIndex
        for _ in 0..<6 {
            let next = hex.index(index, offsetBy: 2)
            parts.append(String(hex[index..<next]))
            index = next
        }
        return parts.joined(separator: ":")
    }

    // MARK: Session

    struct Session {
        let portal: String
        let mac: String
        var token: String = ""

        func raw(_ query: String) async throws -> Any {
            guard let url = URL(string: portal + "/portal.php?" + query) else {
                throw LoadError("Adresse de portail invalide : \(portal)")
            }
            var request = URLRequest(url: url)
            request.timeoutInterval = 25
            request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            request.setValue("Model: MAG254; Link: WiFi", forHTTPHeaderField: "X-User-Agent")
            request.setValue("mac=\(mac); stb_lang=fr; timezone=Europe%2FParis", forHTTPHeaderField: "Cookie")
            if !token.isEmpty {
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            }

            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
                throw LoadError("Le portail répond HTTP \(http.statusCode).")
            }
            guard let text = String(data: data, encoding: .utf8), !text.isEmpty else {
                throw LoadError("Réponse vide du portail.")
            }
            let trimmed = text.trimmed
            guard let jsonData = trimmed.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: jsonData) else {
                throw LoadError("Réponse non JSON : portail Stalker incompatible ou URL erronée (ajoute /c si besoin).")
            }
            return json
        }
    }

    // MARK: API

    static func load(source: SourceConfig) async throws -> [Channel] {
        let portal = normalizePortal(source.portalURL)
        guard !portal.isEmpty else { throw LoadError("Adresse du portail vide.") }
        let mac = normalizeMAC(source.mac.trimmed.isEmpty ? defaultMAC : source.mac)

        var session = Session(portal: portal, mac: mac)
        session.token = try await handshake(session: session, mac: mac)

        // 1. Genres (facultatif : certains portails ne les exposent pas).
        var genres: [String: String] = [:]
        if let json = try? await session.raw("type=itv&action=get_genres&JsHttpRequest=1-xml"),
           let array = json as? [[String: Any]] {
            for item in array {
                guard let id = item["id"].map({ "\($0)" }) else { continue }
                if let title = item["title"] as? String, !title.trimmed.isEmpty {
                    genres[id] = title.trimmed
                }
            }
        }

        // 2. Chaînes live.
        let response = try await session.raw("type=itv&action=get_all_channels&JsHttpRequest=1-xml")
        guard let root = response as? [String: Any],
              let payload = root["js"] as? [String: Any],
              let items = payload["data"] as? [[String: Any]] else {
            throw LoadError("Le portail n'a pas renvoyé de liste de chaînes.")
        }

        var channels: [Channel] = []
        channels.reserveCapacity(items.count)

        for item in items {
            let cmd = (item["cmd"] as? String)?.trimmed ?? ""
            guard !cmd.isEmpty else { continue }
            let name = (item["name"] as? String)?.trimmed ?? "Chaîne"
            let logo = (item["logo"] as? String) ?? (item["tv_icon"] as? String) ?? ""
            let genreID = item["tv_genre_id"].map { "\($0)" } ?? ""
            let group = genres[genreID] ?? "Toutes"
            channels.append(Channel(
                id: "stk-\(stableHash(cmd))",
                name: name,
                group: group,
                logo: logo,
                url: "",
                resolveCmd: cmd
            ))
        }

        if channels.isEmpty { throw LoadError("Portail joignable, mais aucune chaîne live disponible.") }
        return channels
    }

    /// Transforme une commande Stalker (`ffmpeg http://…`) en URL jouable.
    static func resolve(source: SourceConfig, cmd: String) async throws -> String {
        let portal = normalizePortal(source.portalURL)
        let mac = normalizeMAC(source.mac.trimmed.isEmpty ? defaultMAC : source.mac)
        var session = Session(portal: portal, mac: mac)
        session.token = try await handshake(session: session, mac: mac)

        var comps = URLComponents()
        comps.queryItems = [
            URLQueryItem(name: "type", value: "itv"),
            URLQueryItem(name: "action", value: "create_link"),
            URLQueryItem(name: "cmd", value: cmd),
            URLQueryItem(name: "series", value: "0"),
            URLQueryItem(name: "forced_storage", value: ""),
            URLQueryItem(name: "disable_ad", value: "0"),
            URLQueryItem(name: "download", value: "0"),
            URLQueryItem(name: "force_ch_link_check", value: "0"),
            URLQueryItem(name: "JsHttpRequest", value: "1-xml")
        ]
        guard let query = comps.percentEncodedQuery else {
            throw LoadError("Impossible de préparer la requête du flux.")
        }

        let response = try await session.raw(query)
        guard let root = response as? [String: Any],
              let payload = root["js"] as? [String: Any],
              var link = (payload["cmd"] as? String)?.trimmed,
              !link.isEmpty else {
            throw LoadError("Le portail n'a pas fourni de flux pour cette chaîne (abonnement ou MAC non autorisé).")
        }

        for prefix in ["ffmpeg ", "ffrt ", "auto ", "ffmpeg\t"] where link.hasPrefix(prefix) {
            link = String(link.dropFirst(prefix.count)).trimmed
            break
        }
        guard link.lowercased().hasPrefix("http") else {
            throw LoadError("Lien de flux inattendu renvoyé par le portail.")
        }
        return link
    }

    private static func handshake(session: Session, mac: String) async throws -> String {
        let response = try await session.raw("type=stb&action=handshake&token=&JsHttpRequest=1-xml")
        guard let root = response as? [String: Any],
              let payload = root["js"] as? [String: Any],
              let token = payload["token"] as? String,
              !token.isEmpty else {
            throw LoadError("Handshake refusé par le portail. Adresse MAC non autorisée ? (format 00:1A:79:XX:XX:XX)")
        }
        return token
    }
}
