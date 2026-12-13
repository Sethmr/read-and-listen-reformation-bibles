import XCTest

/// Drives the read-along app on the Apple TV simulator with the Siri Remote, as a person would.
/// One test per row of the remote map (docs/APPLE_PLATFORMS.md, "The Siri Remote"), then a walk
/// through the screens with screenshots. Screenshots go to `$SHOTS` when set
/// (`TEST_RUNNER_SHOTS=<dir> xcodebuild test ...`), else to the test report.
@MainActor
final class ReadAlongRemoteTests: XCTestCase {
    private let remote = XCUIRemote.shared

    override func setUp() async throws {
        continueAfterFailure = false
    }

    // MARK: Helpers

    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments + ["-readAlongTheme", "night", "-readAlongTextSize", "large", "-readAlongPace", "1"]
        app.launch()
        return app
    }

    /// Psalm 23 open and reading, the bar up with Pause focused.
    private func openPsalm23() -> XCUIApplication {
        let app = launch(["-readAlongOpen", "ps 23"])
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 10))
        return app
    }

    private func shot(_ name: String) {
        let image = XCUIScreen.main.screenshot()
        if let dir = ProcessInfo.processInfo.environment["SHOTS"] {
            try? image.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
        let attachment = XCTAttachment(screenshot: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func focused(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).element(matching: NSPredicate(format: "hasFocus == true"))
    }

    private func catcher(_ app: XCUIApplication) -> XCUIElement { app.buttons["readalong.catcher"] }

    /// Pauses, then puts the bar away with Back: the reader with nothing on it but the words.
    private func pauseAndHideTheBar(_ app: XCUIApplication) {
        remote.press(.playPause)
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 3))
        remote.press(.menu)
        XCTAssertTrue(catcher(app).waitForExistence(timeout: 3))
    }

    /// The voice's place as the catcher tells VoiceOver: "Psalm 23:2" → (23, 2).
    private func place(_ app: XCUIApplication) -> (chapter: Int, verse: Int)? {
        guard let value = catcher(app).value as? String, let colon = value.lastIndex(of: ":"),
              let verse = Int(value[value.index(after: colon)...]),
              let chapter = Int(value[..<colon].split(separator: " ").last ?? "") else { return nil }
        return (chapter, verse)
    }

    private func waitForPlace(_ app: XCUIApplication, _ expected: (Int, Int), _ message: String) {
        let deadline = Date().addingTimeInterval(4)
        while Date() < deadline {
            if let now = place(app), now == expected { return }
            usleep(200_000)
        }
        XCTFail("\(message): expected \(expected), got \(String(describing: place(app)))")
    }

    private func focus(_ identifier: String, in app: XCUIApplication, moving direction: XCUIRemote.Button = .right) {
        for _ in 0..<12 where focused(app).identifier != identifier {
            remote.press(direction)
        }
        XCTAssertEqual(focused(app).identifier, identifier)
    }

    // MARK: The remote map, a test a row

    /// Play/Pause in the reader pauses and plays again.
    func testPlayPauseTogglesInTheReader() {
        let app = openPsalm23()
        remote.press(.playPause)
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 3))
        remote.press(.playPause)
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 3))
    }

    /// Play/Pause on Home carries on at the place, reading.
    func testPlayPauseOnHomeCarriesOnAtThePlace() {
        let app = openPsalm23()
        remote.press(.menu)                       // the bar away
        remote.press(.menu)                       // home
        XCTAssertTrue(app.buttons["home.continue"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["home.continue"].hasFocus, "Continue should have the focus on Home")
        remote.press(.playPause)
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Psalm 23'")).firstMatch.exists)
    }

    /// Play/Pause in the chapter grid opens the focused chapter, reading. (Psalm 22 to 23: this
    /// debug build carries the narration of a few chapters only, Psalm 23 among them.)
    func testPlayPauseOnAPickerOpensTheFocusedChapter() {
        let app = launch(["-readAlongPlace", "ps 22", "-readAlongScreen", "chapters"])
        XCTAssertTrue(app.buttons["chapter.22"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["chapter.22"].hasFocus, "the place's chapter should have the focus")
        remote.press(.right)
        XCTAssertEqual(focused(app).identifier, "chapter.23")
        remote.press(.playPause)
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Psalm 23'")).firstMatch.exists)
    }

    /// With the bar away, a click brings it back with Play focused.
    func testAClickBringsTheBarBack() {
        let app = openPsalm23()
        pauseAndHideTheBar(app)
        XCTAssertTrue(catcher(app).hasFocus)
        shot("tv-20-bar-away")
        remote.press(.select)
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Play"].hasFocus)
    }

    /// With the bar away, left and right go back and on a verse.
    func testLeftAndRightMoveAVerse() {
        let app = openPsalm23()
        pauseAndHideTheBar(app)
        guard let start = place(app) else { return XCTFail("no place on the catcher") }
        remote.press(.right)
        waitForPlace(app, (start.chapter, start.verse + 1), "right should go on a verse")
        remote.press(.left)
        waitForPlace(app, (start.chapter, start.verse), "left should go back a verse")
        XCTAssertTrue(catcher(app).exists, "a verse move must leave the bar away")
    }

    /// With the bar away, holding left or right goes back or on a chapter.
    func testHoldingLeftOrRightMovesAChapter() {
        let app = openPsalm23()
        pauseAndHideTheBar(app)
        remote.press(.right, forDuration: 1.2)
        waitForPlace(app, (24, 1), "holding right should go on a chapter")
        shot("tv-21-held-right-psalm-24")
        remote.press(.left, forDuration: 1.2)
        waitForPlace(app, (23, 1), "holding left should go back a chapter")
    }

    /// With the bar away, up and down bring it back.
    func testUpOrDownBringsTheBarBack() {
        let app = openPsalm23()
        pauseAndHideTheBar(app)
        remote.press(.up)
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 3))
        remote.press(.menu)
        XCTAssertTrue(catcher(app).waitForExistence(timeout: 3))
        remote.press(.down)
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 3))
    }

    /// Back with the bar up puts the bar away and stays in the reader.
    func testBackPutsTheBarAwayFirst() {
        let app = openPsalm23()
        remote.press(.menu)
        XCTAssertTrue(catcher(app).waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Pause"].exists)
        XCTAssertFalse(app.buttons["home.continue"].exists, "Back with the bar up must not leave the reader")
    }

    /// Back with the bar away goes back one screen: to the chapters it came from, not Home.
    func testBackFromTheReaderGoesBackOneScreen() {
        let app = launch(["-readAlongPlace", "ps 22", "-readAlongScreen", "chapters"])
        XCTAssertTrue(app.buttons["chapter.22"].waitForExistence(timeout: 10))
        remote.press(.right)
        remote.press(.select)                     // Psalm 23
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 8))
        remote.press(.menu)                       // the bar away
        remote.press(.menu)                       // back one screen
        XCTAssertTrue(app.buttons["chapter.23"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["chapter.23"].hasFocus, "the chapter grid should keep its focus")
        remote.press(.menu)                       // and one more: the books
        XCTAssertTrue(app.buttons["book.PSA"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["home.continue"].exists, "Back goes one screen at a time")
    }

    /// Back on Home leaves the app for the Apple TV Home Screen.
    func testBackOnHomeLeavesTheApp() {
        let app = launch(["-readAlongPlace", "gen 1", "-readAlongScreen", "home"])
        XCTAssertTrue(app.buttons["home.continue"].waitForExistence(timeout: 10))
        remote.press(.menu)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5) || app.wait(for: .runningBackgroundSuspended, timeout: 2),
                      "Back on Home should leave the app")
    }

    /// The bar's Chapters opens the grid over the reader at the chapter being read; Back returns
    /// to the reader, and a chapter chosen there is read in it.
    func testChaptersFromTheReaderComeBackToIt() {
        let app = openPsalm23()
        focus("bar.chapters", in: app)
        remote.press(.select)
        XCTAssertTrue(app.buttons["chapter.23"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["chapter.23"].hasFocus, "the chapter being read should have the focus")
        shot("tv-22-chapters-over-the-reader")
        remote.press(.menu)
        XCTAssertTrue(app.buttons["bar.chapters"].waitForExistence(timeout: 5), "Back should return to the reader")
        remote.press(.select)
        XCTAssertTrue(app.buttons["chapter.23"].waitForExistence(timeout: 5))
        remote.press(.right)
        remote.press(.select)                     // Psalm 24
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'PSALM 24' OR label BEGINSWITH 'Psalm 24'")).firstMatch
            .waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["chapter.24"].exists)
    }

    /// The sleep timer steps through its choices on the bar.
    func testTheSleepTimerSteps() {
        let app = openPsalm23()
        focus("bar.sleep", in: app)
        XCTAssertEqual(focused(app).value as? String, "Off")
        remote.press(.select)
        XCTAssertEqual(focused(app).value as? String, "End of chapter")
        remote.press(.select)
        XCTAssertEqual(focused(app).value as? String, "15 minutes")
        shot("tv-23-sleep-timer")
        remote.press(.select); remote.press(.select); remote.press(.select)
        XCTAssertEqual(focused(app).value as? String, "Off")
    }

    // MARK: A walk with screenshots

    func testTheRemoteDrivesTheReadAlong() {
        let app = openPsalm23()
        XCTAssertTrue(app.buttons["Pause"].hasFocus)
        shot("tv-01-reader-bar")
        remote.press(.right)
        XCTAssertEqual(focused(app).label, "Next verse")
        remote.press(.select)
        sleep(1)
        shot("tv-02-next-verse")
        remote.press(.left)
        remote.press(.select)
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 3))
        focus("bar.textSize", in: app)
        remote.press(.select)
        sleep(1)
        shot("tv-03-larger-paused")
        remote.press(.right)
        XCTAssertEqual(focused(app).label, "Pace")
        remote.press(.select)
        shot("tv-04-pace-faster")
        remote.press(.select); remote.press(.select)
        remote.press(.playPause)
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 3))
        sleep(8)
        XCTAssertFalse(app.buttons["Pause"].exists, "the bar should have stepped aside while the voice reads")
        shot("tv-05-bar-away")
        XCTAssertTrue(catcher(app).hasFocus, "the bar's stand-in should hold the focus")
    }

    func testChoosingABookAndAChapter() {
        let app = launch(["-readAlongPlace", "gen 1", "-readAlongScreen", "home"])
        let choose = app.buttons["home.choose"]
        XCTAssertTrue(choose.waitForExistence(timeout: 10))
        shot("tv-10-home")
        focus("home.choose", in: app)
        remote.press(.select)
        XCTAssertTrue(app.buttons["books.continue"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["books.continue"].hasFocus, "Continue should come first in the books")
        shot("tv-11-books")
        remote.press(.down)
        XCTAssertEqual(focused(app).identifier, "book.GEN")
        remote.press(.down)
        XCTAssertEqual(focused(app).identifier, "book.JOS")
        remote.press(.select)
        XCTAssertTrue(app.buttons["chapter.1"].waitForExistence(timeout: 5))
        shot("tv-12-chapters")
    }

    /// The Top Shelf: with the app in the top row of the Home Screen, its place shows above.
    func testTheTopShelfShowsThePlace() {
        let app = openPsalm23()
        sleep(2)
        remote.press(.playPause)
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 3))
        remote.press(.home)
        // The Home Screen: move along the top row to this app's icon, and its Top Shelf opens above.
        // The simulator's top row here: Settings, then the apps in the order they were installed
        // (this one fourth, after a test runner). To the start of the row, then across to it.
        sleep(2)
        for _ in 0..<6 { remote.press(.left) }
        for _ in 0..<3 { remote.press(.right) }
        sleep(5)
        shot("tv-30-top-shelf")
        remote.press(.up)
        sleep(2)
        shot("tv-31-top-shelf-continue")
        // Selecting the card opens the reader at the place.
        remote.press(.select)
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        XCTAssertTrue(app.buttons["bar.chapters"].waitForExistence(timeout: 10), "the Top Shelf card should open the reader")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Psalm 23'")).firstMatch.exists)
    }
}
