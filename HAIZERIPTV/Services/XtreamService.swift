import Foundation

/// Client Xtream Codes : live, VOD, séries, EPG.
struct XtreamService {

    let source: SourceConfig
    var useHLS: Bool = true

    var server: String { trimServer(source.server) }
    var authBase: String {
        "\(server)/player_api.php?username=\(enc(source.username))&password=\(enc(source.password))"
    }

    // MARK: Chargement complet

    func loadAll() async throws -> [MediaItem] {
        var items: [MediaItem] = []
        items += (try? await loadLive()) ?? []
        items += (try? await loadVOD()) ?? []
        items += (try? await loadSeries()) ?? []
        if items.isEmpty {
            throw LoadError("Aucun contenu reçu. Vérifie le serveur, l'identifiant et le mot de passe.")
        }
        return items
    }

    // MARK: Live

    private func loadLive() async throws -> [MediaItem] {
        let categoryNames = try await categories("get_live_categories")
        let raw = try await Http.json("\(authBase)&action=get_live_streams")
        var result: [MediaItem] = []
        for entry in dictList(raw) {
            let streamID = entry.int("stream_id")
            guard streamID > 0 else { continue }
            let name = cleanName(entry.string("name"))
            guard !name.isEmpty else { continue }
            let catID = entry.string("category_id")
            let category = categoryNames[catID] ?? "Chaînes"
            let ext = useHLS ? "m3u8" : "ts"
            let url = "\(server)/live/\(enc(source.username))/\(enc(source.password))/\(streamID).\(ext)"
            var item = MediaItem(
                id: "xt-live-\(streamID)",
                sourceID: source.id,
                kind: .live,
                name: name,
                category: category,
                logo: entry.string("stream_icon"),
                url: url
            )
            item.number = entry.int("num")
            item.xtreamID = streamID
            item.isRadio = looksLikeRadio(name: name, category: category)
            let archive = entry.int("tv_archive")
            if archive == 1 { item.backups = [] }
            result.append(item)
        }
        return result
    }

    // MARK: VOD

    private func loadVOD() async throws -> [MediaItem] {
        let categoryNames = try await categories("get_vod_categories")
        let raw = try await Http.json("\(authBase)&action=get_vod_streams")
        var result: [MediaItem] = []
        for entry in dictList(raw) {
            let streamID = entry.int("stream_id")
            guard streamID > 0 else { continue }
            let name = cleanName(entry.string("name"))
            guard !name.isEmpty else { continue }
            let ext = entry.string("container_extension").isEmpty ? "mp4" : entry.string("container_extension")
            let url = "\(server)/movie/\(enc(source.username))/\(enc(source.password))/\(streamID).\(ext)"
            var item = MediaItem(
                id: "xt-vod-\(streamID)",
                sourceID: source.id,
                kind: .vod,
                name: name,
                category: categoryNames[entry.string("category_id")] ?? "Films",
                logo: entry.string("stream_icon"),
                url: url
            )
            item.xtreamID = streamID
            item.year = entry.string("year")
            item.rating = entry.string("rating")
            item.extensionHint = ext
            result.append(item)
        }
        return result
    }

    // MARK: Séries

    private func loadSeries() async throws -> [MediaItem] {
        let categoryNames = try await categories("get_series_categories")
        let raw = try await Http.json("\(authBase)&action=get_series")
        var result: [MediaItem] = []
        for entry in dictList(raw) {
            let seriesID = entry.int("series_id")
            guard seriesID > 0 else { continue }
            let name = cleanName(entry.string("name"))
            guard !name.isEmpty else { continue }
            var item = MediaItem(
                id: "xt-series-\(seriesID)",
                sourceID: source.id,
                kind: .series,
                name: name,
                category: categoryNames[entry.string("category_id")] ?? "Séries",
                logo: entry.string("cover"),
                url: ""
            )
            item.xtreamID = seriesID
            item.seriesID = seriesID
            item.plot = entry.string("plot")
            item.castNames = entry.string("cast")
            item.rating = entry.string("rating")
            item.year = entry.string("releaseDate")
            result.append(item)
        }
        return result
    }

    private func categories(_ action: String) async throws -> [String: String] {
        let raw = try await Http.json("\(authBase)&action=\(action)")
        var map: [String: String] = [:]
        for entry in dictList(raw) {
            let id = entry.string("category_id")
            let name = entry.string("category_name")
            if !id.isEmpty, !name.isEmpty { map[id] = cleanName(name) }
        }
        return map
    }

