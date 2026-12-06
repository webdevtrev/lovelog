import SwiftUI

/// Everything between "Accept" and being paired: what accepting means (a claim, or an old partner),
/// who takes which color on a clash, then the confirmation and the optional share step.
struct AcceptRequestView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    let request: PairRequest
    let store: UsStore
    /// Set during onboarding: it takes over once paired, so the confirmation and share steps are skipped.
    var onPaired: (() -> Void)?

    @State private var keepMyColor = false
    /// Lived dates from the last time we were paired; nil if we never were.
    @State private var pastDates: Int?
    @State private var step = Step.review

    private enum Step { case review, paired, share }

    private var me: Profile? { session.profile }
    private var clash: Bool { me?.color == request.other.color }

    var body: some View {
        Group {
            switch step {
            case .review: review
            case .paired: paired
            case .share: ShareIdeasView(onDone: { dismiss() })
            }
        }
        .background(Palette.paper.ignoresSafeArea())
        .onAppear { session.isPairingSheetOpen = true; store.clearMessage() }
        .onDisappear { session.isPairingSheetOpen = false }
        .task { await loadHistory() }
    }

    private func loadHistory() async {
        guard let mine = me?.id, let couples = try? await session.apis.pairing.myCouples(),
              let old = couples.first(where: { $0.status == .ended && $0.partnerId(of: mine) == request.other.id }),
              let lived = try? await session.apis.ideas.lived(couple: old.id) else { return }
        pastDates = lived.count
    }

    private var title: String {
        if let offer = request.offer { return "Is this \(offer.name)?" }
        if request.isClaim { return "\(request.other.name)'s been logging dates with you" }
        if pastDates != nil { return "You've paired with \(request.other.name) before" }
        return "Pair with \(request.other.name)?"
    }

    private var explanation: String {
        if let offer = request.offer {
            let who = request.other.handle.map { "\(request.other.name) (@\($0))" } ?? request.other.name
            return "\(who) asked to pair. If that's \(offer.name), who's on this phone, accepting moves \(offer.name)'s reviews and your shared plans to their account. This can't be undone."
        }
        if request.isClaim {
            return "Accept to pick up where you left off: your shared plans, memories, and the reviews you wrote on \(request.other.name)'s phone become yours."
        }
        if let pastDates {
            return "Your \(pastDates == 1 ? "date" : "\(pastDates) dates") together \(pastDates == 1 ? "has" : "have") been kept in Past relationships. Pairing again moves everything back into your shared Plan and Memories. Nothing was deleted."
        }
        return "You'll share a Plan from here on, and each review dates on your own. Nothing you've saved is shared until you choose to."
    }

    private var review: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "", onCancel: { dismiss() }, id: "accept-sheet")
            ScrollView {
                VStack(spacing: Spacing.m) {
                    rings
                    Text(clash && request.offer == nil ? "You both picked \(colorName(request.other.color).lowercased())" : title)
                        .font(AppFont.section).foregroundStyle(Palette.ink).multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader).accessibilityIdentifier("accept-title")
                    if clash {
                        if request.offer != nil || request.isClaim || pastDates != nil { note(explanation) }
                        note("Partners use one color each so you can tell whose is whose. You can swap later in Edit profile.")
                        colorChoice(keep: false)
                        colorChoice(keep: true)
                    } else {
                        note(explanation)
                    }
                    if let offer = request.offer {
                        note("Not \(offer.name)? Decline. To pair with \(request.other.name) instead, remove \(offer.name) on the Us tab first.")
                    }
                    if let message = store.message {
                        Text(message).font(AppFont.caption).foregroundStyle(Palette.destructive)
                            .accessibilityIdentifier("accept-error")
                    }
                }
                .padding(Spacing.l)
            }
            VStack(spacing: Spacing.xs) {
                AppButton(title: confirmTitle, fullWidth: true, id: "accept-confirm") {
                    Task {
                        guard await store.respond(request, accept: true, keepMyColor: keepMyColor, session: session) else { return }
                        if let onPaired { onPaired(); dismiss() } else { step = .paired }
                    }
                }
                AppButton(title: "Decline", kind: .text, fullWidth: true, id: "accept-decline") {
                    Task { if await store.respond(request, accept: false, session: session) { dismiss() } }
                }
            }
            .disabled(store.isWorking)
            .padding(Spacing.m)
        }
    }

    private var confirmTitle: String {
        if request.offer != nil { return "Yes, accept & sync" }
        if request.isClaim { return "Accept & sync" }
        return pastDates != nil ? "Pair again" : "Accept & pair"
    }

    private var paired: some View {
        VStack(spacing: Spacing.m) {
            Spacer()
            rings
            Text("You & \(request.other.name) are paired").font(AppFont.section).foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center).accessibilityIdentifier("paired-title")
            note("New ideas and reviews show up for both of you from here on.")
            AppButton(title: "Continue", id: "paired-continue") { step = .share }
            Spacer()
        }
        .padding(Spacing.l)
        .frame(maxWidth: .infinity)
    }

    private var rings: some View {
        HStack(spacing: -12) {
            InitialCircle(name: me?.name ?? "", color: color(me?.color), size: 56)
            InitialCircle(name: request.other.name, color: color(session.partner?.id == request.other.id ? session.partner?.color : request.other.color), size: 56)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(AppFont.caption).foregroundStyle(Palette.inkSoft).multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func colorChoice(keep: Bool) -> some View {
        let shared = color(request.other.color)
        let other = PersonColor.launch.first { $0.key != shared.key } ?? .teal
        let selected = keepMyColor == keep
        let title = keep ? "Keep \(colorName(shared.key).lowercased())" : "I'll take \(colorName(other.key).lowercased())"
        let detail = keep ? "\(request.other.name) switches to \(colorName(other.key).lowercased())"
                          : "\(request.other.name) keeps \(colorName(shared.key).lowercased())"
        return Button { keepMyColor = keep } label: {
            HStack(spacing: Spacing.s) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle").foregroundStyle(Palette.inkSoft)
                Circle().fill((keep ? shared : other).color).frame(width: 24, height: 24)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(AppFont.label).foregroundStyle(Palette.ink)
                    Text(detail).font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                }
                Spacer(minLength: 0)
            }
            .padding(Spacing.s).frame(minHeight: Hit.minimum)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                .strokeBorder(selected ? Palette.ink : Palette.hairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityIdentifier(keep ? "accept-keep-color" : "accept-switch-color")
    }

    private func color(_ key: String?) -> PersonColor { PersonColor.named(key ?? "", palette: session.palette) }
    private func colorName(_ key: String) -> String {
        session.palette.first { $0.key == key }?.label ?? (key == "rose" ? "Clay rose" : "Harbor teal")
    }
}

/// Who is asking, at the top of an incoming request card (Us tab and onboarding).
struct IncomingRequestSummary: View {
    @Environment(SessionStore.self) private var session
    let request: PairRequest

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack(spacing: Spacing.s) {
                InitialCircle(name: request.other.name, color: PersonColor.named(request.other.color, palette: session.palette))
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(request.other.name) wants to pair").font(AppFont.label).foregroundStyle(Palette.ink)
                    if let handle = request.other.handle { Text("@\(handle)").font(AppFont.caption).foregroundStyle(Palette.inkSoft) }
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            if let offer = request.offer {
                Text("Is this the \(offer.name) on your phone? Nothing moves unless you say so.")
                    .font(AppFont.caption).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("request-offer")
            }
        }
    }
}
