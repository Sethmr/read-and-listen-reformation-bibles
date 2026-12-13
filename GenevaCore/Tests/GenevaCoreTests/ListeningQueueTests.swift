import Foundation
import Testing
@testable import GenevaCore

/// "Listen to these readings": a plan's day played as one queue (docs/READING_PLANS.md,
/// "Listening to a day"). The fixture voice has Genesis 1 (verses 1-5, 37.7 s), Genesis 2
/// (verses 1, 2 and 4), Genesis 50:26, Exodus 1 (verses 1-2, 9.5 s) and Revelation 22:20-21,
/// one track per chapter.
@MainActor @Suite struct ListeningQueueTests {
    let clock = ManualClock()
    let player = FakePlayer()

    /// Day 1: Genesis 1; Exodus 1; Genesis 2 (out of Bible order, so each part is a jump).
    /// Day 2: Genesis 1:1-3; Exodus 1. Day 3: Exodus 1 and Genesis 1 as one reading.
    static let catalog = ReadingPlanCatalog(edition: "test", plans: [
        ReadingPlan(id: "test", revision: "r1", days: [
            PlanDay(readings: [PlanReading(parts: [PlanPart(key: "GEN 1")!]),
                               PlanReading(parts: [PlanPart(key: "EXO 1")!]),
                               PlanReading(parts: [PlanPart(key: "GEN 2")!])]),
            PlanDay(readings: [PlanReading(parts: [PlanPart(key: "GEN 1:1-3")!]),
                               PlanReading(parts: [PlanPart(key: "EXO 1")!])]),
            PlanDay(readings: [PlanReading(parts: [PlanPart(key: "EXO 1")!, PlanPart(key: "GEN 1")!])]),
        ]),
        ReadingPlan(id: "year", revision: "r1", days: [
            PlanDay(readings: [PlanReading(parts: [PlanPart(key: "EXO 1")!])]),
        ]),
    ])

    func makeModel(_ dir: URL? = Fixture.tempDirectory()) -> AppModel {
        let clock = clock
        let model = AppModel(store: Fixture.store, saveDirectory: dir, now: { clock.now }, plans: Self.catalog)
        model.listening.attach(player)
        return model
    }

