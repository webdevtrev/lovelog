import SwiftUI

struct MemoryDetailView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var memory: Memory
    @State private var actions: IdeaDetailStore
    @State private var page = 0
    @State private var viewing: ViewerStart?
    @State private var confirmingDelete = false
    @State private var community = PublishStore()
    @State private var publishing = false

    init(memory: Memory) {
        _memory = State(initialValue: memory)
        _actions = State(initialValue: IdeaDetailStore(idea: memory.idea))
    }

    /// The permission store travels with the item: a separate @State is not yet set when the cover builds its content.
    private struct ViewerStart: Identifiable { let id: Int; var consent: PhotoConsentStore? }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.s) {
                if !memory.photos.isEmpty { hero }
                VStack(alignment: .leading, spacing: Spacing.s) {
                    if actions.idea.isPublished { Badge(text: "published", style: .lived) }
                    if actions.idea.hiddenAt != nil && !actions.idea.isPublished {
                        Text("Removed from the community.").font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                    }
                    Text(memory.idea.title).font(AppFont.display).foregroundStyle(Palette.ink)
                        .accessibilityAddTraits(.isHeader).accessibilityIdentifier("memory-title")
                    Text([memory.date.formatted(.dateTime.month(.abbreviated).day().year()), memory.idea.placeName]
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                    reflections
                    if !memory.photos.isEmpty { grid }
                    if showsCommunity { CommunitySection(idea: actions.idea, store: community, onEditPhotos: memory.photos.isEmpty ? nil : { publishing = true }) { Task { await reload() } } }
                    ErrorLine(error: actions.error)
                }
                .padding(Spacing.m)
            }
        }
        .background(Palette.paper)
        .toolbar(.hidden, for: .tabBar)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if canPublish {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Publish") { publishing = true }.accessibilityIdentifier("memory-publish")
                }
            }
            if actions.canDelete(me: session.profile?.id, couple: session.couple?.id) {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Delete memory", role: .destructive) { confirmingDelete = true }
                            .accessibilityIdentifier("memory-delete")
                    } label: { Image(systemName: "ellipsis") }
                    .accessibilityLabel("More")
                    .accessibilityIdentifier("memory-more")
                }
            }
        }
        .task { await reload() }
        .sheet(isPresented: $publishing) { PublishView(memory: memory, store: community, isUpdate: actions.idea.isPublished) { Task { await reload() } } }
        .refreshable { await reload() }
        .fullScreenCover(item: $viewing, onDismiss: { Task { await reload() } }) {
            PhotoViewer(photos: memory.photos, index: $0.id, consent: $0.consent, partnerName: partnerName)
        }
        .confirmationDialog("Delete “\(memory.idea.title)”?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { Task { await actions.delete(session: session) } }
        } message: {
            Text(memory.idea.coupleId == nil ? "This removes the memory, your review and its photos. It can't be undone."
                 : "This removes the memory for both of you, including both reviews and all photos. It can't be undone.")
        }
        .onChange(of: actions.isDeleted) { if actions.isDeleted { dismiss() } }
    }

    private var partnerName: String {
        memory.idea.coupleId == session.couple?.id ? session.partner?.name ?? "your partner" : "your former partner"
    }

    /// Opens a photo full screen. The permission switch is only there when this memory's photos could be published by a partner.
    private func open(_ index: Int) {
        let editable = AppConfig.communityEnabled
            ? PhotoConsentStore.editableIDs(memory, me: session.profile?.id, currentCouple: session.couple?.id, partner: session.partner) : []
        viewing = ViewerStart(id: index, consent: editable.isEmpty ? nil : PhotoConsentStore(photos: memory.photos, editable: editable))
    }

    private var iReviewed: Bool { memory.reviews.contains { $0.authorId == session.profile?.id } }

    private var canPublish: Bool {
        AppConfig.communityEnabled && iReviewed && !actions.idea.isPublished && actions.idea.hiddenAt == nil
            && actions.canDelete(me: session.profile?.id, couple: session.couple?.id)
    }

    /// Published memories only. Shown in the archive too: taking something back must always be possible.
    private var showsCommunity: Bool { AppConfig.communityEnabled && iReviewed && actions.idea.isPublished }

    /// Fresh reviews and signed URLs. Offline, what the timeline already had stays on screen.
    private func reload() async {
        guard let idea = try? await session.apis.ideas.idea(id: memory.id),
              let fresh = try? await Memory.load([idea], api: session.apis.reviews, me: session.profile?.id,
                                                 phonePartner: session.offlinePartner?.id).first else { return }
        memory = fresh
        actions.adopt(idea)
        page = min(page, max(0, fresh.photos.count - 1))
    }

    private var hero: some View {
        TabView(selection: $page) {
            ForEach(Array(memory.photos.enumerated()), id: \.element.id) { index, photo in
                Button { open(index) } label: {
                    RemotePhoto(photo: photo, tint: MemoryText.color(photo.authorId, session: session).tint)
                }
                .buttonStyle(.plain)
                .tag(index)
                .accessibilityLabel("Photo \(index + 1) of \(memory.photos.count). View full screen")
                .accessibilityIdentifier("memory-hero-\(index)")
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .frame(height: 260)
        .overlay(alignment: .bottomTrailing) {
            Text("\(page + 1) / \(memory.photos.count)").font(AppFont.data).foregroundStyle(.white)
                .padding(.horizontal, Spacing.xs).padding(.vertical, Spacing.xxs)
                .background(.black.opacity(0.55), in: Capsule()).padding(Spacing.s)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder private var reflections: some View {
        let ordered = memory.reviews.sorted { $0.authorId != session.profile?.id && $1.authorId == session.profile?.id }
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: Spacing.xs) { ForEach(ordered) { reflection($0).frame(minWidth: 150) } }
            VStack(spacing: Spacing.xs) { ForEach(ordered) { reflection($0) } }
        }
        if let partner = session.partner, memory.idea.coupleId == session.couple?.id, memory.idea.coupleId != nil,
           !memory.reviews.contains(where: { $0.authorId == partner.id }) {
            Text("\(partner.name) hasn't reviewed yet").font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                .accessibilityIdentifier("memory-partner-missing")
        }
    }

    private func reflection(_ review: Review) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack(spacing: Spacing.xxs) {
                PersonDot(id: review.authorId)
                Text(MemoryText.who(review.authorId, session: session)).font(AppFont.label).foregroundStyle(Palette.ink).lineLimit(1)
            }
            StarRating(rating: review.rating, displaySize: 12, id: "reflection-stars-\(review.id.uuidString.lowercased())")
            if let body = review.body {
                Text(body).font(AppFont.caption).foregroundStyle(Palette.inkSoft).fixedSize(horizontal: false, vertical: true)
            }
            if let origin = ReviewText.writtenOn(review, session: session) {
                Text(origin).font(AppFont.caption).foregroundStyle(Palette.inkSoft)
            }
        }
        .padding(Spacing.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("reflection-\(review.id.uuidString.lowercased())")
    }

    @ViewBuilder private var grid: some View {
        FieldLabel(text: "Photos").padding(.top, Spacing.xs)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Spacing.xs), count: 3), spacing: Spacing.xs) {
            ForEach(Array(memory.photos.enumerated()), id: \.element.id) { index, photo in
                Button { open(index) } label: {
                    RemotePhoto(photo: photo, tint: MemoryText.color(photo.authorId, session: session).tint)
                        .aspectRatio(1, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Photo \(index + 1). View full screen")
                .accessibilityIdentifier("memory-photo-\(index)")
            }
        }
    }
}
