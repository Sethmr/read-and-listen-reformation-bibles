import Foundation
import Testing
@testable import GenevaCore

/// The model feeding the reading plans: which moments tick a reading, and that every change is
/// saved in its own file. The rules themselves are `PlanProgress`'s (ReadingPlanTests).
@MainActor @Suite struct AppModelPlanTests {
    let clock = ManualClock()
    let player = FakePlayer()

    /// Day 1: Genesis 1 and 2; day 2: Genesis 3; day 3: Psalm 119:1-24 and 119:25-48.
    static let catalog = ReadingPlanCatalog(edition: "test", plans: [
        ReadingPlan(id: "test", revision: "r1", days: [
            PlanDay(readings: [PlanReading(parts: [PlanPart(key: "GEN 1")!, PlanPart(key: "GEN 2")!])]),
            PlanDay(readings: [PlanReading(parts: [PlanPart(key: "GEN 3")!])]),
            PlanDay(readings: [PlanReading(parts: [PlanPart(key: "PSA 119:1-24")!]),
                               PlanReading(parts: [PlanPart(key: "PSA 119:25-48")!])]),
        ]),
        ReadingPlan(id: "year", revision: "r1", days: [
            PlanDay(readings: [PlanReading(parts: [PlanPart(key: "EXO 1")!])]),
        ]),
    ])

    func makeModel(_ dir: URL? = Fixture.tempDirectory(), plans: ReadingPlanCatalog? = catalog) -> AppModel {
        let clock = clock
        let model = AppModel(store: Fixture.store, saveDirectory: dir, now: { clock.now }, plans: plans)
        model.listening.attach(player)
        return model
    }

    func status(_ model: AppModel, _ id: String = "test") throws -> PlanStatus {
        let plan = try #require(model.readingPlan(id))
        return try #require(model.planStatus(plan))
    }

    @Test func knownPlansComeFirstInTheirOwnOrder() {
        let model = makeModel()
        #expect(model.readingPlans.map(\.id) == ["year", "test"])
        #expect(makeModel(plans: nil).readingPlans.isEmpty)
        #expect(makeModel(plans: nil).followedPlans.isEmpty)
    }

    @Test func aChapterReadToItsEndTicksItAndIsSaved() throws {
        let dir = Fixture.tempDirectory()
        let model = makeModel(dir)
        let plan = try #require(model.readingPlan("test"))
        model.startPlan(plan)
        #expect(PlanProgress.load(from: dir).enrollment("test") != nil)

        model.go(to: ref("GEN", 1, 1))
        clock.advance(60)
        model.readerDidShow(ref("GEN", 2, 1))
        #expect(try status(model).isDone(day: 1, reading: 0, part: 0))
        #expect(try !status(model).isDone(day: 1, reading: 0, part: 1))
        // Saved at once, in its own file; the reading state and library carry nothing of it.
        let saved = PlanProgress.load(from: dir)
        #expect(saved.enrollment("test")?.marks.map(\.part) == ["GEN 1"])
    }

    @Test func leafingJumpsAndPausedPlansTickNothing() throws {
        let model = makeModel()
        let plan = try #require(model.readingPlan("test"))
        model.startPlan(plan)
        // A page turned a few seconds after the chapter opened is leafing through.
        model.go(to: ref("GEN", 1, 1))
        clock.advance(3)
        model.readerDidShow(ref("GEN", 2, 1))
        // A jump from the controls is not reading to the end either.
        clock.advance(60)
        model.go(to: ref("GEN", 3, 1))
        #expect(try status(model).finishedReadings == 0)
        // Paused: no automatic ticks.
        model.pausePlan(plan)
        clock.advance(60)
        model.readerDidShow(ref("GEN", 4, 1))
        #expect(try status(model).finishedReadings == 0)
        // A plan not followed is untouched; a plan followed and paused can still be ticked by hand.
        model.setPlanReading(true, plan: plan, day: 2, reading: 0)
        #expect(try status(model).isDone(day: 2, reading: 0))
        let year = try #require(model.readingPlan("year"))
        #expect(model.planStatus(year) == nil)
    }

