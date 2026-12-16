import SwiftUI

struct SourcesView: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var library: LibraryStore

    @State private var editing: SourceConfig?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                HStack {
                    Text("Sources")
                        .font(.largeTitle.bold())
                    Spacer()
                    Button {
                        editing = SourceConfig()
                    } label: {
                        Label("Ajouter", systemImage: "plus")
                    }
                    .buttonStyle(.card)
                }

                if settings.sources.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Aucune source enregistrée")
                            .font(.title3)
                        Text("Ajoute un serveur Xtream Codes, une playlist M3U ou un portail Stalker.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 20)
                }

                ForEach(settings.sources) { source in
                    sourceRow(source)
                }

                if library.isLoading {
                    HStack(spacing: 14) {
                        ProgressView()
                        Text(library.status)
                    }
                    .padding(.top, 10)
                }

                if let error = library.errorMessage {
                    Text(error)
                        .foregroundStyle(.orange)
                }

                if let status = library.loadedSource {
                    Text("Source active : \(status.displayName)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(60)
        }
        .sheet(item: $editing) { source in
            SourceEditorView(source: source) { saved in
                settings.upsert(saved)
                editing = nil
            }
            .environmentObject(settings)
        }
    }

    private func sourceRow(_ source: SourceConfig) -> some View {
        HStack(alignment: .center, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text(source.displayName)
                    .font(.headline)
                Text("\(source.kind.title) · \(source.kind.subtitle)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if source.kind == .stalker {
                    Text("MAC : \(StalkerService.normalizeMAC(source.mac))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()

            Button {
                Task { await library.load(source: source, useHLS: settings.settings.useHLS) }
            } label: {
                Label("Charger", systemImage: "arrow.down.circle")
            }
            .buttonStyle(.card)

            Button {
                editing = source
            } label: {
                Label("Modifier", systemImage: "square.and.pencil")
            }
            .buttonStyle(.card)

            Button {
                settings.deleteSource(source.id)
            } label: {
                Label("Supprimer", systemImage: "trash")
            }
            .buttonStyle(.card)
        }
        .padding(20)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
    }
}

// MARK: - Éditeur

struct SourceEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: SourceConfig
    private let onSave: (SourceConfig) -> Void

    init(source: SourceConfig, onSave: @escaping (SourceConfig) -> Void) {
        _draft = State(initialValue: source)
        self.onSave = onSave
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                Text("Source")
                    .font(.title2.bold())

                HStack(spacing: 16) {
                    ForEach(SourceKind.allCases) { kind in
                        Button {
                            draft.kind = kind
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(kind.title).font(.callout)
                                Text(kind.subtitle)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(14)
                            .frame(width: 320, alignment: .leading)
                        }
                        .buttonStyle(.card)
                        .opacity(draft.kind == kind ? 1 : 0.6)
                    }
                }

                VStack(alignment: .leading, spacing: 18) {
                    field("Nom (facultatif)", text: $draft.name)

                    switch draft.kind {
                    case .xtream:
                        field("Serveur (ex. http://mon-serveur.tv:8080)", text: $draft.server)
                        field("Utilisateur", text: $draft.username)
                        field("Mot de passe", text: $draft.password, secure: true)
                    case .m3u:
                        field("Lien M3U / M3U8", text: $draft.m3uURL)
                    case .stalker:
                        field("Portail (ex. http://portail.tv/c)", text: $draft.portalURL)
                        field("Adresse MAC autorisée (00:1A:79:XX:XX:XX)", text: $draft.mac)
                    }
                }

                HStack(spacing: 20) {
                    Button {
                        onSave(draft)
                        dismiss()
                    } label: {
                        Label("Enregistrer", systemImage: "checkmark.circle.fill")
                    }
                    .buttonStyle(.card)
                    .disabled(!draft.isValid)

                    Button {
                        dismiss()
                    } label: {
                        Label("Annuler", systemImage: "xmark.circle")
                    }
                    .buttonStyle(.card)
                }
            }
            .padding(60)
        }
    }

    private func field(_ label: String, text: Binding<String>, secure: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            if secure {
                SecureField("", text: text)
                    .frame(width: 900)
            } else {
                TextField("", text: text)
                    .frame(width: 900)
            }
        }
    }
}
