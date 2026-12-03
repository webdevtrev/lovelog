import SwiftUI

/// Status reads through badge text, never through card color alone.
struct Badge: View {
    enum Style: Equatable {
        /// "planned": a teal wash.
        case planned
        /// "needs review": gold wash, gold-ink text. A quiet label, never an alarm.
        case needsReview
        /// Anything else ("lived", "archived").
        case neutral
        /// A planned date, or "No date set": outlined, in the data face.
        case date
        /// "completed Jul 12".
        case lived
        /// An idea's category.
        case category(String)
    }

    let text: String
    var style: Style = .planned

    var body: some View {
        Text(text)
            .font(style == .date ? AppFont.data : AppFont.badge)
            .foregroundStyle(foreground)
            .padding(.horizontal, Spacing.xs + 2)
            .padding(.vertical, Spacing.xxs)
            .background(background, in: Capsule())
            .overlay { if style == .date { Capsule().strokeBorder(Palette.hairline, lineWidth: 1) } }
            .accessibilityLabel(text)
    }

    private var foreground: Color {
        switch style {
        case .planned: PersonColor.teal.color
        case .needsReview: Palette.goldInk
        case .neutral, .date: Palette.inkSoft
        case .lived: PersonColor.rose.color
        case .category(let key):
            switch key {
            case "outdoors": PersonColor.teal.color
            case "culture": Palette.goldInk
            case "playful": Palette.plum
            default: PersonColor.rose.color
            }
        }
    }

    private var background: Color {
        switch style {
        case .planned: PersonColor.teal.tint
        case .needsReview: Palette.goldTint
        case .neutral: Palette.paper
        case .date: Palette.card
        case .lived: PersonColor.rose.tint
        case .category(let key):
            switch key {
            case "outdoors": PersonColor.teal.tint
            case "culture": Palette.goldTint
            case "playful": Palette.plum.opacity(0.12)
            default: PersonColor.rose.tint
            }
        }
    }
}
