import SwiftUI

// MARK: - Recherche

struct SearchView: View {

    @ObservedObject var model: AppModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore

    var onPlay: (MediaItem) -> Void

    @State private var query: String = ""
    @State private var favoritesOnly = false

    private var results: [MediaItem] {
        model.search(query, favoritesOnly: favoritesOnly, library: library)
    }

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 22) {
                Text("Recherche").font(.system(size: 40, weight: .bold))

                HStack(spacing: 18) {
                    HStack(spacing: 12) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.5))
                        TextField("Nom d'une chaîne, d'un film, d'une série ou d'une catégorie", text: $query)
                            .font(.system(size: 26))
                            .textFieldStyle(.plain)
                    }
                    .padding(.horizontal, 22).padding(.vertical, 16)
                    .background(Palette.card, in: RoundedRectangle(cornerRadius: 14))

                    Button {
                        favoritesOnly.toggle()
                    } label: {
                        Label("Favoris seulement", systemImage: favoritesOnly ? "star.fill" : "star")
                            .padding(.horizontal, 18).padding(.vertical, 14)
                            .background(favoritesOnly ? Palette.green.opacity(0.9) : Palette.card, in: Capsule())
                            .foregroundStyle(favoritesOnly ? .black : .white)
                    }
                    .buttonStyle(.plain)
                }

                Text("\(results.count) résultat(s)")
                    .font(.system(size: 22)).foregroundStyle(.white.opacity(0.5))

                if results.isEmpty {
                    MessageState(symbol: "magnifyingglass", title: "Aucun résultat",
                                 message: "Essaie un autre mot-clé ou vérifie que la source est chargée.")
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 18), GridItem(.flexible(), spacing: 18)],
                                  spacing: 12) {
                            ForEach(results) { item in
                                ChannelCard(item: item, isFavorite: library.isFavorite(item.id),
                                            showLogo: settings.settings.showLogos) {
                                    onPlay(item)
                                }
                            }
                        }
                        .padding(.vertical, 6)
                    }
                }
            }
            .padding(.horizontal, 60)
            .padding(.vertical, 40)
        }
        .navigationTitle("Recherche")
    }
}

// MARK: - Favoris & récents

struct FavoritesView: View {

    @ObservedObject var model: AppModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore

    var onPlay: (MediaItem) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var focusedID: String? = nil

    private var favorites: [MediaItem] {
        model.items.filter { library.isFavorite($0.id) }
    }

    private var recents: [RecentRef] {
        library.data.recents
    }

    /// F9 : films et episodes commences, du plus recent au plus ancien.
    private var continueRefs: [RecentRef] {
        library.continueWatching()
    }

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()

            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    TVPillButton(icon: "arrow.left", title: "Accueil") { dismiss() }
                    Text("Favoris & Récents")
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(Palette.textPrimary)
                    Spacer()
                    TVPillButton(icon: "trash", title: "Effacer l'historique", accent: Palette.focusCyan) {
                        library.clearRecents()
                    }
                }

                // F9 : les contenus commences, avant les favoris.
                if !continueRefs.isEmpty {
                    panel(title: "CONTINUER À REGARDER", icon: "play.circle.fill", tint: Palette.amber,
                          count: continueRefs.count) {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12),
                                            GridItem(.flexible(), spacing: 12),
                                            GridItem(.flexible(), spacing: 12)], spacing: 10) {
                            ForEach(continueRefs) { ref in
                                recentRow(ref)
                            }
                        }
                    }
                }

                HStack(alignment: .top, spacing: 18) {
                    panel(title: "MES FAVORIS", icon: "star.fill", tint: Palette.amber,
                          count: favorites.count) {
                        if favorites.isEmpty {
                            emptyLine("Aucun favori. Appui long sur une chaîne pour l'ajouter.")
                        } else {
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12),
                                                GridItem(.flexible(), spacing: 12)], spacing: 10) {
                                ForEach(favorites) { item in
                                    favoriRow(item)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)

                    panel(title: "LECTURES RÉCENTES", icon: "clock.fill", tint: Palette.focusCyan,
                          count: recents.count) {
                        if recents.isEmpty {
                            emptyLine("Aucune lecture récente.")
                        } else {
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12),
                                                GridItem(.flexible(), spacing: 12)], spacing: 10) {
                                ForEach(recents) { ref in
                                    recentRow(ref)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 44)
            .padding(.top, 28)
            .padding(.bottom, 20)
        }
        .navigationTitle("")
    }

    private func panel<Content: View>(title: String, icon: String, tint: Color, count: Int,
                                      @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 9) {
                Image(systemName: icon).font(.system(size: 20, weight: .bold)).foregroundStyle(tint)
                Text("\(title) (\(count))")
                    .font(.system(size: 22, weight: .heavy))
                    .foregroundStyle(Palette.textPrimary)
                Spacer()
            }
            ScrollView { content() }
        }
        .padding(16)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(
            RoundedRectangle(cornerRadius: 18).fill(Color(hex: 0x0A1626).opacity(0.92))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18).stroke(Color(hex: 0x2B4A73).opacity(0.6), lineWidth: 1)
        )
    }

    private func emptyLine(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 20))
            .foregroundStyle(Palette.textMuted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 8)
    }

    private func favoriRow(_ item: MediaItem) -> some View {
        Button { onPlay(item) } label: {
            HStack(spacing: 12) {
                MediaLogo(url: item.logo, name: item.name, size: CGSize(width: 58, height: 58))
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.name)
                        .font(.system(size: 21, weight: .bold))
                        .foregroundStyle(Palette.textPrimary)
                        .lineLimit(1)
                    Text(item.currentProgram.isEmpty ? item.category : item.currentProgram)
                        .font(.system(size: 17))
                        .foregroundStyle(Palette.textMuted)
                        .lineLimit(1)
                    TVProgressBar(value: 0.4, height: 4)
                }
                Spacer(minLength: 0)
                Image(systemName: "star.fill")
                    .font(.system(size: 17))
                    .foregroundStyle(Palette.amber)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(hex: 0x14263F).opacity(0.85), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.card)
        .onLongPressGesture(minimumDuration: 0.7) { library.toggleFavorite(item) }
    }

    private func recentRow(_ ref: RecentRef) -> some View {
        Button {
            if let item = model.item(id: ref.id) { onPlay(item) }
        } label: {
            HStack(spacing: 12) {
                Poster(url: ref.logo, name: ref.name, width: 54, height: 74)
                VStack(alignment: .leading, spacing: 3) {
                    Text(ref.name)
                        .font(.system(size: 21, weight: .bold))
                        .foregroundStyle(Palette.textPrimary)
                        .lineLimit(2)
                    Text(ref.kind.title)
                        .font(.system(size: 16))
                        .foregroundStyle(Palette.textMuted)
                    TVProgressBar(value: ref.progress, height: 4)
                }
                Spacer(minLength: 0)
                Text("\(Int(ref.progress * 100))%")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Palette.textMuted)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(hex: 0x14263F).opacity(0.85), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.card)
    }
}