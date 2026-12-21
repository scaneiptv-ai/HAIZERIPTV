import Foundation
import Compression

/// Une réplique de sous-titre : début / fin en secondes, texte.
struct SubtitleCue: Identifiable, Hashable {
    let id: Int
    let start: Double
    let end: Double
    let text: String
}

/// Résultat de recherche OpenSubtitles.
struct SubtitleSearchResult: Identifiable, Hashable {
    let id: String
    let name: String
    let language: String
    let url: String
    let format: String
}

enum SubtitleError: LocalizedError {
    case adresseInvalide
    case reseau(String)
    case illisible
    case introuvable

    var errorDescription: String? {
        switch self {
        case .adresseInvalide: return "Adresse de sous-titres invalide"
        case .reseau(let message): return message
        case .illisible: return "Fichier de sous-titres illisible"
        case .introuvable: return "Aucun sous-titre trouvé"
        }
    }
}

/// 2.84 : chargement de sous-titres externes (.srt / .vtt), découpage en
/// répliques et recherche / téléchargement OpenSubtitles.
enum SubtitleService {

    // MARK: Chargement d'une adresse

    /// Charge un fichier .srt ou .vtt depuis une URL (http, https, fichier).
    static func load(from raw: String) async throws -> [SubtitleCue] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw SubtitleError.adresseInvalide }
        let url: URL?
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            url = URL(string: trimmed)
        } else {
            url = URL(string: trimmed) ?? URL(fileURLWithPath: trimmed)
        }
        guard let url else { throw SubtitleError.adresseInvalide }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("HAIZER IPTV+ v1.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw SubtitleError.reseau("Téléchargement refusé (\(http.statusCode))")
        }
        let texte = decodeText(gunzipIfNeeded(data))
        let cues = parse(texte)
        guard !cues.isEmpty else { throw SubtitleError.illisible }
        return cues
    }

    // MARK: OpenSubtitles

    /// Recherche sur l'API publique historique d'OpenSubtitles (français + anglais).
    static func searchOpenSubtitles(query: String) async throws -> [SubtitleSearchResult] {
        let propre = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !propre.isEmpty else { return [] }
        let autorise = CharacterSet.urlPathAllowed
        guard let encode = propre.addingPercentEncoding(withAllowedCharacters: autorise) else {
            throw SubtitleError.adresseInvalide
        }
        let adresse = "https://rest.opensubtitles.org/search/query-\(encode)/sublanguageid-fre,eng"
        guard let url = URL(string: adresse) else { throw SubtitleError.adresseInvalide }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("TemporaryUserAgent", forHTTPHeaderField: "X-User-Agent")
        request.setValue("HAIZER IPTV+ v1.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw SubtitleError.reseau("OpenSubtitles a répondu \(http.statusCode)")
        }
        let json = try? JSONSerialization.jsonObject(with: data)
        guard let liste = json as? [[String: Any]] else { return [] }
        var resultats: [SubtitleSearchResult] = []
        var vus = Set<String>()
        for entree in liste {
            guard let lien = entree["SubDownloadLink"] as? String, !lien.isEmpty else { continue }
            guard vus.insert(lien).inserted else { continue }
            let nom = (entree["MovieReleaseName"] as? String)
                ?? (entree["SubFileName"] as? String)
                ?? "Sous-titres"
            let langue = (entree["SubLanguageID"] as? String) ?? ""
            let format = (entree["SubFormat"] as? String) ?? ""
            resultats.append(SubtitleSearchResult(id: lien, name: nom, language: langue, url: lien, format: format))
            if resultats.count >= 20 { break }
        }
        return resultats
    }

    /// Télécharge un résultat OpenSubtitles et le convertit en répliques.
    static func downloadOpenSubtitles(_ result: SubtitleSearchResult) async throws -> [SubtitleCue] {
        guard let url = URL(string: result.url) else { throw SubtitleError.adresseInvalide }
        var request = URLRequest(url: url)
        request.timeoutInterval = 25
        request.setValue("TemporaryUserAgent", forHTTPHeaderField: "X-User-Agent")
        request.setValue("HAIZER IPTV+ v1.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw SubtitleError.reseau("Téléchargement refusé (\(http.statusCode))")
        }
        let texte = decodeText(gunzipIfNeeded(data))
        let cues = parse(texte)
        guard !cues.isEmpty else { throw SubtitleError.illisible }
        return cues
    }

    // MARK: Décodage / décompression

    static func decodeText(_ data: Data) -> String {
        if data.count >= 3, data[data.startIndex] == 0xEF,
           data[data.startIndex + 1] == 0xBB, data[data.startIndex + 2] == 0xBF {
            return String(decoding: data.dropFirst(3), as: UTF8.self)
        }
        if let utf8 = String(data: data, encoding: .utf8) { return utf8 }
        if let cp = String(data: data, encoding: .windowsCP1252) { return cp }
        if let latin = String(data: data, encoding: .isoLatin1) { return latin }
        return String(decoding: data, as: UTF8.self)
    }

    /// Les fichiers .srt d'OpenSubtitles sont souvent compressés en gzip.
    static func gunzipIfNeeded(_ data: Data) -> Data {
        let octets = [UInt8](data)
        guard octets.count > 18, octets[0] == 0x1F, octets[1] == 0x8B, octets[2] == 0x08 else {
            return data
        }
        let flags = octets[3]
        var offset = 10
        if flags & 0x04 != 0 { // FEXTRA
            guard offset + 2 <= octets.count else { return data }
            let taille = Int(octets[offset]) | (Int(octets[offset + 1]) << 8)
            offset += 2 + taille
        }
        if flags & 0x08 != 0 { // FNAME
            while offset < octets.count, octets[offset] != 0 { offset += 1 }
            offset += 1
        }
        if flags & 0x10 != 0 { // FCOMMENT
            while offset < octets.count, octets[offset] != 0 { offset += 1 }
            offset += 1
        }
        if flags & 0x02 != 0 { offset += 2 } // FHCRC
        guard offset + 8 <= octets.count else { return data }
        let flux = Array(octets[offset..<(octets.count - 8)])
        guard let decompresse = inflate(flux), !decompresse.isEmpty else { return data }
        return decompresse
    }

    /// Décompression DEFLATE brute (flux gzip sans en-tête) via Compression.
    private static func inflate(_ input: [UInt8]) -> Data? {
        let stream = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { stream.deallocate() }
        let initStatus = compression_stream_init(stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB)
        guard initStatus == COMPRESSION_STATUS_OK else { return nil }
        defer { compression_stream_destroy(stream) }
        let capacity = 64 * 1024
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
        defer { buffer.deallocate() }
        var output = Data()
        let resultat: Data? = input.withUnsafeBufferPointer { entree in
            guard let base = entree.baseAddress else { return nil }
            stream.pointee.src_ptr = base
            stream.pointee.src_size = entree.count
            var status = COMPRESSION_STATUS_OK
            repeat {
                stream.pointee.dst_ptr = buffer
                stream.pointee.dst_size = capacity
                status = compression_stream_process(stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                if status == COMPRESSION_STATUS_ERROR { return nil }
                let produit = capacity - stream.pointee.dst_size
                if produit > 0 { output.append(buffer, count: produit) }
            } while status == COMPRESSION_STATUS_OK
            return output
        }
        return resultat
    }

    // MARK: Parseur SRT / WebVTT

    private static let regexTemps: NSRegularExpression? = {
        let motif = "(\\d{1,3}):(\\d{2}):(\\d{2})[,.](\\d{1,3})\\s*-->\\s*(\\d{1,3}):(\\d{2}):(\\d{2})[,.](\\d{1,3})"
        return try? NSRegularExpression(pattern: motif)
    }()

    private static let regexBalises: NSRegularExpression? = {
        try? NSRegularExpression(pattern: "<[^>]+>")
    }()

    static func parse(_ raw: String) -> [SubtitleCue] {
        let normalise = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let blocs = normalise.components(separatedBy: "\n\n")
        var cues: [SubtitleCue] = []
        var identifiant = 0
        for bloc in blocs {
            let lignes = bloc.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            guard let indexTemps = lignes.firstIndex(where: { $0.contains("-->") }) else { continue }
            let ligneTemps = lignes[indexTemps]
            guard let (debut, fin) = analyserTemps(ligneTemps) else { continue }
            let texteBrut = lignes[(indexTemps + 1)...]
                .filter { !$0.isEmpty }
                .joined(separator: "\n")
            let texte = nettoyer(texteBrut)
            guard !texte.isEmpty, fin > debut else { continue }
            cues.append(SubtitleCue(id: identifiant, start: debut, end: fin, text: texte))
            identifiant += 1
        }
        return cues.sorted { $0.start < $1.start }
    }

    private static func analyserTemps(_ ligne: String) -> (Double, Double)? {
        guard let regex = regexTemps else { return nil }
        let plage = NSRange(ligne.startIndex..., in: ligne)
        guard let m = regex.firstMatch(in: ligne, options: [], range: plage) else { return nil }
        func valeur(_ groupe: Int) -> Double? {
            guard let r = Range(m.range(at: groupe), in: ligne) else { return nil }
            return Double(ligne[r])
        }
        guard let h1 = valeur(1), let m1 = valeur(2), let s1 = valeur(3), let ms1 = valeur(4),
              let h2 = valeur(5), let m2 = valeur(6), let s2 = valeur(7), let ms2 = valeur(8) else { return nil }
        let debut = h1 * 3600 + m1 * 60 + s1 + ms1 / 1000
        let fin = h2 * 3600 + m2 * 60 + s2 + ms2 / 1000
        return (debut, fin)
    }

    private static func nettoyer(_ texte: String) -> String {
        var propre = texte
        if let regex = regexBalises {
            let plage = NSRange(propre.startIndex..., in: propre)
            propre = regex.stringByReplacingMatches(in: propre, options: [], range: plage, withTemplate: "")
        }
        propre = propre
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
        return propre.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
