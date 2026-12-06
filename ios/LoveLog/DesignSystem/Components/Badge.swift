import SwiftUI

/// Status reads through badge text, never through card color alone.
struct Badge: View {
    /// Only its creator ever sees this one.
    static let surprise = Badge(text: "Surprise", style: .lived, systemImage: "gift")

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
    var systemImage: String?

    var body: some View {
        HStack(spacing: Spacing.xxs) {
            if let systemImage { Image(systemName: systemImage).accessibilityHidden(true) }
            Text(text)
        }
            .font(style == .date ? AppFont.data : AppFont.badge)
            .foregroundStyle(foreground)
            .padding(.horizontal, Spacing.xs + 2)
            .padding(.vertical, Spacing.xxs)
            .background(background, in: Capsule())
            .overlay { if style == .date { Capsule(style: .circular).strokeBorder(Palette.hairline, lineWidth: 1) } }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
    }

    private var foreground: Color {
        switch style {
        case .planned: PersonColor.teal.color
        case .needsReview: Palette.goldInk
        // .lived and .category are gray for now, so rose and teal keep meaning a person.
        case .neutral, .date, .lived, .category: Palette.inkSoft
        }
    }

    private var background: Color {
        switch style {
        case .planned: PersonColor.teal.tint
        case .needsReview: Palette.goldTint
        case .neutral: Palette.paper
        case .date: Palette.card
        case .lived, .category: Palette.hairline.opacity(0.55)
        }
    }
}