    // MARK: EPG

    func epg(streamID: Int) async -> (current: String, next: String, start: Date?, end: Date?) {
        guard let any = try? await Http.json("\(authBase)&action=get_short_epg&stream_id=\(streamID)&limit=2"),
              let raw = any as? [String: Any],
              let listings = raw["epg_listings"] as? [[String: Any]] else {
            return ("", "", nil, nil)
        }
        var titles: [String] = []
        var bounds: [(Date?, Date?)] = []
        for entry in listings.prefix(2) {
            bounds.append((Self.epoch(entry["start_timestamp"]), Self.epoch(entry["stop_timestamp"])))
            var title = entry.string("title")
            if let decoded = Data(base64Encoded: entry.string("title")),
               let text = String(data: decoded, encoding: .utf8),
               !text.isEmpty {
                title = text
            }
            titles.append(title.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        let current = bounds.first ?? (nil, nil)
        return (titles.first ?? "", titles.count > 1 ? titles[1] : "", current.0, current.1)
    }

    private static func epoch(_ value: Any?) -> Date? {
        if let text = value as? String, let seconds = Double(text) { return Date(timeIntervalSince1970: seconds) }
        if let number = value as? Int { return Date(timeIntervalSince1970: Double(number)) }
        if let number = value as? Double { return Date(timeIntervalSince1970: number) }
        return nil
    }

    // MARK: Détails

    func vodDetails(streamID: Int) async -> MediaDetails {
        var details = MediaDetails()
        guard let raw = try? await Http.json("\(authBase)&action=get_vod_info&vod_id=\(streamID)") as? [String: Any] else {
            return details
        }
        let info = raw.dict("info") ?? [:]
        details.plot = info.string("plot")
        if details.plot.isEmpty { details.plot = info.string("description") }
        details.year = info.string("year")
        details.rating = info.string("rating")
        details.director = info.string("director")
        details.genre = info.string("genre")
        details.durationLabel = info.string("duration")
        if let cast = info.string("cast") as String?, !cast.isEmpty {
            details.cast = cast.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        details.backdrop = info.string("backdrop_path")
        if details.backdrop.isEmpty { details.backdrop = info.string("movie_image") }
        return details
    }

    func seriesEpisodes(seriesID: Int) async -> MediaDetails {
        var details = MediaDetails()
        guard let raw = try? await Http.json("\(authBase)&action=get_series_info&series_id=\(seriesID)") as? [String: Any] else {
            return details
        }
        let info = raw.dict("info") ?? [:]
        details.plot = info.string("plot")
        if details.plot.isEmpty { details.plot = info.string("description") }
        details.year = info.string("releaseDate")
        details.rating = info.string("rating")
        details.director = info.string("director")
        details.genre = info.string("genre")
        if let cast = info.string("cast") as String?, !cast.isEmpty {
            details.cast = cast.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        details.backdrop = info.string("backdrop_path")
        if details.backdrop.isEmpty { details.backdrop = info.string("cover") }

        var episodes: [SeriesEpisode] = []
        if let seasons = raw["episodes"] as? [String: Any] {
            for (seasonKey, value) in seasons {
                let seasonNumber = Int(seasonKey) ?? 0
                for entry in dictList(value) {
                    let epID = entry.int("id")
                    guard epID > 0 else { continue }
                    let ext = entry.string("container_extension").isEmpty ? "mp4" : entry.string("container_extension")
                    let infoDict = entry.dict("info") ?? [:]
                    var title = entry.string("title")
                    if title.isEmpty { title = infoDict.string("name") }
                    if title.isEmpty { title = "Épisode \(entry.int("episode_num"))" }
                    var plot = infoDict.string("plot")
                    if plot.isEmpty { plot = infoDict.string("overview") }
                    let url = "\(server)/series/\(enc(source.username))/\(enc(source.password))/\(epID).\(ext)"
                    episodes.append(SeriesEpisode(
                        id: "xt-ep-\(epID)",
                        title: cleanName(title),
                        season: seasonNumber,
                        episode: entry.int("episode_num"),
                        url: url,
                        durationLabel: durationLabel(seconds: Double(infoDict.int("duration_secs"))),
                        plot: plot
                    ))
                }
            }
        }
        details.episodes = episodes.sorted { ($0.season, $0.episode) < ($1.season, $1.episode) }
        return details
    }
}
