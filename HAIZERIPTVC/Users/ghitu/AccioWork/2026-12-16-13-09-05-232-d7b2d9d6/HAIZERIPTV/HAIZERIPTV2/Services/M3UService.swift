import Foundation

/// Lecture des playlists M3U / M3U8.
struct M3UService {

    let source: SourceConfig

    func load() async throws -> [MediaItem] {
        let text = try await Http.text(trimmedURL)
        let items = M3UParser.parse(text, source: source)
        if items.isEmpty {
            throw LoadError("Playlist vide ou illisible. Vérifie le lien M3U.")
        }
        return items
    }

    private var trimmedURL: String {
        source.m3uURL.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum M3UParser {

    static func parse(_ text: String, source: SourceConfig) -> [MediaItem] {
        var items: [MediaItem] = []
        var pending: [String: String] = [:]
        var pendingName = ""
        var pendingGroup = ""
        var groupDirective = ""

        let lines = text.components(separatedBy: .newlines)

        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }

            if line.uppercased().hasPrefix("#EXTINF") {
                pending = attributes(of: line)
                pendingGroup = pending["group-title"] ?? groupDirective
                if let range = line.range(of: ",", options: .backwards) {
                    pendingName = String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                }
                if pendingName.isEmpty { pendingName = pending["tvg-name"] ?? "" }
                continue
            }

            if line.uppercased().hasPrefix("#EXTGRP:") {
                groupDirective = String(line.dropFirst("#EXTGRP:".count)).trimmingCharacters(in: .whitespaces)
                continue
            }

            if line.hasPrefix("#") { continue }

            // ligne d'URL
            guard line.lowercased().hasPrefix("http") else { continue }
            let name = cleanName(pendingName.isEmpty ? URL(string: line)?.lastPathComponent ?? "Chaîne" : pendingName)
            let category = pendingGroup.isEmpty ? "Toutes les chaînes" : cleanName(pendingGroup)
            let kind = contentType(url: line, category: category, name: name)
            let isRadio = looksLikeRadio(name: name, category: category)

            var item = MediaItem(
                id: "m3u-\(stableHash(line))",
                sourceID: source.id,
                kind: kind,
                name: name,
                category: category,
                logo: pending["tvg-logo"] ?? pending["logo"] ?? "",
                url: line
            )
            item.isRadio = isRadio
            item.number = items.count + 1
            if !(pending["tvg-id"] ?? "").isEmpty { item.extensionHint = "epg" }
            items.append(item)

            pending = [:]
            pendingName = ""
            pendingGroup = groupDirective
        }

        return items
    }

    static func attributes(of line: String) -> [String: String] {
        var result: [String: String] = [:]
        guard let regex = try? NSRegularExpression(pattern: "([A-Za-z0-9_-]+)=\"([^\"]*)\"") else { return result }
        let range = NSRange(line.startIndex..., in: line)
        for match in regex.matches(in: line, options: [], range: range) {
            guard match.numberOfRanges == 3,
                  let keyRange = Range(match.range(at: 1), in: line),
                  let valueRange = Range(match.range(at: 2), in: line) else { continue }
            result[String(line[keyRange]).lowercased()] = String(line[valueRange])
        }
        return result
    }

    static func contentType(url: String, category: String, name: String) -> ContentKind {
        let lowerCategory = category.lowercased()
        if lowerCategory.contains("serie") || lowerCategory.contains("série") || lowerCategory.contains("saison") {
            return .series
        }
        let path = URL(string: url)?.path.lowercased() ?? url.lowercased()
        let vodExtensions = [".mp4", ".mkv", ".avi", ".mov", ".m4v", ".webm", ".wmv", ".flv", ".ts"]
        if vodExtensions.contains(where: { path.hasSuffix($0) }) {
            return lowerCategory.contains("vod") || lowerCategory.contains("film") || lowerCategory.contains("cinema") || lowerCategory.contains("cinéma")
                ? .vod
                : .vod
        }
        if lowerCategory.contains("vod") || lowerCategory.contains("film") || lowerCategory.contains("cinema") || lowerCategory.contains("cinéma") {
            return .vod
        }
        return .live
    }
}
