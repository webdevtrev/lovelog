import SwiftUI

/// Add (or edit) the partner who lives on this phone.
struct PhonePartnerView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    let store: UsStore
    /// nil when adding.
    let partner: Profile?
    @State private var name: String
    @State private var swapped = false

    init(store: UsStore, partner: Profile? = nil) {
        self.store = store
        self.partner = partner
        _name = State(initialValue: partner?.name ?? "")
    }

    private var mine: PersonColor { session.personColor }
    private var theirs: PersonColor {
        partner.map { PersonColor.named($0.color, palette: session.palette) } ?? PersonColor.launch.first { $0.key != mine.key } ?? .teal
    }
    private var canSave: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && !store.isWorking }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: partner == nil ? "Add your partner" : "Edit \(partner?.name ?? "")", onCancel: { dismiss() },
                        actionTitle: partner == nil ? "Add" : "Save", actionEnabled: canSave, onAction: save, id: "phone-partner")
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    if partner == nil {
                        Text("They don't need the app. You can both plan and review on this phone, and if they download Love Log later, everything syncs to them.")
                            .font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                    }
                    FieldLabel(text: "Their name")
                    TextField("Name", text: $name).textContentType(.givenName).fieldStyle()
                        .accessibilityLabel("Their name").accessibilityIdentifier("phone-partner-name")
                    HStack(spacing: Spacing.s) {
                        Circle().fill((swapped ? mine : theirs).color).frame(width: 28, height: 28)
                        VStack(alignment: .leading, spacing: 0) {
                            Text("\(name.isEmpty ? "They" : name) \(name.isEmpty ? "get" : "gets") \(colorName(swapped ? mine : theirs))")
                                .font(AppFont.label).foregroundStyle(Palette.ink)
                            Text("You're \(colorName(swapped ? theirs : mine))").font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                        }
                        Spacer(minLength: 0)
                        AppButton(title: "Swap", kind: .text, id: "phone-partner-swap") { swapped.toggle() }
                    }
                    .padding(Spacing.s)
                    .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                    Text("Reviews they write here are marked \"written on \(session.profile?.name ?? "your")'s phone\" until they join.")
                        .font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                    if let message = store.message { Text(message).font(AppFont.caption).foregroundStyle(Palette.destructive) }
                }
                .padding(Spacing.m)
            }
        }
        .background(Palette.paper.ignoresSafeArea())
        .onAppear { store.clearMessage() }
    }

    private func colorName(_ color: PersonColor) -> String {
        (session.palette.first { $0.key == color.key }?.label ?? (color.key == "rose" ? "Clay rose" : "Harbor teal")).lowercased()
    }

    private func save() {
        Task {
            let done = if partner == nil {
                await store.addOnThisPhone(name: name, swapColors: swapped, session: session)
            } else {
                await store.editPhonePartner(name: name, swapColors: swapped, session: session)
            }
            if done { dismiss() }
        }
    }
}

/// "Find Morgan on Love Log": the request that claims the partner on this phone.
struct ClaimSearchView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    let store: UsStore
    let partner: Profile

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Find \(partner.name)", onCancel: { dismiss() }, id: "claim-sheet")
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Text("When \(partner.name) accepts, their reviews and your shared plans move to their account.")
                        .font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                    PartnerSearchField(isSending: store.isWorking) { hit in
                        Task { if await store.send(to: hit.id, claiming: partner.id, session: session) { dismiss() } }
                    }
                    if let message = store.message { Text(message).font(AppFont.caption).foregroundStyle(Palette.destructive) }
                }
                .padding(Spacing.m)
            }
        }
        .background(Palette.paper.ignoresSafeArea())
        .onAppear { store.clearMessage() }
    }
}

struct RelationshipDatesView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    let store: UsStore
    @State private var dating: Date?
    @State private var engaged: Date?
    @State private var married: Date?

    init(store: UsStore, couple: Couple) {
        self.store = store
        _dating = State(initialValue: couple.datingSince)
        _engaged = State(initialValue: couple.engagedOn)
        _married = State(initialValue: couple.marriedOn)
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Relationship dates", onCancel: { dismiss() }, actionTitle: "Save", actionEnabled: !store.isWorking,
                        onAction: { Task { if await store.saveDates(datingSince: dating, engagedOn: engaged, marriedOn: married, session: session) { dismiss() } } },
                        id: "dates")
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Text("Your relationship stage is figured out from these automatically, so they never disagree.")
                        .font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                    row("Together since", $dating, id: "dating")
                    row("Engaged on", $engaged, id: "engaged")
                    row("Married on", $married, id: "married")
                    if let message = store.message { Text(message).font(AppFont.caption).foregroundStyle(Palette.destructive) }
                }
                .padding(Spacing.m)
            }
        }
        .background(Palette.paper.ignoresSafeArea())
        .onAppear { store.clearMessage() }
    }

    @ViewBuilder private func row(_ title: String, _ date: Binding<Date?>, id: String) -> some View {
        FieldLabel(text: "\(title) · optional")
        if let value = date.wrappedValue {
            HStack {
                DatePicker(title, selection: Binding(get: { value }, set: { date.wrappedValue = $0 }), displayedComponents: .date)
                    .labelsHidden()
                    .environment(\.timeZone, DayDate.utc)
                    .accessibilityIdentifier("dates-\(id)")
                Spacer()
                AppButton(title: "Remove", kind: .text, id: "dates-\(id)-clear") { date.wrappedValue = nil }
            }
            .fieldStyle()
        } else {
            AppButton(title: "Add date", kind: .secondary, fullWidth: true, id: "dates-\(id)-add") { date.wrappedValue = DayDate.today() }
        }
    }
}

struct UnpairView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    let store: UsStore
    let partner: Profile

    private var onPhone: Bool { partner.isPhoneOnly }
    private var lived: Int { store.state.value?.datesLived ?? 0 }

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.s) {
                Text(onPhone ? "Remove \(partner.name)?" : "Unpair from \(partner.name)?").font(AppFont.section)
                    .foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
                Text("Nothing is deleted. Your \(lived == 1 ? "shared date moves" : "\(lived) shared dates move") to an archive, read-only.")
                    .font(AppFont.caption).foregroundStyle(Palette.inkSoft).multilineTextAlignment(.center)
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Text("Shared dates and their reviews stay viewable in Memories → Archive")
                    Divider()
                    Text("Your solo ideas and new plans are yours alone again")
                    Divider()
                    Text(onPhone ? "Adding someone on this phone again starts fresh" : "If you pair with \(partner.name) again, everything reopens")
                }
                .font(AppFont.caption).foregroundStyle(Palette.ink)
                .padding(Spacing.m).frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                if let message = store.message { Text(message).font(AppFont.caption).foregroundStyle(Palette.destructive) }
                AppButton(title: onPhone ? "Remove" : "Unpair", kind: .destructive, fullWidth: true, id: "unpair-confirm") {
                    Task { if await store.endCouple(session: session) { dismiss() } }
                }
                .disabled(store.isWorking)
                AppButton(title: "Keep things as they are", kind: .text, fullWidth: true, id: "unpair-cancel") { dismiss() }
            }
            .padding(Spacing.l)
        }
        .background(Palette.paper.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .onAppear { store.clearMessage() }
    }
}
