import SwiftUI

/// Sheet from Us → Account → Edit profile: name, handle, color.
struct EditProfileView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var store: EditProfileStore?

    var body: some View {
        NavigationStack {
            Group {
                if let store { form(store) } else { Palette.paper }
            }
            .background(Palette.paper.ignoresSafeArea())
            .navigationTitle("Edit profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.accessibilityIdentifier("edit-profile-cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { if await store?.save() == true { dismiss() } } }
                        .disabled(!(store?.canSave ?? false))
                        .accessibilityIdentifier("edit-profile-save")
                }
            }
        }
        .tint(session.personColor.color)
        .task {
            guard store == nil, let profile = session.profile else { return }
            let created = EditProfileStore(session: session, profile: profile)
            store = created
            await created.load()
        }
        .accessibilityIdentifier("edit-profile")
    }

    private func form(_ store: EditProfileStore) -> some View {
        @Bindable var store = store
        let chosen = PersonColor.named(store.colorKey, palette: session.palette)
        let options = session.palette.filter(\.isActive).isEmpty
            ? PersonColor.launch : session.palette.filter(\.isActive).map { PersonColor.named($0.key, palette: session.palette) }
        return ScrollView {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Circle().fill(chosen.color).frame(width: 76, height: 76)
                    .overlay { Text(String(store.name.prefix(1)).uppercased()).font(AppFont.display).foregroundStyle(.white) }
                    .frame(maxWidth: .infinity).accessibilityHidden(true)
                Text("Your initial, in your color").font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                    .frame(maxWidth: .infinity).padding(.bottom, Spacing.s)
                FieldLabel(text: "Name")
                TextField("Your name", text: $store.name)
                    .textContentType(.givenName).fieldStyle().accessibilityIdentifier("edit-profile-name")
                FieldLabel(text: "Handle").padding(.top, Spacing.xs)
                HStack(spacing: 2) {
                    Text("@").foregroundStyle(Palette.inkSoft)
                    TextField("handle", text: $store.handle)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("edit-profile-handle")
                }
                .fieldStyle()
                HandleHint(status: store.handleStatus)
                FieldLabel(text: "Color").padding(.top, Spacing.xs)
                HStack(spacing: Spacing.s) {
                    ForEach(options) { option in
                        colorCard(option, store: store)
                    }
                }
                if let note = store.swapNote {
                    Text(note).font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                        .accessibilityIdentifier("edit-profile-swap-note")
                }
                ErrorLine(error: store.error)
            }
            .padding(Spacing.m)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func colorCard(_ option: PersonColor, store: EditProfileStore) -> some View {
        let label = session.palette.first { $0.key == option.key }?.label ?? (option.key == "rose" ? "Clay rose" : "Harbor teal")
        let selected = store.colorKey == option.key
        let owner = selected ? "You" : (store.partner?.color == option.key ? store.partner?.name ?? " " : " ")
        return Button { store.colorKey = option.key } label: {
            VStack(spacing: Spacing.xs) {
                Circle().fill(option.color).frame(width: 44, height: 44)
                    .overlay { if selected { Circle().strokeBorder(.white, lineWidth: 3).padding(3) } }
                Text(label).font(AppFont.label).foregroundStyle(Palette.ink)
                Text(owner).font(AppFont.caption).foregroundStyle(Palette.inkSoft)
            }
            .frame(maxWidth: .infinity).padding(.vertical, Spacing.m)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                .strokeBorder(selected ? option.color : Palette.hairline, lineWidth: selected ? 1.5 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityIdentifier("edit-profile-color-\(option.key)")
    }
}
