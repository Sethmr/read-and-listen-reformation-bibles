import Foundation
import Testing
@testable import GenevaCore

/// A fixed calendar, so "a later day" does not depend on where the tests run.
private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

/// A time on a day counted from the first (day 0), UTC.
private func time(day: Int, hour: Int = 9, minute: Int = 0) -> Date {
    let start = utc.date(from: DateComponents(year: 2026, month: 12, day: 1))!
    return start.addingTimeInterval(TimeInterval(day * 86_400 + hour * 3600 + minute * 60))
}

private let long = RatingGate.minimumReadingSeconds + 50

@Suite struct RatingGateTests {
    /// Day 0: first use, and three chapters read. The visit is then left.
    private func usedOnTheFirstDay() -> RatingGate {
        var gate = RatingGate()
        gate.cameToFront(at: time(day: 0))
        for chapter in 1...3 { gate.chapterRead(ch("GEN", chapter), openFor: long) }
        gate.wentAway(at: time(day: 0, hour: 10))
        return gate
    }

    private func mayAsk(_ gate: RatingGate, version: String = "1.0.2", at now: Date) -> Bool {
        gate.mayAsk(version: version, now: now, calendar: utc)
    }

    @Test func nothingIsCountedBeforeTheAppSaysAVisitBegan() {
        var gate = RatingGate()
        let counted = gate.chapterRead(ch("GEN", 1), openFor: long)
        #expect(!counted)
        gate.chapterHeard(ch("GEN", 2))
        #expect(gate.record == RatingRecord())
        #expect(!mayAsk(gate, at: time(day: 5)))
    }

    @Test func neverInTheFirstVisitHoweverMuchIsRead() {
        var gate = RatingGate()
        gate.cameToFront(at: time(day: 0))
        for chapter in 1...3 { gate.chapterRead(ch("GEN", chapter), openFor: long) }
        #expect(gate.record.finished.count == 3)
        #expect(!mayAsk(gate, at: time(day: 0, hour: 10)))
        // The same visit read on past midnight is still the first visit.
        #expect(!mayAsk(gate, at: time(day: 1, hour: 0, minute: 30)))
    }

    @Test func notInALaterVisitOnTheFirstDay() {
        var gate = usedOnTheFirstDay()
        gate.cameToFront(at: time(day: 0, hour: 20))
        #expect(gate.visitBegan == time(day: 0, hour: 20))
        #expect(!mayAsk(gate, at: time(day: 0, hour: 20, minute: 5)))
    }

    @Test func asksInAVisitThatBeganOnALaterDay() {
        var gate = usedOnTheFirstDay()
        gate.cameToFront(at: time(day: 1))
        #expect(mayAsk(gate, at: time(day: 1, minute: 5)))
    }

    @Test func aShortTimeAwayIsTheSameVisit() {
        var gate = RatingGate()
        gate.cameToFront(at: time(day: 0, hour: 23, minute: 40))
        for chapter in 1...3 { gate.chapterRead(ch("GEN", chapter), openFor: long) }
        // A look at a message just before midnight and back just after it.
        gate.wentAway(at: time(day: 0, hour: 23, minute: 55))
        gate.cameToFront(at: time(day: 1, hour: 0, minute: 5))
        #expect(gate.visitBegan == time(day: 0, hour: 23, minute: 40))
        #expect(!mayAsk(gate, at: time(day: 1, hour: 0, minute: 6)))
        // Coming to the front without having gone away (Control Centre) changes nothing.
        gate.cameToFront(at: time(day: 1, hour: 0, minute: 10))
        #expect(gate.visitBegan == time(day: 0, hour: 23, minute: 40))
        // Away for the gap or longer: a new visit, on the later day.
        gate.wentAway(at: time(day: 1, hour: 0, minute: 20))
        gate.cameToFront(at: time(day: 1, hour: 0, minute: 50))
        #expect(gate.visitBegan == time(day: 1, hour: 0, minute: 50))
        #expect(mayAsk(gate, at: time(day: 1, hour: 0, minute: 51)))
    }

