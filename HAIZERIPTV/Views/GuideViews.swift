import SwiftUI

// MARK: - Recherche rapide de chaîne (2.84)

/// Saisie directe d'un nom ou d'un numéro de chaîne (« 101 » saute à la 101).
/// Utilisée dans le direct et depuis le lecteur plein écran.
struct QuickChannelSearchView: View {

    let items: [MediaItem]
    var titre: String = "Recherche de chaîne"
    let onSelect: (MediaItem) -> Void
    let onClose: () -> Void

    @State private var query: String = ""
    @FocusState private var champ: Bool

    private var resultats: [MediaItem] {
        let propre = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !propre.isEmpty else { return Array(items.prefix(36)) }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        let chiffres = propre.filter { $0.isNumber }
        let numero = Int(chiffres)
        let filtres = items.filter { item in
            if item.name.range(of: propre, options: options) != nil { return true }
            if item.category.range(of: propre, options: options) != nil { return true }
            if !item.currentProgram.isEmpty,
               item.currentProgram.range(of: propre, options: options) != nil { return true }
            if !chiffres.isEmpty, let numero, item.number == numero { return true }
            return false
        }
        return Array(filtres.prefix(60))
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.78).ignoresSafeArea()

            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(Palette.focusCyan)
                    Text(titre)
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(.white)
                    Spacer()
                    Text("\(resultats.count) résultat(s)")
                        .font(.system(size: 18))
                        .foregroundStyle(.white.opacity(0.55))
                }

                HStack(spacing: 12) {
                    Image(systemName: "keyboard")
                        .font(.system(size: 20))
                        .foregroundStyle(.white.opacity(0.5))
                    TextField("Nom ou numéro de chaîne (ex. 101)", text: $query)
                        .font(.system(size: 24))
                        .textFieldStyle(.plain)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .focused($champ)
                }
                .padding(.horizontal, 18).padding(.vertical, 14)
                .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.16), lineWidth: 1))

                if resultats.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "tv.slash")
                            .font(.system(size: 40))
                            .foregroundStyle(.white.opacity(0.4))
                        Text("Aucune chaîne ne correspond à « \(query) »")
                            .font(.system(size: 21, weight: .medium))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(resultats) { item in
                                Button {
                                    onSelect(item)
                                } label: {
                                    HStack(spacing: 14) {
                                        if !item.displayNumber.isEmpty {
                                            Text(item.displayNumber)
                                                .font(.system(size: 20, weight: .heavy))
                                                .foregroundStyle(Palette.focusCyan)
                                                .frame(minWidth: 54, alignment: .trailing)
                                        }
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.name)
                                                .font(.system(size: 23, weight: .semibold))
                                                .foregroundStyle(.white)
                                                .lineLimit(1)
                                            Text(item.currentProgram.isEmpty ? item.category : item.currentProgram)
                                                .font(.system(size: 16))
                                                .foregroundStyle(.white.opacity(0.58))
                                                .lineLimit(1)
                                        }
                                        Spacer(minLength: 0)
                                        Text(item.category)
                                            .font(.system(size: 15, weight: .medium))
                                            .foregroundStyle(.white.opacity(0.45))
                                            .lineLimit(1)
                                            .frame(maxWidth: 220, alignment: .trailing)
                                    }
                                    .padding(.horizontal, 16)
                                    .frame(height: 62)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                                }
                                .buttonStyle(.card)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }

                Text("Tape un nom ou un numéro · OK lance la chaîne · Menu ferme")
                    .font(.system(size: 15))
                    .foregroundStyle(.white.opacity(0.45))
            }
            .padding(26)
            .frame(width: 1120, height: 760, alignment: .topLeading)
            .background(Color.black.opacity(0.90), in: RoundedRectangle(cornerRadius: 24))
            .overlay(RoundedRectangle(cornerRadius: 24).stroke(Color.white.opacity(0.14), lineWidth: 1))
        }
        .onAppear {
            DispatchQueue.main.async { champ = true }
        }
        .onExitCommand { onClose() }
    }
}

// MARK: - Mini-guide pendant la lecture (2.84)

/// Bandeau compact affiché par-dessus la vidéo : programme en cours et
/// jusqu'à 4 programmes suivants. N'occupe qu'une partie du bas de l'écran.
struct MiniGuideView: View {

    let channelID: String
    let source: SourceConfig?
    let fallbackTitre: String
    let fallbackSuivant: String
    let onClose: () -> Void

