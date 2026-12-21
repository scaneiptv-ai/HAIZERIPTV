import SwiftUI
import Combine

// MARK: - Briques d'interface reprises des maquettes Android TV

/// Pastille d'action de la barre haute (icône + libellé).
struct TVPillButton: View {
    var icon: String? = nil
    let title: String
    var accent: Color = Palette.textSecondary
    var filled: Bool = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                if let icon {
                    Image(systemName: icon).font(.system(size: 21, weight: .semibold))
                }
                Text(title).font(.system(size: 21, weight: .semibold))
            }
            .foregroundStyle(filled ? Palette.focusPillText : accent)
            .padding(.horizontal, 18).padding(.vertical, 11)
            .background(
                Capsule().fill(filled ? Palette.focusPill : Color(hex: 0x0E1B2E).opacity(0.92))
            )
            .overlay(
                Capsule().stroke(filled ? Color.clear : Color(hex: 0x2A3F5C), lineWidth: 1)
            )
        }
        .buttonStyle(.card)
    }
}

/// Barre de progression fine (cyan sur gris bleu).
struct TVProgressBar: View {
    var value: Double
    var tint: Color = Palette.focusCyan
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(hex: 0x24405F))
                Capsule()
                    .fill(tint)
                    .frame(width: max(3, geo.size.width * min(max(value, 0), 1)))
            }
        }
        .frame(height: height)
    }
}

/// Panneau latéral de catégories, style « sidebar » Android TV.
struct TVSidebar: View {
    struct Entry: Identifiable {
        var id: String { name }
        let name: String
        let label: String
        let icon: String
        let count: Int?
    }

    let entries: [Entry]
    @Binding var selection: String
    var width: CGFloat = 330

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(entries) { entry in
                    row(entry)
                }
            }
            .padding(.vertical, 6)
        }
        .frame(width: width, alignment: .leading)
        .padding(.vertical, 8)
    }

    private func row(_ entry: TVSidebar.Entry) -> some View {
        let isOn = selection == entry.name
        return Button {
            selection = entry.name
        } label: {
            HStack(spacing: 14) {
                Image(systemName: entry.icon)
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 26)
                Text(entry.label)
                    .font(.system(size: 23, weight: isOn ? .bold : .medium))
                    .lineLimit(1)
                Spacer(minLength: 6)
                if let count = entry.count {
                    Text("\(count)")
                        .font(.system(size: 17, weight: .semibold))
                        .opacity(0.7)
                }
            }
            .foregroundStyle(isOn ? Palette.focusPillText : Palette.textSecondary)
            .padding(.horizontal, 20).padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                Capsule().fill(isOn ? Palette.focusCyan : Color.clear)
            )
        }
        .buttonStyle(.card)
    }
}

/// Affiche de catalogue : badge d'épisodes, badge qualité, focus avec loupe + fiche.
struct TVPosterTile: View {
    let item: MediaItem
    var badge: String? = nil
    var quality: String? = nil
    var width: CGFloat = 220
    var height: CGFloat = 305
    var isFocused: Bool = false
    var isFavorite: Bool = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .top) {
                Poster(url: item.logo, name: item.name, width: width, height: height)

                HStack {
                    if let badge {
                        Text(badge)
                            .font(.system(size: 12, weight: .heavy))
                            .foregroundStyle(Palette.textPrimary)
                            .padding(.horizontal, 9).padding(.vertical, 4)
                            .background(.black.opacity(0.62), in: Capsule())
                    }
                    Spacer()
                    if let quality {
                        Text(quality)
                            .font(.system(size: 12, weight: .heavy))
                            .foregroundStyle(Palette.textPrimary)
                            .padding(.horizontal, 7).padding(.vertical, 4)
                            .background(.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 6))
                    }
                }
                .padding(9)

                if isFocused {
                    VStack {
                        Spacer()
                        Image(systemName: "play.fill")
                            .font(.system(size: 23, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(13)
                            .background(.black.opacity(0.45), in: Circle())
                        Spacer()
                    }
                }
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isFocused ? Palette.focusCyan : Color.clear, lineWidth: 3)
            )
            .overlay(alignment: .bottomLeading) {
                if isFocused {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.name)
                            .font(.system(size: 21, weight: .bold))
                            .foregroundStyle(Palette.textPrimary)
                            .lineLimit(2)
                        Text(meta)
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.textMuted)
                            .lineLimit(1)
                        if !item.plot.isEmpty {
                            Text(item.plot)
                                .font(.system(size: 12))
                                .foregroundStyle(Palette.textSecondary)
                                .lineLimit(3)
                        }
                    }
                    .padding(10)
                    .frame(width: width, alignment: .leading)
                    .background(.black.opacity(0.72))
                    .offset(y: height - 8)
                }
            }
        }
        .buttonStyle(.card)
    }

    private var meta: String {
        var parts: [String] = []
        if !item.year.isEmpty { parts.append(item.year) }
        if !item.rating.isEmpty { parts.append("★ \(item.rating)") }
        if !item.durationLabel.isEmpty { parts.append(item.durationLabel) }
        return parts.isEmpty ? item.category : parts.joined(separator: " · ")
    }
}

/// Ligne de chaîne : logo, numéro, nom, programme — focus clair comme sur Android TV.
struct TVChannelLine: View {
    let item: MediaItem
    var isSelected: Bool = false
    var showLogo: Bool = true
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                if showLogo {
                    MediaLogo(url: item.logo, name: item.name, size: CGSize(width: 54, height: 54))
                }
                HStack(spacing: 6) {
                    Text(item.displayNumber.isEmpty ? "•" : item.displayNumber + ".")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(isSelected ? Palette.midnight.opacity(0.6) : Palette.textMuted)
                    Text(item.name)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(isSelected ? Palette.focusPillText : Palette.textPrimary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(isSelected ? Palette.focusPill : Color(hex: 0x0A1626).opacity(0.65))
            )
        }
        .buttonStyle(.card)
    }
}

/// Horloge de la barre haute.
struct TVClock: View {
    @State private var now = Date()

    var body: some View {
        Text(text)
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(Palette.textSecondary)
            .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { value in
                now = value
            }
    }

    private var text: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: now)
    }
}
