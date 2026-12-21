import Foundation

/// Nettoie et valide l'adresse d'un flux avant de la confier à un lecteur.
///
/// Un portail Stalker ne renvoie presque jamais une URL propre : la valeur
/// arrive sous forme de commande (`ffmpeg http://…`), parfois avec un `-i` et
/// des options, entre guillemets, avec des entités HTML (`&amp;`) ou des
/// barres obliques échappées (`\/`). AVPlayer, lui, n'accepte qu'une URL
/// complète et supportée : tout le reste échoue en
/// `NSURLErrorUnsupportedURL` (-1002), un code qui ne dit rien de la vraie
/// cause et fait croire à une panne du fournisseur.
///
/// Ce passage unique règle les trois cas qui cassaient le direct :
/// 1. la commande ffmpeg n'était pas retirée (seul le préfixe exact
///    « ffmpeg » + une espace l'était) ;
/// 2. une adresse `udp://`, `rtsp://` ou `rtmp://` partait quand même vers
///    AVPlayer, qui la refuse en -1002 — alors que libVLC la lit ;
/// 3. une adresse contenant une espace ou une entité HTML n'était pas
///    encodée, donc rejetée.
enum StreamAddress {

    /// Schémas qu'AVPlayer sait ouvrir.
    static let httpSchemes: Set<String> = ["http", "https"]

    /// Schémas que libVLC ouvre et qu'AVPlayer refuse (-1002).
    static let vlcSchemes: Set<String> = ["udp", "rtp", "rtsp", "rtmps", "rtmp", "mms", "mmsh", "file"]

    /// Adresse exploitable, ou `nil` si la valeur n'en contient aucune.
    static func normalize(_ raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        text = decodeEntities(text)
        text = stripQuotes(text)
        // « ffmpeg http://… », « ffmpeg -i http://… -vcodec copy » : on garde
        // le premier argument qui porte un schéma.
        if let token = firstURLToken(in: text) { text = token }
        text = stripQuotes(text)
        guard !text.isEmpty else { return nil }

        // Une espace dans le chemin n'est pas encodée par le portail.
        if text.contains(" ") { text = text.replacingOccurrences(of: " ", with: "%20") }

        guard let scheme = scheme(of: text), scheme.count > 1 else { return nil }
        guard httpSchemes.contains(scheme) || vlcSchemes.contains(scheme) else { return nil }
        // Une URL http(s) doit avoir un hôte : « http:///x » n'est pas lisible.
        if httpSchemes.contains(scheme), (URLComponents(string: text)?.host ?? "").isEmpty {
            return nil
        }
        return text
    }

    /// Schéma en minuscules, ou `nil` si la chaîne n'en porte pas.
    static func scheme(of address: String) -> String? {
        guard let separator = address.range(of: "://") else { return nil }
        let candidate = String(address[address.startIndex..<separator.lowerBound]).lowercased()
        guard !candidate.isEmpty,
              candidate.first?.isLetter == true,
              candidate.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "+" || $0 == "." || $0 == "-" })
        else { return nil }
        return candidate
    }

    static func isHTTP(_ address: String) -> Bool {
        guard let scheme = scheme(of: address) else { return false }
        return httpSchemes.contains(scheme)
    }

    /// Vrai pour les adresses qu'il faut confier à libVLC, pas à AVPlayer.
    static func requiresVLC(_ address: String) -> Bool {
        guard let scheme = scheme(of: address) else { return false }
        return vlcSchemes.contains(scheme)
    }

    /// Adresse lisible pour le journal : hôte et fin de chemin, sans identifiants.
    static func masked(_ address: String) -> String {
        let host = URLComponents(string: address)?.host ?? "?"
        let parts = (URL(string: address)?.pathComponents ?? []).filter { $0 != "/" }
        let tail = parts.suffix(2).joined(separator: "/")
        let prefix = scheme(of: address) ?? "?"
        return tail.isEmpty ? "\(prefix)://\(host)" : "\(prefix)://\(host)/…/\(tail)"
    }

    // MARK: Outils

    private static func stripQuotes(_ text: String) -> String {
        var result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let marks = CharacterSet(charactersIn: "\"'`«»“” ")
        while let first = result.unicodeScalars.first, marks.contains(first) { result.removeFirst() }
        while let last = result.unicodeScalars.last, marks.contains(last) { result.removeLast() }
        return result
    }

    private static func decodeEntities(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&#38;", with: "&")
            .replacingOccurrences(of: "&#x26;", with: "&")
            .replacingOccurrences(of: "\\/", with: "/")
            .replacingOccurrences(of: "&quot;", with: "")
    }

    /// Premier fragment qui ressemble à « schéma://… », coupé à la première espace.
    private static func firstURLToken(in text: String) -> String? {
        guard let range = text.range(of: "[A-Za-z][A-Za-z0-9+.-]*://", options: .regularExpression) else {
            return nil
        }
        var token = String(text[range.lowerBound...])
        if let cut = token.firstIndex(where: { $0 == " " || $0 == "\n" || $0 == "\t" || $0 == "\"" }) {
            token = String(token[token.startIndex..<cut])
        }
        return token
    }
}
