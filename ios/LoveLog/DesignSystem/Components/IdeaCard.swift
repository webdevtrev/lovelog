import SwiftUI

/// Every idea belongs to a couple (or one person), so there is no "solo" variant. The 3 pt top bar is
/// the color of whoever created it. Status reads through the badge text, never card color alone.
struct IdeaCard: View {
    let title: String
    let meta: String
    let badge: Badge
    var secondBadge: Badge?
    var isSurprise = false
    let creatorColor: PersonColor
    /// Shown under the meta line: the signed-in person's rating, or empty stars while a review is owed.
    var rating: ShowRating = .none
    let id: String

    enum ShowRating: Equatable {
        case none
        case rated(Int)
        case owed
    }

    @ViewBuilder private var badges: some View {
        badge
        if let secondBadge { secondBadge }
        if isSurprise { Badge.surprise }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            creatorColor.color.frame(height: 3)
            VStack(alignment: .leading, spacing: Spacing.xs) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Spacing.xs) { badges }
                    VStack(alignment: .leading, spacing: Spacing.xxs) { badges }
                }
                Text(title)
                    .font(AppFont.cardTitle)
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if !meta.isEmpty {
                    Text(meta)
                        .font(AppFont.caption)
                        .foregroundStyle(Palette.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                switch rating {
                case .none: EmptyView()
                case .rated(let value): StarRating(rating: value, id: "\(id)-stars")
                case .owed: StarRating(rating: nil, id: "\(id)-stars")
                }
            }
            .padding(Spacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Palette.card)
        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(id)
    }
}
