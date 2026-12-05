import SwiftUI

/// Name → handle → color → pair → all set. Resumes at the saved step; pairing can always be skipped.
struct OnboardingView: View {
    let profile: Profile?
    @Environment(SessionStore.self) private var session
    @State private var store: OnboardingStore?

    var body: some View {
        Group {
            if let store {
                content(store)
            } else {
                Palette.paper
            }
        }
        .background(Palette.paper.ignoresSafeArea())
        .task {
            guard store == nil else { return }
            let created = OnboardingStore(session: session, profile: profile)
            store = created
            await created.prefill()
        }
    }

    @ViewBuilder private func content(_ store: OnboardingStore) -> some View {
        if let outcome = store.outcome {
            AllSetStep(store: store, outcome: outcome)
        } else {
            switch store.step {
            case .name: NameStep(store: store)
            case .color: ColorStep(store: store)
            case .pair, .done: PairStep(store: store)
            }
        }
    }
}

// MARK: - Shared pieces

private struct StepFrame<Content: View, Footer: View>: View {
    let number: Int
    let title: String
    let subtitle: String
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text("Step \(number) of 3").font(AppFont.badge).foregroundStyle(Palette.inkSoft)
                    .accessibilityIdentifier("onboarding-step-\(number)")
                ProgressView(value: Double(number), total: 3).tint(Palette.ink)
                    .accessibilityHidden(true)
            }
            Text(title).font(AppFont.display).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
            Text(subtitle).font(AppFont.body).foregroundStyle(Palette.inkSoft)
            ScrollView { content.padding(.top, Spacing.xs) }.scrollBounceBehavior(.basedOnSize)
            footer
        }
        .padding(Spacing.l)
    }
}

struct ErrorLine: View {
    let error: AppError?
    var body: some View {
        if let error {
            Text(PairingText.message(error))
                .font(AppFont.caption).foregroundStyle(Palette.destructive)
                .accessibilityIdentifier("onboarding-error")
        }
    }
}

struct FieldLabel: View {
    let text: String
    var body: some View { Text(text.uppercased()).font(AppFont.badge).foregroundStyle(Palette.inkSoft).tracking(0.8) }
}

// MARK: - 1. Name and handle

private struct NameStep: View {
    @Bindable var store: OnboardingStore
    @FocusState private var focus: Field?
    private enum Field { case name, handle }

    var body: some View {
        StepFrame(number: 1, title: "What should we call you?", subtitle: "This is how your partner will see you.") {
            VStack(alignment: .leading, spacing: Spacing.s) {
                FieldLabel(text: "First name")
                TextField("Your first name", text: $store.name)
                    .textContentType(.givenName).submitLabel(.next).focused($focus, equals: .name)
                    .onSubmit { focus = .handle }
                    .onChange(of: store.name) { store.nameChanged() }
                    .fieldStyle().accessibilityIdentifier("onboarding-name")
                FieldLabel(text: "Handle").padding(.top, Spacing.xs)
                HStack(spacing: 2) {
                    Text("@").foregroundStyle(Palette.inkSoft)
                    TextField("handle", text: $store.handle)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .submitLabel(.done).focused($focus, equals: .handle)
                        .onChange(of: store.handle) { store.handleChanged() }
                        .accessibilityIdentifier("onboarding-handle")
                }
                .fieldStyle()
                HandleHint(status: store.handleStatus)
            }
        } footer: {
            VStack(spacing: Spacing.xs) {
                ErrorLine(error: store.error)
                AppButton(title: "Continue", fullWidth: true, id: "onboarding-continue") {
                    Task { await store.continueFromName() }
                }
                .disabled(!store.canContinueFromName)
            }
        }
    }
}

