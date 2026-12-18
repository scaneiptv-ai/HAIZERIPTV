import SwiftUI
import CryptoKit
import UIKit

/// Cache d'images en mémoire : sans lui, chaque déplacement du focus relançait
/// les requêtes des logos et des affiches (interface saccadée).
final class ImageStore {

    static let shared = ImageStore()

    private let cache = NSCache<NSString, UIImage>()
    private let session: URLSession

    private init() {
        cache.countLimit = 600
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.httpAdditionalHeaders = ["User-Agent": "HAIZER/2.4 tvOS"]
        session = URLSession(configuration: config)
    }

    func cached(_ url: String) -> UIImage? {
        cache.object(forKey: url as NSString)
    }

    /// Dossier disque des affiches, dans Caches (jamais Application Support).
    private static let diskFolder: URL? = {
        guard let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let dir = base.appendingPathComponent("Images", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    /// Nom de fichier = empreinte de l'URL COMPLÈTE : jamais la position,
    /// jamais le nom du film, jamais le seul nom de fichier distant.
    private static func diskURL(_ url: String) -> URL? {
        guard let folder = diskFolder, let data = url.data(using: .utf8) else { return nil }
        let empreinte = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent(empreinte + ".img")
    }

    func image(_ url: String) async -> UIImage? {
        guard !url.isEmpty else { return nil }
        if let hit = cached(url) { return hit }
        if let fichier = Self.diskURL(url), let data = try? Data(contentsOf: fichier),
           let disque = UIImage(data: data) {
            cache.setObject(disque, forKey: url as NSString)
            return disque
        }
        guard let link = URL(string: url) else { return nil }
        guard let (data, _) = try? await session.data(from: link) else { return nil }
        guard let image = UIImage(data: data) else { return nil }
        cache.setObject(image, forKey: url as NSString)
        if let fichier = Self.diskURL(url) { try? data.write(to: fichier, options: .atomic) }
        return image
    }
}

struct RemoteImage: View {

    let url: String
    var contentMode: ContentMode = .fit
    var padding: CGFloat = 0

    @State private var image: UIImage? = nil

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .padding(padding)
            } else {
                Color.clear
            }
        }
        .onAppear {
            if image == nil { image = ImageStore.shared.cached(url) }
        }
        // A1/A2 : dès que l'URL change, l'affiche précédente disparaît
        // immédiatement, et une réponse qui n'est plus celle de l'URL
        // courante est jetée.
        .onChange(of: url) { nouvelle in
            image = ImageStore.shared.cached(nouvelle)
        }
        .task(id: url) {
            let cible = url
            let chargee = await ImageStore.shared.image(cible)
            guard cible == url else { return }
            image = chargee
        }
    }
}
