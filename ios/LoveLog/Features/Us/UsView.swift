import SwiftUI

/// The Us tab. P1.4 adds the profile card and Account section; pairing, dates and unpairing arrive in Phase 3.
struct UsView: View {
    @Environment(SessionStore.self) private var session
    @State private var editing = false
    @State private var deleting = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Spacing.m) {
                    if let profile = session.profile {
                        VStack(spacing: Spacing.xs) {
                            SeamRing(style: .solo(session.personColor), initials: String(profile.name.prefix(1)).uppercased(),
                                     accessibilityText: "\(profile.name), not paired yet", id: "us-avatar")
                            Text(profile.name).font(AppFont.cardTitle).foregroundStyle(Palette.ink)
                            if let handle = profile.handle {
                                Text("@\(handle)").font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                            }
                        }
                        .padding(Spacing.l).frame(maxWidth: .infinity)
                        .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Palette.hairline))
                        .accessibilityIdentifier("us-profile-card")
                    }
                    Text("ACCOUNT").font(AppFont.badge).foregroundStyle(Palette.inkSoft).tracking(0.8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button { editing = true } label: {
                        HStack { Text("Edit profile").font(AppFont.body).foregroundStyle(Palette.ink); Spacer()
                            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Palette.mutedMark) }
                            .padding(.horizontal, Spacing.m).frame(minHeight: 52)
                            .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(Palette.hairline))
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("us-edit-profile")
                    AppButton(title: "Sign out", kind: .text, id: "us-sign-out") { Task { await session.signOut() } }
                    Divider().overlay(Palette.hairline)
                    Button("Delete account", role: .destructive) { deleting = true }
                        .font(AppFont.label).foregroundStyle(Palette.destructive)
                        .frame(minHeight: Hit.minimum).accessibilityIdentifier("us-delete-account")
                }
                .padding(Spacing.m)
            }
            .background(Palette.paper)
            .navigationTitle("Us")
            .navigationBarTitleDisplayMode(.large)
        }
        .sheet(isPresented: $editing) { EditProfileView() }
        .sheet(isPresented: $deleting) { DeleteAccountView() }
        .accessibilityIdentifier("tab-us")
    }
}
