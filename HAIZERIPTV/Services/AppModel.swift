import Foundation
import SwiftUI

/// État central : source active, contenus chargés, filtres.
@MainActor
final class AppModel: ObservableObject {

    @Published private(set) var items: [MediaItem] = []
    @Published private(set) var isLoading = false
    @Published private(set) var status: String = ""
    @Published var errorMessage: String? = nil

    private var loadedSourceID: UUID?
    /// Une synchronisation en cours ne doit plus faire perdre un changement de playlist :
    /// la demande est mise en attente puis rejouée à la fin du chargement.
    private var pendingSource: SourceConfig? = nil
    private var pendingSettings: AppSettings? = nil
    weak var log: LogStore?

    // Caches : avec 16 000 chaînes, recalculer le tri à chaque rendu saccadait l'interface.
    private var version = 0
    /// Incrémenté à chaque nouveau jeu de données : sert de clé de cache aux vues.
    var dataVersion: Int { version }
    private var filterCache: [String: [MediaItem]] = [:]
    private var categoryCache: [String: [Category]] = [:]

    // MARK: Chargement

    func load(source: SourceConfig?, settings: AppSettings, force: Bool = false) async {
        guard let source else {
            items = []
            errorMessage = "Aucune source configurée. Ajoute une playlist pour commencer."
            return
        }
        if !force, loadedSourceID == source.id, !items.isEmpty { return }
        // Une seule synchronisation à la fois : deux chargements concurrents
        // (ajout de source + onChange) doublaient la mémoire et faisaient tuer l'app.
        if isLoading {
            if pendingSource?.id != source.id {
                pendingSource = source
                pendingSettings = settings
                status = "Changement de playlist en attente…"
            }
            return
        }

        // On vide tout de suite la liste précédente : sans cela l'écran continuait
        // d'afficher les chaînes de la playlist active, comme si rien n'avait changé.
        if loadedSourceID != source.id {
            items = []
            loadedSourceID = nil
            version += 1
            filterCache.removeAll()
            categoryCache.removeAll()
        }

        isLoading = true
        defer {
            isLoading = false
            if let next = pendingSource {
                pendingSource = nil
                let nextSettings = pendingSettings ?? settings
                pendingSettings = nil
                Task { await self.load(source: next, settings: nextSettings, force: true) }
            }
        }
        errorMessage = nil
        status = "Connexion à \(source.displayName)…"
        log?.info("SOURCE", "Synchronisation de \(source.displayName) (\(source.kind.title))")

        do {
            var loaded: [MediaItem] = []
            switch source.kind {
            case .xtream:
                var service = XtreamService(source: source)
                service.useHLS = settings.useHLS
                do {
                    loaded = try await service.loadAll()
                } catch {
                    // Plan B : certains panneaux répondent mal à l'API JSON mais
                    // servent très bien leur playlist get.php. On tente avant d'abandonner.
                    var fallback = source
                    fallback.kind = .m3u
                    fallback.m3uURL = "\(trimServer(source.server))/get.php?username=\(enc(source.username))&password=\(enc(source.password))&type=m3u_plus&output=ts"
                    if let alt = try? await M3UService(source: fallback).load(), !alt.isEmpty {
                        loaded = alt
                        log?.info("SOURCE", "API Xtream muette : playlist M3U de secours utilisée")
                    } else {
                        throw error
                    }
                }
            case .m3u:
                loaded = try await M3UService(source: source).load()
            case .stalker:
                loaded = try await StalkerService(source: source).load()
            }

            let filter = SettingsStore.adultKeywords
            var visible = settings.adultFilter
                ? loaded.filter { !SettingsStore.matchesAdult($0, keywords: filter) }
                : loaded

            // Filtre de langue demandé : seules les chaînes arabes et françaises
            // sont conservées. Les films et séries ne sont pas touchés.
            let beforeLanguage = visible.count
            let dropped = visible.filter { $0.kind == .live && !LiveLanguageFilter.keep($0) }
            if !dropped.isEmpty {
                let droppedIDs = Set(dropped.map { $0.id })
                visible = visible.filter { !droppedIDs.contains($0.id) }
            }
            let droppedCount = beforeLanguage - visible.count

            let capped = visible.count > 30000 ? Array(visible.prefix(30000)) : visible
            items = attachMirrors(capped)
            version += 1
            filterCache.removeAll()
            categoryCache.removeAll()
            loadedSourceID = source.id
            let live = capped.filter { $0.kind == .live }.count
            let vod = capped.filter { $0.kind == .vod }.count
            let series = capped.filter { $0.kind == .series }.count
            status = "\(live) chaînes · \(vod) films · \(series) séries"
            log?.success("SOURCE", "\(live) chaînes, \(vod) films, \(series) séries importés depuis \(source.displayName)")
            if droppedCount > 0 {
                let kept = live + droppedCount
                log?.info("FILTRE", "Langue : \(live) chaînes arabes/françaises conservées sur \(kept) (\(droppedCount) retirées)")
            }
        } catch {
            items = []
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            status = "Échec du chargement"
            log?.error("SOURCE", "Échec \(source.displayName) : \(errorMessage ?? "inconnu")")
        }

        isLoading = false
    }

