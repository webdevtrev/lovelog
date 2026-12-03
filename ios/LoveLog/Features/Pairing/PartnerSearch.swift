import Observation
import SwiftUI

@Observable @MainActor
final class PartnerSearchStore {
    var query = ""
    private(set) var results: [ProfileHit] = []
    private(set) var searchedFor = ""
    private(set) var failed = false

    /// Debounced by the view's `.task(id: query)`, which cancels the previous call.
    func search(api: PairingAPI, delay: Duration = .milliseconds(300)) async {
        let text = query.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "@", with: "")
        guard text.count >= 2 else { results = []; searchedFor = ""; failed = false; return }
        try? await Task.sleep(for: delay)
        guard !Task.isCancelled else { return }
        do {
            let found = try await api.searchProfiles(text)
            guard !Task.isCancelled else { return }
            results = found
            searchedFor = text
            failed = false
        } catch {
            guard !Task.isCancelled else { return }
            results = []
            failed = true
        }
    }
}

/// A search field with a Send button on each match.
struct PartnerSearchField: View {
    @Environment(SessionStore.self) private var session
    @State private var search = PartnerSearchStore()
    var isSending = false
    let onSend: (ProfileHit) -> Void

    var body: some View {
        VStack(spacing: Spacing.xs) {
            TextField("Search by handle…", text: $search.query)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .fieldStyle()
                .accessibilityLabel("Search by handle")
                .accessibilityIdentifier("pair-search")
            ForEach(search.results) { hit in
                let color = PersonColor.named(hit.color, palette: session.palette)
                HStack(spacing: Spacing.s) {
                    InitialCircle(name: hit.name, color: color)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(hit.name).font(AppFont.label).foregroundStyle(Palette.ink)
                        Text("@\(hit.handle)").font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                    }
                    Spacer(minLength: 0)
                    AppButton(title: "Send", id: "pair-send-\(hit.handle)") { onSend(hit) }.disabled(isSending)
                }
                .padding(Spacing.s)
                .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            }
            if search.failed {
                Text("Search isn't available right now.").font(AppFont.caption).foregroundStyle(Palette.inkSoft)
            } else if search.results.isEmpty && !search.searchedFor.isEmpty {
                Text("No one found with that handle.").font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                    .accessibilityIdentifier("pair-no-results")
            }
        }
        .task(id: search.query) { await search.search(api: session.apis.pairing) }
    }
}

struct InitialCircle: View {
    let name: String
    let color: PersonColor
    var size: CGFloat = 40

    var body: some View {
        Circle().fill(color.color).frame(width: size, height: size)
            .overlay { Text(String(name.prefix(1)).uppercased()).font(AppFont.label).foregroundStyle(.white) }
            .accessibilityHidden(true)
    }
}
