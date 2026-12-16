import Foundation

enum XtreamService {

    static func load(source: SourceConfig, useHLS: Bool) async throws -> [Channel] {
        let base = source.server.normalizedServer
        guard !base.isEmpty else { throw LoadError("Adresse du serveur vide.") }
        let user = source.username.trimmed
        let pass = source.password

        var comps = URLComponents(string: base + "/player_api.php")
        comps?.queryItems = [
            URLQueryItem(name: "username", value: user),
            URLQueryItem(name: "password", value: pass),
            URLQueryItem(name: "action", value: "get_live_streams")
        ]
        guard let url = comps?.url else { throw LoadError("Adresse serveur invalide : \(source.server)") }

        let (data, response) = try await URLSession.shared.data(from: url)
        try check(response)

        guard let array = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else {
            // Xtream renvoie un dictionnaire en cas d'identifiants refusés.
            if let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
               let userInfo = dict["user_info"] as? [String: Any],
               let auth = userInfo["auth"] as? Int, auth == 0 {
                throw LoadError("Identifiants refusés par le serveur. Vérifie l'utilisateur et le mot de passe.")
            }
            throw LoadError("Réponse inattendue du serveur Xtream. Vérifie l'adresse, puis les identifiants.")
        }

        if array.isEmpty {
            throw LoadError("Aucune chaîne live renvoyée. Abonnement expiré, ou identifiants sans droit sur le live.")
        }

        let categories = await fetchCategories(base: base, user: user, pass: pass)

        var result: [Channel] = []
        result.reserveCapacity(array.count)

        for item in array {
            guard let rawID = item["stream_id"].map({ "\($0)" }), !rawID.isEmpty else { continue }
            let name = (item["name"] as? String)?.trimmed ?? "Chaîne \(rawID)"
            let logo = (item["stream_icon"] as? String) ?? ""
            let catID = item["category_id"].map { "\($0)" } ?? ""
            let group = categories[catID] ?? "Toutes"
            let ext = useHLS ? "m3u8" : "ts"
            let stream = "\(base)/live/\(user)/\(pass)/\(rawID).\(ext)"
            result.append(Channel(
                id: "xt-\(rawID)",
                name: name,
                group: group,
                logo: logo,
                url: stream
            ))
        }

        if result.isEmpty { throw LoadError("Aucune chaîne exploitable dans la réponse du serveur.") }
        return result
    }

    private static func fetchCategories(base: String, user: String, pass: String) async -> [String: String] {
        var comps = URLComponents(string: base + "/player_api.php")
        comps?.queryItems = [
            URLQueryItem(name: "username", value: user),
            URLQueryItem(name: "password", value: pass),
            URLQueryItem(name: "action", value: "get_live_categories")
        ]
        guard let url = comps?.url else { return [:] }
        guard let (data, _) = try? await URLSession.shared.data(from: url) else { return [:] }
        guard let array = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return [:] }

        var map: [String: String] = [:]
        for item in array {
            guard let id = item["category_id"].map({ "\($0)" }) else { continue }
            if let name = item["category_name"] as? String, !name.trimmed.isEmpty {
                map[id] = name.trimmed
            }
        }
        return map
    }

    private static func check(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { return }
        if http.statusCode == 401 || http.statusCode == 403 {
            throw LoadError("Accès refusé (HTTP \(http.statusCode)). Vérifie les identifiants.")
        }
        if http.statusCode >= 400 {
            throw LoadError("Le serveur répond HTTP \(http.statusCode). Vérifie l'adresse du serveur.")
        }
    }
}
