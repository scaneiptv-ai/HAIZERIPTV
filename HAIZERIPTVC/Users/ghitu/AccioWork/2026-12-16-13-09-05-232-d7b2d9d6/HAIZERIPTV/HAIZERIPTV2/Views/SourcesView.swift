import SwiftUI

/// Gestionnaire de sources.
/// L'ajout tient en un seul champ : on colle le lien M3U / Xtream, l'app détecte
/// le type, convertit automatiquement en Xtream Codes quand c'est possible et
/// lance la synchronisation immédiatement.
struct SourcesView: View {

    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore

    /// `true` = resynchronisation demandée (réimport complet du portail).
    /// `false` = simple changement de liste : le catalogue local s'affiche
    /// tout de suite, sans réimporter 16 000 chaînes.
    var onChanged: (Bool) -> Void
    var onEdit: (SourceConfig, Bool) -> Void

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()

            VStack(alignment: .leading, spacing: 18) {
                header

                if settings.sources.isEmpty {
                    emptyState
                } else {
                    ScrollView {
                        VStack(spacing: 14) {
                            // En tête de liste : la télécommande atteint toujours
                            // ce bouton, même quand une carte est déjà active.
                            addRow
                            ForEach(settings.sources) { source in
                                sourceRow(source)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                Spacer(minLength: 0)

                HStack {
                    TVHintBar(text: "OK : gérer la source · Appui long : renommer")
                    Spacer()
                }
            }
            .padding(.horizontal, 54)
            .padding(.top, 34)
            .padding(.bottom, 26)
        }
        .navigationTitle("")
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("MES SOURCES")
                    .font(.system(size: 34, weight: .black))
                    .foregroundStyle(Palette.textPrimary)
                Text("\(settings.sources.count) source(s) · Xtream Codes / playlist M3U / Stalker")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Palette.textMuted)
            }
            Spacer()
            Button {
                onEdit(SourceConfig(), true)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "plus").font(.system(size: 15, weight: .heavy))
                    Text("Ajouter une source IPTV").font(.system(size: 15, weight: .heavy))
                }
                .foregroundStyle(Palette.focusPillText)
                .padding(.horizontal, 18).padding(.vertical, 11)
                .background(Palette.focusPill, in: Capsule())
            }
            .buttonStyle(.card)
        }
        .focusSection()
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("AUCUNE SOURCE")
                .font(.system(size: 18, weight: .heavy))
                .foregroundStyle(Palette.amberBright)
            Text("Colle un lien M3U ou Xtream Codes : la source est créée et synchronisée aussitôt.")
                .font(.system(size: 17))
                .foregroundStyle(Palette.textSecondary)
            addRow
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel(radius: 20)
    }

    /// Bouton d'ajout de source, présent dans la liste (et dans l'état vide).
    private var addRow: some View {
        Button {
            onEdit(SourceConfig(), true)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "plus.circle.fill").font(.system(size: 20, weight: .heavy))
                Text("AJOUTER UNE AUTRE SOURCE").font(.system(size: 18, weight: .heavy))
                Spacer(minLength: 0)
            }
            .foregroundStyle(Palette.focusPillText)
            .padding(.horizontal, 18).padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.focusPill, in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.card)
    }

    private func sourceRow(_ source: SourceConfig) -> some View {
        let isActive = settings.activeSource?.id == source.id
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Image(systemName: source.kind.symbol)
                    .font(.system(size: 24))
                    .foregroundStyle(isActive ? Palette.emerald : Palette.textMuted)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 9) {
                        Text(source.displayName)
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(Palette.textPrimary)
                            .lineLimit(1)
                        if isActive {
                            Text("ACTIF")
                                .font(.system(size: 11, weight: .heavy))
                                .padding(.horizontal, 8).padding(.vertical, 2)
                                .background(Palette.emerald, in: Capsule())
                                .foregroundStyle(Palette.midnight)
                        }
                    }
                    Text("\(source.kind.title) · \(source.detail)")
                        .font(.system(size: 14))
                        .foregroundStyle(Palette.textMuted)
                        .lineLimit(1)
                    if let error = source.lastError, !error.isEmpty {
                        Text(error)
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.rose)
                            .lineLimit(1)
                    } else if source.lastCount > 0 {
                        Text("\(source.lastCount) contenus")
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.textMuted)
                    }
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 10) {
                rowButton(isActive ? "Source active" : "Activer", "checkmark.circle") {
                    // Bascule simple : le catalogue déjà enregistré pour cette
                    // liste s'affiche immédiatement, la mise à jour se fait
                    // derrière si la copie locale a plus de 12 h.
                    settings.activate(source)
                    onChanged(false)
                }
                rowButton("Renommer", "pencil") {
                    onEdit(source, false)
                }
                rowButton("Resynchroniser", "arrow.clockwise") {
                    // Le seul geste qui relit tout le portail. C'est le bouton
                    // demandé pour forcer un réimport après une bascule.
                    settings.activate(source)
                    onChanged(true)
                }
                rowButton("Supprimer", "trash", tint: Palette.rose) {
                    settings.deleteSource(source.id)
                    onChanged(false)
                }
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 20)
                .fill(isActive ? Palette.emerald.opacity(0.14) : Palette.glass)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .stroke(isActive ? Palette.emerald.opacity(0.6) : Palette.border, lineWidth: isActive ? 2 : 1)
        )
        .onLongPressGesture(minimumDuration: 0.7) { onEdit(source, false) }
    }

    private func rowButton(_ title: String, _ symbol: String, tint: Color = Palette.textSecondary,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 13, weight: .bold))
                Text(title).font(.system(size: 14, weight: .bold))
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(Palette.glassElevated, in: Capsule())
        }
        .buttonStyle(.card)
    }
}

