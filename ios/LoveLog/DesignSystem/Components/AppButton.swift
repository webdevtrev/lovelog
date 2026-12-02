import SwiftUI

/// The one button. `id` is required so every tappable element has an accessibility identifier
/// (Maestro and VoiceOver both rely on them); VoiceOver reads the title.
struct AppButton: View {
    enum Kind { case primary, secondary, text, destructive }

    let title: String
    var kind: Kind = .primary
    var fullWidth = false
    let id: String
    let action: () -> Void

    @Environment(\.personColor) private var person
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(AppFont.label)
                .foregroundStyle(foreground)
                .padding(.horizontal, kind == .text ? Spacing.xs : 20)
                .frame(minWidth: Hit.minimum, minHeight: Hit.minimum)
                .frame(maxWidth: fullWidth ? .infinity : nil)
                .background(background)
                .overlay(border)
                .clipShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .opacity(isEnabled ? 1 : 0.45)
        .accessibilityIdentifier(id)
    }

    private var foreground: Color {
        switch kind {
        case .primary, .destructive: .white
        case .secondary: Palette.ink
        case .text: person.color
        }
    }

    @ViewBuilder private var background: some View {
        switch kind {
        case .primary: person.color
        case .destructive: Palette.destructive
        case .secondary: Palette.card
        case .text: Color.clear
        }
    }

    @ViewBuilder private var border: some View {
        if kind == .secondary {
            RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1)
        }
    }

    private struct PressStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.opacity(configuration.isPressed ? 0.8 : 1)
        }
    }
}
