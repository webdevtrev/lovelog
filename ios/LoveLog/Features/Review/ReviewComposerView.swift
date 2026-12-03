import PhotosUI
import SwiftUI

struct ReviewComposerView: View {
    @Environment(SessionStore.self) private var session
    private let idea: Idea
    /// The partner on this phone, when it's their turn. nil: my own review.
    @State private var actingAs: Profile?

    init(idea: Idea, actingAs: Profile? = nil) {
        self.idea = idea
        _actingAs = State(initialValue: actingAs)
    }

    var body: some View {
        ReviewForm(idea: idea, actingAs: actingAs) { actingAs = $0 }
            .id(actingAs?.id)                    // handing over starts a blank form; nothing of mine carries across
    }
}

private struct ReviewForm: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var store: ReviewComposerStore
    @State private var picked: [PhotosPickerItem] = []
    @State private var isPreparing = false
    @State private var savedTick = 0
    @State private var partnerReviewed: Bool?

    let actingAs: Profile?
    let handOver: (Profile) -> Void
    @State private var offeringHandOff: Profile?

    init(idea: Idea, actingAs: Profile?, handOver: @escaping (Profile) -> Void) {
        _store = State(initialValue: ReviewComposerStore(idea: idea))
        self.actingAs = actingAs
        self.handOver = handOver
    }

    /// While the partner on this phone reviews, the form is theirs, in their color.
    private var formColor: PersonColor {
        actingAs.map { PersonColor.named($0.color, palette: session.palette) } ?? session.personColor
    }

    var body: some View {
        if let next = offeringHandOff { handOff(next) } else { form }
    }

    private var form: some View {
        VStack(spacing: 0) {
            SheetHeader(title: actingAs.map { "\($0.name)'s review" } ?? "Your review", cancelTitle: store.saved == nil ? "Cancel" : "Close", onCancel: { dismiss() },
                        actionTitle: "Save", actionEnabled: store.canSave && !isPreparing, onAction: save, id: "review-composer")
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    if let actingAs {
                        Text("Reviewing as \(actingAs.name) · saved as \"written on \(session.profile?.name ?? "your")'s phone\" until \(actingAs.name) joins")
                            .font(AppFont.caption).foregroundStyle(Palette.ink)
                            .padding(Spacing.m).frame(maxWidth: .infinity, alignment: .leading)
                            .background(formColor.tint, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                            .accessibilityIdentifier("review-acting-as")
                    }
                    Text(store.idea.title).font(AppFont.section).foregroundStyle(Palette.ink)
                    Text(ReviewText.completed(store.idea)).font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                    if actingAs == nil, let partner = session.partner, !partner.isPhoneOnly, store.idea.coupleId != nil {
                        Text(ReviewText.composerNote(partner.name, reviewed: partnerReviewed))
                            .font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                            .padding(Spacing.m)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(PersonColor.named(partner.color, palette: session.palette).tint,
                                        in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                    }

                    FieldLabel(text: actingAs.map { "\($0.name)'s rating" } ?? "Your rating").padding(.top, Spacing.s)
                    StarRating(rating: store.rating, onSelect: { store.rating = $0 }, id: "review-rating")

                    FieldLabel(text: "What stood out?").padding(.top, Spacing.s)
                    TextField("Tell your side of it…", text: $store.text, axis: .vertical)
                        .lineLimit(4...10)
                        .padding(.vertical, Spacing.s)
                        .fieldStyle()
                        .accessibilityLabel("What stood out?")
                        .accessibilityIdentifier("review-text")

                    FieldLabel(text: "Photos").padding(.top, Spacing.s)
                    photoStrip
                    if store.unreadablePhotos > 0 {
                        note("A photo couldn't be read and was left out.", id: "review-photo-unreadable")
                    }
                    if store.hasFailedPhotos {
                        note("Your review is saved. Some photos didn't upload.", id: "review-photos-failed")
                    } else {
                        ErrorLine(error: store.error)
                    }
                    AppButton(title: store.hasFailedPhotos ? "Retry photos" : actingAs.map { "Save \($0.name)'s review" } ?? "Save review", fullWidth: true, id: "review-save", action: save)
                        .disabled(!store.canSave || isPreparing)
                        .padding(.top, Spacing.s)
                }
                .padding(Spacing.m)
            }
            .scrollDismissesKeyboard(.immediately)
        }
        .background(Palette.paper)
        .personColor(formColor)
        .interactiveDismissDisabled(store.isSaving)
        .sensoryFeedback(.success, trigger: savedTick)
        .onChange(of: picked) { Task { await takePicked() } }
        .task {
            guard actingAs == nil, let partner = session.partner, !partner.isPhoneOnly, store.idea.coupleId != nil,
                  let markers = try? await session.apis.reviews.reviewedBy(ideaIds: [store.idea.id]) else { return }
            partnerReviewed = markers.contains { $0.authorId == partner.id }
        }
    }

    private var photoStrip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Spacing.xs) {
                if store.remainingPhotos > 0 {
                    PhotosPicker(selection: $picked, maxSelectionCount: store.remainingPhotos, matching: .images) {
                        Group {
                            if isPreparing { ProgressView() } else { Image(systemName: "plus").foregroundStyle(Palette.inkSoft) }
                        }
                        .frame(width: 72, height: 72)
                        .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                            .strokeBorder(Palette.mutedMark, style: StrokeStyle(lineWidth: 1, dash: [4])))
                    }
                    .disabled(isPreparing || store.isSaving)
                    .accessibilityLabel("Add photos")
                    .accessibilityIdentifier("review-add-photos")
                }
                ForEach(Array(store.drafts.enumerated()), id: \.element.id) { index, draft in
                    thumbnail(draft, index: index)
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private func thumbnail(_ draft: ReviewComposerStore.Draft, index: Int) -> some View {
        Button { store.remove(draft.id) } label: {
            ZStack {
                if let image = UIImage(data: draft.photo.data) { Image(uiImage: image).resizable().scaledToFill() }
                switch draft.status {
                case .waiting, .done: EmptyView()
                case .uploading: ProgressView().padding(Spacing.xs).background(.thinMaterial, in: Circle())
                case .failed: Image(systemName: "exclamationmark.arrow.circlepath").foregroundStyle(.white)
                    .padding(Spacing.xs).background(Palette.ink.opacity(0.7), in: Circle())
                }
            }
            .frame(width: 72, height: 72)
            .clipShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(store.isSaving || draft.status == .done)
        .accessibilityLabel("Photo \(index + 1)\(draft.status == .failed ? ", upload failed" : ""). Remove")
        .accessibilityIdentifier("review-photo-\(index)")
    }

    private func note(_ text: String, id: String) -> some View {
        Text(text).font(AppFont.caption).foregroundStyle(Palette.goldInk).accessibilityIdentifier(id)
    }

    private func takePicked() async {
        guard !picked.isEmpty else { return }
        let items = picked
        picked = []
        isPreparing = true
        defer { isPreparing = false }
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self) { await store.add([data]) } else { store.noteUnreadable() }
        }
    }

    private func save() {
        Task {
            await store.save(session: session, author: actingAs?.id)
            if store.saved != nil { savedTick += 1 }
            guard store.isFinished else { return }
            if let next = await nextTurn() { offeringHandOff = next } else { dismiss() }
        }
    }

    /// After my review: the partner on this phone, if this date is theirs too and they haven't reviewed it.
    private func nextTurn() async -> Profile? {
        guard actingAs == nil, let partner = session.offlinePartner, store.idea.coupleId == session.couple?.id,
              let markers = try? await session.apis.reviews.reviewedBy(ideaIds: [store.idea.id]),
              !markers.contains(where: { $0.authorId == partner.id }) else { return nil }
        return partner
    }

    private func handOff(_ next: Profile) -> some View {
        VStack(spacing: Spacing.m) {
            Spacer()
            InitialCircle(name: next.name, color: PersonColor.named(next.color, palette: session.palette), size: 64)
            Text("Your review is saved. \(next.name)'s turn?").font(AppFont.section).foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center).accessibilityIdentifier("handoff-title")
            Text("Pass the phone to \(next.name) so they can rate it their own way.")
                .font(AppFont.caption).foregroundStyle(Palette.inkSoft).multilineTextAlignment(.center)
            AppButton(title: "Hand to \(next.name)", fullWidth: true, id: "handoff-accept") { handOver(next) }
            AppButton(title: "\(next.name) will do it later", kind: .text, fullWidth: true, id: "handoff-later") { dismiss() }
            Spacer()
        }
        .padding(Spacing.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.paper)
    }
}

