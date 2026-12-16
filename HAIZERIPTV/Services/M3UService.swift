import Foundation

enum M3UService {

    static func load(urlString: String) async throws -> [Channel] {
        let clean = urlString.normalizedServer
        guard let url = URL(string: clean) else { throw LoadError("Lien M3U invalide : \(urlString)") }

        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.setValue("VLC/3.0.20 LibVLC/3.0.20", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
            throw LoadError("La playlist répond HTTP \(http.statusCode).")
        }

        let text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
        guard let content = text, !content.isEmpty else {
            throw LoadError("Playlist vide ou illisible.")
        }
        guard content.contains("#EXTM3U") || content.contains("#EXTINF") else {
            throw LoadError("Ce lien ne renvoie pas une playlist M3U.")
        }

        let channels = parse(content)
        if channels.isEmpty { throw LoadError("Playlist lue, mais aucune chaîne trouvée dedans.") }
        return channels
    }

    static func parse(_ content: String) -> [Channel] {
        var result: [Channel] = []
        var pendingName = ""
        var pendingLogo = ""
        var pendingGroup = ""
        var counter = 0

        for rawLine in content.components(separatedBy: .newlines) {
            let line = rawLine.trimmed
            if line.isEmpty { continue }

            if line.hasPrefix("#EXTINF") {
                let afterComma = line.components(separatedBy: ",").last ?? ""
                pendingName = afterComma.trimmed
                pendingLogo = attribute("tvg-logo", in: line) ?? ""
                pendingGroup = attribute("group-title", in: line) ?? ""
                continue
            }

            if line.hasPrefix("#EXTGRP:") {
                pendingGroup = String(line.dropFirst("#EXTGRP:".count)).trimmed
                continue
            }

            if line.hasPrefix("#") { continue }

            let lower = line.lowercased()
            guard lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("rtmp") else {
                continue
            }

            counter += 1
            let name = pendingName.isEmpty ? "Chaîne \(counter)" : pendingName
            let group = pendingGroup.isEmpty ? "Toutes" : pendingGroup
            result.append(Channel(
                id: "m3u-\(stableHash(line))",
                name: name,
                group: group,
                logo: pendingLogo,
                url: line
            ))
            pendingName = ""
            pendingLogo = ""
            pendingGroup = ""
        }
        return result
    }

    private static func attribute(_ key: String, in line: String) -> String? {
        guard let start = line.range(of: key + "=\"") else { return nil }
        let rest = line[start.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return nil }
        let value = String(rest[..<end]).trimmed
        return value.isEmpty ? nil : value
    }
}
