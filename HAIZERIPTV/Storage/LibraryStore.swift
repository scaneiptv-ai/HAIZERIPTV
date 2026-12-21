import Foundation
import SwiftUI

// MARK: - Favoris, récents, reprise, catégories masquées

struct RecentRef: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var kindRaw: String
    var logo: String
    var date: Date
    var progress: Double

    var kind: ContentKind { ContentKind(rawValue: kindRaw) ?? .live }
}

struct LibraryData: Codable {
    var favorites: [String] = []
    var recents: [RecentRef] = []
    var progress: [String: Double] = [:]
    var hiddenCategories: [String] = []
    var categoryOrder: [String] = []
    var categoryRenames: [String: String] = [:]
    /// Mémoire qualité : nom normalisé -> index de l'URL qui a le mieux fonctionné.
    var qualityMemory: [String: Int] = [:]
    /// Contenus retirés à la main (chaîne, film, série).
    var hiddenItems: [String] = []
    /// Chaînes épinglées : remontent en tête de leur liste.
    var pinned: [String] = []
    /// Adresse qui a réellement répondu, par contenu : zapping immédiat ensuite.
    var knownStreams: [String: String] = [:]
    /// 2.84 : logos personnalisés choisis par l'utilisateur (id du contenu -> URL).
    var logoOverrides: [String: String] = [:]

    enum CodingKeys: String, CodingKey {
        case favorites, recents, progress, hiddenCategories, categoryOrder
        case categoryRenames, qualityMemory, hiddenItems, pinned, knownStreams
        case logoOverrides
    }

    init() {}

    /// Décodage tolérant : l'ajout d'un champ ne doit jamais effacer les favoris
    /// déjà enregistrés sur l'Apple TV.
    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        favorites = (try? box.decode([String].self, forKey: .favorites)) ?? []
        recents = (try? box.decode([RecentRef].self, forKey: .recents)) ?? []
        progress = (try? box.decode([String: Double].self, forKey: .progress)) ?? [:]
        hiddenCategories = (try? box.decode([String].self, forKey: .hiddenCategories)) ?? []
        categoryOrder = (try? box.decode([String].self, forKey: .categoryOrder)) ?? []
        categoryRenames = (try? box.decode([String: String].self, forKey: .categoryRenames)) ?? [:]
        qualityMemory = (try? box.decode([String: Int].self, forKey: .qualityMemory)) ?? [:]
        hiddenItems = (try? box.decode([String].self, forKey: .hiddenItems)) ?? []
        pinned = (try? box.decode([String].self, forKey: .pinned)) ?? []
        knownStreams = (try? box.decode([String: String].self, forKey: .knownStreams)) ?? [:]
        logoOverrides = (try? box.decode([String: String].self, forKey: .logoOverrides)) ?? [:]
    }
}

@MainActor
final class LibraryStore: ObservableObject {

    private static let key = "haizer.library.v2"
    private static let maxRecents = 40

    @Published private(set) var data: LibraryData {
        didSet { persist() }
    }

    init() {
        if let raw = UserDefaults.standard.data(forKey: Self.key),
           let decoded = try? JSONDecoder().decode(LibraryData.self, from: raw) {
            data = decoded
        } else if let favourites = UserDefaults.standard.array(forKey: "haizer.favorites.v1") as? [String] {
            var migrated = LibraryData()
            migrated.favorites = favourites
            data = migrated
        } else {
            data = LibraryData()
        }
    }

    /// F4 : dernière écriture contrôlée par relecture.
    static private(set) var lastWriteError: String? = nil
    static private(set) var lastBytes: Int = 0

    private func persist() {
        guard let raw = try? JSONEncoder().encode(data) else {
            Self.lastWriteError = "encodage"
            return
        }
        UserDefaults.standard.set(raw, forKey: Self.key)
        Self.lastBytes = raw.count
        // 5c : double sauvegarde iCloud cle-valeur, sans bloquer l'interface.
        // Desactivee par defaut (elle exige l'autorisation iCloud du profil).
        if UserDefaults.standard.bool(forKey: "icloudResume") {
            NSUbiquitousKeyValueStore.default.set(raw, forKey: "haizer.library.v2")
        }
        // Relecture immédiate : une écriture refusée par tvOS passerait
        // sinon inaperçue jusqu'au prochain lancement.
        guard let relu = UserDefaults.standard.data(forKey: Self.key) else {
            Self.lastWriteError = "relecture vide"
            return
        }
        if let decode = try? JSONDecoder().decode(LibraryData.self, from: relu) {
            if decode.progress.count != data.progress.count {
                Self.lastWriteError = "relecture \(decode.progress.count)/\(data.progress.count)"
            } else {
                Self.lastWriteError = nil
            }
            Self.reported()
        } else {
            Self.lastWriteError = "relecture illisible"
            Self.reported()
        }
    }

