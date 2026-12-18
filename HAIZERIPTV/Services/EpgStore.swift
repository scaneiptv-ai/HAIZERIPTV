import Foundation

/// Guide des programmes du direct, version legere.
///
/// Mesures sur ce portail (18/12) :
///   get_short_epg&ch_id=13847 -> 4 236 octets, programmes presents
///   get_short_epg&ch_id=79541 -> 9 octets, {"js":[]} : chaine sans guide
///   get_simple_data_table     -> 0 octet, meme avec ch_id + date + p
///   get_epg_info&period=6     -> 5,98 Mo, 1 059 chaines
///
/// Le guide complet (5,98 Mo) est abandonne : telecharge pendant la lecture, il
/// faisait tomber l'application. On interroge une seule chaine a la fois avec
/// `get_short_epg&ch_id` (quelques kilo-octets), avec un cache memoire de
/// 10 minutes.
enum EpgStore {

    private struct Entree {
        let courant: String
        let suivant: String
        let debut: Date?
        let fin: Date?
        let date: Date
    }

    private static var cache: [String: Entree] = [:]
    private static let verrou = NSLock()
    private static let validite: TimeInterval = 10 * 60

    static func maintenant(source: SourceConfig, canal: String) async -> (courant: String, suivant: String, debut: Date?, fin: Date?) {
        let cle = "\(source.id.uuidString)|\(canal)"
        verrou.lock()
        if let connu = cache[cle], Date().timeIntervalSince(connu.date) < validite {
            verrou.unlock()
            await Diagnostics.shared.epg("canal \(canal) : \(connu.courant) (memoire)")
            return (connu.courant, connu.suivant, connu.debut, connu.fin)
        }
        verrou.unlock()

        let debut = Date()
        let info = await StalkerService(source: source).epg(channelID: canal)
        let ms = Date().timeIntervalSince(debut) * 1000
        if info.current.isEmpty {
            await Diagnostics.shared.epg("canal \(canal) : aucune reponse du portail · \(Int(ms)) ms")
            return ("", "", nil, nil)
        }
        let entree = Entree(courant: info.current, suivant: info.next, debut: info.start, fin: info.end, date: Date())
        verrou.lock(); cache[cle] = entree; verrou.unlock()
        await Diagnostics.shared.epg("canal \(canal) : \(info.current) · suivant \(info.next) · \(Int(ms)) ms")
        return (info.current, info.next, info.start, info.end)
    }
}