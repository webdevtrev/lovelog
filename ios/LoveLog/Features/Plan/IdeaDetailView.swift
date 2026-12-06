import SwiftUI

struct IdeaDetailView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var store: IdeaDetailStore
    @State private var editing = false
    @State private var pickingDay = false
    @State private var reviewing = false
    @State private var reviewingAsPartner: Profile?
    @State private var confirmingDelete = false
    @State private var confirmingReveal = false
    @State private var day = Date.now
    @State private var calendarMessage: String?

    init(idea: Idea) { _store = State(initialValue: IdeaDetailStore(idea: idea)) }

    private var idea: Idea { store.idea }
    private var me: UUID? { session.profile?.id }
    private var canEdit: Bool { store.canEdit(me: me, couple: session.couple?.id) }
    private var isSurprise: Bool { idea.visibility == .private }
    private var partnerName: String { session.partner?.name ?? "Your partner" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.s) {
                header
                if let details = idea.description {
                    Text(details).font(AppFont.body).foregroundStyle(Palette.ink).padding(.top, Spacing.xxs)
                }
                if isSurprise { surpriseSection }
                if idea.status == .completed { reviewSection }
                ErrorLine(error: store.error)
                if store.canDelete(me: me, couple: session.couple?.id) {
                    Button { confirmingDelete = true } label: {
                        Text("Delete idea").font(AppFont.label).foregroundStyle(Palette.destructive)
                            .frame(maxWidth: .infinity, minHeight: Hit.minimum).contentShape(Rectangle())
                    }
                        .buttonStyle(.plain)
                        .padding(.top, Spacing.l)
                        .accessibilityIdentifier("idea-delete")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Spacing.m)
        }
        .background(Palette.paper)
        .refreshable { await store.load(session: session) }
        .safeAreaInset(edge: .bottom) { if idea.status == .idea && canEdit { actions } }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            if canEdit {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Edit") { editing = true }.accessibilityIdentifier("idea-edit")
                }
            }
        }
        .task(id: session.changes.version(.reviews)) { await store.load(session: session) }
        .sheet(isPresented: $editing, onDismiss: { Task { await store.load(session: session) } }) { IdeaEditorView(editing: idea) }
        .sheet(isPresented: $pickingDay) { daySheet }
        .sheet(isPresented: $reviewing) { ReviewComposerView(idea: idea) }
        .sheet(item: $reviewingAsPartner) { ReviewComposerView(idea: idea, actingAs: $0) }
        .confirmationDialog("Delete “\(idea.title)”?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { Task { await store.delete(session: session) } }
        } message: {
            Text(deleteWarning)
        }
        .confirmationDialog("Reveal “\(idea.title)”?", isPresented: $confirmingReveal, titleVisibility: .visible) {
            Button("Reveal") { Task { await store.reveal(session: session) } }
                .accessibilityIdentifier("idea-reveal-confirm")
        } message: {
            Text("\(partnerName) will see it in Plan. It can't be made a surprise again.")
        }
        .onChange(of: store.isDeleted) { if store.isDeleted { dismiss() } }
    }

    private var deleteWarning: String {
        let shared = idea.coupleId != nil
        if idea.status == .completed {
            return shared ? "This removes the memory for both of you, including both reviews and all photos. It can't be undone."
                          : "This removes the memory, your review and its photos. It can't be undone."
        }
        return shared && !isSurprise ? "It disappears from both of your plans. It can't be undone." : "It can't be undone."
    }

    @ViewBuilder private var header: some View {
        HStack(spacing: Spacing.xs) {
            IdeaText.statusBadge(idea)
            if let category = idea.category { Badge(text: category, style: .category(category)) }
            if isSurprise { Badge.surprise }
        }
        Text(idea.title).font(AppFont.display).foregroundStyle(Palette.ink)
            .accessibilityAddTraits(.isHeader).accessibilityIdentifier("idea-title")
        HStack(spacing: Spacing.xs) {
            Circle().fill(color(of: idea.creatorId).color).frame(width: 16, height: 16).accessibilityHidden(true)
            Text(IdeaText.byline(idea, me: me, name: session.person(idea.creatorId)?.name))
        }
        .font(AppFont.caption).foregroundStyle(Palette.inkSoft)
        if let place = idea.placeName {
            Text([place, idea.address].compactMap { $0 }.joined(separator: " · "))
                .font(AppFont.caption).foregroundStyle(Palette.inkSoft)
        }
    }

    @ViewBuilder private var surpriseSection: some View {
        Text("Only you can see this.")
            .font(AppFont.caption).foregroundStyle(Palette.inkSoft)
            .padding(.top, Spacing.xs)
            .accessibilityIdentifier("idea-surprise-note")
        if canEdit {
            AppButton(title: "Reveal now", kind: .secondary, fullWidth: true, id: "idea-reveal") { confirmingReveal = true }
                .disabled(store.isWorking)
        }
    }

    private var actionsNote: String {
        if idea.coupleId == nil { return "Marks it done and adds it to your Review tab. Works even if it wasn't on the calendar." }
        if isSurprise { return "Marks it done, reveals it to \(session.partner?.name ?? "your partner") and adds it to your Review tabs." }
        return "Marks it done for both of you and adds it to your Review tabs. Works even if it wasn't on the calendar."
    }

    private var actions: some View {
        VStack(spacing: Spacing.xs) {
            AppButton(title: "We did this", fullWidth: true, id: "idea-we-did-this") {
                Task { await store.complete(at: nil, session: session) }
            }
            .disabled(store.isWorking)
            AppButton(title: "It was another day", kind: .text, id: "idea-another-day") { day = .now; pickingDay = true }
            if let entry = CalendarEntry(idea) {
                AppButton(title: "Add to Calendar", kind: .secondary, fullWidth: true, id: "idea-add-calendar") {
                    Task { calendarMessage = Self.message(for: await CalendarWriter.add(entry)) }
                }
                if isSurprise {
                    Text("If you share that calendar, \(session.partner?.name ?? "your partner") could see it there.")
                        .font(AppFont.caption).foregroundStyle(Palette.inkSoft).multilineTextAlignment(.center)
                        .accessibilityIdentifier("idea-calendar-warning")
                }
                if let calendarMessage {
                    Text(calendarMessage).font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                        .accessibilityIdentifier("idea-calendar-message")
                }
            }
            Text(actionsNote)
                .font(AppFont.caption).foregroundStyle(Palette.inkSoft).multilineTextAlignment(.center)
        }
        .padding(Spacing.m)
        .background(Palette.paper)
    }

    static func message(for outcome: CalendarWriter.Outcome) -> String {
        switch outcome {
        case .added: "Added to your calendar."
        case .denied: "Calendar access is off. You can turn it on in Settings."
        case .failed: "Couldn't add it to your calendar."
        }
    }

    private var daySheet: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "When was this?", onCancel: { pickingDay = false }, id: "day-sheet")
            ScrollView {
                VStack(spacing: Spacing.s) {
                    DatePicker("When was this?", selection: $day, in: ...Date.now, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .accessibilityIdentifier("day-picker")
                    AppButton(title: "We did this", fullWidth: true, id: "day-confirm") {
                        pickingDay = false
                        Task { await store.complete(at: day, session: session) }
                    }
                }
                .padding(Spacing.m)
            }
        }
        .background(Palette.paper)
        .tint(session.personColor.color)
    }

    @ViewBuilder private var reviewSection: some View {
        Divider().padding(.vertical, Spacing.xs)
        Text("Reviews").font(AppFont.section).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
        switch store.reviews {
        case .idle, .loading:
            SkeletonList(rows: 1, id: "reviews-loading")
        case .failed(let error):
            ErrorState(error: error, retry: { Task { await store.load(session: session) } }, id: "reviews-error")
        case .loaded(let reviews):
            let mine = reviews.first { $0.authorId == me }
            ForEach(reviews) { reviewRow($0) }
            if mine == nil {
                note("You haven't reviewed yet", id: "review-mine-missing")
                if canEdit { AppButton(title: "Write review", fullWidth: true, id: "idea-write-review") { reviewing = true } }
                if let partner = session.partner, !partner.isPhoneOnly, idea.coupleId != nil {
                    note(ReviewText.partnerStatus(partner.name, reviewed: store.reviewedBy.map { $0.contains(partner.id) }),
                         id: "review-partner-status")
                }
            } else if let partner = session.partner, idea.coupleId != nil, !reviews.contains(where: { $0.authorId == partner.id }) {
                note("\(partner.name) hasn't reviewed yet", id: "review-partner-missing")
                if partner.id == session.offlinePartner?.id && canEdit && idea.coupleId == session.couple?.id {
                    AppButton(title: "\(partner.name)'s turn", kind: .secondary, fullWidth: true, id: "idea-partner-review") { reviewingAsPartner = partner }
                }
            }
        }
    }

    private func reviewRow(_ review: Review) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            HStack(spacing: Spacing.xs) {
                Circle().fill(color(of: review.authorId).color).frame(width: 16, height: 16).accessibilityHidden(true)
                Text(review.authorId == me ? "You" : session.person(review.authorId)?.name ?? "Partner")
                    .font(AppFont.label).foregroundStyle(Palette.ink)
                StarRating(rating: review.rating, id: "review-stars-\(review.id.uuidString.lowercased())")
            }
            if let body = review.body { Text(body).font(AppFont.body).foregroundStyle(Palette.inkSoft) }
            if let origin = ReviewText.writtenOn(review, session: session) {
                Text(origin).font(AppFont.caption).foregroundStyle(Palette.inkSoft)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("review-row-\(review.id.uuidString.lowercased())")
    }

    private func note(_ text: String, id: String) -> some View {
        Text(text).font(AppFont.caption).foregroundStyle(Palette.inkSoft)
            .padding(Spacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            .accessibilityIdentifier(id)
    }

    private func color(of id: UUID) -> PersonColor {
        PersonColor.named(session.person(id)?.color ?? "", palette: session.palette)
    }
}