    @ObservedObject private var epg = EpgLive.shared
    @State private var detail: EpgStore.Detail? = nil
    @State private var chargement = false
    @State private var maintenant = Date()

    private var programmes: [EpgProgramme] { epg.index[channelID] ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "calendar.badge.clock")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(Palette.focusCyan)
                Text("MINI-GUIDE")
                    .font(.system(size: 19, weight: .heavy))
                    .foregroundStyle(.white)
                if chargement {
                    ProgressView().scaleEffect(0.7)
                }
                Spacer()
                Text("Menu pour fermer")
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.45))
            }

            if !programmes.isEmpty {
                listeIndexee
            } else if let d = detail, !(d.courant.isEmpty && d.suivant.isEmpty) {
                listeSecours(d)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text(fallbackTitre.isEmpty ? "Programme non communiqué" : fallbackTitre)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    if !fallbackSuivant.isEmpty {
                        Text("À suivre : \(fallbackSuivant)")
                            .font(.system(size: 18))
                            .foregroundStyle(.white.opacity(0.7))
                            .lineLimit(1)
                    }
                    if programmes.isEmpty && detail == nil && !chargement {
                        Text("Guide indisponible pour cette chaîne.")
                            .font(.system(size: 15))
                            .foregroundStyle(.white.opacity(0.45))
                    }
                }
            }
        }
        .padding(18)
        .frame(width: 880, alignment: .leading)
        .background(Color.black.opacity(0.70), in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.14), lineWidth: 1))
        .padding(.leading, 60)
        .padding(.bottom, 96)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .task(id: channelID) {
            maintenant = Date()
            await chargerDetail()
        }
        .onReceive(Timer.publish(every: 20, on: .main, in: .common).autoconnect()) { value in
            maintenant = value
        }
    }

    @ViewBuilder
    private var listeIndexee: some View {
        let liste = programmes
        let index = liste.firstIndex(where: { $0.debut <= maintenant && maintenant < $0.fin })
            ?? liste.firstIndex(where: { $0.debut > maintenant })
            ?? max(0, liste.count - 1)
        let visibles = Array(liste[index...].prefix(5))
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(visibles.enumerated()), id: \.offset) { position, programme in
                ligne(programme, enCours: position == 0)
            }
        }
    }

    @ViewBuilder
    private func listeSecours(_ d: EpgStore.Detail) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if !d.courant.isEmpty {
                HStack(spacing: 12) {
                    Text(heure(d.debut))
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Palette.focusCyan)
                        .frame(width: 60, alignment: .leading)
                    Text(d.courant)
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    if let debut = d.debut, let fin = d.fin, fin > debut {
                        miniProgression(debut: debut, fin: fin)
                    }
                }
            }
            if !d.suivant.isEmpty {
                HStack(spacing: 12) {
                    Text(heure(d.suivantDebut))
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white.opacity(0.6))
                        .frame(width: 60, alignment: .leading)
                    Text(d.suivant)
                        .font(.system(size: 19))
                        .foregroundStyle(.white.opacity(0.8))
                        .lineLimit(1)
                }
            }
        }
    }

    private func ligne(_ programme: EpgProgramme, enCours: Bool) -> some View {
        HStack(spacing: 12) {
            Text(heure(programme.debut))
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(enCours ? Palette.focusCyan : Color.white.opacity(0.6))
                .frame(width: 60, alignment: .leading)
            Text(programme.titre)
                .font(.system(size: enCours ? 21 : 19, weight: enCours ? .semibold : .regular))
                .foregroundStyle(enCours ? .white : .white.opacity(0.8))
                .lineLimit(1)
            Spacer(minLength: 6)
            if enCours {
                miniProgression(debut: programme.debut, fin: programme.fin)
            } else {
                Text(heure(programme.fin))
                    .font(.system(size: 15))
                    .foregroundStyle(.white.opacity(0.45))
            }
        }
    }

    private func miniProgression(debut: Date, fin: Date) -> some View {
        TVProgressBar(value: min(1, max(0, maintenant.timeIntervalSince(debut) / max(1, fin.timeIntervalSince(debut)))),
                      height: 5)
            .frame(width: 120)
    }

    private func chargerDetail() async {
        guard programmes.isEmpty, let source else { return }
        if let enCache = EpgStore.enCache(canal: channelID, source: source) {
            detail = enCache
            return
        }
        chargement = true
        let d = await EpgStore.detail(source: source, canal: channelID, numero: 0)
        guard !Task.isCancelled else { return }
        detail = d
        chargement = false
    }

    private func heure(_ date: Date?) -> String {
        guard let date else { return "--:--" }
        return Self.formatter.string(from: date)
    }

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "fr_FR")
        f.dateFormat = "HH:mm"
        return f
    }()
}

