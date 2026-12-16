import Foundation

/// Hachage stable (FNV-1a) : sert à fabriquer des identifiants reproductibles
/// entre deux lancements de l'app (favoris, dernière chaîne).
func stableHash(_ input: String) -> String {
    var hash: UInt64 = 1469598103934665603
    for byte in input.utf8 {
        hash ^= UInt64(byte)
        hash = hash &* 1099511628211
    }
    return String(hash, radix: 16)
}

func urlEncoded(_ value: String) -> String {
    var allowed = CharacterSet.urlQueryAllowed
    allowed.remove(charactersIn: "&+=?")
    return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Ajoute http:// si absent et retire les slashs de fin.
    var normalizedServer: String {
        var s = trimmed
        if s.isEmpty { return s }
        if !s.lowercased().hasPrefix("http://") && !s.lowercased().hasPrefix("https://") {
            s = "http://" + s
        }
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }
}
