import SwiftUI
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

    func image(_ url: String) async -> UIImage? {
        guard !url.isEmpty else { return nil }
        if let hit = cached(url) { return hit }
        guard let link = URL(string: url) else { return nil }
        guard let (data, _) = try? await session.data(from: link) else { return nil }
        guard let image = UIImage(data: data) else { return nil }
        cache.setObject(image, forKey: url as NSString)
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
        .id(url)
        .onAppear {
            if image == nil { image = ImageStore.shared.cached(url) }
        }
        .task(id: url) {
            if image == nil {
                image = await ImageStore.shared.image(url)
            }
        }
    }
}
