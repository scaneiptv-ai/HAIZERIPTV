import SwiftUI

/// Accueil hub — reprise de `HomeHubScreen.kt` (Android) :
/// barre haute + grille de 6 grandes cartes + panneau d'aperçu dynamique à droite.
struct HomeHubView: View {

    @ObservedObject var model: AppModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore

    var onNavigate: (Route) -> Void
    var onPlay: (MediaItem) -> Void

    @FocusState private var focusedCard: String?

    private var live: [MediaItem] {
        model.filtered(kind: .live, sort: settings.settings.sortMode, radio: settings.settings.tvRadio)
    }
    private var films: [MediaItem] { model.items(kind: .vod) }
    private var series: [MediaItem] { model.items(kind: .series) }

    private var resumeItem: MediaItem? {
        if let id = settings.settings.lastChannelID, let item = model.item(id: id) { return item }
        return library.data.recents.first.flatMap { model.item(id: $0.id) }
    }

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()

            VStack(alignment: .leading, spacing: 26) {
                topBar

                HStack(alignment: .top, spacing: 28) {
                    hubGrid
                        .frame(maxWidth: .infinity, alignment: .topLeading)

                    previewPanel
                        .frame(width: 470)
                }

                Spacer(minLength: 0)

                HStack {
                    TVHintBar(text: "OK : ouvrir la section · Menu : retour")
                    Spacer()
                    if model.isLoading {
                        HStack(spacing: 10) {
                            ProgressView().scaleEffect(0.7)
                            Text("Synchronisation…")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(Palette.textMuted)
                        }
                    }
                }
            }
            .padding(.horizontal, 60)
            .padding(.top, 40)
            .padding(.bottom, 28)
        }
        .navigationTitle("")
    }

    // MARK: Barre haute

    private var topBar: some View {
        HStack(alignment: .center, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text("HAIZER IPTV")
                    .font(.system(size: 40, weight: .black))
                    .foregroundStyle(Palette.textPrimary)
                HStack(spacing: 10) {
                    Text("IPTV · 10-FOOT UI")
                        .font(.system(size: 13, weight: .heavy))
                        .foregroundStyle(Palette.focusPillText)
                        .padding(.horizontal, 9).padding(.vertical, 3)
                        .background(Palette.focusPill, in: Capsule())
                    Text(model.status.isEmpty ? "Prêt" : model.status)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Palette.textMuted)
                }
            }

            Spacer()

            sourcePill

            Button { onNavigate(.search) } label: {
                pillLabel("Recherche", "magnifyingglass")
            }
            .buttonStyle(.card)

            Button { onNavigate(.settings) } label: {
                pillLabel("Réglages", "gearshape")
            }
            .buttonStyle(.card)

            Button {
                settings.settings.autoFailover.toggle()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "bolt.horizontal.circle")
                        .font(.system(size: 17, weight: .bold))
                    Text(settings.settings.autoFailover ? "ANTI-COUPURE ON" : "ANTI-COUPURE OFF")
                        .font(.system(size: 14, weight: .heavy))
                }
                .foregroundStyle(settings.settings.autoFailover ? Palette.focusPillText : Palette.textSecondary)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(settings.settings.autoFailover ? Palette.emerald : Palette.glassElevated, in: Capsule())
            }
            .buttonStyle(.card)
        }
    }

    private var sourcePill: some View {
        Button { onNavigate(.sources) } label: {
            HStack(spacing: 10) {
                Image(systemName: settings.activeSource == nil ? "exclamationmark.triangle.fill" : "antenna.radiowaves.left.and.right")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(settings.activeSource == nil ? Palette.amberBright : Palette.emerald)
                VStack(alignment: .leading, spacing: 1) {
                    Text(settings.activeSource?.displayName ?? "AUCUNE SOURCE")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Palette.textPrimary)
                        .lineLimit(1)
                    Text(settings.activeSource == nil ? "OK pour ajouter une source" : "ACTIF")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Palette.textMuted)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 9)
            .glassPanel(radius: 20)
        }
        .buttonStyle(.card)
    }

    private func pillLabel(_ title: String, _ symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 16, weight: .bold))
            Text(title).font(.system(size: 15, weight: .bold))
        }
        .foregroundStyle(Palette.textSecondary)
        .padding(.horizontal, 16).padding(.vertical, 10)
        .glassPanel(radius: 20)
    }

    // MARK: Grille

    private var hubGrid: some View {
        VStack(spacing: 18) {
            HStack(spacing: 18) {
                hubCard(id: "live", title: "CHAÎNES LIVE TV", count: live.count,
                        detail: "DIRECT HD / 4K", symbol: "tv.fill", accent: Palette.focusCyan) {
                    onNavigate(.live)
                }
                hubCard(id: "vod", title: "FILMS VOD", count: films.count,
                        detail: "Films & sagas", symbol: "film.fill", accent: Palette.azure) {
                    onNavigate(.vod)
                }
                hubCard(id: "series", title: "SÉRIES", count: series.count,
                        detail: "Saisons & épisodes", symbol: "play.rectangle.on.rectangle.fill", accent: Palette.amberBright) {
                    onNavigate(.series)
                }
            }

            HStack(spacing: 18) {
                hubCard(id: "favorites", title: "FAVORIS & RÉCENTS", count: library.data.favorites.count,
                        detail: "Reprise de lecture", symbol: "star.fill", accent: Palette.amber) {
                    onNavigate(.favorites)
                }
                hubCard(id: "sources", title: "MES SOURCES", count: settings.sources.count,
                        detail: "Playlist, portail, MAC", symbol: "externaldrive.fill", accent: Palette.emerald) {
                    onNavigate(.sources)
                }
                hubCard(id: "settings", title: "PROTECTION & FILTRES", count: settings.settings.adultFilter ? 1 : 0,
                        detail: settings.settings.adultFilter ? "Filtre Adulte (-18) actif" : "Filtres FR/AR & -18",
                        symbol: "shield.lefthalf.filled", accent: Palette.rose) {
                    onNavigate(.settings)
                }
            }

            if let resumeItem {
                resumeCard(resumeItem)
            }

            if let error = model.errorMessage {
                errorCard(error)
            }
        }
    }

    private func hubCard(id: String, title: String, count: Int, detail: String,
                         symbol: String, accent: Color, action: @escaping () -> Void) -> some View {
        let isFocused = focusedCard == id
        return Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    Image(systemName: symbol)
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(isFocused ? Palette.focusPill : accent)
                    Spacer()
                    Text("\(count)")
                        .font(.system(size: 34, weight: .black))
                        .foregroundStyle(isFocused ? Palette.focusPill : Palette.textPrimary)
                }
                Spacer(minLength: 8)
                Text(title)
                    .font(.system(size: 19, weight: .heavy))
                    .foregroundStyle(isFocused ? Palette.focusPill : Palette.textPrimary)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Text(detail)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(isFocused ? Palette.focusPill.opacity(0.85) : Palette.textMuted)
                    .lineLimit(1)
            }
            .padding(20)
            .frame(height: 190, alignment: .leading)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 22)
                    .fill(isFocused ? Palette.focusCyan.opacity(0.92) : Palette.glass)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 22)
                    .stroke(isFocused ? Palette.focusPill : Palette.border, lineWidth: isFocused ? 3 : 1)
            )
        }
        .buttonStyle(.plain)
        .focused($focusedCard, equals: id)
    }

    private func resumeCard(_ item: MediaItem) -> some View {
        let progress = library.progress(for: item.id)
        return Button { onPlay(item) } label: {
            HStack(spacing: 18) {
                MediaLogo(url: item.logo, name: item.name, size: CGSize(width: 112, height: 64))
                VStack(alignment: .leading, spacing: 4) {
                    Text("REPRENDRE")
                        .font(.system(size: 12, weight: .heavy))
                        .foregroundStyle(Palette.amberBright)
                    Text(item.name)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(Palette.textPrimary)
                        .lineLimit(1)
                    Text(progress > 2 ? "Reprendre à \(timecode(progress))" : "Lancer la lecture")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Palette.textMuted)
                }
                Spacer()
                Image(systemName: "play.fill")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Palette.focusPillText)
                    .padding(14)
                    .background(Palette.focusPill, in: Circle())
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassPanel(radius: 22, strong: true)
        }
        .buttonStyle(.card)
    }

    private func timecode(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    private func errorCard(_ message: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 24)).foregroundStyle(Palette.amberBright)
            VStack(alignment: .leading, spacing: 2) {
                Text("Source indisponible")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Palette.textPrimary)
                Text(message)
                    .font(.system(size: 14))
                    .foregroundStyle(Palette.textSecondary)
                    .lineLimit(2)
            }
            Spacer()
            Button("Sources") { onNavigate(.sources) }.buttonStyle(.card)
        }
        .padding(18)
        .glassPanel(radius: 18)
    }

    // MARK: Panneau d'aperçu dynamique

    private var previewPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            TVSectionTitle(text: "APERÇU", accent: Palette.amberBright)

            let highlighted = previewItem
            ZStack {
                RoundedRectangle(cornerRadius: 20).fill(Palette.glassElevated)
                if let item = highlighted {
                    VStack(spacing: 12) {
                        MediaLogo(url: item.logo, name: item.name, size: CGSize(width: 300, height: 170))
                        Text(item.name)
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(Palette.textPrimary)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                        Text(item.category)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Palette.textMuted)
                            .lineLimit(1)
                    }
                    .padding(18)
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "sparkles.tv")
                            .font(.system(size: 40))
                            .foregroundStyle(Palette.textMuted)
                        Text("Aucun contenu chargé")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(Palette.textMuted)
                    }
                }
            }
            .frame(height: 320)

            Text(previewHint)
                .font(.system(size: 14))
                .foregroundStyle(Palette.textSecondary)
                .lineLimit(3)

            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .padding(20)
        .glassPanel(radius: 24)
    }

    private var previewItem: MediaItem? {
        switch focusedCard {
        case "live": return live.first
        case "vod": return films.first
        case "series": return series.first
        case "favorites": return resumeItem
        default: return live.first ?? films.first ?? series.first
        }
    }

    private var previewHint: String {
        switch focusedCard {
        case "live": return "Lancer le Direct TV : \(live.count) chaînes dans \(Set(live.map(\.category)).count) catégories."
        case "vod": return "\(films.count) films disponibles dans le catalogue VOD."
        case "series": return "\(series.count) séries, avec saisons et épisodes."
        case "favorites": return "\(library.data.favorites.count) favoris et \(library.data.recents.count) lectures récentes."
        case "sources": return "Gérer ou renommer la source active."
        case "settings": return "Protection, filtres FR/AR, filtre adulte (-18) et confort."
        default:
            if settings.activeSource == nil {
                return "Ajoute une source IPTV (Xtream Codes, M3U ou Stalker) pour commencer."
            }
            return "Accès rapide à la dernière chaîne et à toutes les sections."
        }
    }
}
