import SwiftUI

/// Each person's rating, side by side. Ratings are never averaged inside a couple.
struct PartnerRatings: View {
    struct Entry: Identifiable {
        enum State: Equatable {
            case rated(Int)
            /// They haven't reviewed yet.
            case notYet
            /// They have, but you can't see it until you save yours.
            case hiddenUntilYouReview
        }

        let name: String
        let color: PersonColor
        let state: State
        var id: String { name }
    }

    let entries: [Entry]
    var id = "partner-ratings"

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            ForEach(entries) { entry in
                HStack(spacing: Spacing.xs) {
                    Circle().fill(entry.color.color).frame(width: 10, height: 10)
                    Text(entry.name).font(AppFont.label).foregroundStyle(Palette.ink)
                    switch entry.state {
                    case .rated(let value):
                        StarRating(rating: value, id: "\(id)-\(entry.name.lowercased())")
                    case .notYet:
                        Text("hasn't reviewed yet").font(AppFont.caption).foregroundStyle(Palette.inkSoft).fixedSize(horizontal: false, vertical: true)
                    case .hiddenUntilYouReview:
                        Text("reviewed · you'll see it after you add yours").font(AppFont.caption).foregroundStyle(Palette.inkSoft).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .accessibilityIdentifier(id)
    }
}
