import SwiftUI

/// Palette minimale reprise de la v1 : les modules partages (LogStore,
/// reglages) y font reference. Les vues de la v2 utilisent Theme2.
enum Palette {
    static let midnight = Color(hex: 0x020B24)
    static let abyss = Color(hex: 0x041744)
    static let royalBlue = Color(hex: 0x082D7B)
    static let sapphire = Color(hex: 0x0F4EC2)
    static let azure = Color(hex: 0x1E6BF1)
    static let glass = Color(hex: 0x072461).opacity(0.80)
    static let glassElevated = Color(hex: 0x0B3280).opacity(0.90)
    static let border = Color(hex: 0x7DD3FC).opacity(0.30)
    static let borderBright = Color(hex: 0x60A5FA)
    static let text = Color.white
    static let textSecondary = Color(hex: 0xA9BFEA)
    static let emerald = Color(hex: 0x34D399)
    static let amber = Color(hex: 0xF59E0B)
    static let amberBright = Color(hex: 0xFBBF24)
    static let rose = Color(hex: 0xFB7185)
}