import SwiftUI

/// Gestionnaire de sources — reprise de `SourcesManagerScreen.kt` (Android).
/// L'édition se fait sur un écran dédié (plus de feuille modale : évite tout
/// plantage de présentation et reproduit le « Clavier TV » d'Android).
struct SourcesView: View {

    @ObservedObject var settings: SettingsStore
    @ObservedObject var library: LibraryStore

    var onChanged: () -> Void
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
                var fresh = SourceConfig()
                fresh.name = ""
                fresh.kind = .m3u
                onEdit(fresh, true)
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
        // Regroupe la barre haute : le focus peut ainsi remonter du bouton
        // « Ajouter » vers le titre puis vers les cartes de sources.
        .focusSection()
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("AUCUNE SOURCE")
                .font(.system(size: 18, weight: .heavy))
                .foregroundStyle(Palette.amberBright)
            Text("Xtream Codes (serveur + identifiant), une playlist M3U ou un portail Stalker.")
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
            var fresh = SourceConfig()
            fresh.name = ""
            fresh.kind = .m3u
            onEdit(fresh, true)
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
                    settings.activate(source)
                    onChanged()
                }
                rowButton("Renommer", "pencil") {
                    onEdit(source, false)
                }
                rowButton("Actualiser", "arrow.clockwise") {
                    settings.activate(source)
                    onChanged()
                }
                rowButton("Supprimer", "trash", tint: Palette.rose) {
                    settings.deleteSource(source.id)
                    onChanged()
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

// MARK: - Éditeur pleine page

struct SourceEditorScreen: View {

    @ObservedObject var settings: SettingsStore
    @State var source: SourceConfig
    let isNew: Bool
    var onClose: () -> Void

    @FocusState private var focusedField: String?

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()

            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(isNew ? "AJOUTER UNE SOURCE" : "MODIFIER LA SOURCE")
                            .font(.system(size: 30, weight: .black))
                            .foregroundStyle(Palette.textPrimary)
                        Text("Renseigne les champs puis valide avec Enregistrer.")
                            .font(.system(size: 14))
                            .foregroundStyle(Palette.textMuted)
                    }
                    Spacer()
                }

                HStack(spacing: 12) {
                    ForEach(SourceKind.allCases) { kind in
                        Button {
                            source.kind = kind
                        } label: {
                            VStack(spacing: 6) {
                                Image(systemName: kind.symbol).font(.system(size: 22))
                                Text(kind.title).font(.system(size: 15, weight: .bold))
                            }
                            .foregroundStyle(source.kind == kind ? Palette.focusPillText : Palette.textSecondary)
                            .frame(width: 250, height: 84)
                            .background(source.kind == kind ? Palette.focusPill : Palette.glassElevated,
                                        in: RoundedRectangle(cornerRadius: 16))
                        }
                        .buttonStyle(.card)
                    }
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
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

                HStack(spacing: 14) {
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

                    if !source.isValid {
                        Text("Champs obligatoires manquants")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Palette.amberBright)
                    }
                }
            }
            .padding(.horizontal, 54)
            .padding(.top, 34)
            .padding(.bottom, 26)
        }
        .navigationTitle("")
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
