import Foundation
import Combine

/// 2.53 : un seul guide, observable, indexe par ch_id du portail.
/// Le volet de droite, le lecteur et le diag lisent la MEME table.
@MainActor
final class EpgLive: ObservableObject {

    static let shared = EpgLive()

    /// Index global (get_epg_info), cle = ch_id du portail.
    @Published private(set) var index: [String: [EpgProgramme]] = [:]

    /// Mesures du dernier chargement global, reprises dans le diag.
    @Published private(set) var mesuresIndex = EpgIndex.Mesures()

    /// Secours par chaine (get_short_epg), meme cle.
    @Published private(set) var courants: [String: EpgStore.Detail] = [:]

    /// Ce que le volet affiche vraiment.
    @Published var lecture: String = "rien"

    func indexExistant() -> [String: [EpgProgramme]]? {
        index.isEmpty ? nil : index
    }

    /// Charge l'index (disque < 30 min, sinon reseau). Priorite basse.
    func charger(source: SourceConfig, forcer: Bool = false) async {
        let (idx, mes) = await EpgIndex.charger(source: source, forcer: forcer)
        if !idx.isEmpty { index = idx }
        mesuresIndex = mes
        await Diagnostics.shared.epg(rapport(mes))
    }

    func rapport(_ mes: EpgIndex.Mesures) -> String {
        "guide global period \(mes.period) · \(mes.octets / 1024) Ko · reseau \(mes.reseauMs) ms · decodage \(mes.decodageMs) ms · \(mes.chaines) chaines · \(mes.programmes) prog · cles \(mes.premieresCles) · \(mes.depuisCache ? "disque" : mes.raison) · volet \(lecture)"
    }

    func publier(_ detail: EpgStore.Detail, cle: String) {
        courants[cle] = detail
        // 2.54 : le resultat par chaine alimente AUSSI l'index global,
        // pour que le volet de droite (qui lit index[ch_id]) affiche
        // exactement ce que le plein ecran affiche.
        if detail.ok, !detail.courant.isEmpty, let debut = detail.debut, let fin = detail.fin {
            let p = EpgProgramme(titre: detail.courant, debut: debut, fin: fin, brutDebut: detail.premierDebut, brutFin: detail.premierFin)
            var liste = index[cle] ?? []
            liste.removeAll { $0.titre == p.titre && $0.debut == p.debut }
            liste.append(p)
            liste.sort { $0.debut < $1.debut }
            index[cle] = liste
        }
    }

    func noteLecture(cle: String, titre: String) {
        lecture = titre.isEmpty ? "rien · cle lue \(cle) · trouve non" : "\(titre) · cle lue \(cle) · trouve oui"
    }
}
