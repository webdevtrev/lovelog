import SwiftUI

/// Search Maps for a place, or just keep the words typed.
struct PlacePickerView: View {
    let onPick: (PickedPlace) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var search = PlaceSearch()
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Location", onCancel: { dismiss() }, id: "place-sheet")
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    TextField("Search for a place", text: $search.query)
                        .focused($focused)
                        .submitLabel(.done)
                        .onSubmit(useTyped)
                        .fieldStyle()
                        .accessibilityLabel("Search for a place")
                        .accessibilityIdentifier("place-search-field")
                    if let typed = PickedPlace.typed(search.query) {
                        row(title: "Use “\(typed.name)”", subtitle: "Without a map pin", id: "place-use-typed", action: useTyped)
                    }
                    if search.failed {
                        Text("Maps search isn't available right now. You can still use what you typed.")
                            .font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                            .accessibilityIdentifier("place-search-failed")
                    }
                    ForEach(Array(search.suggestions.enumerated()), id: \.offset) { index, suggestion in
                        row(title: suggestion.title, subtitle: suggestion.subtitle, id: "place-result-\(index)") {
                            Task {
                                // If Maps can't resolve it, keep the name rather than doing nothing.
                                if let place = await search.resolve(suggestion) ?? PickedPlace.typed(suggestion.title) { pick(place) }
                            }
                        }
                        .disabled(search.isResolving)
                    }
                }
                .padding(Spacing.m)
            }
        }
        .background(Palette.paper)
        .onAppear { focused = true }
    }

    private func row(title: String, subtitle: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(AppFont.label).foregroundStyle(Palette.ink)
                if !subtitle.isEmpty { Text(subtitle).font(AppFont.caption).foregroundStyle(Palette.inkSoft) }
            }
            .padding(Spacing.s)
            .frame(maxWidth: .infinity, minHeight: Hit.minimum, alignment: .leading)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(id)
    }

    private func useTyped() {
        if let typed = PickedPlace.typed(search.query) { pick(typed) }
    }

    private func pick(_ place: PickedPlace) {
        onPick(place)
        dismiss()
    }
}
