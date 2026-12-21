import Foundation
import CryptoKit
import Combine

/// Contrôle parental (2.84) : un code PIN à 4 chiffres protège l'accès aux
/// réglages et la lecture des chaînes / catégories verrouillées.
///
/// Le PIN n'est jamais stocké en clair : seul son empreinte SHA-256 salée
/// reste dans UserDefaults. Les verrous (catégories, chaînes) sont des noms /
/// identifiants, conservés séparément pour ne pas toucher au catalogue.
final class ParentalControl: ObservableObject {

    static let shared = ParentalControl()

    private let defaults = UserDefaults.standard
    private enum Keys {
        static let enabled = "haizer.parental.enabled"
        static let categories = "haizer.parental.categories"
        static let items = "haizer.parental.items"
        static let pinHash = "haizer.parental.pinhash"
        static let pinSalt = "haizer.parental.pinsalt"
    }

    @Published var enabled: Bool {
        didSet { defaults.set(enabled, forKey: Keys.enabled) }
    }

    /// Catégories d'images / contenus verrouillés (nom de catégorie).
    @Published var lockedCategories: Set<String> {
        didSet { defaults.set(Array(lockedCategories).sorted(), forKey: Keys.categories) }
    }

    /// Chaînes verrouillées : identifiant -> nom affiché (pour la liste des réglages).
    @Published var lockedItemNames: [String: String] {
        didSet { defaults.set(lockedItemNames, forKey: Keys.items) }
    }

    private init() {
        enabled = defaults.bool(forKey: Keys.enabled)
        lockedCategories = Set(defaults.stringArray(forKey: Keys.categories) ?? [])
        lockedItemNames = (defaults.dictionary(forKey: Keys.items) as? [String: String]) ?? [:]
    }

    // MARK: Code PIN

    var hasPin: Bool {
        guard let hash = defaults.string(forKey: Keys.pinHash) else { return false }
        return !hash.isEmpty
    }

    private static func empreinte(_ pin: String, salt: String) -> String {
        let digest = SHA256.hash(data: Data("\(salt):\(pin)".utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Enregistre un nouveau code PIN (4 chiffres).
    @discardableResult
    func setPin(_ pin: String) -> Bool {
        let propre = pin.trimmingCharacters(in: .whitespacesAndNewlines)
        guard propre.count == 4, propre.allSatisfy({ $0.isNumber }) else { return false }
        let salt = UUID().uuidString
        defaults.set(salt, forKey: Keys.pinSalt)
        defaults.set(Self.empreinte(propre, salt: salt), forKey: Keys.pinHash)
        return true
    }

    func verify(_ pin: String) -> Bool {
        guard let hash = defaults.string(forKey: Keys.pinHash), !hash.isEmpty else { return true }
        let salt = defaults.string(forKey: Keys.pinSalt) ?? ""
        return Self.empreinte(pin, salt: salt) == hash
    }

    /// Efface le code et désactive le contrôle.
    func removePin() {
        defaults.removeObject(forKey: Keys.pinHash)
        defaults.removeObject(forKey: Keys.pinSalt)
        enabled = false
    }

    // MARK: Verrous

    func isLocked(_ item: MediaItem) -> Bool {
        guard enabled else { return false }
        if lockedItemNames[item.id] != nil { return true }
        if lockedCategories.contains(item.category) { return true }
        return false
    }

    func isCategoryLocked(_ name: String) -> Bool {
        enabled && lockedCategories.contains(name)
    }

    func isItemLocked(_ id: String) -> Bool {
        enabled && lockedItemNames[id] != nil
    }

    func toggleCategory(_ name: String) {
        if lockedCategories.contains(name) {
            lockedCategories.remove(name)
        } else {
            lockedCategories.insert(name)
        }
    }

    func toggleItem(_ item: MediaItem) {
        if lockedItemNames[item.id] != nil {
            lockedItemNames.removeValue(forKey: item.id)
        } else {
            lockedItemNames[item.id] = item.name
        }
    }

    func unlockItem(_ id: String) {
        lockedItemNames.removeValue(forKey: id)
    }

    func unlockCategory(_ name: String) {
        lockedCategories.remove(name)
    }
}
