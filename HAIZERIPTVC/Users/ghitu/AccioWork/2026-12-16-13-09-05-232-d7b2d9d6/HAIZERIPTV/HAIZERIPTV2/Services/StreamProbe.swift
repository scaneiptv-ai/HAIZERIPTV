import Foundation

/// Vérifie qu'une adresse de flux répond vraiment, et **quel format** elle sert.
///
/// Les panneaux IPTV annoncent souvent un conteneur faux : un film annoncé en
/// `.mp4` alors que le serveur envoie du Matroska (`.mkv`), ou un direct annoncé
/// en `.m3u8` alors qu'il n'existe qu'en `.ts`. Sans le savoir, AVPlayer ouvre
/// l'adresse, échoue, et l'écran affiche « Cannot Open » sans explication.
///
/// En lisant les premiers octets de la réponse, on sait à quoi on a affaire :
/// - `#EXTM3U`      -> playlist HLS (le lecteur gère)
/// - octet 0x47     -> flux MPEG-TS (le lecteur gère)
/// - « ftyp »       -> fichier MP4/MOV (le lecteur gère)
/// - 1A 45 DF A3    -> Matroska (l'Apple TV ne sait pas décoder : message clair)
enum StreamProbe {

    enum Format: Equatable {
        case hls, ts, mp4, matroska, other, unknown

        var isPlayable: Bool { self != .matroska }

        var label: String {
            switch self {
            case .hls: return "HLS"
            case .ts: return "MPEG-TS"
            case .mp4: return "MP4"
            case .matroska: return "MKV"
            case .other: return "inconnu"
            case .unknown: return "inconnu"
            }
        }
    }

    enum Outcome: Equatable {
        case playable
        case rejected(Int)
        case unknown

        var isPlayable: Bool { self == .playable }

        var code: Int? {
            if case .rejected(let value) = self, value > 0 { return value }
            return nil
        }
    }

    struct Result {
        var address: String
        var outcome: Outcome
        var format: Format

        var usable: Bool { outcome.isPlayable && format.isPlayable }
    }

    /// Même identité que celle envoyée au lecteur : si la sonde passe et que le
    /// lecteur échoue, ce ne doit pas venir d'un en-tête différent.
    static let headers: [String: String] = [
        "User-Agent": "VLC/3.0.20 LibVLC/3.0.20",
        "Accept": "*/*"
    ]

    static func probe(_ address: String, timeout: TimeInterval = 4) async -> Result {
        guard let url = URL(string: address), let scheme = url.scheme,
              scheme.lowercased() == "http" || scheme.lowercased() == "https" else {
            return Result(address: address, outcome: .rejected(0), format: .unknown)
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("bytes=0-511", forHTTPHeaderField: "Range")
        for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }

        do {
            // Lecture de quelques octets seulement : un flux .ts ne se termine
            // jamais, il ne faut surtout pas télécharger la réponse entière.
            let (bytes, response) = try await Http.session.bytes(for: request)
            guard let http = response as? HTTPURLResponse else {
                return Result(address: address, outcome: .unknown, format: .unknown)
            }
            let code = http.statusCode
            if code == 401 || code == 403 || code == 404 || code == 410 || code >= 500 {
                return Result(address: address, outcome: .rejected(code), format: .unknown)
            }
            guard (200...299).contains(code) else {
                return Result(address: address, outcome: .unknown, format: .unknown)
            }
            let type = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            if type.contains("text/html") {
                // Page d'erreur renvoyée avec un code 200 : refus déguisé.
                return Result(address: address, outcome: .rejected(code), format: .unknown)
            }

            var head: [UInt8] = []
            head.reserveCapacity(512)
            for try await byte in bytes {
                head.append(byte)
                if head.count >= 512 { break }
            }
            if head.isEmpty, http.expectedContentLength == 0 {
                return Result(address: address, outcome: .rejected(code), format: .unknown)
            }
            return Result(address: address, outcome: .playable, format: detect(head, mime: type))
        } catch {
            // Délai, DNS, TLS : on ne condamne pas l'adresse, le lecteur jugera.
            return Result(address: address, outcome: .unknown, format: .unknown)
        }
    }

    /// Reconnaît le conteneur sur les premiers octets.
    static func detect(_ head: [UInt8], mime: String = "") -> Format {
        guard !head.isEmpty else { return .unknown }
        // Certains serveurs commencent par des blancs avant #EXTM3U.
        let start = head.firstIndex { $0 != 0x20 && $0 != 0x0A && $0 != 0x0D && $0 != 0x09 } ?? 0
        let trimmed = Array(head[start...])
        guard !trimmed.isEmpty else { return .unknown }
        if trimmed.count >= 7 {
            let magic = String(decoding: trimmed.prefix(7), as: UTF8.self)
            if magic == "#EXTM3U" { return .hls }
        }
        if mime.contains("mpegurl") { return .hls }
        if trimmed.count >= 4, trimmed[0] == 0x1A, trimmed[1] == 0x45,
           trimmed[2] == 0xDF, trimmed[3] == 0xA3 {
            return .matroska
        }
        if trimmed[0] == 0x47 {
            // Un vrai transport stream a un octet de synchronisation tous les 188.
            if trimmed.count > 188 {
                if trimmed[188] == 0x47 { return .ts }
            } else {
                return .ts
            }
        }
        if trimmed.count >= 8 {
            let box = String(decoding: trimmed[4..<8], as: UTF8.self)
            if box == "ftyp" { return .mp4 }
        }
        if mime.contains("mp4") { return .mp4 }
        if mime.contains("matroska") || mime.contains("x-mkv") { return .matroska }
        if mime.contains("mp2t") { return .ts }
        return .other
    }

    /// Interroge plusieurs adresses en parallèle et renvoie les verdicts dans
    /// l'ordre d'origine. Un seul délai au total, pas un par adresse.
    static func scan(_ addresses: [String], timeout: TimeInterval = 4) async -> [Result] {
        guard !addresses.isEmpty else { return [] }
        if addresses.count == 1 { return [await probe(addresses[0], timeout: timeout)] }
        var results = [Result?](repeating: nil, count: addresses.count)
        await withTaskGroup(of: (Int, Result).self) { group in
            for (index, address) in addresses.enumerated() {
                group.addTask {
                    (index, await probe(address, timeout: timeout))
                }
            }
            for await (index, result) in group where index < results.count {
                results[index] = result
            }
        }
        return addresses.indices.compactMap { results[$0] }
    }
}