    /// Associe les miroirs : chaînes live de même nom (HD/SD/backup) -> flux de secours.
    private func attachMirrors(_ list: [MediaItem]) -> [MediaItem] {
        var groups: [String: [Int]] = [:]
        for (index, item) in list.enumerated() where item.kind == .live {
            let key = LibraryStore.mirrorKey(item.name)
            guard key.count > 2 else { continue }
            groups[key, default: []].append(index)
        }
        guard !groups.isEmpty else { return list }
        var result = list
        for (_, indices) in groups where indices.count > 1 && indices.count < 40 {
            for index in indices {
                let others = indices.filter { $0 != index }.prefix(4).compactMap { list[$0].url }
                result[index].backups = Array(Set(others + result[index].backups))
            }
        }
        return result
    }

    func reset() {
        items = []
        version += 1
        filterCache.removeAll()
        categoryCache.removeAll()
        loadedSourceID = nil
        status = ""
    }

    // MARK: Accès

    func items(kind: ContentKind) -> [MediaItem] {
        items.filter { $0.kind == kind }
    }

    func item(id: String) -> MediaItem? {
        items.first { $0.id == id }
    }

    func categories(kind: ContentKind, hidden: [String], sort: ChannelSortMode, radio: TvRadioFilter) -> [Category] {
        let key = "c|\(kind.rawValue)|\(sort.rawValue)|\(radio.rawValue)|\(version)|\(hidden.count)"
        if let cached = categoryCache[key] { return cached }
        var counts: [String: Int] = [:]
        for item in filtered(kind: kind, sort: sort, radio: radio) {
            counts[item.category, default: 0] += 1
        }
        let result = counts
            .filter { !hidden.contains($0.key) }
            .map { Category(name: $0.key, count: $0.value) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        if categoryCache.count > 24 { categoryCache.removeAll() }
        categoryCache[key] = result
        return result
    }

    func filtered(kind: ContentKind, sort: ChannelSortMode = .original, radio: TvRadioFilter = .all) -> [MediaItem] {
        let key = "f|\(kind.rawValue)|\(sort.rawValue)|\(radio.rawValue)|\(version)"
        if let cached = filterCache[key] { return cached }
        var list = items.filter { $0.kind == kind }
        if kind == .live {
            switch radio {
            case .tvOnly: list = list.filter { !$0.isRadio }
            case .radioOnly: list = list.filter { $0.isRadio }
            case .all: break
            }
        }
        switch sort {
        case .original:
            list.sort { ($0.number == 0 ? Int.max : $0.number) < ($1.number == 0 ? Int.max : $1.number) }
        case .nameAsc:
            list.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .nameDesc:
            list.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedDescending }
        case .favoritesFirst:
            break
        }
        if filterCache.count > 12 { filterCache.removeAll() }
        filterCache[key] = list
        return list
    }