struct HandleHint: View {
    let status: HandleStatus
    var body: some View {
        let (text, color): (String, Color) = switch status {
        case .empty: ("People find you by your handle when pairing.", Palette.inkSoft)
        case .invalid: ("Use 2–30 letters, numbers, dots or underscores.", Palette.destructive)
        case .checking: ("Checking…", Palette.inkSoft)
        case .available: ("That handle is yours.", PersonColor.teal.color)
        case .taken: ("That handle is taken. Try another.", Palette.destructive)
        case .unknown: ("Couldn't check right now. We'll confirm when you continue.", Palette.inkSoft)
        }
        Text(text).font(AppFont.caption).foregroundStyle(color)
            .accessibilityIdentifier("onboarding-handle-status")
    }
}

extension View {
    func fieldStyle() -> some View {
        self.font(AppFont.body).foregroundStyle(Palette.ink)
            .padding(.horizontal, Spacing.m).frame(minHeight: 52)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
    }
}

// MARK: - 2. Color

private struct ColorStep: View {
    @Environment(SessionStore.self) private var session
    @Bindable var store: OnboardingStore

    private var options: [PersonColor] {
        let rows = session.palette.filter(\.isActive)
        return rows.isEmpty ? PersonColor.launch : rows.map { PersonColor.named($0.key, palette: session.palette) }
    }
    private var chosen: PersonColor { PersonColor.named(store.colorKey, palette: session.palette) }

    var body: some View {
        StepFrame(number: 2, title: "Pick your color",
                  subtitle: "Love Log uses two colors so you can always tell whose is whose. Pick yours — your partner gets the other. You can swap anytime.") {
            VStack(spacing: Spacing.l) {
                Circle().fill(chosen.color).frame(width: 64, height: 64)
                    .overlay { Text(String(store.name.prefix(1)).uppercased()).font(AppFont.section).foregroundStyle(.white) }
                    .accessibilityHidden(true)
                HStack(spacing: Spacing.s) {
                    ForEach(options) { option in swatch(option) }
                }
            }
            .frame(maxWidth: .infinity)
        } footer: {
            VStack(spacing: Spacing.xs) {
                ErrorLine(error: store.error)
                AppButton(title: "Continue", fullWidth: true, id: "onboarding-continue") {
                    Task { await store.continueFromColor() }
                }
                .disabled(store.isWorking)
            }
        }
        .personColor(chosen)
    }

