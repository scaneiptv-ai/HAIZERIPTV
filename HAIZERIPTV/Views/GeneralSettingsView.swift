import SwiftUI

struct GeneralSettingsView: View {

    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore
    var onOpenLog: (() -> Void)? = nil
    /// B5 : recharge la liste après un changement de filtre pays.
    var onReload: (() -> Void)? = nil

    @State private var filtrePays = CountryFilter.isEnabled
    @State private var diagVisible = UserDefaults.standard.bool(forKey: "diagAffiche")
    @State private var testEnCours = false
    @State private var resultatTest: String? = nil
    @State private var precharge: Bool = UserDefaults.standard.object(forKey: "prefetchLinks") == nil
        || UserDefaults.standard.bool(forKey: "prefetchLinks")

    // MARK: 2.84 · contrôle parental
    @ObservedObject private var parental = ParentalControl.shared
    @State private var pinFlow: PinFlow? = nil

    private enum PinFlow: String, Identifiable {
        case creer, verifierAncien, changerNouveau, desactiver
        var id: String { rawValue }
    }

    private var versionLabel: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (build \(build))"
    }

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    Text("Réglages").font(.system(size: 40, weight: .bold))

                    section("LECTURE") {
                        toggleRow("Priorité HLS (.m3u8)", subtitle: "Adresse essayée en premier ; l'autre format est tenté automatiquement", isOn: settings.settings.useHLS) {
                            settings.settings.useHLS = !settings.settings.useHLS
                        }
                        toggleRow("Reconnexion automatique", subtitle: "Nouvelle tentative si le flux ne répond pas", isOn: settings.settings.autoFailover) {
                            settings.settings.autoFailover = !settings.settings.autoFailover
                        }
                        toggleRow("Reprendre la lecture", subtitle: "Films et séries repartent où tu t'es arrêté", isOn: settings.settings.resumePlayback) {
                            settings.settings.resumePlayback = !settings.settings.resumePlayback
                        }
                        toggleRow("Relancer la dernière chaîne", subtitle: "Au démarrage de l'app", isOn: settings.settings.startLastChannel) {
                            settings.settings.startLastChannel = !settings.settings.startLastChannel
                        }
                        optionRow("Durée de l'OSD", value: "\(Int(settings.settings.osdDuration)) s") {
                            let values: [Double] = [2, 3, 4, 6, 8, 12]
                            if let index = values.firstIndex(of: settings.settings.osdDuration) {
                                settings.settings.osdDuration = values[(index + 1) % values.count]
                            } else {
                                settings.settings.osdDuration = 4
                            }
                        }
                        // 2.84 : auto-skip intro des séries.
                        toggleRow("Sauter l'intro (séries)",
                                  subtitle: "Démarre l'épisode après le générique d'ouverture",
                                  isOn: settings.autoSkipIntro) {
                            settings.settings.autoSkipIntro = !settings.autoSkipIntro
                        }
                        optionRow("Durée de l'intro sautée", value: "\(Int(settings.introSeconds)) s") {
                            let values: [Double] = [15, 30, 45, 60, 90, 120]
                            if let index = values.firstIndex(of: settings.introSeconds) {
                                settings.settings.introSeconds = values[(index + 1) % values.count]
                            } else {
                                settings.settings.introSeconds = 60
                            }
                        }
                    }

                    section("SOUS-TITRES") {
                        optionRow("Taille des sous-titres externes", value: "\(Int(settings.subtitleFontSize)) pt") {
                            let values: [Double] = [24, 28, 34, 40, 48, 56]
                            if let index = values.firstIndex(of: settings.subtitleFontSize) {
                                settings.settings.subtitleFontSize = values[(index + 1) % values.count]
                            } else {
                                settings.settings.subtitleFontSize = 34
                            }
                        }
                        optionRow("Décalage de synchronisation", value: decalageLabel(settings.subtitleDelay)) {
                            let values: [Double] = [-5, -2, -1, -0.5, 0, 0.5, 1, 2, 5]
                            if let index = values.firstIndex(of: settings.subtitleDelay) {
                                settings.settings.subtitleDelay = values[(index + 1) % values.count]
                            } else {
                                settings.settings.subtitleDelay = 0
                            }
                        }
                        infoRow("Sources", "Flux · OpenSubtitles · .srt / .vtt")
                    }

                    section("CONTRÔLE PARENTAL") {
                        toggleRow("Contrôle parental",
                                  subtitle: "Code PIN à 4 chiffres pour les chaînes et catégories verrouillées",
                                  isOn: parental.enabled) {
                            if parental.enabled {
                                pinFlow = .desactiver
                            } else if parental.hasPin {
                                parental.enabled = true
                            } else {
                                pinFlow = .creer
                            }
                        }
                        optionRow("Code PIN", value: parental.hasPin ? "Modifier" : "Définir") {
                            pinFlow = parental.hasPin ? .verifierAncien : .creer
                        }
                        if !parental.lockedCategories.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Catégories verrouillées")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.6))
                                ForEach(Array(parental.lockedCategories).sorted(), id: \.self) { nom in
                                    HStack(spacing: 12) {
                                        Image(systemName: "lock.fill").foregroundStyle(Palette.amberBright)
                                        Text(nom).font(.system(size: 18)).lineLimit(1)
                                        Spacer()
                                        Button("Déverrouiller") { parental.unlockCategory(nom) }
                                            .buttonStyle(.card)
                                    }
                                    .padding(.horizontal, 22).padding(.vertical, 8)
                                }
                            }
                        }
                        if !parental.lockedItemNames.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Chaînes verrouillées")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.6))
                                ForEach(Array(parental.lockedItemNames.keys).sorted(by: {
                                    (parental.lockedItemNames[$0] ?? "") < (parental.lockedItemNames[$1] ?? "")
                                }), id: \.self) { ident in
                                    HStack(spacing: 12) {
                                        Image(systemName: "lock.fill").foregroundStyle(Palette.amberBright)
                                        Text(parental.lockedItemNames[ident] ?? ident)
                                            .font(.system(size: 18)).lineLimit(1)
                                        Spacer()
                                        Button("Déverrouiller") { parental.unlockItem(ident) }
                                            .buttonStyle(.card)
                                    }
                                    .padding(.horizontal, 22).padding(.vertical, 8)
                                }
                            }
                        }
                        infoRow("Verrouillage", "Appui long sur une chaîne ou catégorie dans LIVE TV")
                    }

                    section("AFFICHAGE") {
                        toggleRow("Logos des chaînes", subtitle: "Charge les vignettes des programmes", isOn: settings.settings.showLogos) {
                            settings.settings.showLogos = !settings.settings.showLogos
                        }
                        toggleRow("Programme en cours (EPG)", subtitle: "Affiche le titre du programme quand disponible", isOn: settings.settings.showEPG) {
                            settings.settings.showEPG = !settings.settings.showEPG
                        }
                        optionRow("Tri des chaînes", value: settings.settings.sortMode.title) {
                            settings.settings.sortMode = settings.settings.sortMode.suivant
                        }
                    }

                    section("FILTRES") {
                        // B5 / D7 : deux réglages qui changent vraiment le
                        // comportement, avec la valeur courante affichée.
                        toggleRow("Filtre pays : arabe + français",
                                  subtitle: "Garde le monde arabe et la France ; les autres bouquets sont masqués",
                                  isOn: filtrePays) {
                            filtrePays.toggle()
                            CountryFilter.isEnabled = filtrePays
                            onReload?()
                        }
                        toggleRow("Afficher le diagnostic",
                                  subtitle: "Bandeau de mesures techniques en haut de l'écran",
                                  isOn: diagVisible) {
                            diagVisible.toggle()
                            UserDefaults.standard.set(diagVisible, forKey: "diagAffiche")
                        }
                        toggleRow("Préchargement des liens",
                                  subtitle: "Demande le lien des 2 chaînes voisines pendant la lecture",
                                  isOn: precharge) {
                            precharge.toggle()
                            UserDefaults.standard.set(precharge, forKey: "prefetchLinks")
                        }
                        optionRow("TV / Radio", value: settings.settings.tvRadio.title) {
                            switch settings.settings.tvRadio {
                            case .all: settings.settings.tvRadio = .tvOnly
                            case .tvOnly: settings.settings.tvRadio = .radioOnly
                            case .radioOnly: settings.settings.tvRadio = .all
                            }
                        }
                        toggleRow("Filtre Adulte (-18)", subtitle: "Masque les catégories et titres +18 à l'import", isOn: settings.settings.adultFilter) {
                            settings.settings.adultFilter = !settings.settings.adultFilter
                        }
                        if !library.data.hiddenCategories.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Catégories masquées").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
                                ForEach(library.data.hiddenCategories, id: \.self) { category in
                                    HStack {
                                        Text(category).font(.system(size: 18))
                                        Spacer()
                                        Button("Réafficher") { library.toggleHidden(category) }
                                            .buttonStyle(.card)
                                    }
                                }
                            }
                        }
                    }

                    section("MAINTENANCE") {
                        if let onOpenLog {
                            optionRow("Journal technique", value: "Ouvrir") { onOpenLog() }
                        }
                        optionRow("Version", value: versionLabel) { }
                    }

                    section("CONFORT") {
                        toggleRow("Mode Nuit", subtitle: "Baisse la luminosité de l'interface", isOn: settings.settings.nightMode) {
                            settings.settings.nightMode = !settings.settings.nightMode
                        }
                        optionRow("Minuterie de veille", value: settings.settings.sleepTimer.title) {
                            let values = SleepTimer.allCases
                            if let index = values.firstIndex(of: settings.settings.sleepTimer) {
                                settings.settings.sleepTimer = values[(index + 1) % values.count]
                            }
                        }
                    }

                    section("THÈME") {
                        NavigationLink(value: Route.theme) {
                            rowLabel("Thème", subtitle: "Thème actif : \(ThemeManager.shared.currentTheme.name)", symbol: "paintpalette")
                        }
                        .buttonStyle(.card)
                    }

                    section("TÉLÉCOMMANDE") {
                        NavigationLink(value: Route.remote) {
                            rowLabel("Touches de la télécommande", subtitle: "11 boutons × 20 actions", symbol: "appletvremote.gen4")
                        }
                        .buttonStyle(.card)
                        toggleRow("Inverser haut / bas", subtitle: "Zapping inversé", isOn: settings.settings.swapUpDown) {
                            settings.settings.swapUpDown = !settings.settings.swapUpDown
                        }
                    }

                    section("SOURCES") {
                        NavigationLink(value: Route.sources) {
                            rowLabel("Gérer les playlists", subtitle: "\(settings.sources.count) source(s) configurée(s)", symbol: "externaldrive.connected.to.line.below")
                        }
                        .buttonStyle(.card)
                    }

                    section("À PROPOS") {
                        infoRow("Version", "HAIZER IPTV \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?") (build \(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"))")
                        infoRow("Signature", "Compte Apple gratuit · valable 7 jours")
                        infoRow("Moteur", "AVPlayer + libVLC · MKV, AVI, WMV · tvOS 17+")
                    }
                }
                .padding(.horizontal, 60)
                .padding(.vertical, 40)
            }

            if let flux = pinFlow {
                pinPad(flux).id(flux)
            }
        }
        .navigationTitle("Réglages")
    }

    // MARK: Contrôle parental (2.84)

    private func decalageLabel(_ valeur: Double) -> String {
        if abs(valeur) < 0.01 { return "0 s" }
        let signe = valeur > 0 ? "+" : "−"
        let absValeur = abs(valeur)
        let texte = absValeur == absValeur.rounded()
            ? String(format: "%.0f", absValeur)
            : String(format: "%.1f", absValeur)
        return "\(signe) \(texte) s"
    }

    @ViewBuilder
    private func pinPad(_ flux: PinFlow) -> some View {
        switch flux {
        case .creer:
            PinPadView(
                titre: "Nouveau code PIN",
                sousTitre: "Choisis 4 chiffres. Ils protégeront les chaînes verrouillées et le menu.",
                onComplete: { code in
                    guard parental.setPin(code) else { return false }
                    parental.enabled = true
                    pinFlow = nil
                    return true
                },
                onAnnuler: { pinFlow = nil }
            )
        case .verifierAncien:
            PinPadView(
                titre: "Code PIN actuel",
                sousTitre: "Entre le code existant pour le modifier.",
                onComplete: { code in
                    guard parental.verify(code) else { return false }
                    pinFlow = .changerNouveau
                    return true
                },
                onAnnuler: { pinFlow = nil }
            )
        case .changerNouveau:
            PinPadView(
                titre: "Nouveau code PIN",
                sousTitre: "Choisis 4 nouveaux chiffres.",
                onComplete: { code in
                    guard parental.setPin(code) else { return false }
                    pinFlow = nil
                    return true
                },
                onAnnuler: { pinFlow = nil }
            )
        case .desactiver:
            PinPadView(
                titre: "Désactiver le contrôle parental",
                sousTitre: "Entre le code PIN pour désactiver.",
                onComplete: { code in
                    guard parental.verify(code) else { return false }
                    parental.enabled = false
                    pinFlow = nil
                    return true
                },
                onAnnuler: { pinFlow = nil }
            )
        }
    }

    // MARK: Composants

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.system(size: 17, weight: .bold)).foregroundStyle(Palette.green)
            VStack(spacing: 10) { content() }
        }
    }

    private func toggleRow(_ title: String, subtitle: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 21, weight: .medium))
                    Text(subtitle).font(.system(size: 15)).foregroundStyle(.white.opacity(0.5))
                }
                Spacer()
                Text(isOn ? "ACTIF" : "OFF")
                    .font(.system(size: 15, weight: .heavy))
                    .padding(.horizontal, 12).padding(.vertical, 5)
                    .background(isOn ? Palette.green : Color.white.opacity(0.15), in: Capsule())
                    .foregroundStyle(isOn ? .black : .white.opacity(0.7))
            }
            .padding(.horizontal, 22).padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.card)
    }

    private func optionRow(_ title: String, value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).font(.system(size: 21, weight: .medium))
                Spacer()
                Text(value).font(.system(size: 19, weight: .semibold)).foregroundStyle(Palette.green)
                Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 15)).foregroundStyle(.white.opacity(0.4))
            }
            .padding(.horizontal, 22).padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.card)
    }

    private func rowLabel(_ title: String, subtitle: String, symbol: String) -> some View {
        HStack(spacing: 16) {
            Image(systemName: symbol).font(.system(size: 22)).foregroundStyle(Palette.green)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 21, weight: .medium))
                Text(subtitle).font(.system(size: 15)).foregroundStyle(.white.opacity(0.5))
            }
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 15)).foregroundStyle(.white.opacity(0.4))
        }
        .padding(.horizontal, 22).padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(.system(size: 18)).foregroundStyle(.white.opacity(0.6))
            Spacer()
            Text(value).font(.system(size: 18, weight: .medium))
        }
        .padding(.horizontal, 22).padding(.vertical, 12)
    }
}