    @Test func needsThreeDifferentChapters() {
        var gate = RatingGate()
        gate.cameToFront(at: time(day: 0))
        gate.wentAway(at: time(day: 0, hour: 10))
        gate.cameToFront(at: time(day: 2))
        gate.chapterRead(ch("PSA", 23), openFor: long)
        gate.chapterHeard(ch("PSA", 23))
        gate.chapterRead(ch("PSA", 23), openFor: long)
        #expect(gate.record.finished == [ch("PSA", 23)])
        gate.chapterHeard(ch("PSA", 24))
        #expect(!mayAsk(gate, at: time(day: 2, minute: 30)))
        gate.chapterRead(ch("JHN", 3), openFor: long)
        #expect(gate.record.finished == [ch("PSA", 23), ch("PSA", 24), ch("JHN", 3)])
        #expect(mayAsk(gate, at: time(day: 2, minute: 31)))
        // No more are kept than are needed.
        gate.chapterRead(ch("JHN", 4), openFor: long)
        #expect(gate.record.finished.count == RatingGate.chaptersNeeded)
    }

    @Test func leafingThroughIsNotReading() {
        var gate = RatingGate()
        gate.cameToFront(at: time(day: 0))
        let glanced = gate.chapterRead(ch("GEN", 1), openFor: 2)
        let almost = gate.chapterRead(ch("GEN", 2), openFor: RatingGate.minimumReadingSeconds - 0.1)
        #expect(!glanced && !almost)
        #expect(gate.record.finished.isEmpty)
        let read = gate.chapterRead(ch("GEN", 3), openFor: RatingGate.minimumReadingSeconds)
        #expect(read)
        #expect(gate.record.finished == [ch("GEN", 3)])
    }

    @Test func onceForAVersionAndNotSoonAfterForTheNext() {
        var gate = usedOnTheFirstDay()
        gate.cameToFront(at: time(day: 1))
        #expect(mayAsk(gate, at: time(day: 1)))
        gate.asked(version: "1.0.2", at: time(day: 1))
        #expect(gate.record.askedVersion == "1.0.2" && gate.record.askedOn == time(day: 1))
        #expect(gate.record.finished.isEmpty)

        // The same version never asks again, whatever is read and however long after.
        for chapter in 1...3 { gate.chapterRead(ch("EXO", chapter), openFor: long) }
        gate.wentAway(at: time(day: 1, hour: 10))
        gate.cameToFront(at: time(day: 300))
        #expect(!mayAsk(gate, at: time(day: 300)))

        // The next version: not within the days between asks, then yes.
        let soon = RatingGate.daysBetweenAsks
        #expect(!gate.mayAsk(version: "1.0.3", now: time(day: soon), calendar: utc))
        #expect(gate.mayAsk(version: "1.0.3", now: time(day: soon + 1), calendar: utc))
    }

    @Test func theNextVersionNeedsChaptersOfItsOwn() {
        var gate = usedOnTheFirstDay()
        gate.cameToFront(at: time(day: 1))
        gate.asked(version: "1.0.2", at: time(day: 1))
        gate.wentAway(at: time(day: 1, hour: 10))
        gate.cameToFront(at: time(day: 200))
        #expect(!mayAsk(gate, version: "1.0.3", at: time(day: 200)))
        for chapter in 1...3 { gate.chapterHeard(ch("ROM", chapter)) }
        #expect(mayAsk(gate, version: "1.0.3", at: time(day: 200)))
    }

    @Test func aClockSetBackDoesNotAsk() {
        var gate = usedOnTheFirstDay()
        gate.cameToFront(at: time(day: -3))
        #expect(!mayAsk(gate, at: time(day: -3)))
        // Asked "in the future", then the clock is put right: still inside the days between.
        var later = usedOnTheFirstDay()
        later.cameToFront(at: time(day: 400))
        later.asked(version: "1.0.2", at: time(day: 400))
        for chapter in 1...3 { later.chapterHeard(ch("ROM", chapter)) }
        later.wentAway(at: time(day: 400, hour: 10))
        later.cameToFront(at: time(day: 5))
        #expect(!mayAsk(later, version: "1.0.3", at: time(day: 5)))
    }

