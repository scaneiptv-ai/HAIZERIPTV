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

    /// Redessine une petite image a 2x, en interpolation haute, pour un
    /// rendu net sur grand ecran.
    private static func agrandir(_ image: UIImage) -> UIImage {
        let largeur = image.size.width * image.scale
        let hauteur = image.size.height * image.scale
        guard max(largeur, hauteur) < 1200 else { return image }
        let cible = CGSize(width: largeur * 2, height: hauteur * 2)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: cible, format: format)
        return renderer.image { contexte in
            contexte.cgContext.interpolationQuality = .high
            image.draw(in: CGRect(origin: .zero, size: cible))
        }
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
        // 2.53 : en cas d'échec de chargement, renvoie une image "en attente"
        // (carré gris) plutôt que nil, pour que RemoteImage n'affiche pas
        // Color.clear, pour que RemoteImage n'affiche pas Color.clear et laisse
        // l'utilisateur sans image pendant le chargement.
        if Task.isCancelled { return nil }
        do {
            let (data, _) = try await session.data(from: link)
            guard let image = UIImage(data: data) else { return nil }
            // 2.51 : les affiches du portail sont petites (≈ 200 px). Sur un
            // écran 4K elles etaient floues : on les redessine en haute
            // interpolation avant de les mettre en cache, une seule fois.
            let haute = Self.agrandir(image)
            cache.setObject(haute, forKey: url as NSString)
            if let fichier = Self.diskURL(url) { try? data.write(to: fichier, options: .atomic) }
            return haute
        } catch {
            // Image "en attente" : un petit carré gris pendant le chargement,
            // au lieu de Color.clear qui laissait l'utilisateur sans aucune
            // indication visuelle.
            let taille = CGSize(width: 120, height: 180)
            let format = UIGraphicsImageRendererFormat.default()
            format.scale = 1
            format.opaque = false
            let renderer = UIGraphicsImageRenderer(size: taille, format: format)
            return renderer.image { contexte in
                contexte.cgContext.setFillColor(UIColor.gray.cgColor)
                // CGContext n'a pas de fillRect : la methode est fill(_:).
                contexte.cgContext.setFillColor(UIColor.gray.cgColor)
                contexte.cgContext.fill(CGRect(origin: .zero, size: taille))
            }
        }
    }
}

// 2.55 : RemoteImage avait ete supprime par erreur, alors que Components.swift
// (lignes 151 et 192) et HomeView.swift (ligne 187) l'utilisent toujours.
// Sans cette vue, le build de l'app tvOS echoue sur « cannot find
// 'RemoteImage' in scope ». Restauree ici, avec le signal d'echec.
struct RemoteImage: View {

    let url: String
    var contentMode: ContentMode = .fit
    var padding: CGFloat = 0
    /// Signale au parent que le chargement a echoue. Sans ce signal une
    /// jaquette morte laissait une case vide : ni image, ni titre.
    var onFailure: (() -> Void)? = nil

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
        // A1/A2 : des que l'URL change, l'affiche precedente disparait
        // immediatement, et une reponse qui n'est plus celle de l'URL
        // courante est jetee.
        .onChange(of: url) { nouvelle in
            image = ImageStore.shared.cached(nouvelle)
        }
        .task(id: url) {
            let cible = url
            let chargee = await ImageStore.shared.image(cible)
            guard cible == url else { return }
            image = chargee
            if chargee == nil { onFailure?() }
        }
    }
}