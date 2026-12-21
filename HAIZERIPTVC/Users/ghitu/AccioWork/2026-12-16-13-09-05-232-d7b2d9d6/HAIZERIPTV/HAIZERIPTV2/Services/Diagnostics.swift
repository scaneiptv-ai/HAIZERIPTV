import Foundation
import SwiftUI

/// Mesures affichées en permanence à l'écran (build de diagnostic).
///
/// Objectif : lire directement sur la TV — et donc sur une capture d'écran —
/// ce qui prend du temps. Trois questions à trancher :
///
/// 1. le démarrage : relecture du catalogue local, filtres, ou attente réseau ?
/// 2. le zapping : temps de résolution du lien, temps d'ouverture du flux,
///    temps de la première image, et combien de mises en tampon ensuite ;
/// 3. la VOD : le portail rend-il vraiment zéro film, ou est-ce la demande
///    qui est mal formée (genre, action, point d'entrée) ?
///
/// Rien ici ne modifie la lecture : uniquement des mesures et du texte.
@MainActor
final class Diagnostics: ObservableObject {

    static let shared = Diagnostics()

    /// Toutes les lignes affichées, dans l'ordre.
    @Published private(set) var lines: [String] = []

    let version = "2.55"

    private var launch = Date()
    private var zapStart: Date?
    private var zapResolvedAt: Date?
    private var zapDone = false
    private var zapNumber = 0
    private var bufferEvents = 0
    private var lastBufferAt: Date?
    /// Vrai quand le dernier zap a utilisé un lien préchargé.
    private var lienPrecharge = false

    private var portalLine = "portail : —"
    private var bootLine = "demarrage : —"
    private var cacheLine = "cache local : —"
    private var filterLine = "filtres : —"
    private var catalogLine = "catalogue : —"
    private var syncLine = "sync : —"
    private var vodLine = "vod : —"
    /// Dernière page reçue : numéro, temps, taille, titres, total.
    private var pageLine = "page : —"
    /// Chargement du direct : réseau, décodage, groupement, taille, gzip.
    private var liveLine = "live : —"
    /// Les requêtes d'ouverture d'une catégorie VOD/séries.
    private var catLine = "cat : —"
    private var openLine = "ouverture : —"
    /// D1 : cinq derniers événements du lecteur.
    private var journalLine = "journal : —"
    /// D4 : âge du lien et hôte du flux.
    private var linkLine = "lien : —"
    /// F9 : reprise de lecture.
    private var resumeLine = "reprise : —"
    /// D5 : compteur de reprises automatiques du direct.
    private var autoLine = "reprise auto : 0/3"
    /// D7 : état réel du préchargement de liens.
    private var progressLine = "reprise stockage : —"
    /// B8 : ce que le filtre pays a garde, ecarte, ou n'a pas reconnu.
    private var paysLine = "filtre pays : —"
    /// 2.51 : ordre du serveur, compteurs d'accueil, etat du menu lecture.
    private var orderLine = "ordre : —"
    private var accueilLine = "accueil : —"
    private var menuLine = "menu : —"
    private var epgLine = "epg : —"
    private var ouvertureLine = "live ouverture : —"
    private var prefetchNoteText = "aucun envoi"
    private var prefetchSends = 0

    var prefetchState: String {
        let actif = UserDefaults.standard.object(forKey: "prefetchLinks") == nil
            || UserDefaults.standard.bool(forKey: "prefetchLinks")
        return actif ? "ON (\(prefetchSends) lien(s) · \(prefetchNoteText))" : "OFF"
    }

    func prefetchNote(_ texte: String) {
        prefetchNoteText = texte
        rebuild()
    }

    func prefetchSent() {
        prefetchSends += 1
        prefetchNoteText = "lien obtenu"
        rebuild()
    }

    func countryFilter(_ text: String) {
        paysLine = "filtre pays : " + text
        rebuild()
    }

    func progress(kb: Double, entries: Int, error: String?) {
        let taille = String(format: "%.1f Ko", kb)
        progressLine = "reprise stockage : \(taille) · \(entries) entree(s) · erreur \(error ?? "aucune")"
        rebuild()
    }