    @Test func theRecordIsKeptWithTheReadingPlaceAndOlderFilesStillLoad() throws {
        let dir = Fixture.tempDirectory()
        var gate = usedOnTheFirstDay()
        gate.cameToFront(at: time(day: 1))
        gate.asked(version: "1.0.2", at: time(day: 1))
        gate.chapterHeard(ch("ROM", 8))
        let state = ReadingState(position: ref("ROM", 9, 1), rating: gate.record)
        try state.save(to: dir)
        let loaded = ReadingState.load(from: dir)
        #expect(loaded == state)
        #expect(loaded.rating == RatingRecord(firstUse: time(day: 0), finished: [ch("ROM", 8)],
                                              askedVersion: "1.0.2", askedOn: time(day: 1)))

        // A file saved before there was a rating record.
        let older = Fixture.tempDirectory()
        try Data(#"{"schemaVersion":1,"position":{"book":"GEN","chapter":1,"verse":4},"backStack":[]}"#.utf8)
            .write(to: older.appendingPathComponent(ReadingState.fileName))
        let old = ReadingState.load(from: older)
        #expect(old.position == ref("GEN", 1, 4) && old.rating == nil)

        // A record with fields missing, of the wrong kind, or with too many chapters.
        let odd = #"{"firstUse":"yesterday","askedVersion":7,"finished":[{"book":"GEN","chapter":1},{"book":"GEN","chapter":2},{"book":"GEN","chapter":3},{"book":"GEN","chapter":4}]}"#
        let record = try JSONDecoder().decode(RatingRecord.self, from: Data(odd.utf8))
        #expect(record.firstUse == nil && record.askedVersion == nil && record.askedOn == nil)
        #expect(record.finished == [ch("GEN", 1), ch("GEN", 2), ch("GEN", 3)])
        #expect(try JSONDecoder().decode(RatingRecord.self, from: Data("{}".utf8)) == RatingRecord())
    }

    /// The rating record is the device's own business: it must never be part of what goes to
    /// the reader's iCloud.
    @Test func theLibraryThatGoesToICloudCarriesNoRatingRecord() throws {
        let json = try JSONEncoder().encode(SyncedLibrary())
        let keys = try #require(JSONSerialization.jsonObject(with: json) as? [String: Any]).keys
        #expect(Set(keys) == ["schemaVersion", "bookmarks", "highlights", "notes", "removals"])
        let local = try JSONEncoder().encode(SavedLibrary())
        let localKeys = try #require(JSONSerialization.jsonObject(with: local) as? [String: Any]).keys
        #expect(!localKeys.contains("rating"))
    }
}

/// The model feeding the gate: what counts as a chapter finished, and which moments are calm.
@MainActor @Suite struct RatingMomentTests {
    let clock = ManualClock()
    let player = FakePlayer()
    static let day: TimeInterval = 86_400

    func makeModel(_ dir: URL? = Fixture.tempDirectory(), version: String = "1.0.2") throws -> AppModel {
        let clock = clock
        let model = AppModel(store: Fixture.store, saveDirectory: dir, now: { clock.now }, appVersion: version)
        model.listening.attach(player)
        return model
    }

    /// Reads on from the chapter being shown into the next, a minute after opening it.
    func readToTheNextChapter(_ model: AppModel) {
        clock.advance(60)
        let next = model.store.nextChapter(after: model.position.chapterRef)!
        model.readerDidShow(model.store.firstVerse(of: next))
    }

