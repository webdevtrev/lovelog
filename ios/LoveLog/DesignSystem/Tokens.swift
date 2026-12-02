import SwiftUI

// Design tokens from docs/design/src/design-system.html. Views use these names, never raw hex.

extension Color {
    /// `Color(hex: 0xB15366)`
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

enum Palette {
    /// Page background: dusk-grey, not cream.
    static let paper = Color(hex: 0xEDEAF0)
    /// Raised surfaces and sheets.
    static let card = Color(hex: 0xFBFAFC)
    /// Primary text.
    static let ink = Color(hex: 0x211D2A)
    static let inkSoft = Color(hex: 0x5A5564)
    /// Borders and dividers.
    static let hairline = Color(hex: 0xDBD6E2)
    /// Dusk plum: the color a couple makes together; appears only on shared surfaces.
    static let plum = Color(hex: 0x6B4A6E)
    /// Warm gold: "needs review", filled stars. Never a person color and too light for text.
    static let gold = Color(hex: 0xB4842D)
    /// Gold for text, e.g. "needs review" labels (4.7:1 on card).
    static let goldInk = Color(hex: 0x86601F)
    /// Empty stars and unchecked boxes on a card (3:1).
    static let mutedMark = Color(hex: 0x948D9E)
    static let goldTint = Color(hex: 0xF4E9D3)
    /// Destructive actions.
    static let destructive = Color(hex: 0xB42318)
}

/// A person's color. Keys match `palette_colors.key` in the database; the hex comes from the table when
/// it is loaded and falls back to the launch values, so a new color row appears without an app update.
struct PersonColor: Hashable, Sendable, Identifiable {
    let key: String
    let hex: UInt32
    let tintHex: UInt32

    var id: String { key }
    var color: Color { Color(hex: hex) }
    /// A soft wash of the color for badges and selected states.
    var tint: Color { Color(hex: tintHex) }

    static let rose = PersonColor(key: "rose", hex: 0xB15366, tintHex: 0xF3E1E3)
    static let teal = PersonColor(key: "teal", hex: 0x2E6B66, tintHex: 0xE1EBE8)

    static let launch: [PersonColor] = [.rose, .teal]

    /// Resolves a profile's `color` key. Unknown keys use a database row when given, else rose.
    static func named(_ key: String, palette: [PaletteColor] = []) -> PersonColor {
        if let known = launch.first(where: { $0.key == key }) { return known }
        if let row = palette.first(where: { $0.key == key }), let hex = UInt32(row.hex.dropFirst(), radix: 16) {
            return PersonColor(key: key, hex: hex, tintHex: PersonColor.derivedTint(of: hex))
        }
        return .rose
    }

    /// 16% of the color over white, which lands within a shade of the hand-picked rose and teal tints.
    static func derivedTint(of hex: UInt32) -> UInt32 {
        func mix(_ channel: UInt32) -> UInt32 { UInt32((Double(channel) * 0.16 + 255 * 0.84).rounded()) }
        return mix((hex >> 16) & 0xFF) << 16 | mix((hex >> 8) & 0xFF) << 8 | mix(hex & 0xFF)
    }
}

/// 8 pt grid.
enum Spacing {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let s: CGFloat = 12
    static let m: CGFloat = 16
    static let l: CGFloat = 24
    static let xl: CGFloat = 32
    static let xxl: CGFloat = 48
}

enum Radius {
    /// Cards and sheets.
    static let card: CGFloat = 20
    /// Buttons and inputs.
    static let control: CGFloat = 14
    /// Avatars and badges.
    static let full: CGFloat = 999
}

/// Minimum tappable size (Apple HIG).
enum Hit {
    static let minimum: CGFloat = 44
}
