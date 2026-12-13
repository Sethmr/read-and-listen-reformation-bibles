import XCTest

/// Each screen of the read-along app through Xcode's accessibility audit
/// (`performAccessibilityAudit`) on the Apple TV simulator, in the dark and the light theme, with
/// a screenshot of each. The iPhone and iPad screens have theirs in GenevaUITests.
@MainActor
final class ReadAlongAuditTests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = true
    }

    func testHome() throws { try audit(["-readAlongScreen", "home"]) }

    func testBooks() throws { try audit(["-readAlongScreen", "books"]) }

    func testChapters() throws { try audit(["-readAlongPlace", "ps 23", "-readAlongScreen", "chapters"]) }

    /// The reader paused with its bar up.
    func testReader() throws {
        try audit(["-readAlongOpen", "ps 23"]) { app in
            XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 10))
            XCUIRemote.shared.press(.playPause)
            XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 3))
        }
    }

    /// The reader paused with its bar put away: the words and the catcher that holds the focus.
    func testReaderWithoutTheBar() throws {
        try audit(["-readAlongOpen", "ps 23"]) { app in
            XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 10))
            XCUIRemote.shared.press(.playPause)
            XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 3))
            XCUIRemote.shared.press(.menu)
            XCTAssertTrue(app.buttons["readalong.catcher"].waitForExistence(timeout: 3))
        }
    }

    // MARK: Running one screen

    private func audit(_ arguments: [String], open: (XCUIApplication) -> Void = { _ in }) throws {
        for theme in ["night", "paper"] {
            try XCTContext.runActivity(named: theme) { _ in
                let app = XCUIApplication()
                app.launchArguments = arguments + ["-readAlongTheme", theme, "-readAlongTextSize", "large",
                                                   "-readAlongPace", "1"]
                app.launch()
                Thread.sleep(forTimeInterval: 3)
                open(app)
                Thread.sleep(forTimeInterval: 1)
                let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                shot.name = "\(name) \(theme)"
                shot.lifetime = .keepAlways
                add(shot)
                try app.performAccessibilityAudit(for: .all) { issue in
                    let element = issue.element.map { "\($0.elementType.rawValue) '\($0.label)' \($0.frame)" } ?? "no element"
                    if let reason = Self.exception(issue) {
                        print("AUDIT-EXCEPTION tv \(self.name) [\(theme)] \(issue.auditType): \(issue.compactDescription) — \(element) — \(reason)")
                        return true
                    }
                    print("AUDIT tv \(self.name) [\(theme)] \(issue.auditType): \(issue.compactDescription) — \(element)")
                    return false
                }
                app.terminate()
            }
        }
    }

    /// Issues that are not the app's to fix, each with its reason (docs/ACCESSIBILITY.md,
    /// "Audit exceptions"). nil: a real issue.
    static func exception(_ issue: XCUIAccessibilityAuditIssue) -> String? {
        guard let element = issue.element else { return nil }
        // tvOS has no Dynamic Type setting: text there is sized for the room, and the reader
        // has its own text size (Medium to Largest, 48 to 96 points).
        if issue.auditType == .dynamicType {
            return "tvOS has no Dynamic Type setting"
        }
        // A control that cannot be used yet (Previous verse before the voice starts).
        if issue.auditType == .contrast, !element.isEnabled {
            return "disabled control"
        }
        return nil
    }
}