    /// The first day's visit, with three chapters read; then two days pass and the app is opened.
    func returningReader(_ dir: URL? = Fixture.tempDirectory()) throws -> AppModel {
        let model = try makeModel(dir)
        model.appCameToFront()
        for _ in 1...3 { readToTheNextChapter(model) }
        #expect(model.chaptersFinishedForRating == [ch("GEN", 1), ch("GEN", 2), ch("GEN", 3)])
        #expect(model.ratingMoment == 0 && !model.canAskForRatingNow)
        model.appWentAway()
        clock.advance(2 * Self.day)
        model.appCameToFront()
        return model
    }

    @Test func aReturningReaderIsAskedAtTheEndOfAChapterAndOnlyOnce() throws {
        let dir = Fixture.tempDirectory()
        let model = try returningReader(dir)
        // Opening the app is not the moment: the reader has not done what they came for.
        #expect(model.canAskForRatingNow && model.ratingMoment == 0)
        // Pages inside a chapter are not the moment either.
        model.readerDidShow(ref("GEN", 4, 9))
        #expect(model.ratingMoment == 0)
        readToTheNextChapter(model)
        #expect(model.ratingMoment == 1)

        model.ratingWasAsked()
        #expect(!model.canAskForRatingNow && model.chaptersFinishedForRating.isEmpty)
        for _ in 1...4 { readToTheNextChapter(model) }
        #expect(model.ratingMoment == 1)

        // It is saved with the reading place, and a relaunch a year on still does not ask.
        model.saveNow()
        let saved = try #require(ReadingState.load(from: dir).rating)
        #expect(saved.askedVersion == "1.0.2" && saved.finished.count == 3)
        clock.advance(365 * Self.day)
        let relaunched = try makeModel(dir)
        relaunched.appCameToFront()
        readToTheNextChapter(relaunched)
        #expect(relaunched.ratingMoment == 0)
        // The next version does, at its own next chapter end.
        let updated = try makeModel(dir, version: "1.0.3")
        updated.appCameToFront()
        readToTheNextChapter(updated)
        #expect(updated.ratingMoment == 1)
    }

    @Test func theFirstVisitIsSavedSoALaterLaunchKnowsItIsLater() throws {
        let dir = Fixture.tempDirectory()
        let model = try makeModel(dir)
        #expect(ReadingState.load(from: dir).rating == nil)
        model.appCameToFront()
        #expect(ReadingState.load(from: dir).rating?.firstUse == clock.now)
        for _ in 1...3 { readToTheNextChapter(model) }
        model.appWentAway()
        model.saveNow()

        clock.advance(Self.day)
        let nextDay = try makeModel(dir)
        #expect(!nextDay.canAskForRatingNow) // not before the app says it is in front
        nextDay.appCameToFront()
        #expect(nextDay.canAskForRatingNow)
    }

    @Test func onlyAPageTurnedByHandIntoTheNextChapterCounts() throws {
        let model = try makeModel()
        model.appCameToFront()
        clock.advance(60)
        // A jump from the controls, and Back.
        model.go(to: ref("GEN", 2, 1))
        model.readerDidShow(ref("GEN", 2, 1))
        clock.advance(60)
        model.goBack()
        // A page turned back into the chapter before.
        model.go(to: ref("GEN", 5, 1))
        clock.advance(60)
        model.readerDidShow(ref("GEN", 4, 20))
        // A page turned by following the voice.
        clock.advance(60)
        model.readerDidShow(ref("GEN", 5, 1), hideControls: false)
        // Leafing through: three chapters in three seconds.
        for chapter in 6...8 {
            clock.advance(1)
            model.readerDidShow(ref("GEN", chapter, 1))
        }
        // A jump resets the time in the chapter, so the turn that follows at once is leafing too.
        clock.advance(60)
        model.go(to: ref("EXO", 1, 1))
        clock.advance(2)
        model.readerDidShow(ref("EXO", 2, 1))
        #expect(model.chaptersFinishedForRating.isEmpty)

        clock.advance(RatingGate.minimumReadingSeconds)
        model.readerDidShow(ref("EXO", 3, 1))
        #expect(model.chaptersFinishedForRating == [ch("EXO", 2)])
        // The last chapter of a book read on into the next book.
        model.go(to: ref("GEN", 50, 20))
        clock.advance(60)
        model.readerDidShow(ref("EXO", 1, 1))
        #expect(model.chaptersFinishedForRating == [ch("EXO", 2), ch("GEN", 50)])
    }