    func autoResume(_ n: Int, max maximum: Int) {
        autoLine = "reprise auto : \(n)/\(maximum)"
        rebuild()
    }
    private var journalStart = Date()
    private var journal: [String] = []
    /// Ouverture d'une catégorie : t1 et écart focus → clic.
    /// Ouverture d'une catégorie : t1 et écart focus → clic.
    private var zapLine = "zap : —"
    private var playLine = "lecture : —"
    /// État du fichier de catalogue sur le disque : taille, âge, et surtout la
    /// réponse du disque à la dernière écriture. Une écriture refusée passait
    /// inaperçue et le catalogue repartait de zéro à chaque lancement.
    private var diskLine = "disque : —"

    // MARK: Cycle de vie

    func boot() {
        launch = Date()
        rebuild()
    }

    /// Millisecondes écoulées depuis le démarrage.
    func ms() -> Double { Date().timeIntervalSince(launch) * 1000 }

    // MARK: Démarrage

    func uiReady() {
        bootLine = String(format: "interface prete : %.0f ms", ms())
        rebuild()
    }

    func cache(ms duration: Double, count: Int) {
        let lecture = CatalogCache.lastReadMs
        let decodage = CatalogCache.lastDecodeMs
        cacheLine = String(format: "cache local : %.0f ms (lecture %.0f · decodage %.0f) · %d contenus",
                           duration, lecture, decodage, count)
        rebuild()
    }

    func filters(ms duration: Double, kept: Int, total: Int) {
        filterLine = String(format: "filtres : %.0f ms · %d/%d gardes", duration, kept, total)
        rebuild()
    }

    /// Filtrage évité : le résultat de la session précédente a été relu.
    func filtersCached(_ count: Int) {
        filterLine = "filtres : 0 ms (resultat deja filtre · \(count) contenus)"
        rebuild()
    }

    /// Le lien de la chaîne venait du préchargement (aucun `create_link`).
    func zapPrefetched(_ oui: Bool) {
        lienPrecharge = oui
    }

    func catalog(live: Int, vod: Int, series: Int, source: String) {
        let name = source.count > 22 ? String(source.prefix(22)) : source
        catalogLine = "catalogue : \(live) live · \(vod) vod · \(series) ser · \(name)"
        rebuild()
    }

    func sync(_ text: String) {
        syncLine = "sync : " + text
        rebuild()
    }

    func disk(_ text: String) {
        guard diskLine != "disque : " + text else { return }
        diskLine = "disque : " + text
        rebuild()
    }

    // MARK: Portail et VOD

    func portal(host: String, mac: String, endpoint: String) {
        let ep = endpoint.replacingOccurrences(of: "http://", with: "")
            .replacingOccurrences(of: "https://", with: "")
        let short = ep.count > 26 ? String(ep.prefix(26)) : ep
        portalLine = "portail : \(host) · \(mac) · \(short)"
        rebuild()
    }

    func live(_ text: String) {
        liveLine = "live : " + text
        rebuild()
    }

    func logPlayback(_ text: String) {
        if journal.isEmpty { journalStart = Date() }
        let ecoule = Date().timeIntervalSince(journalStart)
        let heure = Self.heure.string(from: Date())
        journal.append(String(format: "%@ +%.0fs %@", heure, ecoule, text))
        if journal.count > 6 { journal.removeFirst(journal.count - 6) }
        journalLine = "journal : " + journal.joined(separator: " | ")
        rebuild()
    }

    func order(_ text: String) {
        orderLine = "ordre : \(text)"
        rebuild()
    }

    func home(_ text: String) {
        accueilLine = "accueil : \(text)"
        rebuild()
    }

    /// 2.51 : tout ce qui concerne le guide des programmes, pour voir ou ca
    /// bloque (session, requete, chaine absente, programme trouve).
    func ouverture(_ text: String) {
        ouvertureLine = "live ouverture : \(text)"
        rebuild()
    }

