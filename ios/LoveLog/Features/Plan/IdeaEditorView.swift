import SwiftUI

struct IdeaEditorView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var store: IdeaEditorStore
    @State private var pickingPlace = false

    init(editing: Idea? = nil) { _store = State(initialValue: IdeaEditorStore(editing: editing)) }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: store.editing == nil ? "New idea" : "Edit idea", onCancel: { dismiss() },
                        actionTitle: "Save", actionEnabled: store.canSave, onAction: save, id: "idea-editor")
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    FieldLabel(text: "Title")
                    TextField("Rooftop dinner, downtown", text: $store.title)
                        .fieldStyle()
                        .accessibilityLabel("Title")
                        .accessibilityIdentifier("idea-editor-title")

                    FieldLabel(text: "Description")
                    TextField("What's the plan?", text: $store.details, axis: .vertical)
                        .lineLimit(3...8)
                        .padding(.vertical, Spacing.s)
                        .fieldStyle()
                        .accessibilityLabel("Description")
                        .accessibilityIdentifier("idea-editor-description")

                    if !store.categories.isEmpty {
                        FieldLabel(text: "Category · optional")
                        categoryPicker
                    }

                    FieldLabel(text: "Location")
                    placeField

                    FieldLabel(text: "Date · optional")
                    dateField

                    if store.editing == nil, let partner = session.surprisePartner { surpriseToggle(partner.name) }

                    ErrorLine(error: store.error)
                    AppButton(title: "Save idea", fullWidth: true, id: "idea-editor-save", action: save)
                        .disabled(!store.canSave)
                        .padding(.top, Spacing.s)
                }
                .padding(Spacing.m)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(Palette.paper)
        .task { await store.loadCategories(session.apis.profiles) }
        .sheet(isPresented: $pickingPlace) { PlacePickerView { store.place = $0 } }
    }

    private func surpriseToggle(_ name: String) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Toggle(isOn: $store.isSurprise) {
                Label("Keep it a surprise", systemImage: "gift").font(AppFont.body).foregroundStyle(Palette.ink)
            }
            .tint(session.personColor.color)
            .fieldStyle()
            .accessibilityLabel("Keep it a surprise")
            .accessibilityIdentifier("idea-editor-surprise")
            Text("\(name) won't see it until you reveal it or mark it done.")
                .font(AppFont.caption).foregroundStyle(Palette.inkSoft)
        }
        .padding(.top, Spacing.xs)
    }

    private var categoryPicker: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Spacing.xs) {
                ForEach(store.categories) { category in
                    let selected = store.category == category.key
                    Button { store.category = selected ? nil : category.key } label: {
                        Text(category.label)
                            .font(AppFont.label)
                            .foregroundStyle(selected ? Color.white : Palette.ink)
                            .padding(.horizontal, Spacing.m)
                            .frame(minHeight: Hit.minimum)
                            .background(selected ? session.personColor.color : Palette.card, in: Capsule())
                            .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: selected ? 0 : 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? [.isSelected] : [])
                    .accessibilityIdentifier("idea-editor-category-\(category.key)")
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private var placeField: some View {
        HStack(spacing: Spacing.xs) {
            Button { pickingPlace = true } label: {
                HStack(spacing: Spacing.xs) {
                    Image(systemName: "mappin").accessibilityHidden(true)
                    Text(store.place?.name ?? "Add a location")
                        .foregroundStyle(store.place == nil ? Palette.inkSoft : Palette.ink)
                    Spacer(minLength: 0)
                }
                .font(AppFont.body)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fieldStyle()
            }
            .buttonStyle(.plain)
            .accessibilityLabel(store.place.map { "Location, \($0.name)" } ?? "Add a location")
            .accessibilityIdentifier("idea-editor-place")
            if store.place != nil { clearButton("Remove location", id: "idea-editor-place-clear") { store.place = nil } }
        }
    }

    @ViewBuilder private var dateField: some View {
        if store.hasDate {
            HStack(spacing: Spacing.xs) {
                DatePicker("Date", selection: $store.date)
                    .labelsHidden()
                    .accessibilityIdentifier("idea-editor-date")
                Spacer(minLength: 0)
                clearButton("Remove date", id: "idea-editor-date-clear") { store.hasDate = false }
            }
            .fieldStyle()
        } else {
            Button { store.hasDate = true } label: {
                HStack(spacing: Spacing.xs) {
                    Image(systemName: "calendar").accessibilityHidden(true)
                    Text("No date set").foregroundStyle(Palette.inkSoft)
                    Spacer(minLength: 0)
                }
                .font(AppFont.body)
                .fieldStyle()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("No date set. Add a date")
            .accessibilityIdentifier("idea-editor-add-date")
        }
    }

    private func clearButton(_ label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.mutedMark)
                .frame(width: Hit.minimum, height: Hit.minimum)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    private func save() {
        Task { if await store.save(session: session) != nil { dismiss() } }
    }
}