    @Test func nothingIsCountedInALaunchThatNeverSaysItIsInFront() throws {
        let dir = Fixture.tempDirectory()
        let model = try makeModel(dir)
        for _ in 1...5 { readToTheNextChapter(model) }
        model.listening.start(at: ref("GEN", 1, 5))
        player.time = 37700
        model.listening.tick()
        model.listening.stop()
        model.saveNow()
        #expect(model.chaptersFinishedForRating.isEmpty && model.ratingMoment == 0)
        #expect(ReadingState.load(from: dir).rating == nil)
    }

    @Test func chaptersHeardToTheEndCountButSkipsDoNot() throws {
        let model = try makeModel()
        model.appCameToFront()
        // The narration runs from Genesis 1 into Genesis 2.
        model.listening.start(at: ref("GEN", 1, 5))
        player.time = 37700
        model.listening.tick()
        #expect(model.listening.currentVerse == ref("GEN", 2, 1))
        #expect(model.chaptersFinishedForRating == [ch("GEN", 1)])
        // "Next chapter" and a verse skip across the end of a chapter are not hearing it out.
        model.listening.nextChapter()
        model.listening.tick()
        #expect(model.chaptersFinishedForRating == [ch("GEN", 1)])
        // The end of a book, by the player's own callback.
        model.listening.start(at: ref("GEN", 50, 26))
        player.finish(at: 6890)
        #expect(model.chaptersFinishedForRating == [ch("GEN", 1), ch("GEN", 50)])
        // The end of the voice.
        model.listening.start(at: ref("REV", 22, 21))
        player.time = 13900
        model.listening.tick()
        #expect(model.chaptersFinishedForRating == [ch("GEN", 1), ch("GEN", 50), ch("REV", 22)])
        #expect(model.ratingMoment == 0) // the first visit
    }

    @Test func neverOverTheNarrationAndAskedWhenTheListenerClosesThePlayer() throws {
        let model = try returningReader()
        // Reading by hand while the voice plays: the chapter counts, the moment is not offered.
        model.listening.start(at: ref("EXO", 1, 1))
        #expect(model.listening.isPlaying && !model.canAskForRatingNow)
        readToTheNextChapter(model)
        #expect(model.ratingMoment == 0)
        // Paused is not playing, but closing the player is the moment.
        model.listening.pause()
        #expect(model.canAskForRatingNow && model.ratingMoment == 0)
        model.listening.stop()
        #expect(model.ratingMoment == 1)
    }

    @Test func notWhileAVerseMenuOrItsNotesAreOpen() throws {
        let model = try returningReader()
        model.selection = ref("GEN", 4, 1)
        readToTheNextChapter(model)
        #expect(model.ratingMoment == 0 && !model.canAskForRatingNow)
        model.selection = nil
        model.notesRequest = ref("GEN", 5, 1)
        readToTheNextChapter(model)
        #expect(model.ratingMoment == 0)
        model.notesRequest = nil
        readToTheNextChapter(model)
        #expect(model.ratingMoment == 1)
    }

    @Test func aPreviewNeverAsks() throws {
        let model = try makeModel(nil)
        model.appCameToFront()
        for _ in 1...3 { readToTheNextChapter(model) }
        model.appWentAway()
        clock.advance(2 * Self.day)
        model.appCameToFront()
        readToTheNextChapter(model)
        // With nothing saved the answer could not be remembered, but the rule itself still holds.
        #expect(model.ratingMoment == 1)
        model.ratingWasAsked()
        readToTheNextChapter(model)
        #expect(model.ratingMoment == 1)
    }
}
