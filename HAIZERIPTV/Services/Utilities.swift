import Foundation

// MARK: - Couche HTTP commune

enum Http {

    static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 180
        config.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (AppleTV; tvOS) HAIZER/2.0",
            "Accept": "*/*"
        ]
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        // Connexions keep-alive réutilisées pour toutes les requêtes : c'est ce
        // qui évite un nouveau handshake TLS/TCP à chaque page.
        config.httpMaximumConnectionsPerHost = 8
        config.httpShouldUsePipelining = false
        return URLSession(configuration: config)
    }()

    /// Réponse mesurée : taille reçue, durée, et présence de la compression.
    ///
    /// URLSession négocie et décompresse le gzip tout seul : on ne fixe donc
    /// pas `Accept-Encoding` à la main (le faire désactiverait la
    /// décompression automatique). On lit seulement l'en-tête pour l'afficher.
    struct Probe {
        var data: Data
        var ms: Double
        var gzip: Bool
        var status: Int
    }

    /// 2.55 : delai reglable. La session commune autorise 60 s par requete,
    /// ce qui laissait la barre de chargement bloquee plusieurs minutes sur
    /// un portail muet. Les appels critiques passent maintenant un delai court.
    static func probe(_ urlString: String, headers: [String: String] = [:],
                      timeout: TimeInterval = 60) async throws -> Probe {
        guard let url = URL(string: urlString) else { throw LoadError("Adresse invalide : \(urlString)") }
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
        let depart = Date()
        let (data, response) = try await session.data(for: request)
        let ms = Date().timeIntervalSince(depart) * 1000
        let http = response as? HTTPURLResponse
        if let http, http.statusCode >= 400 { throw LoadError("Le serveur a répondu \(http.statusCode)") }
        let encoding = (http?.value(forHTTPHeaderField: "Content-Encoding") ?? "").lowercased()
        return Probe(data: data, ms: ms, gzip: encoding.contains("gzip"), status: http?.statusCode ?? 0)
    }

    /// 2.56 : delai reglable. La session commune autorise 60 s, ce qui laissait
    /// le handshake du portail geler la barre de chargement a 45 % pendant
    /// plusieurs minutes sur un serveur lent.
    static func data(_ urlString: String, headers: [String: String] = [:],
                     timeout: TimeInterval = 60) async throws -> Data {
        guard let url = URL(string: urlString) else { throw LoadError("Adresse invalide : \(urlString)") }
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
            throw LoadError("Le serveur a répondu \(http.statusCode)")
        }
        return data
    }

    static func text(_ urlString: String, headers: [String: String] = [:],
                     timeout: TimeInterval = 60) async throws -> String {
        let raw = try await data(urlString, headers: headers, timeout: timeout)
        if let utf8 = String(data: raw, encoding: .utf8) { return utf8 }
        if let latin = String(data: raw, encoding: .isoLatin1) { return latin }
        throw LoadError("Réponse illisible")
    }

    static func json(_ urlString: String, headers: [String: String] = [:]) async throws -> Any {
        let raw = try await data(urlString, headers: headers)
        return try JSONSerialization.jsonObject(with: raw, options: [.fragmentsAllowed])
    }
}

// MARK: - Aides

func enc(_ value: String) -> String {
    value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? value
}

func trimServer(_ value: String) -> String {
    var text = value.trimmingCharacters(in: .whitespacesAndNewlines)
    while text.hasSuffix("/") { text.removeLast() }
    if !text.lowercased().hasPrefix("http") { text = "http://" + text }
    return text
}

/// Détecte une chaîne ou une catégorie radio.
func looksLikeRadio(name: String, category: String) -> Bool {
    let haystack = (name + " " + category).lowercased()
    let hints = ["radio", "fm ", " fm", "webradio", "web radio", "stations"]
    return hints.contains { haystack.contains($0) }
}

/// Nettoie un nom de chaîne pour l'affichage.
func cleanName(_ raw: String) -> String {
    raw.replacingOccurrences(of: "_", with: " ")
        .replacingOccurrences(of: "  ", with: " ")
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

func stableHash(_ text: String) -> String {
    var hash: UInt64 = 0xcbf29ce484222325
    for byte in text.utf8 {
        hash ^= UInt64(byte)
        hash = hash &* 0x100000001b3
    }
    return String(hash, radix: 16)
}

func durationLabel(seconds: Double) -> String {
    guard seconds > 0, seconds.isFinite else { return "" }
    let total = Int(seconds)
    let h = total / 3600
    let m = (total % 3600) / 60
    if h > 0 { return "\(h) h \(String(format: "%02d", m))" }
    return "\(m) min"
}

// MARK: - JSON tolérant

extension Dictionary where Key == String, Value == Any {
    func string(_ key: String) -> String {
        if let v = self[key] as? String { return v }
        if let v = self[key] as? Int { return String(v) }
        if let v = self[key] as? Double { return String(Int(v)) }
        if let v = self[key] as? NSNumber { return v.stringValue }
        return ""
    }

    func int(_ key: String) -> Int {
        if let v = self[key] as? Int { return v }
        if let v = self[key] as? Double { return Int(v) }
        if let v = self[key] as? String { return Int(v) ?? 0 }
        if let v = self[key] as? NSNumber { return v.intValue }
        return 0
    }

    func dict(_ key: String) -> [String: Any]? {
        self[key] as? [String: Any]
    }
}

func dictList(_ value: Any?) -> [[String: Any]] {
    if let list = value as? [[String: Any]] { return list }
    if let single = value as? [String: Any] { return [single] }
    return []
}
