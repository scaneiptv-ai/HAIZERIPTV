import Foundation
import SwiftUI

// MARK: - Réglages persistés

struct AppSettings: Codable {
    var sources: [SourceConfig] = []
    var mapping: [String: RemoteAction] = RemoteButton.defaultMapping

    // Flux
    var useHLS: Bool = true
    var autoFailover: Bool = true

    // Affichage
    var showLogos: Bool = true
    var osdDuration: Double = 4
    var sortMode: ChannelSortMode = .original
    var tvRadio: TvRadioFilter = .all
    var showEPG: Bool = true

    // Confort
    var nightMode: Bool = false
    var sleepTimer: SleepTimer = .off
    var adultFilter: Bool = false

    // Télécommande
    var swapUpDown: Bool = false

    // Reprise
    var resumePlayback: Bool = true
    var startLastChannel: Bool = true
    var lastChannelID: String?
    var lastSourceID: UUID?

    // Options ajoutees en 2.84 : optionnelles pour que les reglages deja
    // enregistres sur l'Apple TV se decodent sans perdre les sources.
    /// Saute automatiquement le debut d'un episode de serie (auto-skip intro).
    var autoSkipIntro: Bool? = nil
    /// Duree sautee au debut d'un episode, en secondes.
    var introSeconds: Double? = nil
    /// Taille de police des sous-titres externes (points).
    var subtitleFontSize: Double? = nil
    /// Decalage de synchronisation des sous-titres externes (secondes).
    var subtitleDelay: Double? = nil
}

@MainActor
final class SettingsStore: ObservableObject {

    private static let storageKey = "haizer.settings.v2"
    private static let legacyKey = "haizer.settings.v1"

    @Published var settings: AppSettings {
        didSet { persist() }
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            settings = decoded
        } else if let legacy = UserDefaults.standard.data(forKey: Self.legacyKey),
                  let old = try? JSONDecoder().decode(LegacySettings.self, from: legacy) {
            var migrated = AppSettings()
            migrated.sources = old.sources
            migrated.mapping = old.mapping
            migrated.useHLS = old.useHLS
            migrated.showLogos = old.showLogos
            migrated.osdDuration = old.osdDuration
            migrated.swapUpDown = old.swapUpDown
            migrated.startLastChannel = old.startLastChannel
            migrated.lastChannelID = old.lastChannelID
            migrated.lastSourceID = old.lastSourceID
            settings = migrated
        } else {
            settings = AppSettings()
        }
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        UserDefaults.standard.set(data, forKey: Self.storageKey)
    }

    // MARK: Options 2.84 (lecture / sous-titres)

    var autoSkipIntro: Bool { settings.autoSkipIntro ?? true }
    var introSeconds: Double { settings.introSeconds ?? 60 }
    var subtitleFontSize: Double { settings.subtitleFontSize ?? 34 }
    var subtitleDelay: Double { settings.subtitleDelay ?? 0 }

    // MARK: Sources

    var sources: [SourceConfig] { settings.sources }

    var activeSource: SourceConfig? {
        settings.sources.first { $0.id == settings.lastSourceID }
            ?? settings.sources.first { $0.isActive }
            ?? settings.sources.first
    }

    func upsert(_ source: SourceConfig) {
        if let index = settings.sources.firstIndex(where: { $0.id == source.id }) {
            settings.sources[index] = source
        } else {
            settings.sources.append(source)
        }
    }

    func deleteSource(_ id: UUID) {
        settings.sources.removeAll { $0.id == id }
        // Le catalogue écrit sur le disque suit la playlist : sans cela un
        // fichier orphelin resterait pour toujours dans l'application.
        CatalogCache.remove(for: id)
        if settings.lastSourceID == id { settings.lastSourceID = settings.sources.first?.id }
    }

    func source(withID id: UUID?) -> SourceConfig? {
        guard let id else { return nil }
        return settings.sources.first { $0.id == id }
    }

    func activate(_ source: SourceConfig) {
        // Une seule écriture / sauvegarde pour toute la bascule.
        var copie = settings
        for index in copie.sources.indices {
            copie.sources[index].isActive = (copie.sources[index].id == source.id)
        }
        copie.lastSourceID = source.id
        settings = copie
    }

    // MARK: Télécommande

    func action(for button: RemoteButton) -> RemoteAction {
        if settings.swapUpDown {
            if button == .up { return settings.mapping[RemoteButton.down.rawValue] ?? .none }
            if button == .down { return settings.mapping[RemoteButton.up.rawValue] ?? .none }
        }
        return settings.mapping[button.rawValue] ?? .none
    }

    func setAction(_ action: RemoteAction, for button: RemoteButton) {
        settings.mapping[button.rawValue] = action
    }

    func resetMapping() {
        settings.mapping = RemoteButton.defaultMapping
    }

    // MARK: Reprise

    func remember(source: SourceConfig, itemID: String) {
        // 2.55 : ne touche PLUS a la source active.
        // Jouer une chaine rattachee a une autre playlist ecrivait
        // lastSourceID, ce qui basculait l'app sur ce serveur sans que
        // l'utilisateur l'ait demande : rechargement complet du catalogue et
        // lecture en cours coupee. Seul activate() a le droit de changer de
        // serveur, et uniquement sur une action explicite.
        settings.lastChannelID = itemID
    }
}

// MARK: - Ancien format (migration)

private struct LegacySettings: Codable {
    var sources: [SourceConfig] = []
    var mapping: [String: RemoteAction] = RemoteButton.defaultMapping
    var useHLS: Bool = true
    var showLogos: Bool = true
    var osdDuration: Double = 4
    var swapUpDown: Bool = false
    var startLastChannel: Bool = true
    var confirmMenuLong: Bool = false
    var lastChannelID: String?
    var lastSourceID: UUID?

    private enum CodingKeys: String, CodingKey {
        case sources, mapping, useHLS, showLogos, osdDuration, swapUpDown, startLastChannel, confirmMenuLong, lastChannelID, lastSourceID
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sources = (try? container.decodeIfPresent([SourceConfig].self, forKey: .sources)) ?? []
        mapping = (try? container.decodeIfPresent([String: RemoteAction].self, forKey: .mapping)) ?? RemoteButton.defaultMapping
        useHLS = (try? container.decodeIfPresent(Bool.self, forKey: .useHLS)) ?? true
        showLogos = (try? container.decodeIfPresent(Bool.self, forKey: .showLogos)) ?? true
        osdDuration = (try? container.decodeIfPresent(Double.self, forKey: .osdDuration)) ?? 4
        swapUpDown = (try? container.decodeIfPresent(Bool.self, forKey: .swapUpDown)) ?? false
        startLastChannel = (try? container.decodeIfPresent(Bool.self, forKey: .startLastChannel)) ?? true
        confirmMenuLong = (try? container.decodeIfPresent(Bool.self, forKey: .confirmMenuLong)) ?? false
        lastChannelID = try? container.decodeIfPresent(String.self, forKey: .lastChannelID)
        lastSourceID = try? container.decodeIfPresent(UUID.self, forKey: .lastSourceID)
    }
}
