import SwiftUI

/// The relationship and the account: who I'm paired with, requests, the partner on this phone.
struct UsView: View {
    @Environment(SessionStore.self) private var session
    @State private var store = UsStore()
    @State private var sheet: Sheet?

    private enum Sheet: Identifiable {
        case editProfile, deleteAccount, addOnPhone, dates, share, about, past
        case editPartner(Profile), claim(Profile), unpair(Profile)
        case accept(PairRequest)

        var id: String {
            switch self {
            case .editProfile: "editProfile"
            case .about: "about"
            case .past: "past"
            case .deleteAccount: "deleteAccount"
            case .addOnPhone: "addOnPhone"
            case .dates: "dates"
            case .share: "share"
            case .editPartner: "editPartner"
            case .claim: "claim"
            case .unpair: "unpair"
            case .accept(let request): "accept-\(request.id)"
            }
        }
    }

    private var requests: UsState { store.state.value ?? UsState() }
    private var showsPairCard: Bool {
        session.couple == nil && requests.incoming.isEmpty && requests.outgoing.isEmpty && store.state.value != nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Spacing.m) {
                    Text("Us").font(AppFont.display).foregroundStyle(Palette.ink)
                        .frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
                    if let profile = session.profile { profileCard(profile) }
                    if case .failed(let error) = store.state {
                        ErrorState(error: error, retry: { Task { await store.refresh(session: session) } }, id: "us-error")
                    }
                    ForEach(requests.incoming) { incomingCard($0) }
                    ForEach(requests.outgoing) { outgoingCard($0) }
                    if showsPairCard { pairCard }
                    // An offer to be the partner on this phone already is the way to hand them over.
                    if let partner = session.offlinePartner, requests.outgoing.isEmpty,
                       !requests.incoming.contains(where: { $0.offer?.id == partner.id }) { claimCard(partner) }
                    if let message = store.message, sheet == nil, !(showsPairCard && store.sendFailure != nil) {
                        Text(message).font(AppFont.caption).foregroundStyle(Palette.destructive).accessibilityIdentifier("us-message")
                    }
                    account
                }
                .padding(Spacing.m)
            }
            .background(Palette.paper)
            .scrollDismissesKeyboard(.immediately)
            .refreshable { await store.refresh(session: session) }
            .toolbar(.hidden, for: .navigationBar)
        }
        .task(id: session.couple?.id) { await store.refresh(session: session) }
        .sheet(item: $sheet, onDismiss: { Task { await store.refresh(session: session) } }) { sheetContent($0) }
        .accessibilityIdentifier("tab-us")
    }

    @ViewBuilder private func sheetContent(_ sheet: Sheet) -> some View {
        switch sheet {
        case .editProfile: EditProfileView()
        case .about: AboutView()
        case .past: PastRelationshipsView()
        case .deleteAccount: DeleteAccountView()
        case .addOnPhone: PhonePartnerView(store: store)
        case .editPartner(let partner): PhonePartnerView(store: store, partner: partner)
        case .claim(let partner): ClaimSearchView(store: store, partner: partner)
        case .unpair(let partner): UnpairView(store: store, partner: partner)
        case .dates: if let couple = session.couple { RelationshipDatesView(store: store, couple: couple) }
        case .share: ShareIdeasView { self.sheet = nil }
        case .accept(let request): AcceptRequestView(request: request, store: store)
        }
    }

    private func profileCard(_ profile: Profile) -> some View {
        VStack(spacing: Spacing.xs) {
            if let partner = session.partner, let couple = session.couple {
                let theirs = PersonColor.named(partner.color, palette: session.palette)
                SeamRing(style: .paired(session.personColor, theirs), initials: initial(profile.name) + initial(partner.name),
                         accessibilityText: "\(profile.name) and \(partner.name), paired", id: "us-avatar")
                Text("\(profile.name) & \(partner.name)").font(AppFont.cardTitle).foregroundStyle(Palette.ink)
                    .accessibilityIdentifier("us-couple-names")
                if partner.isPhoneOnly { Badge(text: "\(partner.name) is on this phone", style: .neutral).accessibilityIdentifier("us-on-phone") }
                if let stage = PairingText.stage(couple.relationshipStage) {
                    Text(stage).font(AppFont.data).foregroundStyle(Palette.inkSoft).accessibilityIdentifier("us-stage")
                }
                if let dates = PairingText.dates(couple) {
                    Text(dates).font(AppFont.caption).foregroundStyle(Palette.inkSoft).multilineTextAlignment(.center)
                        .accessibilityIdentifier("us-dates")
                }
                HStack(spacing: Spacing.s) {
                    fact("\(requests.datesLived)", requests.datesLived == 1 ? "date lived" : "dates lived")
                    if let since = couple.datingSince { fact(PairingText.together(since: since), "together") }
                }
                .padding(.top, Spacing.xs)
            } else {
                SeamRing(style: .solo(session.personColor), initials: initial(profile.name),
                         accessibilityText: "\(profile.name), not paired yet", id: "us-avatar")
                Text(profile.name).font(AppFont.cardTitle).foregroundStyle(Palette.ink)
                Text(profile.handle.map { "@\($0) · not paired" } ?? "Not paired yet").font(AppFont.caption).foregroundStyle(Palette.inkSoft)
            }
        }
        .padding(Spacing.l).frame(maxWidth: .infinity)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Palette.hairline))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("us-profile-card")
    }

    private func initial(_ name: String) -> String { String(name.prefix(1)).uppercased() }

    private func fact(_ value: String, _ label: String) -> some View {
        VStack(spacing: 0) {
            Text(value).font(AppFont.section).foregroundStyle(Palette.ink)
            Text(label).font(AppFont.caption).foregroundStyle(Palette.inkSoft)
        }
        .frame(maxWidth: .infinity).padding(Spacing.s)
        .background(Palette.paper, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s, content: content)
            .padding(Spacing.m).frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Palette.hairline))
    }

    private func person(_ profile: Profile, title: String) -> some View {
        HStack(spacing: Spacing.s) {
            InitialCircle(name: profile.name, color: PersonColor.named(profile.color, palette: session.palette))
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(AppFont.label).foregroundStyle(Palette.ink)
                if let handle = profile.handle { Text("@\(handle)").font(AppFont.caption).foregroundStyle(Palette.inkSoft) }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private func incomingCard(_ request: PairRequest) -> some View {
        card {
            IncomingRequestSummary(request: request)
            HStack(spacing: Spacing.xs) {
                AppButton(title: request.offer == nil ? "Accept" : "Review", fullWidth: true, id: "us-accept") { sheet = .accept(request) }
                AppButton(title: "Decline", kind: .secondary, fullWidth: true, id: "us-decline") {
                    Task { _ = await store.respond(request, accept: false, session: session) }
                }
            }
            .disabled(store.isWorking)
        }
    }

    private func outgoingCard(_ request: PairRequest) -> some View {
        card {
            person(request.other, title: "Waiting on \(request.other.name)")
            Text("Nothing you've saved is shared until you choose to.").font(AppFont.caption).foregroundStyle(Palette.inkSoft)
            AppButton(title: "Cancel request", kind: .secondary, fullWidth: true, id: "us-cancel-request") {
                Task { _ = await store.cancel(request, session: session) }
            }
            .disabled(store.isWorking)
        }
    }

    private var pairCard: some View {
        card {
            Text("Pair with your partner").font(AppFont.cardTitle).foregroundStyle(Palette.ink)
            Text("Everything you've saved stays yours. Pairing just adds a shared list and independent reviews.")
                .font(AppFont.caption).foregroundStyle(Palette.inkSoft)
            PartnerSearchField(isSending: store.isWorking, failure: store.sendFailure) { hit in
                Task { _ = await store.send(to: hit.id, handle: hit.handle, session: session) }
            }
            Text("Partner not on Love Log?").font(AppFont.caption).foregroundStyle(Palette.inkSoft).frame(maxWidth: .infinity)
            AppButton(title: "Add them on this phone", kind: .secondary, fullWidth: true, id: "us-add-on-phone") { sheet = .addOnPhone }
        }
    }

    private func claimCard(_ partner: Profile) -> some View {
        card {
            Text("When \(partner.name) gets the app").font(AppFont.cardTitle).foregroundStyle(Palette.ink)
            Text("Send them a pairing request and their profile, reviews and your shared plans move to their phone.")
                .font(AppFont.caption).foregroundStyle(Palette.inkSoft)
            AppButton(title: "Find \(partner.name) on Love Log", fullWidth: true, id: "us-claim") { sheet = .claim(partner) }
        }
    }

    @ViewBuilder private var account: some View {
        Text("ACCOUNT").font(AppFont.badge).foregroundStyle(Palette.inkSoft).tracking(0.8)
            .frame(maxWidth: .infinity, alignment: .leading)
        row("Edit profile", id: "us-edit-profile") { sheet = .editProfile }
        if let partner = session.offlinePartner { row("Edit \(partner.name)", id: "us-edit-partner") { sheet = .editPartner(partner) } }
        if session.couple != nil {
            row("Relationship dates", id: "us-relationship-dates") { sheet = .dates }
            row("Share past ideas", id: "us-share-ideas") { sheet = .share }
        }
        if let partner = session.partner, session.couple != nil {
            destructiveLink(partner.isPhoneOnly ? "Remove \(partner.name)" : "Unpair from \(partner.name)", id: "us-unpair") { sheet = .unpair(partner) }
        }
        if requests.hasPastRelationships { row("Past relationships", id: "us-past") { sheet = .past } }
        row("About & support", id: "us-about") { sheet = .about }
        AppButton(title: "Sign out", kind: .text, id: "us-sign-out") { Task { await session.signOut() } }
        Divider().overlay(Palette.hairline)
        destructiveLink("Delete account", id: "us-delete-account") { sheet = .deleteAccount }
    }

    /// The frame is inside the label, so the whole 44 pt is tappable.
    private func destructiveLink(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(role: .destructive, action: action) {
            Text(title).font(AppFont.label).foregroundStyle(Palette.destructive)
                .frame(minWidth: Hit.minimum, minHeight: Hit.minimum).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private func row(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).font(AppFont.body).foregroundStyle(Palette.ink)
                Spacer()
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Palette.mutedMark)
            }
            .padding(.horizontal, Spacing.m).frame(minHeight: 52)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(Palette.hairline))
        }
        .buttonStyle(.plain).accessibilityIdentifier(id)
    }
}