    func epg(_ text: String) {
        epgLine = "epg : \(text)"
        rebuild()
    }

    func menu(_ text: String) {
        menuLine = "menu : \(text)"
        rebuild()
    }

    func resume(_ text: String) {
        resumeLine = "reprise : " + text
        rebuild()
    }

    func link(age: Double?, host: String) {
        let ageTexte = age.map { String(format: "%.0f s", $0) } ?? "—"
        linkLine = "lien : age \(ageTexte) · hote \(host.isEmpty ? "—" : host)"
        rebuild()
    }

    private static let heure: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    func open(_ text: String) {
        openLine = "ouverture : " + text
        rebuild()
    }

    func cat(_ text: String) {
        catLine = "cat : " + text
        rebuild()
    }

    /// 3a : rapport des categories films / series.
    func catalogPage(_ text: String) {
        pageLine = "categories : \(text)"
        rebuild()
    }

    func page(_ text: String) {
        pageLine = "page : " + text
        rebuild()
    }

    func vod(_ text: String) {
        vodLine = "vod : " + text
        rebuild()
    }

    // MARK: Zapping et lecture

    func zapBegin(_ name: String) {
        zapStart = Date()
        zapResolvedAt = nil
        zapDone = false
        zapLine = "zap #\(zapNumber + 1) : \(name.prefix(18)) · resolution..."
        rebuild()
    }

    func zapResolved() {
        guard let start = zapStart else { return }
        zapResolvedAt = Date()
        let seconds = Date().timeIntervalSince(start)
        zapLine = String(format: "zap #%d : lien %.2fs · ouverture...", zapNumber + 1, seconds)
        rebuild()
    }

    /// Première image affichée : c'est le temps réellement ressenti.
    func zapPlaying() {
        guard let start = zapStart, !zapDone else { return }
        zapDone = true
        zapNumber += 1
        let total = Date().timeIntervalSince(start)
        let resolve = zapResolvedAt.map { Date().timeIntervalSince($0) } ?? 0
        let origine = lienPrecharge ? "lien precharge" : "lien portail"
        lienPrecharge = false
        zapLine = String(format: "zap #%d : image %.2fs (lien %.2fs + flux %.2fs) · %@",
                         zapNumber, total, total - resolve, resolve, origine)
        rebuild()
    }

    /// Une mise en tampon de plus : sur un direct, c'est le symptôme à compter.
    func bufferEvent() {
        let now = Date()
        if let last = lastBufferAt, now.timeIntervalSince(last) < 1.5 { return }
        lastBufferAt = now
        bufferEvents += 1
        playLine = "lecture : \(bufferEvents) mise(s) en tampon · cache VLC \(VLCEngine.liveCaching) ms (\(VLCEngine.raison)) · liens 60 s \(StalkerService.linksLast60) · prechargement \(prefetchState)"
        rebuild()
    }

    func playing() {
        playLine = "lecture : stable · \(bufferEvents) mise(s) en tampon · cache VLC \(VLCEngine.liveCaching) ms (\(VLCEngine.raison)) · liens 60 s \(StalkerService.linksLast60) · prechargement \(prefetchState)"
        rebuild()
    }

    // MARK: Affichage

    private func rebuild() {
        var out = ["DIAG \(version)"]
        out.append(bootLine)
        out.append(cacheLine)
        out.append(filterLine)
        out.append(catalogLine)
        out.append(portalLine)
        out.append(syncLine)
        out.append(diskLine)
        out.append(vodLine)
        out.append(liveLine)
        out.append(catLine)
        out.append(openLine)
        out.append(journalLine)
        out.append(linkLine)
        out.append(resumeLine)
        out.append(autoLine)
        out.append(progressLine)
        out.append(paysLine)
        out.append(orderLine)
        out.append(accueilLine)
        out.append(menuLine)
        out.append(epgLine)
        out.append(ouvertureLine)
        out.append(pageLine)
        out.append(zapLine)
        out.append(playLine)
        lines = out
    }
}