    @Test func aChapterHeardOutTicksIt() throws {
        let model = makeModel()
        let plan = try #require(model.readingPlan("test"))
        model.startPlan(plan)
        // The narration runs from Genesis 1 into Genesis 2 (as in the rating tests).
        model.listening.start(at: ref("GEN", 1, 5))
        player.time = 37700
        model.listening.tick()
        #expect(model.listening.currentVerse == ref("GEN", 2, 1))
        #expect(try status(model).isDone(day: 1, reading: 0, part: 0))
        // A skip to the next chapter is not hearing it out.
        model.listening.nextChapter()
        model.listening.tick()
        #expect(try !status(model).isDone(day: 1, reading: 0, part: 1))
    }

    @Test func aPortionIsFinishedWhenAPageTurnsPastItsLastVerse() throws {
        let model = makeModel()
        let plan = try #require(model.readingPlan("test"))
        model.startPlan(plan)
        model.setPlanDay(true, plan: plan, day: 1)
        model.setPlanDay(true, plan: plan, day: 2)
        model.go(to: ref("PSA", 119, 1))
        clock.advance(60)
        model.readerDidShow(ref("PSA", 119, 20))
        #expect(try !status(model).isDone(day: 3, reading: 0))
        clock.advance(60)
        // The page now begins at verse 25: verses 1-24 were read.
        model.readerDidShow(ref("PSA", 119, 25))
        #expect(try status(model).isDone(day: 3, reading: 0))
        #expect(try !status(model).isDone(day: 3, reading: 1))
        // Turning back does not tick, and neither does a page shown by following the voice
        // backwards; following the voice forward does.
        model.readerDidShow(ref("PSA", 119, 9))
        model.readerDidShow(ref("PSA", 119, 49), hideControls: false)
        #expect(try status(model).isFinished)
    }

    @Test func pauseResumeRestartAndDropAreSaved() throws {
        let dir = Fixture.tempDirectory()
        let model = makeModel(dir)
        let plan = try #require(model.readingPlan("test"))
        var changes = 0
        model.onPlansChange = { changes += 1 }
        model.startPlan(plan, firstDay: 2)
        #expect(try status(model).enrollment.firstDay == 2)
        model.setPlanReading(true, plan: plan, day: 2, reading: 0)
        model.pausePlan(plan)
        #expect(PlanProgress.load(from: dir).enrollment("test")?.isPaused == true)
        clock.advance(86_400)
        model.resumePlan(plan)
        #expect(PlanProgress.load(from: dir).enrollment("test")?.isPaused == false)
        model.restartPlan(plan)
        #expect(try status(model).finishedReadings == 0)
        #expect(try status(model).enrollment.firstDay == 2)
        model.dropPlan(plan)
        #expect(model.followedPlans.isEmpty)
        #expect(PlanProgress.load(from: dir).enrollments.isEmpty)
        #expect(changes == 6)
        // A relaunch reads the file back.
        model.startPlan(plan)
        #expect(makeModel(dir).followedPlans.map(\.plan.id) == ["test"])
    }

    @Test func oldWordsNeedTheGlossaryAndTheSetting() throws {
        let model = makeModel()
        #expect(!model.marksOldWords)
        #expect(model.oldWord("wot", in: ref("GEN", 1, 1)) == nil)
        let glossary = Glossary(entries: [GlossaryEntry(word: "wot", meaning: "know", forms: ["wot"])])
        let english = AppModel(store: Fixture.store, saveDirectory: nil, glossary: glossary)
        #expect(english.marksOldWords)
        #expect(english.oldWord("Wot,", in: ref("GEN", 1, 1))?.meaning == "know")
        #expect(english.oldWords(in: ref("GEN", 1, 1)).isEmpty)
        let wot = Glossary(entries: [GlossaryEntry(word: "beginning", meaning: "start", forms: ["beginning"]),
                                     GlossaryEntry(word: "heaven", meaning: "sky", forms: ["heaven", "heauen"])])
        let marked = AppModel(store: Fixture.store, saveDirectory: nil, glossary: wot)
        #expect(marked.oldWords(in: ref("GEN", 1, 1)).map(\.word) == ["beginning", "heaven"])
        english.settings.markOldWords = false
        #expect(!english.marksOldWords)
        // The setting is in the layout key, so the page is set again without the marks.
        #expect(ReaderSettings().layoutKey != english.settings.layoutKey)
    }

    @Test func aSettingsFileWithoutTheNewKeyMarksOldWords() throws {
        let old = #"{"theme":"paper","fontSize":21}"#.data(using: .utf8)!
        let settings = try JSONDecoder().decode(ReaderSettings.self, from: old)
        #expect(settings.markOldWords && settings.theme == .paper)
    }
}
