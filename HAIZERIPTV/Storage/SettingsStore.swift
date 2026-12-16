import Foundation
import SwiftUI

// MARK: - Réglages persistés

struct AppSettings: Codable {
    var sources: [SourceConfig] = []
    var mapping: [String: RemoteAction] = RemoteButton.defaultMapping

    // Options générales
    var useHLS: Bool = true
    var showLogos: Bool = true
    var osdDuration: Double = 4
    var swapUpDown: Bool = false
    var startLastChannel: Bool = true
    var confirmMenuLong: Bool = false

    // Reprise
    var lastChannelID: String?
    var lastSourceID: UUID?
}

@MainActor
final class SettingsStore: ObservableObject {

    private static let storageKey = "haizer.settings.v1"

    @Published var settings: AppSettings {
        didSet { persist() }
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            settings = decoded
        } else {
            settings = AppSettings()
        }
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        UserDefaults.standard.set(data, forKey: Self.storageKey)
    }

    // MARK: Sources

    var sources: [SourceConfig] { settings.sources }

    func upsert(_ source: SourceConfig) {
        if let index = settings.sources.firstIndex(where: { $0.id == source.id }) {
            settings.sources[index] = source
        } else {
            settings.sources.append(source)
        }
    }

    func deleteSource(_ id: UUID) {
        settings.sources.removeAll { $0.id == id }
        if settings.lastSourceID == id { settings.lastSourceID = nil }
    }

    func source(withID id: UUID?) -> SourceConfig? {
        guard let id else { return nil }
        return settings.sources.first { $0.id == id }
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

    func remember(source: SourceConfig, channelID: String) {
        settings.lastSourceID = source.id
        settings.lastChannelID = channelID
    }
}