enum ReviewText {
    static func completed(_ idea: Idea) -> String {
        [idea.completedAt.map { "Completed \(IdeaText.shortDate($0))" } ?? "Completed", idea.placeName]
            .compactMap { $0 }.joined(separator: " · ")
    }

    /// "Completed Jul 12 · Sam already reviewed". `partnerReviewed` is nil when unknown or there's no partner.
    static func cardLine(_ idea: Idea, partnerName: String?, partnerReviewed: Bool?) -> String {
        let done = idea.completedAt.map { "Completed \(IdeaText.shortDate($0))" } ?? "Completed"
        guard let partnerName, let partnerReviewed else { return done }
        return "\(done) · \(partnerReviewed ? "\(partnerName) already reviewed" : "waiting on both of you")"
    }

    /// nil unless the review was typed on someone else's phone.
    @MainActor static func writtenOn(_ review: Review, session: SessionStore) -> String? {
        guard review.wasWrittenOnAnotherPhone else { return nil }
        if review.enteredById == session.profile?.id { return "Written on your phone" }
        return "Written on \(session.person(review.enteredById)?.name ?? "a partner")'s phone"
    }

    /// The partner on this phone's review stays out of sight until mine is saved. The database lets me read
    /// it (I manage that profile), so the app is what keeps it independent.
    static func visible(_ reviews: [Review], me: UUID?, phonePartner: UUID?) -> [Review] {
        reviews.contains { $0.authorId == me } ? reviews : reviews.filter { $0.authorId != phonePartner }
    }

    static func composerNote(_ name: String, reviewed: Bool?) -> String {
        reviewed == true ? "\(name) has reviewed this one. You'll see their rating and thoughts once you save yours."
                         : "You'll see \(name)'s rating and thoughts once you've saved yours."
    }

    /// The line on idea detail while I haven't reviewed.
    static func partnerStatus(_ name: String, reviewed: Bool?) -> String {
        switch reviewed {
        case true?: "\(name) reviewed · you'll see it after you add yours"
        case false?: "\(name) hasn't reviewed yet"
        case nil: "\(name)'s review stays hidden until you've saved yours"
        }
    }

    static func waiting(_ count: Int) -> String {
        switch count {
        case 0: "You're all caught up."
        case 1: "1 date waiting on your thoughts."
        default: "\(count) dates waiting on your thoughts."
        }
    }
}
