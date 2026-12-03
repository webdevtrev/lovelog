import SnapshotTesting
import SwiftUI
import Testing
@testable import LoveLog

/// Reference images live in `__Snapshots__/`. They were recorded on the iPhone 17 Pro simulator (iOS 26);
/// delete a file and re-run to re-record it after an intentional design change.
@MainActor
struct ComponentSnapshotTests {
    private func frame<V: View>(_ view: V, color: PersonColor = .rose, xl: Bool = false) -> some View {
        view
            .padding(Spacing.m)
            .frame(width: 390, alignment: .leading)
            .background(Palette.paper)
            .personColor(color)
            .environment(\.dynamicTypeSize, xl ? .xxxLarge : .large)
    }

    private func check<V: View>(_ view: V, named name: String, color: PersonColor = .rose, xl: Bool = false,
                                fileID: StaticString = #filePath, function: StaticString = #function, line: UInt = #line) {
        assertSnapshot(
            of: frame(view, color: color, xl: xl),
            as: .image(perceptualPrecision: 0.97, layout: .sizeThatFits, traits: .init(userInterfaceStyle: .light)),
            named: name + (xl ? "-xl" : ""),
            file: fileID, testName: String("\(function)".prefix { $0 != "(" }), line: line
        )
    }

    // MARK: buttons

    private var buttons: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack {
                AppButton(title: "Save idea", id: "b1") {}
                AppButton(title: "Not now", kind: .secondary, id: "b2") {}
            }
            AppButton(title: "Share to community", kind: .text, id: "b3") {}
            HStack {
                AppButton(title: "Delete account", kind: .destructive, id: "b4") {}
                AppButton(title: "Disabled", id: "b5") {}.disabled(true)
            }
            AppButton(title: "Full width", fullWidth: true, id: "b6") {}
        }
    }

    @Test func buttonsInRose() { check(buttons, named: "rose") }
    @Test func buttonsInTeal() { check(buttons, named: "teal", color: .teal) }
    @Test func buttonsAtLargeText() { check(buttons, named: "rose", xl: true) }

    // MARK: badges, stars, seam ring

    @Test func badges() {
        check(HStack { Badge(text: "planned"); Badge(text: "needs review", style: .needsReview); Badge(text: "archived", style: .neutral) }, named: "all")
    }

    @Test func starsDisplayAndInput() {
        check(VStack(alignment: .leading, spacing: Spacing.s) {
            StarRating(rating: nil, id: "s0")
            StarRating(rating: 3, id: "s3")
            StarRating(rating: 5, id: "s5")
            StarRating(rating: 4, onSelect: { _ in }, id: "s-in")
        }, named: "all")
    }

    @Test func seamRings() {
        check(HStack(spacing: Spacing.l) {
            SeamRing(style: .paired(.rose, .teal), initials: "JS", accessibilityText: "Jordan and Sam", id: "r1")
            SeamRing(style: .paired(.teal, .rose), initials: "SJ", accessibilityText: "Sam and Jordan", id: "r2")
            SeamRing(style: .solo(.rose), initials: "R", accessibilityText: "Riley", id: "r3")
            SeamRing(style: .solo(.teal), initials: "M", size: 48, accessibilityText: "Morgan", id: "r4")
        }, named: "all")
    }

    // MARK: cards and rating rows

    private var cards: some View {
        VStack(spacing: Spacing.s) {
            IdeaCard(title: "Rooftop dinner, downtown", meta: "Sat, Aug 2 · added by Jordan", badge: Badge(text: "planned"), creatorColor: .rose, id: "c1")
            IdeaCard(title: "Hike to the overlook", meta: "Completed jul 12 · your review pending",
                     badge: Badge(text: "needs review", style: .needsReview), creatorColor: .teal, rating: .owed, id: "c2")
            IdeaCard(title: "Pottery class with an unreasonably long title that has to wrap", meta: "Completed jun 3 · you rated it",
                     badge: Badge(text: "lived", style: .neutral), creatorColor: .teal, rating: .rated(4), id: "c3")
        }
    }

    @Test func ideaCards() { check(cards, named: "all") }
    @Test func ideaCardsAtLargeText() { check(cards, named: "all", xl: true) }

    private var ratings: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            PartnerRatings(entries: [.init(name: "Jordan", color: .rose, state: .rated(5)), .init(name: "Sam", color: .teal, state: .rated(4))], id: "p1")
            PartnerRatings(entries: [.init(name: "Jordan", color: .rose, state: .rated(5)), .init(name: "Sam", color: .teal, state: .hiddenUntilYouReview)], id: "p2")
            PartnerRatings(entries: [.init(name: "Jordan", color: .rose, state: .rated(5)), .init(name: "Morgan", color: .teal, state: .notYet)], id: "p3")
        }
    }

    @Test func partnerRatings() { check(ratings, named: "all") }
    @Test func partnerRatingsAtLargeText() { check(ratings, named: "all", xl: true) }

    private var planCards: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            IdeaCard(title: "Dinner at the pasta place", meta: "Added by Jordan", badge: Badge(text: "Thu, Dec 10", style: .date),
                     secondBadge: Badge(text: "dinner", style: .category("dinner")), creatorColor: .rose, id: "p1")
            IdeaCard(title: "Bookstore crawl", meta: "", badge: Badge(text: "No date set", style: .date),
                     secondBadge: Badge(text: "culture", style: .category("culture")), creatorColor: .rose, id: "p2")
            IdeaCard(title: "Pottery class", meta: "Added by Sam", badge: Badge(text: "completed Nov 23", style: .lived),
                     secondBadge: Badge(text: "playful", style: .category("playful")), creatorColor: .teal, id: "p3")
            Badge(text: "outdoors", style: .category("outdoors"))
        }
    }

    @Test func planIdeaCards() { check(planCards, named: "all") }
    @Test func planIdeaCardsAtLargeText() { check(planCards, named: "all", xl: true) }

    // MARK: states and sheet header

    private var states: some View {
        VStack(spacing: Spacing.m) {
            EmptyState(title: "Nothing planned yet", message: "Save the first idea you'd like to try together, or on your own.",
                       actionTitle: "Add an idea", action: {}, id: "e1")
            ErrorState(error: .network, retry: {}, id: "e2")
            ErrorState(error: .unknown(message: "x"), retry: {}, id: "e3")
            SheetHeader(title: "New idea", onCancel: {}, actionTitle: "Save", onAction: {}, id: "e4")
        }
    }

    @Test func emptyErrorAndSheetHeader() { check(states, named: "all") }
    @Test func emptyErrorAndSheetHeaderAtLargeText() { check(states, named: "all", xl: true) }
}