    private func swatch(_ option: PersonColor) -> some View {
        let label = session.palette.first { $0.key == option.key }?.label ?? (option.key == "rose" ? "Clay rose" : "Harbor teal")
        let selected = store.colorKey == option.key
        return Button { store.colorKey = option.key } label: {
            VStack(spacing: Spacing.xs) {
                Circle().fill(option.color).frame(width: 44, height: 44)
                    .overlay { if selected { Circle().strokeBorder(.white, lineWidth: 3).padding(3) } }
                Text(label).font(AppFont.label).foregroundStyle(Palette.ink)
                Text(selected ? "Selected" : " ").font(AppFont.caption).foregroundStyle(Palette.inkSoft)
            }
            .frame(maxWidth: .infinity).padding(.vertical, Spacing.m)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                .strokeBorder(selected ? option.color : Palette.hairline, lineWidth: selected ? 1.5 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityIdentifier("onboarding-color-\(option.key)")
    }
}

// MARK: - 3. Pair (optional)

private struct PairStep: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(SessionStore.self) private var sessionStore
    @Bindable var store: OnboardingStore
    @State private var addingOnPhone = false
    @State private var accepting: PairRequest?
    @State private var pairedWith: String?

    var body: some View {
        StepFrame(number: 3, title: "Pair with your partner?",
                  subtitle: "Optional — everything works solo too, and you can pair anytime from the Us tab.") {
            VStack(spacing: Spacing.s) {
                ForEach(store.incoming) { incomingCard($0) }
                if let message = store.pairing.message, store.pairing.sendFailure == nil, accepting == nil {
                    Text(message).font(AppFont.caption).foregroundStyle(Palette.destructive)
                        .accessibilityIdentifier("onboarding-request-error")
                }
                PartnerSearchField(isSending: store.pairing.isWorking || store.isWorking, failure: store.pairing.sendFailure) { hit in
                    Task { await store.sendRequest(to: hit) }
                }
                HStack(spacing: Spacing.s) {
                    Rectangle().fill(Palette.hairline).frame(height: 1)
                    Text("or").font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                    Rectangle().fill(Palette.hairline).frame(height: 1)
                }
                if addingOnPhone {
                    TextField("Their name", text: $store.partnerName)
                        .textContentType(.givenName).fieldStyle().accessibilityIdentifier("onboarding-partner-name")
                    AppButton(title: "Add \(store.partnerName.isEmpty ? "them" : store.partnerName)", kind: .secondary, fullWidth: true, id: "onboarding-add-phone-confirm") {
                        Task { await store.addOnThisPhone() }
                    }
                    .disabled(store.partnerName.trimmingCharacters(in: .whitespaces).isEmpty || store.isWorking)
                } else {
                    AppButton(title: "Add them on this phone", kind: .secondary, fullWidth: true, id: "onboarding-add-phone") { addingOnPhone = true }
                }
                ErrorLine(error: store.error)
                Text("Partner not on Love Log? Add their name — their color is the one you didn't pick — and you can both plan and review on this phone. If they download it later, everything syncs to them.")
                    .font(AppFont.caption).foregroundStyle(Palette.inkSoft).multilineTextAlignment(.center)
            }
        } footer: {
            AppButton(title: "Skip for now", kind: .text, fullWidth: true, id: "onboarding-skip") { store.skipPairing() }
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await store.loadRequests() }
        .task { await store.loadRequests() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await store.loadRequests() } } }
        .sheet(item: $accepting, onDismiss: {
            if let pairedWith { store.didPair(with: pairedWith) } else { Task { await store.loadRequests() } }
        }) { request in
            AcceptRequestView(request: request, store: store.pairing, onPaired: { pairedWith = request.other.name })
        }
    }

    private func incomingCard(_ request: PairRequest) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            IncomingRequestSummary(request: request)
            HStack(spacing: Spacing.xs) {
                AppButton(title: "Accept", fullWidth: true, id: "onboarding-accept") { accepting = request }
                AppButton(title: "Decline", kind: .secondary, fullWidth: true, id: "onboarding-decline") {
                    Task { _ = await store.pairing.respond(request, accept: false, session: sessionStore) }
                }
            }
            .disabled(store.pairing.isWorking)
        }
        .padding(Spacing.m)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Palette.hairline))
    }
}

// MARK: - 4. All set

private struct AllSetStep: View {
    @Environment(SessionStore.self) private var session
    let store: OnboardingStore
    let outcome: PairOutcome

    private var message: String {
        switch outcome {
        case .requested(let name): "A request went out to \(name). In the meantime, start saving date ideas."
        case .paired(let name): "You and \(name) are paired. Start saving date ideas together."
        case .onThisPhone(let name): "\(name) is set up on this phone. Start saving date ideas together."
        case .skipped: "Start saving date ideas. You can pair anytime from the Us tab."
        }
    }

    var body: some View {
        VStack(spacing: Spacing.m) {
            Spacer()
            Circle().fill(PersonColor.teal.tint).frame(width: 64, height: 64)
                .overlay { Image(systemName: "checkmark").font(.title2).foregroundStyle(PersonColor.teal.color) }
                .accessibilityHidden(true)
            Text("You're all set, \(session.profile?.name ?? "")").font(AppFont.display).foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
            Text(message).font(AppFont.body).foregroundStyle(Palette.inkSoft).multilineTextAlignment(.center)
            ErrorLine(error: store.error)
            AppButton(title: "Start planning", id: "onboarding-start") { Task { await store.finish() } }
                .disabled(store.isWorking)
            Spacer()
        }
        .padding(Spacing.l)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("onboarding-all-set")
    }
}
