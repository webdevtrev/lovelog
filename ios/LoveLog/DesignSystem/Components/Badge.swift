import SwiftUI

/// Status reads through badge text, never through card color alone.
struct Badge: View {
    enum Style {
        /// "planned": a teal wash.
        case planned
        /// "needs review": gold wash, gold-ink text. A quiet label, never an alarm.
        case needsReview
        /// Anything else ("lived", "archived").
        case neutral
    }

    let text: String
    var style: Style = .planned

    var body: some View {
        Text(text)
            .font(AppFont.badge)
            .foregroundStyle(foreground)
            .padding(.horizontal, Spacing.xs + 2)
            .padding(.vertical, Spacing.xxs)
            .background(background, in: Capsule())
            .accessibilityLabel(text)
    }

    private var foreground: Color {
        switch style {
        case .planned: PersonColor.teal.color
        case .needsReview: Palette.goldInk
        case .neutral: Palette.inkSoft
        }
    }

    private var background: Color {
        switch style {
        case .planned: PersonColor.teal.tint
        case .needsReview: Palette.goldTint
        case .neutral: Palette.paper
        }
    }
}