    func search(_ query: String, favoritesOnly: Bool, library: LibraryStore) -> [MediaItem] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var pool = items
        if favoritesOnly { pool = pool.filter { library.isFavorite($0.id) } }
        guard !needle.isEmpty else { return Array(pool.prefix(120)) }
        return pool.filter {
            $0.name.lowercased().contains(needle) || $0.category.lowercased().contains(needle)
        }
    }

    /// Retrouve une chaîne par son numéro (saisie au pavé numérique).
    func channel(number: Int) -> MediaItem? {
        items.first { $0.kind == .live && $0.number == number }
    }

    func nextChannel(after item: MediaItem, sort: ChannelSortMode) -> MediaItem? {
        let list = filtered(kind: .live, sort: sort)
        guard let index = list.firstIndex(where: { $0.id == item.id }) else { return nil }
        return list[(index + 1) % max(list.count, 1)]
    }

    func previousChannel(before item: MediaItem, sort: ChannelSortMode) -> MediaItem? {
        let list = filtered(kind: .live, sort: sort)
        guard let index = list.firstIndex(where: { $0.id == item.id }) else { return nil }
        return list[(index - 1 + list.count) % max(list.count, 1)]
    }

    // MARK: Lecture

    /// Renvoie toutes les URL candidates (secours compris) pour un contenu.
    func playableURLs(for item: MediaItem) async throws -> [String] {
        guard let source = SettingsStoreRef.source(for: item.sourceID) else {
            return item.candidates()
        }
        if item.needsResolve, source.kind == .stalker, let cmd = item.resolveCmd {
            let resolved = try await StalkerService(source: source).resolve(cmd: cmd)
            return [resolved]
        }

        var list = item.candidates()

        // Films : le conteneur annoncé par le panneau est souvent faux (.mkv servi
        // en .mp4, etc.), d'où « lecture impossible ». On ajoute les variantes
        // courantes ; le lecteur bascule tout seul sur la première qui répond.
        if item.kind == .vod, item.xtreamID > 0, source.kind == .xtream {
            let base = "\(trimServer(source.server))/movie/\(enc(source.username))/\(enc(source.password))/\(item.xtreamID)"
            for ext in ["mp4", "mkv", "avi", "ts", "m4v", "mov"] {
                let candidate = "\(base).\(ext)"
                if !list.contains(candidate) { list.append(candidate) }
            }
        }
        return list
    }

    func details(for item: MediaItem) async -> MediaDetails {
        let needsDetails = (item.kind == .series || item.kind == .vod)
        guard needsDetails, item.xtreamID > 0, let source = SettingsStoreRef.source(for: item.sourceID) else {
            return MediaDetails(plot: item.plot, year: item.year, rating: item.rating, cast: [], episodes: [])
        }
        let service = XtreamService(source: source)
        if item.kind == .series {
            return await service.seriesEpisodes(seriesID: item.xtreamID)
        }
        return await service.vodDetails(streamID: item.xtreamID)
    }

    func refreshEPG(for items: [MediaItem], source: SourceConfig?, limit: Int = 40) async {
        guard let source, source.kind == .xtream else { return }
        let service = XtreamService(source: source)
        var updated = self.items
        for item in items.prefix(limit) where item.kind == .live && item.xtreamID > 0 {
            let info = await service.epg(streamID: item.xtreamID)
            if let index = updated.firstIndex(where: { $0.id == item.id }) {
                updated[index].currentProgram = info.current
                updated[index].nextProgram = info.next
                updated[index].epgStart = info.start
                updated[index].epgEnd = info.end
            }
            self.items = updated
        }
    }
}

// Petit accesseur global utilisé par le modèle (rempli par RootView).
@MainActor
enum SettingsStoreRef {
    static var current: SettingsStore?

    static func source(for id: UUID) -> SourceConfig? {
        current?.settings.sources.first { $0.id == id }
    }
}
