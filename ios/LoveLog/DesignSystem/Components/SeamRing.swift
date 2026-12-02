import SwiftUI

/// The app's signature: a couple's avatar ring blends both colors through a plum seam. Solo people
/// get a single-color ring in their own color; nothing borrows a color that doesn't exist yet.
struct SeamRing: View {
    enum Style {
        case solo(PersonColor)
        /// Partner A's color starts at the top and runs clockwise to the seam; B takes the rest.
        case paired(PersonColor, PersonColor)
    }

    let style: Style
    let initials: String
    var size: CGFloat = 76
    /// Spoken by VoiceOver, e.g. "Jordan and Sam, paired".
    var accessibilityText: String
    var id = "seam-ring"

    var body: some View {
        let ring = max(3, size * 4 / 76)
        ZStack {
            Circle().fill(gradient)
            Circle().fill(Palette.card).padding(ring)
            Text(initials)
                .font(Font.custom("Fraunces-SemiBold", size: size * 0.3, relativeTo: .title3))
                .foregroundStyle(Palette.ink)
                .minimumScaleFactor(0.6)
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityIdentifier(id)
    }

    private var gradient: AngularGradient {
        let colors: [(Color, Double)]
        switch style {
        case .solo(let color):
            colors = [(color.color, 0), (color.color, 1)]
        case .paired(let a, let b):
            let seamStart = 176.0 / 360, seamEnd = 184.0 / 360
            colors = [(a.color, 0), (a.color, seamStart), (Palette.plum, seamStart), (Palette.plum, seamEnd), (b.color, seamEnd), (b.color, 1)]
        }
        return AngularGradient(stops: colors.map { .init(color: $0.0, location: $0.1) }, center: .center, angle: .degrees(-90))
    }
}
