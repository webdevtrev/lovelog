import SwiftUI

struct PublishView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    let memory: Memory
    let store: PublishStore
    /// True when the date is already published and only its photos are being changed.
    var isUpdate = false
    var onPublished: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: isUpdate ? "Photos" : "Publish", onCancel: { dismiss() }, id: "publish")
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Text(isUpdate ? "Choose the photos for “\(memory.idea.title)”" : "Share “\(memory.idea.title)” with the community").font(AppFont.section).foregroundStyle(Palette.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text("Others will see the title, description, place, category, an average rating, your first name and the photos you pick. Your written reviews stay private. You can unpublish at any time.")
                        .font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                    if !memory.photos.isEmpty {
                        FieldLabel(text: "Photos to include").padding(.top, Spacing.xs)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Spacing.xs), count: 3), spacing: Spacing.xs) {
                            ForEach(Array(memory.photos.enumerated()), id: \.element.id) { index, photo in tile(photo, index: index) }
                        }
                        if memory.photos.contains(where: { !allowed($0) }) {
                            Text("Locked photos belong to \(session.partner?.name ?? "your partner"), who hasn't cleared them for sharing. They can allow each one from the photo's full-screen view.")
                                .font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                        }
                    }
                    if let message = store.message {
                        Text(message).font(AppFont.caption).foregroundStyle(Palette.destructive).accessibilityIdentifier("publish-error")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Spacing.m)
            }
            AppButton(title: isUpdate ? "Save photos" : "Publish to community", fullWidth: true, id: "publish-confirm") {
                Task {
                    if await store.publish(memory.idea, photos: memory.photos, session: session) { dismiss(); onPublished() }
                }
            }
            .disabled(store.isWorking)
            .padding(Spacing.m)
        }
        .background(Palette.paper.ignoresSafeArea())
        .task {
            store.clearMessage()
            if isUpdate { await store.preselectPublished(memory.idea, photos: memory.photos, session: session) }
            else { store.preselect(memory.photos, me: session.profile?.id) }
        }
    }

    private func allowed(_ photo: MemoryPhoto) -> Bool {
        PublishStore.canPick(photo, me: session.profile?.id, phonePartner: session.offlinePartner?.id)
    }

    private func tile(_ photo: MemoryPhoto, index: Int) -> some View {
        let on = store.picked.contains(photo.id)
        let open = allowed(photo)
        return Button { if on { store.picked.remove(photo.id) } else { store.picked.insert(photo.id) } } label: {
            RemotePhoto(photo: photo, tint: MemoryText.color(photo.authorId, session: session).tint)
                .aspectRatio(1, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                .opacity(open ? 1 : 0.4)
                .overlay(alignment: .topTrailing) {
                    Image(systemName: !open ? "lock.circle.fill" : on ? "checkmark.circle.fill" : "circle")
                        .font(.title3).foregroundStyle(.white, on ? session.personColor.color : .black.opacity(0.45))
                        .padding(Spacing.xxs)
                }
        }
        .buttonStyle(.plain)
        .disabled(!open)
        .accessibilityLabel("Photo \(index + 1)\(open ? "" : ", not cleared for sharing")")
        .accessibilityAddTraits(on ? [.isSelected] : [])
        .accessibilityIdentifier("publish-photo-\(index)")
    }
}

/// The bottom of a published memory: its numbers and the way back.
struct CommunitySection: View {
    @Environment(SessionStore.self) private var session
    let idea: Idea
    let store: PublishStore
    /// Opens the photo picker for a date that is already published.
    var onEditPhotos: (() -> Void)?
    var onChanged: () -> Void
    @State private var confirming = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Divider().padding(.vertical, Spacing.xs)
            Text("In the community").font(AppFont.section).foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader).accessibilityIdentifier("community-section")
            if idea.hiddenAt != nil {
                Text("It's hidden from other people while a report is looked at.").font(AppFont.caption).foregroundStyle(Palette.inkSoft)
            }
            if let stats = store.stats {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: Spacing.s) {
                    fact("\(stats.addedCount)", stats.addedCount == 1 ? "couple added it" : "couples added it")
                    fact(stats.avgRating.map { $0.formatted(.number.precision(.fractionLength(1))) } ?? "–", "avg. rating")
                    fact("\(stats.viewCount)", stats.viewCount == 1 ? "view" : "views")
                    fact("\(stats.completedCount)", "completed it")
                }
            } else if store.statsFailed {
                AppButton(title: "Load community numbers", kind: .secondary, id: "community-stats-retry") {
                    Task { await store.loadStats(idea, session: session) }
                }
            }
            if let message = store.message { Text(message).font(AppFont.caption).foregroundStyle(Palette.destructive) }
            if let onEditPhotos, idea.hiddenAt == nil {
                AppButton(title: "Change photos", kind: .secondary, fullWidth: true, id: "community-edit-photos", action: onEditPhotos)
                    .disabled(store.isWorking)
            }
            AppButton(title: "Unpublish from community", kind: .secondary, fullWidth: true, id: "community-unpublish") { confirming = true }
                .disabled(store.isWorking)
        }
        .confirmationDialog("Take “\(idea.title)” out of the community?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Unpublish", role: .destructive) { Task { if await store.unpublish(idea, session: session) { onChanged() } } }
        } message: {
            Text("Others will no longer find it. Plans they already added stay theirs.")
        }
        .task(id: idea.sharedAt) { await store.loadStats(idea, session: session) }
    }

    private func fact(_ value: String, _ label: String) -> some View {
        VStack(spacing: 0) {
            Text(value).font(AppFont.section).foregroundStyle(Palette.ink)
            Text(label).font(AppFont.caption).foregroundStyle(Palette.inkSoft)
        }
        .frame(maxWidth: .infinity).padding(Spacing.s)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
