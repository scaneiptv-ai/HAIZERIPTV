import Foundation
import Combine

/// 2.53 : un seul cache de guide, observable, indexe par le ch_id du portail.
/// Le volet de droite ET le diag lisent exactement la meme table.
@MainActor
final class EpgLive: ObservableObject {

    static let shared = EpgLive()

    /// Guide par ch_id (« 443 »), jamais par numero ni par identifiant interne.
    @Published var courants: [String: EpgStore.Detail] = [:]

    /// Ce que le volet de droite affiche reellement, avec la cle lue.
    @Published var lecture: String = "rien"

    func publier(_ detail: EpgStore.Detail, cle: String) {
        courants[cle] = detail
    }

    func noteLecture(cle: String, titre: String) {
        lecture = titre.isEmpty ? "rien · cle lue \(cle) · trouve non" : "\(titre) · cle lue \(cle) · trouve oui"
    }
}