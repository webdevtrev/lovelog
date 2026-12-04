import SwiftUI

/// About, with the contact App Review expects wherever people share things.
struct AboutView: View {
    @Environment(\.dismiss) private var dismiss

    private var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "About", cancelTitle: "Done", onCancel: { dismiss() }, id: "about")
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Text("Love Log \(version)").font(AppFont.cardTitle).foregroundStyle(Palette.ink)
                    Text("Plan dates, live them, and keep the memories, on your own or with a partner.")
                        .font(AppFont.body).foregroundStyle(Palette.inkSoft)
                    FieldLabel(text: "Support").padding(.top, Spacing.s)
                    if AppConfig.communityEnabled {
                        Text("Anything shared in Discover can be reported or blocked from its ··· menu. To reach a person about content or your account, use the address below.")
                            .font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                    }
                    if let email = AppConfig.supportEmail, let url = URL(string: "mailto:\(email)") {
                        Link(email, destination: url).font(AppFont.label).frame(minHeight: Hit.minimum)
                            .accessibilityIdentifier("about-support")
                    } else {
                        Text("No support address is set up in this build.").font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                            .accessibilityIdentifier("about-support-missing")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Spacing.m)
            }
        }
        .background(Palette.paper.ignoresSafeArea())
        .accessibilityIdentifier("about")
    }
}
