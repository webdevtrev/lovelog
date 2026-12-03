import PhotosUI
import SwiftUI

struct ReviewComposerView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var store: ReviewComposerStore
    @State private var picked: [PhotosPickerItem] = []
    @State private var isPreparing = false
    @State private var savedTick = 0
    @State private var partnerReviewed: Bool?

    init(idea: Idea) { _store = State(initialValue: ReviewComposerStore(idea: idea)) }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Your review", cancelTitle: store.saved == nil ? "Cancel" : "Close", onCancel: { dismiss() },
                        actionTitle: "Save", actionEnabled: store.canSave && !isPreparing, onAction: save, id: "review-composer")
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(store.idea.title).font(AppFont.section).foregroundStyle(Palette.ink)
                    Text(ReviewText.completed(store.idea)).font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                    if let partner = session.partner, store.idea.coupleId != nil {
                        Text(ReviewText.composerNote(partner.name, reviewed: partnerReviewed))
                            .font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                            .padding(Spacing.m)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(PersonColor.named(partner.color, palette: session.palette).tint,
                                        in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                    }

                    FieldLabel(text: "Your rating").padding(.top, Spacing.s)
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
                    AppButton(title: store.hasFailedPhotos ? "Retry photos" : "Save review", fullWidth: true, id: "review-save", action: save)
                        .disabled(!store.canSave || isPreparing)
                        .padding(.top, Spacing.s)
                }
                .padding(Spacing.m)
            }
            .scrollDismissesKeyboard(.immediately)
        }
        .background(Palette.paper)
        .interactiveDismissDisabled(store.isSaving)
        .sensoryFeedback(.success, trigger: savedTick)
        .onChange(of: picked) { Task { await takePicked() } }
        .task {
            guard let partner = session.partner, store.idea.coupleId != nil,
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
            await store.save(session: session)
            if store.saved != nil { savedTick += 1 }
            if store.isFinished { dismiss() }
        }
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
