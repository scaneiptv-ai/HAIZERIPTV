import SwiftUI

/// Gestion des sources HAIZER IPTV 2 — affichee dans la zone de contenu,
/// donc au-dessus des tuiles.
///
/// Tout est bouton natif : le bouton OK de la telecommande est traite par
/// tvOS lui-meme (aucun geste bricole). Le moteur reste celui de la v1 :
/// `SettingsStore.upsert` / `deleteSource` / `activate` puis
/// `AppModel.load(...)`, exactement comme l'ecran Sources d'origine.
struct Sources2: View {

    @ObservedObject var settings: SettingsStore
    @ObservedObject var model: AppModel
    var onClose: () -> Void

    private enum Mode: Equatable {
        case liste
        case actions(UUID)
        case form(UUID?)
    }

    private enum Champ: Hashable {
        case nom, url, mac, utilisateur, motDePasse, enregistrer, annuler
    }

    @State private var mode: Mode = .liste
    @State private var bandeau: String? = nil

    @State private var nom = ""
    @State private var url = ""
    @State private var mac = ""
    @State private var utilisateur = ""
    @State private var motDePasse = ""
    @State private var enCours = false
    @State private var note = ""

    @FocusState private var ligneFocus: Int?
    @FocusState private var actionFocus: Int?
    @FocusState private var champ: Champ?

    // MARK: - Corps

    var body: some View {
        ZStack {
            panneau
            contenu
                .padding(.horizontal, 24)
                .padding(.vertical, 18)
        }
        .frame(width: 1180, height: 470)
        .onExitCommand {
            if estFormulaire {
                revenirListe()
            } else if estActions {
                mode = .liste
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { ligneFocus = 0 }
            } else {
                onClose()
            }
        }
    }

    private var panneau: some View {
        RoundedRectangle(cornerRadius: 18)
            .fill(Color(hex: 0x12306E).opacity(0.92))
            .overlay(
                RoundedRectangle(cornerRadius: 18)
                    .strokeBorder(Color(hex: 0x8AB6F5).opacity(0.32), lineWidth: 1)
            )
    }

    @ViewBuilder
    private var contenu: some View {
        switch mode {
        case .liste:
            liste
        case .actions(let id):
            actions(id)
        case .form(let id):
            formulaire(id)
        }
    }

    private var estFormulaire: Bool {
        if case .form = mode { return true }
        return false
    }

    private var estActions: Bool {
        if case .actions = mode { return true }
        return false
    }

    // MARK: - Liste des sources