// MARK: - Téléchargement OpenSubtitles (2.84)

struct OpenSubtitlesView: View {

    var requeteInitiale: String = ""
    let onChoisir: (SubtitleSearchResult) -> Void
    let onAnnuler: () -> Void

    @State private var requete: String
    @State private var resultats: [SubtitleSearchResult] = []
    @State private var chargement = false
    @State private var erreur: String? = nil
    @State private var rechercheLancee = false
    @FocusState private var champ: Bool

    init(requeteInitiale: String = "",
         onChoisir: @escaping (SubtitleSearchResult) -> Void,
         onAnnuler: @escaping () -> Void) {
        self.requeteInitiale = requeteInitiale
        self.onChoisir = onChoisir
        self.onAnnuler = onAnnuler
        _requete = State(initialValue: requeteInitiale)
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.82).ignoresSafeArea()

            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    Image(systemName: "captions.bubble.fill")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(Palette.focusCyan)
                    Text("Sous-titres · OpenSubtitles")
                        .font(.system(size: 29, weight: .bold))
                        .foregroundStyle(.white)
                    Spacer()
                    if chargement { ProgressView().scaleEffect(0.9) }
                }

                HStack(spacing: 12) {
                    TextField("Titre du film ou de l'épisode", text: $requete)
                        .font(.system(size: 23))
                        .textFieldStyle(.plain)
                        .autocorrectionDisabled()
                        .focused($champ)
                        .onSubmit { lancerRecherche() }
                        .padding(.horizontal, 18).padding(.vertical, 13)
                        .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
                    Button("Rechercher") { lancerRecherche() }
                        .buttonStyle(.card)
                }

                if let erreur {
                    Text(erreur)
                        .font(.system(size: 19))
                        .foregroundStyle(Palette.rose)
                }

                if resultats.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: chargement ? "arrow.down.circle" : "captions.bubble")
                            .font(.system(size: 40))
                            .foregroundStyle(.white.opacity(0.4))
                        Text(chargement ? "Recherche en cours…" : (rechercheLancee ? "Aucun sous-titre trouvé. Essaie un autre titre." : "Saisis un titre puis Rechercher."))
                            .font(.system(size: 20))
                            .foregroundStyle(.white.opacity(0.65))
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(resultats) { resultat in
                                Button {
                                    onChoisir(resultat)
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: "arrow.down.circle.fill")
                                            .font(.system(size: 22))
                                            .foregroundStyle(Palette.focusCyan)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(resultat.name)
                                                .font(.system(size: 20, weight: .semibold))
                                                .foregroundStyle(.white)
                                                .lineLimit(1)
                                            Text("\(resultat.language.uppercased()) · \(resultat.format.uppercased())")
                                                .font(.system(size: 15))
                                                .foregroundStyle(.white.opacity(0.55))
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    .padding(.horizontal, 16)
                                    .frame(height: 62)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                                }
                                .buttonStyle(.card)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }

                Text("Choisis un résultat pour le télécharger · Menu ferme")
                    .font(.system(size: 15))
                    .foregroundStyle(.white.opacity(0.45))
            }
            .padding(26)
            .frame(width: 1080, height: 760, alignment: .topLeading)
            .background(Color.black.opacity(0.92), in: RoundedRectangle(cornerRadius: 24))
            .overlay(RoundedRectangle(cornerRadius: 24).stroke(Color.white.opacity(0.14), lineWidth: 1))
        }
        .onAppear {
            DispatchQueue.main.async { champ = true }
            if !rechercheLancee { lancerRecherche() }
        }
        .onExitCommand { onAnnuler() }
    }

    private func lancerRecherche() {
        let texte = requete.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !texte.isEmpty, !chargement else { return }
        rechercheLancee = true
        chargement = true
        erreur = nil
        Task { @MainActor in
            do {
                let trouves = try await SubtitleService.searchOpenSubtitles(query: texte)
                resultats = trouves
                if trouves.isEmpty { erreur = "Aucun résultat OpenSubtitles pour « \(texte) »." }
            } catch {
                resultats = []
                erreur = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
            chargement = false
        }
    }
}
