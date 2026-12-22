import Foundation

/// Résultat d'un import de playlist.
struct ImportOutcome {
    /// Source prête à être enregistrée (Xtream Codes ou playlist M3U).
    var source: SourceConfig
    /// Vrai quand un lien M3U a été converti automatiquement en Xtream Codes.
    var convertedToXtream: Bool
    /// Message court affichable (détection, serveur, nombre de chaînes…).
    var note: String
}

/// Import instantané : l'utilisateur colle **un seul lien**.
/// 1. Lien `get.php` / `player_api.php` avec identifiants  -> Xtream Codes direct.
/// 2. Playlist M3U dont les flux contiennent `/live/<user>/<pass>/` -> convertie en Xtream.
/// 3. Sinon -> playlist M3U classique.
enum SourceImporter {

    /// Nombre d'octets lus pour l'analyse d'une playlist (au lieu du fichier entier).
    private static let sniffBytes = 96 * 1024

    // MARK: Entrée

    static func build(from raw: String) async -> ImportOutcome {
        let link = normalize(raw)

        // 1. Lien Xtream complet (get.php ou player_api.php).
        if let xtream = xtreamLink(from: link) {
            let verified = await verify(xtream)
            if verified {
                return ImportOutcome(source: xtream,
                                     convertedToXtream: true,
                                     note: "Xtream Codes · \(xtream.server)")
            }
            // Le serveur ne répond pas à l'API : le lien reste lisible en M3U.
            var fallback = xtream
            fallback.kind = .m3u
            fallback.m3uURL = link
            return ImportOutcome(source: fallback,
                                 convertedToXtream: false,
                                 note: "Serveur Xtream injoignable · import en playlist M3U")
        }

        // 2. On lit seulement le début de la playlist pour y chercher des identifiants.
        // 2.87 : on ne convertit plus automatiquement M3U en Xtream — on garde
        // la playlist telle quelle pour que l'utilisateur contrôle les identifiants.
        if let head = try? await prefix(link, limit: sniffBytes),
           let xtream = xtreamFromPlaylist(head, fallbackName: hostName(link)) {
            // ancien comportement : if await verify(xtream) {
            //     return ImportOutcome(source: xtream,
            //                          convertedToXtream: true,
            //                          note: "Playlist convertie en Xtream · \(xtream.server)")
            // }
        }

        // 3. Playlist M3U classique.
        var source = SourceConfig()
        source.kind = .m3u
        source.m3uURL = link
        source.name = hostName(link)
        return ImportOutcome(source: source,
                             convertedToXtream: false,
                             note: "Playlist M3U · \(source.name)")
    }

    // MARK: Normalisation

    static func normalize(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: "\"'«»<>"))
        text = text.replacingOccurrences(of: "\n", with: "")
        text = text.replacingOccurrences(of: "\r", with: "")
        text = text.replacingOccurrences(of: " ", with: "")
        while text.hasSuffix("/") { text.removeLast() }
        if !text.lowercased().hasPrefix("http"), text.contains(".") {
            text = "http://" + text
        }
        return text
    }

    private static func hostName(_ link: String) -> String {
        guard let host = URL(string: link)?.host else { return "Ma playlist" }
        var name = host
        if name.lowercased().hasPrefix("www.") { name.removeFirst(4) }
        return name
    }

    // MARK: Détection Xtream

    /// `http://host:8080/get.php?username=x&password=y&type=m3u_plus`
    /// `http://host:8080/player_api.php?username=x&password=y`
    static func xtreamLink(from link: String) -> SourceConfig? {
        guard let components = URLComponents(string: link),
              let host = components.host, !host.isEmpty else { return nil }
        let items = components.queryItems ?? []
        func value(_ keys: [String]) -> String? {
            for key in keys {
                if let found = items.first(where: { $0.name.lowercased() == key })?.value,
                   !found.isEmpty { return found }
            }
            return nil
        }
        guard let user = value(["username", "user"]),
              let pass = value(["password", "pass"]) else { return nil }

        let scheme = (components.scheme ?? "http").lowercased()
        var server = "\(scheme)://\(host)"
        if let port = components.port { server += ":\(port)" }

        var source = SourceConfig()
        source.kind = .xtream
        source.server = server
        source.username = user
        source.password = pass
        source.name = host
        return source
    }

    /// Cherche `host:port/live/user/pass/…` dans les premières lignes d'une playlist.
    static func xtreamFromPlaylist(_ text: String, fallbackName: String) -> SourceConfig? {
        guard let regex = try? NSRegularExpression(
            pattern: "(https?://[^/\\s\"']+(?::\\d+)?)/(?:live|movie|series)/([^/\\s\"']+)/([^/\\s\"']+)/",
            options: [.caseInsensitive]) else { return nil }

        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range),
              match.numberOfRanges == 4,
              let serverRange = Range(match.range(at: 1), in: text),
              let userRange = Range(match.range(at: 2), in: text),
              let passRange = Range(match.range(at: 3), in: text) else { return nil }

        let server = String(text[serverRange])
        let user = String(text[userRange])
        let pass = String(text[passRange])
        guard pass.count >= 2, user.count >= 2 else { return nil }

        var source = SourceConfig()
        source.kind = .xtream
        source.server = server
        source.username = user
        source.password = pass
        source.name = URL(string: server)?.host ?? fallbackName
        return source
    }

    // MARK: Vérification

    static func verify(_ source: SourceConfig) async -> Bool {
        await XtreamService(source: source).probe()
    }

    // MARK: Lecture partielle (rapide)

    /// Lit uniquement le début du flux : indispensable pour ne pas télécharger
    /// une playlist de 40 Mo quand deux lignes suffisent à détecter Xtream.
    static func prefix(_ link: String, limit: Int) async throws -> String {
        guard let url = URL(string: link) else { throw LoadError("Adresse invalide") }
        var request = URLRequest(url: url)
        request.setValue("bytes=0-\(limit)", forHTTPHeaderField: "Range")
        request.timeoutInterval = 12

        let (bytes, _) = try await Http.session.bytes(for: request)
        var data = Data()
        data.reserveCapacity(limit)
        for try await byte in bytes {
            data.append(byte)
            if data.count >= limit { break }
        }
        if let utf8 = String(data: data, encoding: .utf8) { return utf8 }
        if let latin = String(data: data, encoding: .isoLatin1) { return latin }
        throw LoadError("Réponse illisible")
    }
}
