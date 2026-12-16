import Foundation

// MARK: - Types de source

enum SourceKind: String, Codable, CaseIterable, Identifiable {
    case xtream
    case m3u
    case stalker

    var id: String { rawValue }

    var title: String {
        switch self {
        case .xtream: return "Xtream Codes"
        case .m3u: return "Playlist M3U"
        case .stalker: return "Stalker Portal"
        }
    }

    var subtitle: String {
        switch self {
        case .xtream: return "Serveur + identifiant + mot de passe"
        case .m3u: return "Lien .m3u ou .m3u8"
        case .stalker: return "Portail MAG et adresse MAC"
        }
    }
}

struct SourceConfig: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var kind: SourceKind = .xtream
    var name: String = ""
    var server: String = ""
    var username: String = ""
    var password: String = ""
    var m3uURL: String = ""
    var portalURL: String = ""
    var mac: String = ""

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        switch kind {
        case .xtream: return server.isEmpty ? "Xtream" : server
        case .m3u: return "Playlist M3U"
        case .stalker: return portalURL.isEmpty ? "Stalker" : portalURL
        }
    }

    var isValid: Bool {
        switch kind {
        case .xtream:
            return !server.trimmingCharacters(in: .whitespaces).isEmpty
                && !username.trimmingCharacters(in: .whitespaces).isEmpty
        case .m3u:
            return !m3uURL.trimmingCharacters(in: .whitespaces).isEmpty
        case .stalker:
            return !portalURL.trimmingCharacters(in: .whitespaces).isEmpty
        }
    }
}

// MARK: - Chaîne

struct Channel: Identifiable, Hashable {
    let id: String
    let name: String
    let group: String
    let logo: String
    var url: String
    /// Commande Stalker à résoudre au moment de la lecture (`ffmpeg http://...`).
    var resolveCmd: String? = nil

    var needsResolve: Bool { resolveCmd != nil && !(resolveCmd ?? "").isEmpty }
}

struct ChannelGroup: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let channels: [Channel]
}

// MARK: - Erreurs

struct LoadError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
    init(_ message: String) { self.message = message }
}