    private var liste: some View {
        VStack(alignment: .leading, spacing: 8) {
            entete("SOURCES",
                   sous: settings.sources.isEmpty
                       ? "Aucune source enregistrée"
                       : "\(settings.sources.count) source(s) enregistrée(s)")

            ForEach(fenetre, id: \.self) { index in
                ligneListe(index)
            }

            Spacer(minLength: 0)

            Text(bandeau
                 ?? (model.isLoading && !model.status.isEmpty
                     ? model.status
                     : "OK sur une source : activer, modifier ou supprimer."))
                .font(.system(size: 15))
                .foregroundStyle(.white.opacity(0.65))
                .lineLimit(1)
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                if ligneFocus == nil { ligneFocus = 0 }
            }
        }
    }

    private var totalLignes: Int { settings.sources.count + 3 }

    private var fenetre: [Int] {
        let visible = 5
        guard totalLignes > visible else { return Array(0..<totalLignes) }
        let curseur = ligneFocus ?? 0
        let debut = min(max(0, curseur - 2), totalLignes - visible)
        return Array(debut..<(debut + visible))
    }

    @ViewBuilder
    private func ligneListe(_ index: Int) -> some View {
        if index < settings.sources.count {
            let source = settings.sources[index]
            let active = settings.activeSource?.id == source.id
            boutonLigne(index: index) {
                mode = .actions(source.id)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { actionFocus = 0 }
            } contenu: { actif in
                HStack(spacing: 14) {
                    Image(systemName: active ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 20))
                        .foregroundStyle(active ? Theme2.accentOr : (actif ? Color.black.opacity(0.5) : .white.opacity(0.45)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(source.displayName)
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(actif ? Color.black : .white)
                            .lineLimit(1)
                        Text(source.detail)
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(actif ? Color.black.opacity(0.65) : .white.opacity(0.6))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Text(typeTexte(source.kind))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(actif ? Color.black.opacity(0.6) : .white.opacity(0.55))
                }
            }
        } else {
            let rang = index - settings.sources.count
            let titre = rang == 0 ? "Ajouter une source" : (rang == 1 ? "Actualiser" : "Retour")
            let symbole = rang == 0 ? "plus.circle.fill" : (rang == 1 ? "arrow.clockwise" : "chevron.left")
            boutonLigne(index: index) {
                if rang == 0 {
                    preparerForm(nil)
                } else if rang == 1 {
                    actualiser()
                } else {
                    onClose()
                }
            } contenu: { actif in
                HStack(spacing: 14) {
                    Image(systemName: symbole)
                        .font(.system(size: 19))
                        .foregroundStyle(actif ? Color.black.opacity(0.75) : .white.opacity(0.85))
                    Text(titre)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(actif ? Color.black : .white)
                    Spacer()
                }
            }
        }
    }

    private func boutonLigne<C: View>(index: Int,
                                      action: @escaping () -> Void,
                                      @ViewBuilder contenu: @escaping (Bool) -> C) -> some View {
        let actif = (ligneFocus == index)
        return Button(action: action) {
            contenu(actif)
                .padding(.horizontal, 16)
                .frame(height: 56)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(actif ? Color.white : Color(hex: 0x2A5AD8).opacity(0.45))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(Color.white.opacity(actif ? 0 : 0.12), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .focused($ligneFocus, equals: index)
    }

    private func typeTexte(_ kind: SourceKind) -> String {
        switch kind {
        case .stalker: return "PORTAIL"
        case .xtream: return "XTREAM"
        case .m3u: return "M3U"
        }
    }

    // MARK: - Actions sur une source

    private func actions(_ id: UUID) -> some View {
        let source = settings.source(withID: id)
        let options = ["Activer", "Modifier", "Supprimer", "Retour"]
        return VStack(alignment: .leading, spacing: 8) {
            entete(source?.displayName ?? "Source",
                   sous: source?.detail ?? "")

            ForEach(Array(options.enumerated()), id: \.offset) { i, titre in
                boutonAction(index: i, titre: titre, actif: actionFocus == i) {
                    switch i {
                    case 0: activer(id)
                    case 1: preparerForm(id)
                    case 2: supprimer(id)
                    default:
                        mode = .liste
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { ligneFocus = 0 }
                    }
                }
            }

            Spacer(minLength: 0)

            if let message = bandeau {
                Text(message)
                    .font(.system(size: 15))
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                if actionFocus == nil { actionFocus = 0 }
            }
        }
    }

    private func boutonAction(index: Int, titre: String, actif: Bool, action: @escaping () -> Void) -> some View {
        let symbole: String
        switch titre {
        case "Activer": symbole = "play.circle.fill"
        case "Modifier": symbole = "pencil.circle.fill"
        case "Supprimer": symbole = "trash.circle.fill"
        default: symbole = "chevron.left"
        }
        return Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbole)
                    .font(.system(size: 19))
                    .foregroundStyle(actif ? Color.black.opacity(0.75) : .white.opacity(0.85))
                Text(titre)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(actif ? Color.black : .white)
                Spacer()
            }
            .padding(.horizontal, 16)
            .frame(height: 56)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(actif ? Color.white : Color(hex: 0x2A5AD8).opacity(0.45))
            )
        }
        .buttonStyle(.plain)
        .focused($actionFocus, equals: index)
    }

    // MARK: - Formulaire

    private func formulaire(_ id: UUID?) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            entete(id == nil ? "AJOUTER UNE SOURCE" : "MODIFIER LA SOURCE",
                   sous: "Portail Stalker (adresse + MAC) ou playlist / Xtream (adresse)")

            champTexte("Nom", texte: $nom, cle: .nom, aide: "Facultatif")
            champTexte("Adresse", texte: $url, cle: .url, aide: "http://serveur:8080/portal.php")
            champTexte("Adresse MAC", texte: $mac, cle: .mac, aide: "00:1A:79:… (portail Stalker)")
            champTexte("Utilisateur", texte: $utilisateur, cle: .utilisateur, aide: "Xtream : facultatif")
            champTexte("Mot de passe", texte: $motDePasse, cle: .motDePasse, aide: "Xtream : facultatif")

            HStack(spacing: 14) {
                boutonForm("Enregistrer", cle: .enregistrer) {
                    Task { await enregistrer(id) }
                }
                boutonForm("Annuler", cle: .annuler) {
                    revenirListe()
                }
                if enCours {
                    Text("Connexion…")
                        .font(.system(size: 15))
                        .foregroundStyle(.white.opacity(0.7))
                } else if !note.isEmpty {
                    Text(note)
                        .font(.system(size: 15))
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(1)
                }
                Spacer()
            }
            .padding(.top, 2)
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                if champ == nil { champ = .url }
            }
        }
    }

    private func champTexte(_ label: String, texte: Binding<String>, cle: Champ, aide: String) -> some View {
        HStack(spacing: 14) {
            Text(label)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 132, alignment: .leading)
            TextField(aide, text: texte)
                .font(.system(size: 18))
                .foregroundStyle(.white)
                .focused($champ, equals: cle)
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(
                    RoundedRectangle(cornerRadius: 9)
                        .fill(Color.black.opacity(champ == cle ? 0.42 : 0.26))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9)
                        .strokeBorder(champ == cle ? Color.white.opacity(0.9) : Color.white.opacity(0.18),
                                      lineWidth: champ == cle ? 2 : 1)
                )
        }
    }

    private func boutonForm(_ titre: String, cle: Champ, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(titre)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(champ == cle ? Color.black : .white)
                .padding(.horizontal, 22)
                .frame(height: 40)
                .background(
                    RoundedRectangle(cornerRadius: 9)
                        .fill(champ == cle ? Color.white : Color(hex: 0x2A5AD8).opacity(0.65))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9)
                        .strokeBorder(Color.white.opacity(champ == cle ? 0.95 : 0.2),
                                      lineWidth: champ == cle ? 2 : 1)
                )
        }
        .buttonStyle(.plain)
        .focused($champ, equals: cle)
    }

    // MARK: - Briques

    private func entete(_ titre: String, sous: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(titre)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
            Text(sous)
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
        }
        .padding(.bottom, 2)
    }

    // MARK: - Navigation interne

    private func revenirListe() {
        mode = .liste
        note = ""
        champ = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { ligneFocus = 0 }
    }

    private func preparerForm(_ id: UUID?) {
        let source = settings.source(withID: id)
        nom = source?.name ?? ""
        url = source?.portalURL ?? source?.m3uURL ?? source?.server ?? ""
        mac = source?.mac ?? ""
        utilisateur = source?.username ?? ""
        motDePasse = source?.password ?? ""
        note = ""
        champ = nil
        mode = .form(id)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { champ = .url }
    }

    // MARK: - Moteur (identique a la v1)

    private func activer(_ id: UUID) {
        guard let source = settings.source(withID: id) else { return }
        settings.activate(source)
        bandeau = "\(source.displayName) activée — chargement en cours"
        mode = .liste
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { ligneFocus = 0 }
        Task { await model.load(source: settings.activeSource, settings: settings.settings) }
    }

    private func supprimer(_ id: UUID) {
        guard let source = settings.source(withID: id) else { return }
        settings.deleteSource(id)
        bandeau = "\(source.displayName) supprimée"
        mode = .liste
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { ligneFocus = 0 }
        Task { await model.load(source: settings.activeSource, settings: settings.settings) }
    }

    private func actualiser() {
        bandeau = "Actualisation des catégories…"
        Task {
            await model.load(source: settings.activeSource, settings: settings.settings, force: true)
            bandeau = "Catégories rechargées"
        }
    }

    private func enregistrer(_ id: UUID?) async {
        enCours = true
        note = "Connexion au serveur…"

        let lien = SourceImporter.normalize(url)
        let macPropre = mac.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let nomPropre = nom.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !lien.isEmpty else {
            note = "Adresse vide"
            enCours = false
            return
        }

        var source = settings.source(withID: id) ?? SourceConfig()
        let portail = !macPropre.isEmpty || lien.lowercased().contains("portal")

        if portail {
            source.kind = .stalker
            source.portalURL = lien
            source.mac = macPropre
            if nomPropre.isEmpty, source.name.isEmpty {
                source.name = URL(string: lien)?.host ?? "Portail"
            }
        } else {
            let issue = await SourceImporter.build(from: lien)
            let detecte = issue.source
            source.kind = detecte.kind
            source.server = detecte.server
            source.username = detecte.username
            source.password = detecte.password
            source.m3uURL = detecte.m3uURL
            source.portalURL = detecte.portalURL
            if nomPropre.isEmpty, source.name.isEmpty {
                source.name = detecte.name
            }
        }

        if !nomPropre.isEmpty { source.name = nomPropre }
        if !utilisateur.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            source.username = utilisateur.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if !motDePasse.isEmpty { source.password = motDePasse }

        guard source.isValid else {
            note = "Adresse incomplète : vérifie le lien"
            enCours = false
            return
        }

        settings.upsert(source)
        settings.activate(source)
        await model.load(source: settings.activeSource, settings: settings.settings, force: true)

        enCours = false
        note = ""
        champ = nil
        mode = .liste
        onClose()
    }
}
