import Foundation

/// Vérifie qu'une adresse de flux répond vraiment avant de la confier au lecteur.
///
/// Les panneaux IPTV annoncent souvent un conteneur faux (film annoncé en .mp4
/// mais servi en .mkv, direct annoncé en .m3u8 mais servi en .ts). Sans
/// vérification, AVPlayer ouvre l'adresse, échoue, et l'écran affiche
/// « Lecture impossible » sans dire pourquoi.
/// En interrogeant l'adresse d'abord, on choisit la bonne du premier coup et on
/// peut afficher un message utile quand aucune ne répond.
enum StreamProbe {

    enum Outcome {
        case playable
        case rejected(Int)
        case unknown

        var isPlayable: Bool {
            if case .playable = self { return true }
            return false
        }

        /// Code HTTP à afficher, 0 si l'adresse est simplement invalide.
        var code: Int? {
            if case .rejected(let value) = self, value > 0 { return value }
            return nil
        }
    }

    /// Requête courte (2 Ko) : on ne veut que le code HTTP et le type de contenu.
    static func check(_ address: String, timeout: TimeInterval = 4) async -> Outcome {
        guard let url = URL(string: address), let scheme = url.scheme,
              scheme.lowercased() == "http" || scheme.lowercased() == "https" else {
            return .rejected(0)
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("bytes=0-2047", forHTTPHeaderField: "Range")
        request.setValue("VLC/3.0.20 LibVLC/3.0.20", forHTTPHeaderField: "User-Agent")

        do {
            // Lecture de quelques octets seulement : un flux .ts ne se termine
            // jamais, il ne faut donc surtout pas télécharger la réponse.
            let (bytes, response) = try await Http.session.bytes(for: request)
            guard let http = response as? HTTPURLResponse else { return .unknown }
            let code = http.statusCode
            // Refus explicite : compte suspendu, flux retiré, identifiants faux.
            if code == 401 || code == 403 || code == 404 || code == 410 || code >= 500 {
                return .rejected(code)
            }
            guard (200...299).contains(code) else { return .unknown }
            let type = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            // Page d'erreur HTML renvoyée avec un code 200 : refus déguisé.
            if type.contains("text/html") { return .rejected(code) }

            var received = 0
            for try await _ in bytes {
                received += 1
                if received >= 256 { break }
            }
            if received > 0 || http.expectedContentLength > 0 { return .playable }
            return .rejected(code)
        } catch {
            // Délai, DNS, TLS : on ne condamne pas l'adresse, on la laisse juger au lecteur.
            return .unknown
        }
    }

    /// Interroge plusieurs adresses en parallèle et renvoie l'indice de la
    /// première qui répond (l'ordre d'origine départage les réussites).
    /// Durée totale : un seul délai, pas un par adresse.
    static func firstPlayable(_ addresses: [String], timeout: TimeInterval = 4) async -> Int? {
        guard !addresses.isEmpty else { return nil }
        if addresses.count == 1 {
            return (await check(addresses[0], timeout: timeout)).isPlayable ? 0 : nil
        }
        return await withTaskGroup(of: (Int, Bool).self) { group in
            for (index, address) in addresses.enumerated() {
                group.addTask {
                    let outcome = await check(address, timeout: timeout)
                    return (index, outcome.isPlayable)
                }
            }
            var best: Int? = nil
            for await (index, ok) in group {
                guard ok else { continue }
                // L'adresse annoncée par le panneau répond : inutile d'attendre
                // les autres, on rend la main tout de suite (zapping immédiat).
                if index == 0 {
                    group.cancelAll()
                    return 0
                }
                if let current = best {
                    if index < current { best = index }
                } else {
                    best = index
                }
            }
            return best
        }
    }
}
