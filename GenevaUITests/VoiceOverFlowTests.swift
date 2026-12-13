import XCTest

/// The paths a blind listener takes, checked through the accessibility tree the way VoiceOver
/// reads it: names, values, traits and order. English app. (VoiceOver itself does not run in
/// the simulator; docs/ACCESSIBILITY.md lists what was walked by hand.)
@MainActor
final class VoiceOverFlowTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-genevaFirstRunDone", "1", "-genevaAssistive", "1"] + arguments
        app.launch()
        return app
    }

    /// From launch, "continue listening" is the third element in VoiceOver's order at most
    /// (book title, then Listen), and says where it will start.
    func testContinueListeningIsNearTheStart() {
        let app = launch(["-genevaJump", "ps 23"])
        // "Continue listening" once an earlier test has listened here, else "Listen".
        let listen = app.buttons.matching(NSPredicate(format: "label IN %@", ["Listen", "Continue listening"])).firstMatch
        XCTAssertTrue(listen.waitForExistence(timeout: 10))
        XCTAssertTrue((listen.value as? String)?.hasPrefix("Psalm 23, verse ") == true, "\(listen.value ?? "")")
        // Reading order follows the top bar from the leading edge: only the title (and Back,
        // after a jump) come before it.
        let title = app.buttons["Psalm 23"]
        XCTAssertTrue(title.exists)
        XCTAssertLessThan(title.frame.minX, listen.frame.minX)
        XCTAssertEqual(title.frame.minY, listen.frame.minY, accuracy: 12)
    }

    /// The player is one element whose value is the place and the state ("Psalm 23, verse 2,
    /// paused"). That it is adjustable (swipe up or down by verse) is checked in Accessibility
    /// Inspector: XCUITest on iOS cannot send VoiceOver's adjust.
    func testPlayerSaysPlaceAndState() throws {
        let app = launch(["-genevaListen", "ps 23:1", "-genevaListenPaused", "1"])
        let player = app.descendants(matching: .any)["Player"]
        XCTAssertTrue(player.waitForExistence(timeout: 10))
        // Paused about three seconds after it starts.
        let paused = NSPredicate(format: "value ENDSWITH 'paused'")
        expectation(for: paused, evaluatedWith: player)
        waitForExpectations(timeout: 10)
        let value = try XCTUnwrap(player.value as? String)
        XCTAssertTrue(value.hasPrefix("Psalm 23, verse "), value)
    }

    /// "Listen to John 3" by search: a typed reference, then the Go to row.
    func testSearchByReference() {
        let app = launch(["-genevaJump", "gen 1", "-genevaSheet", "search"])
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.typeText("jn 3")
        let go = app.buttons["Go to John 3"]
        XCTAssertTrue(go.waitForExistence(timeout: 5))
        go.tap()
        XCTAssertTrue(app.buttons["John 3"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label IN %@", ["Listen", "Continue listening"])).firstMatch.exists)
    }

    /// "Listen to John 3" by Book then Chapter, with no hidden gestures: every step is a
    /// named button.
    func testBookThenChapter() {
        let app = launch(["-genevaJump", "gen 1"])
        let title = app.buttons["Genesis 1"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        title.tap()
        let john = app.buttons["John"]
        XCTAssertTrue(john.waitForExistence(timeout: 5))
        // The testaments are headings (the audit's trait check covers the trait itself).
        XCTAssertTrue(app.staticTexts["New Testament"].exists)
        john.tap()
        let three = app.buttons["John 3"]
        XCTAssertTrue(three.waitForExistence(timeout: 5))
        three.tap()
        XCTAssertTrue(app.buttons["John 3"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label IN %@", ["Listen", "Continue listening"])).firstMatch.exists)
    }

    /// Each verse is one element that reads its number then its text.
    func testVerseReadsNumberThenText() {
        let app = launch(["-genevaJump", "ps 23"])
        let verse = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Verse 1. '")).firstMatch
        XCTAssertTrue(verse.waitForExistence(timeout: 10))
        XCTAssertTrue(verse.label.contains("Lord"), verse.label)
    }
}
