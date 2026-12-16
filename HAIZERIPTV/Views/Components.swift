import SwiftUI

enum Palette {
    static let green = Color(red: 0.20, green: 0.85, blue: 0.55)
    static let deep = Color(red: 0.04, green: 0.07, blue: 0.06)
    static let card = Color.white.opacity(0.07)
    static let cardStrong = Color.white.opacity(0.12)
}

// MARK: - Logo / affiche

struct MediaLogo: View {
    let url: String
    let name: String
    var size: CGSize = CGSize(width: 120, height: 68)

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.08))
            if let link = URL(string: url), !url.isEmpty {
                AsyncImage(url: link) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFit().padding(4)
                    default:
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private var placeholder: some View {
        Text(initials)
            .font(.system(size: min(size.height * 0.42, 26), weight: .heavy))
            .foregroundStyle(.white.opacity(0.55))
    }

    private var initials: String {
        let letters = name.split(separator: " ").prefix(2).compactMap { $0.first }
        return String(letters).uppercased()
    }
}

struct Poster: View {
    let url: String
    let name: String
    var width: CGFloat = 240
    var height: CGFloat = 340

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.08))
            if let link = URL(string: url), !url.isEmpty {
                AsyncImage(url: link) { phase in
                    if case .success(let image) = phase {
                        image.resizable().scaledToFill()
                    } else {
                        fallback
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 14))
            } else {
                fallback
            }
        }
        .frame(width: width, height: height)
        .clipped()
    }

    private var fallback: some View {
        VStack(spacing: 8) {
            Image(systemName: "film").font(.system(size: 34)).foregroundStyle(.white.opacity(0.4))
            Text(name).font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white.opacity(0.6))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .padding(.horizontal, 10)
        }
    }
}

// MARK: - Cartes focusables

struct ChannelCard: View {
    let item: MediaItem
    let isFavorite: Bool
    let showLogo: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                if showLogo {
                    MediaLogo(url: item.logo, name: item.name, size: CGSize(width: 96, height: 56))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.name)
                        .font(.system(size: 20, weight: .semibold))
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        if !item.displayNumber.isEmpty {
                            Text("#\(item.displayNumber)")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(Palette.green)
                        }
                        Text(item.currentProgram.isEmpty ? item.category : item.currentProgram)
                            .font(.system(size: 15))
                            .foregroundStyle(.white.opacity(0.6))
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if isFavorite {
                    Image(systemName: "star.fill").foregroundStyle(.yellow).font(.system(size: 16))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.card)
    }
}

struct SectionTile: View {
    let title: String
    let subtitle: String
    let symbol: String
    var accent: Color = Palette.green
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundStyle(accent)
                Spacer(minLength: 0)
                Text(title).font(.system(size: 26, weight: .bold))
                Text(subtitle)
                    .font(.system(size: 16))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(2)
            }
            .padding(22)
            .frame(width: 300, height: 200, alignment: .leading)
        }
        .buttonStyle(.card)
    }
}

struct RailTitle: View {
    let title: String
    var count: Int? = nil

    var body: some View {
        HStack(spacing: 10) {
            Text(title).font(.system(size: 26, weight: .bold))
            if let count { Text("\(count)").font(.system(size: 18, weight: .medium)).foregroundStyle(.white.opacity(0.45)) }
        }
    }
}

// MARK: - États

struct LoadingState: View {
    let text: String

    var body: some View {
        VStack(spacing: 18) {
            ProgressView().scaleEffect(1.4)
            Text(text).font(.system(size: 22)).foregroundStyle(.white.opacity(0.7))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct MessageState: View {
    let symbol: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: symbol).font(.system(size: 52)).foregroundStyle(Palette.green.opacity(0.8))
            Text(title).font(.system(size: 28, weight: .bold))
            Text(message)
                .font(.system(size: 20))
                .foregroundStyle(.white.opacity(0.65))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 780)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct ChipRow: View {
    let categories: [Category]
    @Binding var selection: String
    var onHide: ((String) -> Void)? = nil

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                chip("Toutes", count: nil, isOn: selection == "")
                ForEach(categories) { category in
                    chip(category.name, count: category.count, isOn: selection == category.name)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func chip(_ title: String, count: Int?, isOn: Bool) -> some View {
        Button(action: { selection = (title == "Toutes" ? "" : title) }) {
            HStack(spacing: 8) {
                Text(title).font(.system(size: 18, weight: isOn ? .bold : .medium))
                if let count {
                    Text("\(count)").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(0.5))
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 10)
            .background(isOn ? Palette.green.opacity(0.9) : Color.white.opacity(0.08), in: Capsule())
            .foregroundStyle(isOn ? .black : .white)
        }
        .buttonStyle(.plain)
    }
}