// MARK: - Éditeur / import instantané

struct SourceEditorScreen: View {

    @ObservedObject var settings: SettingsStore
    @State var source: SourceConfig
    let isNew: Bool
    var onClose: () -> Void

    @FocusState private var focusedField: String?

    /// Lien collé : un seul champ pour tout (M3U, get.php, player_api.php).
    @State private var link: String = ""
    @State private var busy = false
    @State private var progress: String = ""
    @State private var outcome: ImportOutcome? = nil
    @State private var failure: String? = nil
    @State private var manual = false

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()

            VStack(alignment: .leading, spacing: 20) {
                title

                if isNew && !manual {
                    instantImport
                } else {
                    manualForm
                }

                Spacer(minLength: 0)

                footer
            }
            .padding(.horizontal, 54)
            .padding(.top, 34)
            .padding(.bottom, 26)

            if busy {
                busyOverlay
            }
        }
        .navigationTitle("")
        .onAppear {
            if !isNew { manual = true }
        }
    }

    // MARK: Titre

    private var title: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(isNew ? "AJOUTER UNE SOURCE" : "MODIFIER LA SOURCE")
                .font(.system(size: 30, weight: .black))
                .foregroundStyle(Palette.textPrimary)
            Text(isNew
                 ? "Colle ton lien M3U ou Xtream : détection, conversion en Xtream et synchronisation automatiques."
                 : "Ajuste les champs puis enregistre.")
                .font(.system(size: 15))
                .foregroundStyle(Palette.textMuted)
        }
    }

    // MARK: Import instantané

    private var instantImport: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "link")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Palette.focusCyan)

                TextField("http://serveur:8080/get.php?username=…&password=… ou http://…/playlist.m3u",
                          text: $link)
                    .font(.system(size: 20))
                    .textFieldStyle(.plain)
                    .foregroundStyle(Palette.textPrimary)
                    .focused($focusedField, equals: "link")
                    .onSubmit { importNow() }
            }
            .padding(.horizontal, 20).padding(.vertical, 18)
            .background(Palette.glassElevated, in: RoundedRectangle(cornerRadius: 14))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(focusedField == "link" ? Palette.focusCyan : Palette.border,
                            lineWidth: focusedField == "link" ? 2 : 1)
            )

            HStack(spacing: 16) {
                Button {
                    importNow()
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: "bolt.fill").font(.system(size: 16, weight: .bold))
                        Text("IMPORTER MAINTENANT").font(.system(size: 16, weight: .heavy))
                    }
                    .foregroundStyle(Palette.focusPillText)
                    .padding(.horizontal, 24).padding(.vertical, 13)
                    .background(Palette.focusPill, in: Capsule())
                }
                .buttonStyle(.card)
                .disabled(link.trimmingCharacters(in: .whitespaces).isEmpty)

                Button {
                    manual = true
                } label: {
                    Text("SAISIE MANUELLE")
                        .font(.system(size: 15, weight: .heavy))
                        .foregroundStyle(Palette.textSecondary)
                        .padding(.horizontal, 22).padding(.vertical, 13)
                        .glassPanel(radius: 22)
                }
                .buttonStyle(.card)

                Spacer(minLength: 0)
            }

            if let outcome {
                detection(outcome)
            } else if let failure {
                Text(failure)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Palette.rose)
                    .lineLimit(2)
            } else {
                Text("Astuce : un lien get.php (Xtream) est importé en quelques secondes, sans télécharger la playlist entière.")
                    .font(.system(size: 14))
                    .foregroundStyle(Palette.textMuted)
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel(radius: 20)
    }

    private func detection(_ result: ImportOutcome) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 9) {
                Image(systemName: result.convertedToXtream ? "bolt.circle.fill" : "list.bullet.rectangle")
                    .font(.system(size: 16))
                    .foregroundStyle(result.convertedToXtream ? Palette.emerald : Palette.amberBright)
                Text(result.note)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.textPrimary)
            }
            Text("Source enregistrée et synchronisation lancée.")
                .font(.system(size: 14))
                .foregroundStyle(Palette.textMuted)
        }
    }

    private var busyOverlay: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            VStack(spacing: 16) {
                ProgressView().scaleEffect(1.3)
                Text(progress.isEmpty ? "Import en cours…" : progress)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .padding(34)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22))
        }
    }

    private func importNow() {
        guard !busy else { return }
        let raw = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        busy = true
        failure = nil
        outcome = nil
        progress = "Analyse du lien…"

        Task { @MainActor in
            let result = await SourceImporter.build(from: raw)
            progress = result.convertedToXtream ? "Conversion en Xtream…" : "Ajout de la playlist…"
            var fresh = result.source
            fresh.lastError = nil
            settings.upsert(fresh)
            settings.activate(fresh)
            outcome = ImportOutcome(source: fresh,
                                    convertedToXtream: result.convertedToXtream,
                                    note: result.note)
            busy = false
            // La synchronisation démarre tout de suite derrière.
            onClose()
        }
    }

    // MARK: Formulaire manuel

    private var manualForm: some View {
        VStack(alignment: .leading, spacing: 16) {
            if isNew {
                HStack(spacing: 12) {
                    ForEach(SourceKind.allCases) { kind in
                        Button {
                            source.kind = kind
                        } label: {
                            VStack(spacing: 6) {
                                Image(systemName: kind.symbol).font(.system(size: 20))
                                Text(kind.title).font(.system(size: 14, weight: .bold))
                            }
                            .foregroundStyle(source.kind == kind ? Palette.focusPillText : Palette.textSecondary)
                            .frame(width: 230, height: 76)
                            .background(source.kind == kind ? Palette.focusPill : Palette.glassElevated,
                                        in: RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(.card)
                    }
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    field("Nom de la source", "name", placeholder: "Ma playlist")
                    switch source.kind {
                    case .xtream:
                        field("Serveur (http://…)", "server", placeholder: "http://mon-serveur.tv:8080")
                        field("Nom d'utilisateur", "user", placeholder: "identifiant")
                        field("Mot de passe", "pass", placeholder: "mot de passe", secure: true)
                    case .m3u:
                        field("Lien M3U / M3U8", "m3u", placeholder: "http://…/playlist.m3u")
                    case .stalker:
                        field("Portail (URL portal.php)", "portal", placeholder: "http://mon-portail.tv/c")
                        field("Adresse MAC", "mac", placeholder: "00:1A:79:XX:XX:XX")
                        field("Serial Number (optionnel)", "serial", placeholder: "")
                        field("Device ID (optionnel)", "device", placeholder: "")
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 14) {
            if isNew && manual {
                Button {
                    settings.upsert(source)
                    if isNew || settings.activeSource == nil {
                        settings.activate(source)
                    }
                    onClose()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 16, weight: .bold))
                        Text("ENREGISTRER & SYNCHRONISER").font(.system(size: 15, weight: .heavy))
                    }
                    .foregroundStyle(Palette.focusPillText)
                    .padding(.horizontal, 22).padding(.vertical, 12)
                    .background(Palette.focusPill, in: Capsule())
                }
                .buttonStyle(.card)
                .disabled(!source.isValid)
                .opacity(source.isValid ? 1 : 0.45)
            }

            if !isNew {
                Button {
                    settings.upsert(source)
                    onClose()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 16, weight: .bold))
                        Text("ENREGISTRER & SYNCHRONISER").font(.system(size: 15, weight: .heavy))
                    }
                    .foregroundStyle(Palette.focusPillText)
                    .padding(.horizontal, 22).padding(.vertical, 12)
                    .background(Palette.focusPill, in: Capsule())
                }
                .buttonStyle(.card)
                .disabled(!source.isValid)
                .opacity(source.isValid ? 1 : 0.45)
            }

            Button {
                onClose()
            } label: {
                Text("ANNULER")
                    .font(.system(size: 15, weight: .heavy))
                    .foregroundStyle(Palette.textSecondary)
                    .padding(.horizontal, 22).padding(.vertical, 12)
                    .glassPanel(radius: 22)
            }
            .buttonStyle(.card)

            if isNew && manual && !source.isValid {
                Text("Champs obligatoires manquants")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Palette.amberBright)
            }

            Spacer(minLength: 0)
        }
    }

    private func field(_ label: String, _ key: String, placeholder: String, secure: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Palette.textMuted)
            Group {
                if secure {
                    SecureField(placeholder, text: binding(for: key))
                } else {
                    TextField(placeholder, text: binding(for: key))
                }
            }
            .font(.system(size: 18))
            .textFieldStyle(.plain)
            .foregroundStyle(Palette.textPrimary)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(Palette.glassElevated, in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(focusedField == key ? Palette.focusCyan : Palette.border, lineWidth: focusedField == key ? 2 : 1)
            )
            .focused($focusedField, equals: key)
        }
    }

    private func binding(for key: String) -> Binding<String> {
        switch key {
        case "name": return $source.name
        case "server": return $source.server
        case "user": return $source.username
        case "pass": return $source.password
        case "m3u": return $source.m3uURL
        case "portal": return $source.portalURL
        case "mac": return $source.mac
        case "serial": return $source.serial
        case "device": return $source.deviceID
        default: return $source.name
        }
    }
}
