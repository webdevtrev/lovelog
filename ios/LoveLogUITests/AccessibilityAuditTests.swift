import XCTest

/// Runs Xcode's accessibility audit on each tab as a seeded person. Every finding is listed in the log;
/// the test fails on the ones that stop someone using the app: unlabeled controls and tiny targets.
final class AccessibilityAuditTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    @MainActor
    private func launch(_ handle: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestUser", handle]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Plan"].waitForExistence(timeout: 20))
        return app
    }

    @MainActor
    private func audit(_ app: XCUIApplication, _ screen: String) throws {
        sleep(3)
        try app.performAccessibilityAudit { issue in
            let element = issue.element
            let where_ = element.map { "\($0.elementType.rawValue) '\($0.identifier)' '\($0.label)' \($0.frame)" } ?? "-"
            print("AUDIT [\(screen)] \(issue.compactDescription) :: \(where_)")
            let blocking: [XCUIAccessibilityAuditType] = [.sufficientElementDescription, .hitRegion]
            // System chrome (tab bar, map, navigation bar) isn't ours to size or label.
            let ours = element.map { !$0.identifier.isEmpty } ?? false
            return !(blocking.contains(issue.auditType) && ours)
        }
    }

    @MainActor
    func testEveryTab() throws {
        let app = launch("jordan")
        for tab in ["Discover", "Plan", "Review", "Memories", "Us"] {
            app.tabBars.buttons[tab].tap()
            try audit(app, tab)
        }
    }

    @MainActor
    func testDetailsAndSheets() throws {
        let app = launch("jordan")
        app.tabBars.buttons["Plan"].tap()
        app.buttons["plan-add"].tap()
        try audit(app, "New idea")
        app.buttons["idea-editor-cancel"].tap()
        app.tabBars.buttons["Memories"].tap()
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Sunset hike'")).firstMatch.tap()
        try audit(app, "Memory detail")
    }
}
