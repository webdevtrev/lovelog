import SwiftUI

/// Five stars. Display mode shows a rating (or empty stars when nothing is saved); pass `onSelect`
/// for input mode, which has 44 pt targets, a selection haptic and a VoiceOver adjustable control.
struct StarRating: View {
    var rating: Int?
    var onSelect: ((Int) -> Void)?
    /// Star size in display mode. Input stars are always large enough to tap.
    var displaySize: CGFloat = 14
    var id = "star-rating"

    var body: some View {
        if let onSelect { input(onSelect) } else { display }
    }

    private var display: some View {
        HStack(spacing: 2) {
            ForEach(1...5, id: \.self) { index in
                Image(systemName: "star.fill")
                    .font(.system(size: displaySize))
                    .foregroundStyle(index <= (rating ?? 0) ? Palette.gold : Palette.mutedMark)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rating.map { "\($0) out of 5 stars" } ?? "Not rated")
        .accessibilityIdentifier(id)
    }

    private func input(_ onSelect: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 0) {
            ForEach(1...5, id: \.self) { index in
                Button { onSelect(index) } label: {
                    Image(systemName: "star.fill")
                        .font(.system(size: 28))
                        .foregroundStyle(index <= (rating ?? 0) ? Palette.gold : Palette.mutedMark)
                        .frame(width: Hit.minimum, height: Hit.minimum)
                }
                .buttonStyle(.plain)
                .accessibilityHidden(true)               // the group below is the one VoiceOver element
                .accessibilityIdentifier("\(id)-\(index)")
            }
        }
        .sensoryFeedback(.selection, trigger: rating)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rating")
        .accessibilityValue(rating.map { "\($0) out of 5 stars" } ?? "Not rated")
        .accessibilityIdentifier(id)
        .accessibilityAdjustableAction { direction in
            let current = rating ?? 0
            switch direction {
            case .increment: onSelect(min(5, current + 1))
            case .decrement: onSelect(max(1, current - 1))
            @unknown default: break
            }
        }
    }
}
