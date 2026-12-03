import SwiftUI

/// Typed confirmation before deleting the account. Deletion is permanent, so the button stays off until "delete" is typed.
struct DeleteAccountView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""
    @State private var working = false
    @State private var error: AppError?

    private var confirmed: Bool { typed.trimmingCharacters(in: .whitespaces).lowercased() == "delete" }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    Text("Delete your account?").font(AppFont.display).foregroundStyle(Palette.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text("This can't be undone.").font(AppFont.body).foregroundStyle(Palette.inkSoft)
                    VStack(alignment: .leading, spacing: 0) {
                        row("Your solo ideas, reviews and photos are deleted.")
                        row("If you're paired, your partner keeps your shared dates and both reviews, and sees your name only.")
                        row("Your link to Sign in with Apple is removed.")
                    }
                    .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(Palette.hairline))
                    FieldLabel(text: "Type delete to confirm")
                    TextField("delete", text: $typed)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .submitLabel(.go).onSubmit { if confirmed { submit() } }
                        .fieldStyle().accessibilityIdentifier("delete-account-confirm")
                    if error != nil {
                        Text(error == .network ? "You're offline. Nothing was deleted; try again when you're connected."
                             : "Something went wrong and nothing was deleted. Please try again.")
                            .font(AppFont.caption).foregroundStyle(Palette.destructive)
                            .accessibilityIdentifier("delete-account-error")
                    }
                    AppButton(title: working ? "Deleting…" : "Delete my account", kind: .destructive, fullWidth: true, id: "delete-account-submit") {
                        submit()
                    }
                    .disabled(!confirmed || working)
                }
                .padding(Spacing.m)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Palette.paper.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(working).accessibilityIdentifier("delete-account-cancel")
                }
            }
        }
        .interactiveDismissDisabled(working)
        .accessibilityIdentifier("delete-account")
    }

    private func submit() {
        guard !working else { return }
        Task {
            working = true
            error = await session.deleteAccount()
            working = false
        }
    }

    private func row(_ text: String) -> some View {
        Text(text).font(AppFont.body).foregroundStyle(Palette.ink)
            .padding(Spacing.s).frame(maxWidth: .infinity, alignment: .leading)
    }
}
