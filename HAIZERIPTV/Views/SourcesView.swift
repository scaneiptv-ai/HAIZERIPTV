import SwiftUI

struct SourcesView: View {

    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore

    var onChanged: () -> Void

    @State private var editing: SourceConfig? = nil
    @State private var isNew = false

    var body: some View {
        ZStack {
            LinearGradient(colors: [Palette.deep, .black], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    if settings.sources.isEmpty {
                        emptyState
                    } else {
                        ForEach(settings.sources) { source in
                            sourceRow(source)
                        }
                    }
                }
                .padding(.horizontal, 60)
                .padding(.vertical, 40)
            }
        }
        .navigationTitle("Sources")
        .sheet(item: $editing) { source in
            SourceEditorView(source: source, isNew: isNew) { saved in
                settings.upsert(saved)
                if isNew || settings.activeSource == nil {
                    settings.activate(saved)
                }
                editing = nil
                onChanged()
            } onCancel: {
                editing = nil
            }
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Sources & Playlists").font(.system(size: 40, weight: .bold))
                Text("Xtream Codes · M3U · Stalker").font(.system(size: 18)).foregroundStyle(.white.opacity(0.55))
            }
            Spacer()
            Button {
                var fresh = SourceConfig()
                fresh.name = ""
                isNew = true
                editing = fresh
            } label: {
                Label("Ajouter une source", systemImage: "plus")
                    .padding(.horizontal, 20).padding(.vertical, 12)
            }
            .buttonStyle(.card)
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Aucune playlist configurée").font(.system(size: 26, weight: .bold))
            Text("Ajoute une source : Xtream Codes (serveur + identifiant), une playlist M3U ou un portail Stalker.")
                .font(.system(size: 19)).foregroundStyle(.white.opacity(0.65))
        }
        .padding(30)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 20))
    }

    private func sourceRow(_ source: SourceConfig) -> some View {
        let isActive = settings.activeSource?.id == source.id
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                Image(systemName: source.kind.symbol)
                    .font(.system(size: 26))
                    .foregroundStyle(isActive ? Palette.green : .white.opacity(0.6))
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 10) {
                        Text(source.displayName).font(.system(size: 24, weight: .semibold))
                        if isActive {
                            Text("ACTIVE")
                                .font(.system(size: 13, weight: .heavy))
                                .padding(.horizontal, 9).padding(.vertical, 3)
                                .background(Palette.green, in: Capsule())
                                .foregroundStyle(.black)
                        }
                    }
                    Text("\(source.kind.title) · \(source.detail)")
                        .font(.system(size: 16)).foregroundStyle(.white.opacity(0.55))
                    if let error = source.lastError, !error.isEmpty {
                        Text(error).font(.system(size: 15)).foregroundStyle(.orange)
                    } else if source.lastCount > 0 {
                        Text("\(source.lastCount) contenus").font(.system(size: 15)).foregroundStyle(.white.opacity(0.45))
                    }
                }
                Spacer()
            }
            HStack(spacing: 14) {
                Button(isActive ? "Source active" : "Activer") {
                    settings.activate(source)
                    onChanged()
                }
                .buttonStyle(.card)

                Button("Modifier") {
                    isNew = false
                    editing = source
                }
                .buttonStyle(.card)

                Button("Actualiser") {
                    settings.activate(source)
                    onChanged()
                }
                .buttonStyle(.card)

                Button("Supprimer") {
                    settings.deleteSource(source.id)
                    onChanged()
                }
                .buttonStyle(.card)
            }
        }
        .padding(24)
        .background(isActive ? Palette.green.opacity(0.10) : Palette.card, in: RoundedRectangle(cornerRadius: 20))
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .stroke(isActive ? Palette.green.opacity(0.5) : .clear, lineWidth: 2)
        )
    }
}

// MARK: - Éditeur

struct SourceEditorView: View {

    @State var source: SourceConfig
    let isNew: Bool
    var onSave: (SourceConfig) -> Void
    var onCancel: () -> Void

    var body: some View {
        ZStack {
            LinearGradient(colors: [Palette.deep, .black], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text(isNew ? "Ajouter une source" : "Modifier la source")
                        .font(.system(size: 34, weight: .bold))

                    HStack(spacing: 12) {
                        ForEach(SourceKind.allCases) { kind in
                            Button {
                                source.kind = kind
                            } label: {
                                VStack(spacing: 6) {
                                    Image(systemName: kind.symbol).font(.system(size: 24))
                                    Text(kind.title).font(.system(size: 16, weight: .semibold))
                                }
                                .frame(width: 220, height: 92)
                            }
                            .buttonStyle(.card)
                            .overlay(
                                RoundedRectangle(cornerRadius: 14)
                                    .stroke(source.kind == kind ? Palette.green : .clear, lineWidth: 2)
                            )
                        }
                    }

                    field("Nom de la source", text: $source.name, placeholder: "Ma playlist")

                    switch source.kind {
                    case .xtream:
                        field("Serveur (http://…)", text: $source.server, placeholder: "http://mon-serveur.tv:8080")
                        field("Nom d'utilisateur", text: $source.username, placeholder: "identifiant")
                        field("Mot de passe", text: $source.password, placeholder: "mot de passe", secure: true)
                    case .m3u:
                        field("Lien M3U / M3U8", text: $source.m3uURL, placeholder: "http://…/playlist.m3u")
                    case .stalker:
                        field("Portail (URL portal.php)", text: $source.portalURL, placeholder: "http://mon-portail.tv/c")
                        field("Adresse MAC", text: $source.mac, placeholder: "00:1A:79:XX:XX:XX")
                        field("Serial Number (optionnel)", text: $source.serial, placeholder: "")
                        field("Device ID (optionnel)", text: $source.deviceID, placeholder: "")
                    }

                    if !source.isValid {
                        Text("Renseigne les champs obligatoires pour pouvoir enregistrer.")
                            .font(.system(size: 16)).foregroundStyle(.orange)
                    }

                    HStack(spacing: 18) {
                        Button {
                            onSave(source)
                        } label: {
                            Label("Enregistrer & synchroniser", systemImage: "checkmark.circle")
                                .padding(.horizontal, 22).padding(.vertical, 12)
                        }
                        .buttonStyle(.card)
                        .disabled(!source.isValid)

                        Button("Annuler") { onCancel() }
                            .buttonStyle(.card)
                    }
                }
                .padding(50)
            }
        }
    }

    private func field(_ label: String, text: Binding<String>, placeholder: String, secure: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.system(size: 17, weight: .medium)).foregroundStyle(.white.opacity(0.65))
            Group {
                if secure {
                    SecureField(placeholder, text: text)
                } else {
                    TextField(placeholder, text: text)
                }
            }
            .font(.system(size: 22))
            .textFieldStyle(.plain)
            .padding(.horizontal, 18).padding(.vertical, 14)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        }
    }
}
