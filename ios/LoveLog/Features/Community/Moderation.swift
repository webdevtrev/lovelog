import SwiftUI

/// Report and block, from a ··· button wherever a community date appears. A screen applies `.moderation(store)`
/// once; every `ModerationButton` inside it opens the same menu and report sheet.
@Observable @MainActor
final class ModerationState {
    var menuFor: DiscoverItem?
    var reporting: DiscoverItem?
}

private struct ModerationModifier: ViewModifier {
    @Environment(SessionStore.self) private var session
    let store: DiscoverStore
    var onBlocked: () -> Void
    @State private var state = ModerationState()

    func body(content: Content) -> some View {
        content
            .environment(state)
            .confirmationDialog(title, isPresented: Binding(get: { state.menuFor != nil }, set: { if !$0 { state.menuFor = nil } }),
                                titleVisibility: .visible, presenting: state.menuFor) { item in
                Button("Report this idea", role: .destructive) { state.reporting = item }
                Button("Block \(item.sharerName ?? "who shared it")", role: .destructive) {
                    Task { if await store.block(item, session: session) { onBlocked() } }
                }
            }
            .sheet(item: Binding(get: { state.reporting }, set: { state.reporting = $0 })) { item in
                ReportView(item: item, store: store, onBlocked: onBlocked)
            }
    }

    private var title: String {
        guard let item = state.menuFor else { return "" }
        return [item.row.title, item.sharerName.map { "shared by \($0)" }].compactMap { $0 }.joined(separator: " · ")
    }
}

extension View {
    func moderation(_ store: DiscoverStore, onBlocked: @escaping () -> Void = {}) -> some View {
        modifier(ModerationModifier(store: store, onBlocked: onBlocked))
    }
}

struct ModerationButton: View {
    @Environment(ModerationState.self) private var state
    let item: DiscoverItem

    var body: some View {
        Button { state.menuFor = item } label: {
            Image(systemName: "ellipsis").font(.headline).foregroundStyle(Palette.ink)
                .frame(width: Hit.minimum, height: Hit.minimum)
                .background(Palette.card.opacity(0.92), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Report or block, \(item.row.title)")
        .accessibilityIdentifier("moderate-\(item.id.uuidString.lowercased())")
    }
}

struct ReportView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    let item: DiscoverItem
    let store: DiscoverStore
    var onBlocked: () -> Void
    @State private var reason: ReportReason?
    @State private var alsoBlock = true
    @State private var sent = false

    private var who: String { item.sharerName ?? "who shared it" }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Report idea", cancelTitle: sent ? "Done" : "Cancel", onCancel: { dismiss() }, id: "report")
            if sent {
                EmptyState(title: "Report sent", message: "Thank you. We'll take a look.", id: "report-sent").padding(Spacing.m)
                Spacer()
            } else {
                form
            }
        }
        .background(Palette.paper.ignoresSafeArea())
        .onAppear { store.clearMessage() }
    }

    private var form: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Text("What's wrong with it? We review every report. \(item.sharerName ?? "They") won't know who reported it.")
                        .font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                    VStack(spacing: 0) {
                        ForEach(ReportReason.allCases, id: \.self) { option in
                            Button { reason = option } label: {
                                HStack {
                                    Text(CommunityText.reason(option)).font(AppFont.body).foregroundStyle(Palette.ink)
                                    Spacer()
                                    if reason == option { Image(systemName: "checkmark").foregroundStyle(session.personColor.color) }
                                }
                                .padding(.horizontal, Spacing.m).frame(minHeight: Hit.minimum + Spacing.xxs)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(reason == option ? [.isSelected] : [])
                            .accessibilityIdentifier("report-reason-\(option.rawValue)")
                            if option != ReportReason.allCases.last { Divider() }
                        }
                    }
                    .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                    if let message = store.message {
                        Text(message).font(AppFont.caption).foregroundStyle(Palette.destructive).accessibilityIdentifier("report-error")
                    }
                }
                .padding(Spacing.m)
            }
            VStack(alignment: .leading, spacing: Spacing.s) {
                Button { alsoBlock.toggle() } label: {
                    Label("Also block \(who)", systemImage: alsoBlock ? "checkmark.square.fill" : "square")
                        .font(AppFont.body).foregroundStyle(Palette.ink).frame(minHeight: Hit.minimum)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(alsoBlock ? [.isSelected] : [])
                .accessibilityIdentifier("report-also-block")
                AppButton(title: "Send report", fullWidth: true, id: "report-send") {
                    guard let reason else { return }
                    Task {
                        guard await store.report(item, reason: reason, alsoBlock: alsoBlock, session: session) else { return }
                        if alsoBlock { dismiss(); onBlocked() } else { sent = true }
                    }
                }
                .disabled(reason == nil || store.isWorking)
            }
            .padding(Spacing.m)
        }
    }
}