    func plan(_ model: AppModel, _ id: String = "test") throws -> ReadingPlan { try #require(model.readingPlan(id)) }
    func status(_ model: AppModel, _ id: String = "test") throws -> PlanStatus {
        try #require(model.planStatus(try plan(model, id)))
    }

    /// Starts following the test plan and listening to `day`.
    func listen(_ model: AppModel, day: Int = 1) throws {
        let plan = try plan(model)
        if model.planStatus(plan) == nil { model.startPlan(plan) }
        #expect(model.canListen(to: plan, day: day))
        #expect(model.listen(to: plan, day: day, title: "Test, day \(day)"))
    }

    // MARK: The queue itself

    @Test func aDayBecomesOneEntryPerPart() throws {
        let model = makeModel()
        let queue = try #require(model.listeningQueue(for: try plan(model), day: 2, title: "Day 2"))
        #expect(queue.entries.map(\.part) == ["GEN 1:1-3", "EXO 1"])
        #expect(queue.entries.map(\.title) == ["Genesis 1:1–3", "Exodus 1"])
        #expect(queue.entries[0].first == ref("GEN", 1, 1) && queue.entries[0].last == ref("GEN", 1, 3))
        #expect(!queue.entries[0].wholeChapter && queue.entries[1].wholeChapter)
        #expect(queue.entries[1].last == Fixture.store.lastVerse(of: ch("EXO", 1)))
        #expect(queue.entryIndex(of: ref("GEN", 1, 4)) == nil)
        let three = try #require(model.listeningQueue(for: try plan(model), day: 3, title: ""))
        #expect(three.entries.map { [$0.reading, $0.partIndex] } == [[0, 0], [0, 1]])
        #expect(model.listeningQueue(for: try plan(model), day: 9, title: "") == nil)
    }

    @Test func aQueueSurvivesBeingSavedAndAnUnreadableOneCostsOnlyItself() throws {
        let model = makeModel()
        let queue = try #require(model.listeningQueue(for: try plan(model), day: 1, title: "Day 1")).at(2)
        let point = ListeningPosition(verse: ref("GEN", 2, 1), ms: 1000, rate: 1.25, queue: queue)
        let data = try JSONEncoder().encode(point)
        #expect(try JSONDecoder().decode(ListeningPosition.self, from: data) == point)
        // A file of 1.1, before queues, reads as it did.
        let old = Data(#"{"verse":{"book":"GEN","chapter":1,"verse":2},"ms":5600}"#.utf8)
        #expect(try JSONDecoder().decode(ListeningPosition.self, from: old).queue == nil)
        let damaged = Data(#"{"verse":{"book":"GEN","chapter":1,"verse":2},"ms":5600,"queue":{"plan":"x","entries":[]}}"#.utf8)
        let read = try JSONDecoder().decode(ListeningPosition.self, from: damaged)
        #expect(read.queue == nil && read.verse == ref("GEN", 1, 2))
    }

    // MARK: Playing a day

    @Test func theDayPlaysPartAfterPartAndTicksEachAsItIsHeard() throws {
        let model = makeModel()
        try listen(model)
        let listening = model.listening
        #expect(listening.currentVerse == ref("GEN", 1, 1) && listening.isPlaying)
        #expect(listening.nowPlaying?.title == "Genesis 1" && listening.nowPlaying?.queueTitle == "Test, day 1")
        #expect(listening.nowPlaying?.queueIndex == 0 && listening.nowPlaying?.queueCount == 3)

        // Genesis 1 plays to its end: ticked, and the narration goes to Exodus 1, not Genesis 2.
        player.finish(at: 37700)
        #expect(try status(model).isDone(day: 1, reading: 0))
        #expect(listening.currentVerse == ref("EXO", 1, 1) && listening.isPlaying && player.playing)
        #expect(player.loaded == "EXO-001" && player.time == 0) // from its heading
        #expect(listening.nowPlaying?.title == "Exodus 1" && listening.nowPlaying?.queueIndex == 1)

        player.finish(at: 9500)
        #expect(try status(model).isDone(day: 1, reading: 1))
        #expect(listening.currentVerse == ref("GEN", 2, 1) && listening.isPlaying)

        // The last part: the day is done and the narration stops at what follows, paused, with
        // the session still open and ordinary listening from there.
        player.finish(at: 18500)
        #expect(try status(model).isDone(day: 1))
        #expect(listening.isActive && !listening.isPlaying && listening.queue == nil)
        #expect(listening.currentVerse == ref("GEN", 50, 26))
        // Each part ticked once, in this plan only where it belongs.
        #expect(try status(model).enrollment.marks.map(\.part) == ["EXO 1", "GEN 1", "GEN 2"])
    }

    @Test func aPortionEndsWhereTheNextVerseBegins() throws {
        let model = makeModel()
        try listen(model, day: 2)
        let listening = model.listening
        #expect(listening.nowPlaying?.title == "Genesis 1:1–3")
        player.time = 20000 // verse 3's last words
        listening.tick()
        #expect(listening.currentVerse == ref("GEN", 1, 3))
        #expect(try !status(model).isDone(day: 2, reading: 0))
        player.time = 20400 // verse 4's lead-in: verse 4 is not today's
        listening.tick()
        #expect(try status(model).isDone(day: 2, reading: 0))
        #expect(listening.currentVerse == ref("EXO", 1, 1) && player.loaded == "EXO-001")
    }

    @Test func aPartOfOneReadingRunsOnIntoTheNext() throws {
        let model = makeModel()
        try listen(model, day: 3)
        player.finish(at: 9500)
        #expect(try status(model).isDone(day: 3, reading: 0, part: 0))
        #expect(try !status(model).isDone(day: 3, reading: 0, part: 1))
        #expect(model.listening.currentVerse == ref("GEN", 1, 1) && model.listening.isPlaying)
        player.finish(at: 37700)
        #expect(try status(model).isDone(day: 3))
    }

    @Test func theSameChapterCountsInTheOtherPlansFollowed() throws {
        let model = makeModel()
        model.startPlan(try plan(model, "year"))
        try listen(model)
        player.finish(at: 37700)
        #expect(try !status(model, "year").isDone(day: 1))
        player.finish(at: 9500) // Exodus 1, also the year plan's first day
        #expect(try status(model, "year").isDone(day: 1))
    }

    @Test func aPausedPlanIsNotTickedByListening() throws {
        let model = makeModel()
        let plan = try plan(model)
        model.startPlan(plan)
        model.pausePlan(plan)
        try listen(model)
        player.finish(at: 37700)
        #expect(try !status(model).isDone(day: 1, reading: 0))
        #expect(model.listening.currentVerse == ref("EXO", 1, 1)) // the day still plays on
    }

    // MARK: Next and previous (lock screen, CarPlay)

    @Test func nextAndPreviousMoveWithinTheDayAndTickNothing() throws {
        let model = makeModel()
        try listen(model)
        let listening = model.listening
        #expect(listening.canGoToNext)
        listening.nextChapter()
        #expect(listening.currentVerse == ref("EXO", 1, 1) && listening.queue?.index == 1 && listening.isPlaying)
        listening.nextChapter()
        #expect(listening.currentVerse == ref("GEN", 2, 1) && listening.queue?.index == 2)
        #expect(!listening.canGoToNext)
        listening.nextChapter() // nothing after the last part
        #expect(listening.currentVerse == ref("GEN", 2, 1))

        // Some way into a part, previous goes back to its start; at its start, to the part before.
        player.time = 8000
        listening.tick()
        #expect(listening.currentVerse == ref("GEN", 2, 2))
        listening.previousChapter()
        #expect(listening.currentVerse == ref("GEN", 2, 1) && listening.queue?.index == 2)
        listening.previousChapter()
        #expect(listening.currentVerse == ref("EXO", 1, 1) && listening.queue?.index == 1)
        listening.previousChapter()
        listening.previousChapter()
        #expect(listening.currentVerse == ref("GEN", 1, 1) && listening.queue?.index == 0)
        #expect(try status(model).finishedReadings == 0)
    }

    @Test func aVerseSkipStaysInTheDay() throws {
        let model = makeModel()
        try listen(model, day: 2)
        let listening = model.listening
        listening.skipVerse(2)
        #expect(listening.currentVerse == ref("GEN", 1, 3))
        listening.skipVerse(1) // Genesis 1:4 is not today's: on to Exodus 1
        #expect(listening.currentVerse == ref("EXO", 1, 1) && listening.queue?.index == 1)
        listening.skipVerse(-1)
        #expect(listening.currentVerse == ref("GEN", 1, 3) && listening.queue?.index == 0)
        #expect(try status(model).finishedReadings == 0)
    }

    @Test func aSeekOutOfTheDayOrAnOrdinaryStartLeavesIt() throws {
        let model = makeModel()
        try listen(model, day: 2)
        model.listening.seek(toTrackMs: 28000) // Genesis 1:5
        #expect(model.listening.queue == nil && model.listening.isActive)

        try listen(model, day: 1)
        #expect(model.listening.queue != nil)
        model.listening.start(at: ref("REV", 22, 20)) // "Listen from here"
        #expect(model.listening.queue == nil)
        // Ordinary listening ticks by the ordinary rule again.
    }

    // MARK: Resuming

    @Test func listeningAgainStartsAtTheFirstPartNotDone() throws {
        let model = makeModel()
        let plan = try plan(model)
        model.startPlan(plan)
        model.setPlanReading(true, plan: plan, day: 1, reading: 0)
        try listen(model)
        #expect(model.listening.currentVerse == ref("EXO", 1, 1) && model.listening.queue?.index == 1)
        // A day all done plays again from its start.
        model.setPlanDay(true, plan: plan, day: 1)
        try listen(model)
        #expect(model.listening.currentVerse == ref("GEN", 1, 1))
    }

    @Test func listeningAgainCarriesOnWhereTheDayWasLeft() throws {
        let dir = Fixture.tempDirectory()
        let model = makeModel(dir)
        try listen(model)
        player.finish(at: 37700)
        // Part way into Exodus 1 (the fixture's text of it is one verse long).
        player.time = 5000
        model.listening.tick()
        #expect(model.listening.currentVerse == ref("EXO", 1, 1) && model.listening.currentWord != nil)
        model.listening.stop()
        #expect(model.listening.queue == nil && model.listening.resumePoint?.queue?.index == 1)

        try listen(model)
        #expect(model.listening.currentVerse == ref("EXO", 1, 1) && player.time == 5000)
        model.listening.stop()
        model.saveNow()

        // After a relaunch: the plan's button and the lock screen's play both carry on there.
        let again = makeModel(dir)
        try listen(again)
        #expect(again.listening.currentVerse == ref("EXO", 1, 1) && player.time == 5000 && again.listening.queue?.index == 1)
        again.listening.stop()
        #expect(again.listening.resume())
        #expect(again.listening.queue?.plan == "test" && again.listening.currentVerse == ref("EXO", 1, 1))
        player.finish(at: 9500)
        #expect(try status(again).isDone(day: 1, reading: 1))
        #expect(again.listening.currentVerse == ref("GEN", 2, 1))
    }

    @Test func aPlaceInAnotherDayIsNotResumed() throws {
        let model = makeModel()
        try listen(model, day: 3) // Exodus 1 is in day 3 too
        player.time = 5000
        model.listening.tick()
        model.listening.stop()
        try listen(model, day: 1)
        #expect(model.listening.currentVerse == ref("GEN", 1, 1))
    }

    @Test func theEndOfChapterTimerStopsBetweenParts() throws {
        let model = makeModel()
        try listen(model)
        model.listening.setSleepTimer(.endOfChapter)
        player.finish(at: 37700)
        #expect(try status(model).isDone(day: 1, reading: 0))
        #expect(model.listening.currentVerse == ref("EXO", 1, 1) && !model.listening.isPlaying)
        #expect(model.listening.queue?.index == 1)
        #expect(model.listening.resume())
        #expect(model.listening.isPlaying && model.listening.queue?.index == 1)
    }

    @Test func aDayWithNoRecordingCannotBeListenedTo() throws {
        let catalog = ReadingPlanCatalog(edition: "test", plans: [
            ReadingPlan(id: "test", revision: "r1", days: [PlanDay(readings: [PlanReading(parts: [PlanPart(key: "MAT 1")!])])]),
        ])
        let model = AppModel(store: Fixture.store, saveDirectory: nil, plans: catalog)
        model.listening.attach(player)
        let plan = try plan(model)
        #expect(!model.canListen(to: plan, day: 1))
        #expect(!model.listen(to: plan, day: 1, title: ""))
        #expect(model.listening.problem != nil && !model.listening.isActive && model.listening.queue == nil)
    }
}