    /// F9 : une seule ligne de diag, alimentée à chaque écriture.
    static func reported() {
        let ko = Double(lastBytes) / 1024
        Diagnostics.shared.progress(kb: ko, entries: (try? UserDefaults.standard.data(forKey: key))
            .flatMap { try? JSONDecoder().decode(LibraryData.self, from: $0) }?.progress.count ?? 0,
            error: lastWriteError)
    }

    // MARK: Favoris

    func isFavorite(_ id: String) -> Bool {
        data.favorites.contains(id)
    }

    func toggleFavorite(_ item: MediaItem) {
        if let index = data.favorites.firstIndex(of: item.id) {
            data.favorites.remove(at: index)
        } else {
            data.favorites.append(item.id)
        }
    }

    // MARK: Logos personnalisés (2.84)

    func logoOverride(for id: String) -> String? {
        data.logoOverrides[id]
    }

    /// Enregistre une adresse d'image personnelle pour ce contenu.
    /// Vide ou nil = retour au logo fourni par le portail.
    func setLogoOverride(_ url: String?, for id: String) {
        let propre = (url ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if propre.isEmpty {
            data.logoOverrides.removeValue(forKey: id)
        } else {
            data.logoOverrides[id] = propre
        }
    }

    /// Adresse réellement affichée : logo personnalisé sinon logo du portail.
    func logo(for item: MediaItem) -> String {
        if let perso = data.logoOverrides[item.id], !perso.isEmpty { return perso }
        return item.logo
    }

    // MARK: Récents

    func markOpened(_ item: MediaItem) {
        var recents = data.recents
        // La progression est une fraction 0…1 : on reprend celle deja
        // enregistree au lieu d'y copier la position brute en secondes.
        let ancienne = recents.first(where: { $0.id == item.id })?.progress ?? 0
        recents.removeAll { $0.id == item.id }
        recents.insert(RecentRef(
            id: item.id,
            name: item.name,
            kindRaw: item.kind.rawValue,
            logo: item.logo,
            date: Date(),
            progress: ancienne
        ), at: 0)
        if recents.count > Self.maxRecents { recents = Array(recents.prefix(Self.maxRecents)) }
        data.recents = recents
    }

    func clearRecents() {
        data.recents = []
        data.progress = [:]
    }

    // MARK: Reprise

    func progress(for id: String) -> Double {
        data.progress[id] ?? 0
    }

    /// Repartir du début : efface le point de reprise enregistré.
    func clearProgress(for id: String) {
        data.progress.removeValue(forKey: id)
        if let index = data.recents.firstIndex(where: { $0.id == id }) {
            var recents = data.recents
            recents[index].progress = 0
            data.recents = recents
        }
    }

    func saveProgress(_ seconds: Double, for id: String, duration: Double) {
        guard seconds.isFinite, seconds > 5 else { return }
        var value = seconds
        // F7 : a 95 % le film est vu, le point de reprise disparait.
        // 5g : vu = 95 % OU moins de 2 minutes restantes.
        if duration > 0, seconds >= duration * 0.95 || (duration - seconds) < 120 {
            clearProgress(for: id)
            return
        }
        // L'ancienne regle « duration - 25 » effacait le point de reprise des
        // que la duree estimee par libVLC etait trop courte. Seul le seuil de
        // 95 % (vraie fin) remet le film a zero, et il est traite plus haut.
        data.progress[id] = value
        if let index = data.recents.firstIndex(where: { $0.id == id }) {
            var recents = data.recents
            recents[index].progress = duration > 0 ? min(1, value / duration) : 0
            data.recents = recents
        }
        // F4 : 300 entrees au maximum, les plus recemment ouvertes d'abord.
        if data.progress.count > 300 {
            var gardes: [String: Double] = [:]
            for ref in data.recents {
                if let point = data.progress[ref.id] { gardes[ref.id] = point }
            }
            for (cle, point) in data.progress where gardes.count < 300 {
                if gardes[cle] == nil { gardes[cle] = point }
            }
            data.progress = gardes
        }
    }

    /// F9 : contenus commences, du plus recent au plus ancien.
    func continueWatching(limit: Int = 12) -> [RecentRef] {
        data.recents.filter { $0.kind != .live && ($0.progress > 0.02) }.prefix(limit).map { $0 }
    }

    // MARK: Catégories

    func isHidden(_ category: String) -> Bool {
        data.hiddenCategories.contains(category)
    }

    func toggleHidden(_ category: String) {
        if let index = data.hiddenCategories.firstIndex(of: category) {
            data.hiddenCategories.remove(at: index)
        } else {
            data.hiddenCategories.append(category)
        }
    }

    func title(for category: String) -> String {
        data.categoryRenames[category] ?? category
    }

    func rename(_ category: String, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            data.categoryRenames.removeValue(forKey: category)
        } else {
            data.categoryRenames[category] = trimmed
        }
    }

