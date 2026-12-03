import SwiftUI

/// Calm, designed empty state: a quiet title, one line of help, and (optionally) the next step.
struct EmptyState: View {
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?
    var id = "empty-state"

    var body: some View {
        VStack(spacing: Spacing.s) {
            Text(title).font(AppFont.section).foregroundStyle(Palette.ink).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Text(message).font(AppFont.body).foregroundStyle(Palette.inkSoft).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let actionTitle, let action {
                AppButton(title: actionTitle, id: "\(id)-action", action: action).padding(.top, Spacing.xs)
            }
        }
        .padding(Spacing.l)
        .frame(maxWidth: .infinity)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(id)
    }
}

/// A failed load, never a stuck spinner and never an alarm. Offers a retry.
struct ErrorState: View {
    let error: AppError
    var retry: (() -> Void)?
    var id = "error-state"

    var body: some View {
        VStack(spacing: Spacing.s) {
            Text(title).font(AppFont.section).foregroundStyle(Palette.ink).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Text(message).font(AppFont.body).foregroundStyle(Palette.inkSoft).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let retry {
                AppButton(title: "Try again", kind: .secondary, id: "\(id)-retry", action: retry).padding(.top, Spacing.xs)
            }
        }
        .padding(Spacing.l)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(id)
    }

    private var title: String {
        switch error {
        case .network: "You're offline"
        case .notAllowed: "That isn't available"
        case .conflict, .unknown: "Something went wrong"
        }
    }

    private var message: String {
        switch error {
        case .network: "Check your connection and try again. Nothing is lost."
        case .notAllowed: "You may need to sign in again, or this was changed by someone else."
        case .conflict, .unknown: "We couldn't finish that. Please try again in a moment."
        }
    }
}

/// Quiet placeholder cards while a list loads for the first time.
struct SkeletonList: View {
    var rows = 3
    var id = "loading"

    var body: some View {
        VStack(spacing: Spacing.s) {
            ForEach(0..<rows, id: \.self) { _ in
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    bar(width: 90, height: 14)
                    bar(width: 210, height: 18)
                    bar(width: 120, height: 12)
                }
                .padding(Spacing.m)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
        .accessibilityIdentifier(id)
    }

    private func bar(width: CGFloat, height: CGFloat) -> some View {
        Capsule().fill(Palette.hairline.opacity(0.6)).frame(width: width, height: height)
    }
}

/// Top of a sheet: cancel on the left, title in the middle, the confirming action on the right.
struct SheetHeader: View {
    let title: String
    var cancelTitle = "Cancel"
    var onCancel: () -> Void
    var actionTitle: String?
    var actionEnabled = true
    var onAction: (() -> Void)?
    var id = "sheet"

    var body: some View {
        HStack {
            AppButton(title: cancelTitle, kind: .text, id: "\(id)-cancel", action: onCancel)
            Spacer(minLength: Spacing.xs)
            Text(title).font(AppFont.section).foregroundStyle(Palette.ink).lineLimit(1).minimumScaleFactor(0.8)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Spacing.xs)
            if let actionTitle, let onAction {
                AppButton(title: actionTitle, kind: .text, id: "\(id)-action", action: onAction).disabled(!actionEnabled)
            } else {
                Color.clear.frame(width: Hit.minimum, height: Hit.minimum)
            }
        }
        .padding(.horizontal, Spacing.xs)
        .frame(minHeight: Hit.minimum + Spacing.xs)
    }
}
