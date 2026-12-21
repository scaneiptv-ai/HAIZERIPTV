import Foundation
import SwiftUI

enum LogLevel: String, Codable {
    case info = "INFO"
    case success = "SUCCESS"
    case warning = "WARNING"
    case error = "ERROR"

    var color: Color {
        switch self {
        case .info: return Palette.textSecondary
        case .success: return Palette.emerald
        case .warning: return Palette.amberBright
        case .error: return Palette.rose
        }
    }
}

struct LogEntry: Identifiable, Hashable, Codable {
    var id: UUID = UUID()
    var date: Date = Date()
    var level: LogLevel = .info
    var tag: String = ""
    var message: String = ""

    var timeText: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }
}

/// Journal technique persistant : il survit à un plantage, ce qui permet de
/// retrouver la dernière étape exécutée avant la fermeture de l'app.
@MainActor
final class LogStore: ObservableObject {

    private static let key = "haizer.logs.v1"
    private static let maxEntries = 80

    @Published private(set) var entries: [LogEntry] = []

    init() {
        if let raw = UserDefaults.standard.data(forKey: Self.key),
           let decoded = try? JSONDecoder().decode([LogEntry].self, from: raw) {
            entries = decoded
        }
    }

    func add(_ level: LogLevel, _ tag: String, _ message: String) {
        entries.insert(LogEntry(date: Date(), level: level, tag: tag, message: message), at: 0)
        if entries.count > Self.maxEntries { entries.removeLast(entries.count - Self.maxEntries) }
        persist()
    }

    func info(_ tag: String, _ message: String) { add(.info, tag, message) }
    func success(_ tag: String, _ message: String) { add(.success, tag, message) }
    func warning(_ tag: String, _ message: String) { add(.warning, tag, message) }
    func error(_ tag: String, _ message: String) { add(.error, tag, message) }

    func clear() {
        entries = []
        persist()
    }

    private func persist() {
        guard let raw = try? JSONEncoder().encode(entries) else { return }
        UserDefaults.standard.set(raw, forKey: Self.key)
    }
}
