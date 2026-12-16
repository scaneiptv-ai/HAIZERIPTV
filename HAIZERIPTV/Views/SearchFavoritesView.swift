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
            LinearGradient(colors: [Palette.deep, .black], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 22) {
                Text("Recherche").font(.system(size: 40, weight: .bold))

                HStack(spacing: 18) {
                    HStack(spacing: 12) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.5))
                        TextField("Nom d'une chaîne, d'un film, d'une série ou d'une catégorie", text: $query)
                            .font(.system(size: 22))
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
                    .font(.system(size: 17)).foregroundStyle(.white.opacity(0.5))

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

    private var favorites: [MediaItem] {
        model.items.filter { library.isFavorite($0.id) }
    }

    private var recents: [MediaItem] {
        library.data.recents.compactMap { ref in model.item(id: ref.id) }
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Palette.deep, .black], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    HStack {
                        Text("Favoris & Récents").font(.system(size: 40, weight: .bold))
                        Spacer()
                        Button("Effacer l'historique") {
                            library.clearRecents()
                        }
                        .buttonStyle(.card)
                    }

                    if favorites.isEmpty {
                        Text("Aucun favori. Appuie sur ★ dans une fiche ou pendant la lecture.")
                            .font(.system(size: 19)).foregroundStyle(.white.opacity(0.6))
                    } else {
                        RailTitle(title: "MES FAVORIS", count: favorites.count)
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 18), GridItem(.flexible(), spacing: 18)], spacing: 12) {
                            ForEach(favorites) { item in
                                ChannelCard(item: item, isFavorite: true, showLogo: settings.settings.showLogos) {
                                    onPlay(item)
                                }
                            }
                        }
                    }

                    if !recents.isEmpty {
                        RailTitle(title: "LECTURES RÉCENTES", count: recents.count)
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 18), GridItem(.flexible(), spacing: 18)], spacing: 12) {
                            ForEach(recents) { item in
                                ChannelCard(item: item, isFavorite: library.isFavorite(item.id),
                                            showLogo: settings.settings.showLogos) {
                                    onPlay(item)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 60)
                .padding(.vertical, 40)
            }
        }
        .navigationTitle("Favoris")
    }
}
