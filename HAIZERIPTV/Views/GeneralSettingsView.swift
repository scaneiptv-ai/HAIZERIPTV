import SwiftUI

struct GeneralSettingsView: View {

    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore
    var onOpenLog: (() -> Void)? = nil
    /// B5 : recharge la liste après un changement de filtre pays.
    var onReload: (() -> Void)? = nil

    @State private var filtrePays = CountryFilter.isEnabled
    @State private var diagVisible = UserDefaults.standard.bool(forKey: "diagAffiche")
    @State private var testEnCours = false`r`n    @State private var resultatTest: String? = nil`r`n    @State private var precharge: Bool = UserDefaults.standard.object(forKey: "prefetchLinks") == nil
        || UserDefaults.standard.bool(forKey: "prefetchLinks")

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

                    section("TEST PORTAIL") {
                        VStack(alignment: .leading, spacing: 10) {
                            Button {
                                guard let source = settings.activeSource else { return }
                                testEnCours = true
                                Task { @MainActor in
                                    resultatTest = await StalkerService(source: source).testerPortail()
                                    testEnCours = false
                                }
                            } label: {
                                Text(testEnCours ? "Test en cours..." : "Tester ce portail")
                            }
                            if let resultatTest {
                                Text(resultatTest)
                                    .font(.system(size: 18))
                                    .foregroundStyle(.secondary)
                            }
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
                        optionRow("Version", value: "2.24 (build 46)") { }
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
        }
        .navigationTitle("Réglages")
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
