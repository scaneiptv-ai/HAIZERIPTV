import SwiftUI

/// Palette reprise à l'identique de l'app Android (com.example.ui.theme.Color.kt).
enum Palette {
    // Surfaces bleu royal
    static let midnight = Color(hex: 0x020B24)
    static let abyss = Color(hex: 0x041744)
    static let royalBlue = Color(hex: 0x082D7B)
    static let sapphire = Color(hex: 0x0F4EC2)
    static let azure = Color(hex: 0x1E6BF1)

    // Panneaux vitrés
    static let glass = Color(hex: 0x072461).opacity(0.80)
    static let glassElevated = Color(hex: 0x0B3280).opacity(0.90)
    static let border = Color(hex: 0x7DD3FC).opacity(0.30)
    static let borderBright = Color(hex: 0x60A5FA)

    // Focus
    static let focusCyan = Color(hex: 0x38BDF8)
    static let focusPill = Color(hex: 0xF1F6FF)
    static let focusPillText = Color(hex: 0x061E54)

    // Accents
    static let amber = Color(hex: 0xF59E0B)
    static let amberBright = Color(hex: 0xFBBF24)
    static let liveRed = Color(hex: 0xEF4444)
    static let emerald = Color(hex: 0x10B981)
    static let rose = Color(hex: 0xFB7185)

    // Texte
    static let textPrimary = Color(hex: 0xF8FAFC)
    static let textSecondary = Color(hex: 0xBFD4F5)
    static let textMuted = Color(hex: 0x7FA3D9)

    // Alias historiques (compatibilité des écrans existants)
    static let green = focusCyan
    static let deep = midnight
    static let card = Color(hex: 0x072461).opacity(0.80)
    static let cardStrong = Color(hex: 0x0B3280).opacity(0.90)

    /// Fond dégradé commun à tous les écrans (bleu royal 10-foot).
    static var background: some View {
        ZStack {
            Color(hex: 0x050A16)
            RadialGradient(
                colors: [Color(hex: 0x123A73).opacity(0.75), Color(hex: 0x050A16).opacity(0.0)],
                center: .init(x: 0.5, y: -0.1),
                startRadius: 40,
                endRadius: 1150
            )
            RadialGradient(
                colors: [Color(hex: 0x0B2450).opacity(0.55), Color(hex: 0x050A16).opacity(0.0)],
                center: .init(x: 0.08, y: 1.05),
                startRadius: 30,
                endRadius: 900
            )
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: 1.0
        )
    }
}

/// Panneau vitré : fond bleu translucide + liseré cyan.
struct GlassPanel: ViewModifier {
    var radius: CGFloat = 22
    var strong: Bool = false

    func body(content: Content) -> some View {
        content
            .background(strong ? Palette.glassElevated : Palette.glass, in: RoundedRectangle(cornerRadius: radius))
            .overlay(
                RoundedRectangle(cornerRadius: radius)
                    .stroke(Palette.border, lineWidth: 1)
            )
    }
}

extension View {
    func glassPanel(radius: CGFloat = 22, strong: Bool = false) -> some View {
        modifier(GlassPanel(radius: radius, strong: strong))
    }

    /// Fond bleu royal plein écran.
    func tvBackground() -> some View {
        background(Palette.background.ignoresSafeArea())
    }
}

/// Titre de bandeau (traduction des `Text` Android en casse haute).
struct TVSectionTitle: View {
    let text: String
    var subtitle: String? = nil
    var accent: Color = Palette.focusCyan

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            RoundedRectangle(cornerRadius: 2)
                .fill(accent)
                .frame(width: 4, height: 22)
            Text(text)
                .font(.system(size: 22, weight: .heavy))
                .foregroundStyle(Palette.textPrimary)
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Palette.textMuted)
            }
        }
    }
}

/// Barre d'aide en bas d'écran, comme sur Android.
struct TVHintBar: View {
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "appletvremote.gen4").font(.system(size: 15))
                .foregroundStyle(Palette.textMuted)
            Text(text)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Palette.textMuted)
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 8)
        .glassPanel(radius: 18)
    }
}

// MARK: - Logo / affiche

struct MediaLogo: View {
    let url: String
    let name: String
    var size: CGSize = CGSize(width: 120, height: 68)

    @State private var manquee = false

    private var montreImage: Bool { !url.isEmpty && !manquee }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(Palette.glass)
            if montreImage {
                RemoteImage(url: url, contentMode: .fit, padding: 4) { manquee = true }
            } else {
                // URL vide, logo mort (404) ou illisible : initiales de la
                // chaîne au lieu d'une case vide ou d'un carré gris.
                placeholder
            }
        }
        .frame(width: size.width, height: size.height)
        .onChange(of: url) { _ in manquee = false }
    }

    private var placeholder: some View {
        Text(initials)
            .font(.system(size: min(size.height * 0.42, 26), weight: .heavy))
            .foregroundStyle(Palette.textMuted)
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

    @State private var manquee = false

    private var montreImage: Bool { !url.isEmpty && !manquee }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14).fill(Palette.glass)
            if montreImage {
                // 2.87 : l'affiche entiere, jamais rognee. Le portail melange
                // des jaquettes 2:3 et des captures 16:9 : un `.fill` coupait
                // les bords des secondes (visages et titres hors cadre). Un
                // `.fit` dans le meme cadre montre toute l'image ; le fond
                // vitre comble les marges. Pas de `.interpolation` ici : ce
                // modificateur n'existe que sur `Image`, pas sur une vue
                // generique. Le lissage est deja fait par `ImageStore`.
                RemoteImage(url: url, contentMode: .fit) { manquee = true }
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            } else {
                // Image absente, ou chargement echoue : on affiche le nom
                // plutot qu'une case vide.
                fallback
            }
        }
        .frame(width: width, height: height)
        .clipped()
        // Si la vue est reutilisee avec une autre affiche, l'echec precedent
        // ne doit pas la condamner : on repart d'une chance.
        .onChange(of: url) { _ in manquee = false }
    }

    private var fallback: some View {
        VStack(spacing: 8) {
            Image(systemName: "film").font(.system(size: 34)).foregroundStyle(Palette.textMuted)
            Text(name).font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Palette.textSecondary)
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
                            .foregroundStyle(Palette.textSecondary)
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
                    .foregroundStyle(Palette.textSecondary)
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
            if let count { Text("\(count)").font(.system(size: 18, weight: .medium)).foregroundStyle(Palette.textMuted) }
        }
    }
}

// MARK: - États

struct LoadingState: View {
    let text: String

    var body: some View {
        VStack(spacing: 18) {
            ProgressView().scaleEffect(1.4)
            Text(text).font(.system(size: 22)).foregroundStyle(Palette.textSecondary)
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
                .foregroundStyle(Palette.textSecondary)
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
                    Text("\(count)").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.textMuted)
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 10)
            .background(isOn ? Palette.green.opacity(0.9) : Palette.glassElevated, in: Capsule())
            .foregroundStyle(isOn ? Palette.focusPillText : Palette.textSecondary)
        }
        .buttonStyle(.plain)
    }
}