    /// Applique l'ordre personnalisé puis l'alphabet.
    /// 2.51 : l'ordre du portail est conserve tel quel. L'ancien tri
    /// alphabetique par `categoryOrder` ecrasait l'ordre du serveur ; il ne
    /// s'applique plus que si l'utilisateur a lui-meme deplace une categorie.
    func ordered(_ categories: [Category]) -> [Category] {
        guard UserDefaults.standard.bool(forKey: "categoriesMoved") else { return categories }
        let order = data.categoryOrder
        guard !order.isEmpty else { return categories }
        var places: [Category] = []
        var reste = categories
        for nom in order {
            if let index = reste.firstIndex(where: { $0.name == nom }) {
                places.append(reste.remove(at: index))
            }
        }
        return places + reste
    }

    func moveCategory(_ name: String, up: Bool, all: [String]) {
        UserDefaults.standard.set(true, forKey: "categoriesMoved")
        var order = data.categoryOrder
        for item in all where !order.contains(item) { order.append(item) }
        guard let index = order.firstIndex(of: name) else { return }
        let target = up ? index - 1 : index + 1
        guard target >= 0, target < order.count else { return }
        order.swapAt(index, target)
        data.categoryOrder = order
    }

    func moveCategoryToTop(_ name: String) {
        // 2.51 : sans ce drapeau, ordered() continuait de renvoyer l'ordre du
        // portail et « Deplacer en haut » ne faisait rien a l'ecran.
        UserDefaults.standard.set(true, forKey: "categoriesMoved")
        var order = data.categoryOrder
        if order.isEmpty { order = data.categoryOrder }
        order = order.filter { $0 != name }
        order.insert(name, at: 0)
        data.categoryOrder = order
    }

    // MARK: Contenus masqués / épinglés (menu appui long)

    func isItemHidden(_ id: String) -> Bool {
        data.hiddenItems.contains(id)
    }

    func hideItem(_ id: String) {
        guard !data.hiddenItems.contains(id) else { return }
        data.hiddenItems.append(id)
    }

    func restoreItem(_ id: String) {
        data.hiddenItems.removeAll { $0 == id }
    }

    func isPinned(_ id: String) -> Bool {
        data.pinned.contains(id)
    }

    /// Épingle ou détache : une chaîne épinglée remonte en tête de sa liste.
    func togglePinned(_ id: String) {
        if data.pinned.contains(id) {
            data.pinned.removeAll { $0 == id }
        } else {
            data.pinned.insert(id, at: 0)
        }
    }

    // MARK: Adresse validée

    func knownStream(for id: String) -> String? {
        data.knownStreams[id]
    }

    func rememberStream(_ url: String, for id: String) {
        data.knownStreams[id] = url
        if data.knownStreams.count > 600 {
            data.knownStreams.removeAll()
            data.knownStreams[id] = url
        }
    }

    func forgetStream(for id: String) {
        data.knownStreams.removeValue(forKey: id)
    }

    // MARK: Mémoire qualité

    func preferredIndex(for key: String) -> Int? {
        data.qualityMemory[key]
    }

    func rememberIndex(_ index: Int, for key: String) {
        data.qualityMemory[key] = index
        if data.qualityMemory.count > 350 {
            data.qualityMemory = [key: index]
        }
    }

    /// Nom normalisé servant de clé pour les miroirs et la mémoire qualité.
    static func mirrorKey(_ name: String) -> String {
        var text = name.lowercased()
        for token in ["4k", "uhd", "fhd", "full hd", "hd", "sd", "hevc", "h265", "h264", "backup", "secours", "mirror", "raw"] {
            text = text.replacingOccurrences(of: token, with: " ")
        }
        text = text.replacingOccurrences(of: "_", with: " ")
        let cleaned = text.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return cleaned
    }
}
