import Foundation
import Testing
@testable import GenevaCore

/// The path from the app to its widgets: the snapshot the app writes into the App Group
/// container, the file the extension reads back, and the links a widget opens the app with.
@MainActor @Suite struct WidgetSnapshotTests {
    let clock = ManualClock()

    func makeModel(_ dir: URL? = Fixture.tempDirectory()) -> AppModel {
        let clock = clock
        let model = AppModel(store: Fixture.store, saveDirectory: dir, now: { clock.now },
                             plans: AppModelPlanTests.catalog)
        model.listening.attach(FakePlayer())
        return model
    }

    static func dayTitle(_ plan: ReadingPlan, _ day: Int) -> String { "Day \(day)" }

    // MARK: Made from the model

    @Test func withNoPlanItCarriesThePlace() {
        let model = makeModel()
        model.go(to: ref("PSA", 23, 1))
        let snapshot = WidgetSnapshot(model: model, dayTitle: Self.dayTitle)
        #expect(snapshot.place.ref == ref("PSA", 23, 1))
        #expect(snapshot.place.title == "Psalm 23:1")
        #expect(snapshot.place.chapterTitle == "Psalm 23")
        #expect(snapshot.place.excerpt.hasPrefix("The Lord is my shepheard"))
        #expect(snapshot.plan == nil)
        #expect(snapshot.listening == nil)
        #expect(snapshot.primaryTarget == ref("PSA", 23, 1))
        #expect(snapshot.edition == Fixture.store.edition)
        #expect(snapshot.theme == model.settings.theme.rawValue)
    }

    @Test func theExcerptFollowsTheSpellingSetting() {
        let model = makeModel()
        model.go(to: ref("GEN", 1, 1))
        model.settings.modernLetters = false
        #expect(WidgetSnapshot(model: model, dayTitle: Self.dayTitle).place.excerpt.contains("heauen"))
        model.settings.modernLetters = true
        #expect(WidgetSnapshot(model: model, dayTitle: Self.dayTitle).place.excerpt.contains("heaven"))
    }

    @Test func aFollowedPlanGivesTheDayAndItsNextReading() throws {
        let model = makeModel()
        let plan = try #require(model.readingPlan("test"))
        model.startPlan(plan, firstDay: 3)
        model.go(to: ref("GEN", 1, 1))
        var snapshot = WidgetSnapshot(model: model, dayTitle: Self.dayTitle)
        var today = try #require(snapshot.plan)
        #expect(today.id == "test")
        #expect(today.dayTitle == "Day 3")
        #expect(today.readings.map(\.title) == ["Psalm 119:1\u{2013}24", "Psalm 119:25\u{2013}48"])
        #expect(today.readings.map(\.done) == [false, false])
        #expect(today.next?.start == ref("PSA", 119, 1))
        // The widget's first target is the reading, not the place.
        #expect(snapshot.primaryTarget == ref("PSA", 119, 1))
        #expect(!today.readOn(clock.now, calendar: .current))

        model.setPlanReading(true, plan: plan, day: 3, reading: 0)
        snapshot = WidgetSnapshot(model: model, dayTitle: Self.dayTitle)
        today = try #require(snapshot.plan)
        #expect(today.readings.map(\.done) == [true, false])
        #expect(today.next?.start == ref("PSA", 119, 25))
        #expect(today.finishedReadings == 1)
        #expect(today.readOn(clock.now, calendar: .current))
        clock.advance(2 * 86_400)
        #expect(!today.readOn(clock.now, calendar: .current))
    }

    @Test func aPlanBeingReadWinsOverAPausedOne() throws {
        let model = makeModel()
        let year = try #require(model.readingPlan("year"))
        let test = try #require(model.readingPlan("test"))
        model.startPlan(year)
        model.startPlan(test)
        model.pausePlan(year)
        #expect(WidgetSnapshot(model: model, dayTitle: Self.dayTitle).plan?.id == "test")
        // With every plan paused, the first still shows where it stands.
        model.pausePlan(test)
        let paused = try #require(WidgetSnapshot(model: model, dayTitle: Self.dayTitle).plan)
        #expect(paused.id == "year")
        #expect(paused.isPaused)
    }

    @Test func aFinishedDayHasNoNextReadingAndTheWidgetFallsBackToThePlace() throws {
        let model = makeModel()
        let year = try #require(model.readingPlan("year"))
        model.startPlan(year)
        model.setPlanDay(true, plan: year, day: 1)
        model.go(to: ref("JHN", 3, 16))
        let snapshot = WidgetSnapshot(model: model, dayTitle: Self.dayTitle)
        let plan = try #require(snapshot.plan)
        #expect(plan.isFinished)
        #expect(plan.next == nil)
        #expect(snapshot.primaryTarget == ref("JHN", 3, 16))
    }

    @Test func whereListeningStoppedIsCarried() {
        let model = makeModel()
        #expect(model.listening.start(at: ref("GEN", 1, 3)))
        model.listening.stop()
        let snapshot = WidgetSnapshot(model: model, dayTitle: Self.dayTitle)
        #expect(snapshot.listening?.ref == ref("GEN", 1, 3))
        #expect(snapshot.listening?.chapterTitle == "Genesis 1")
    }

    @Test func longVersesAreCutAtAWord() {
        let text = String(repeating: "word ", count: 60)
        let excerpt = WidgetSnapshot.excerpt(text, limit: 23)
        #expect(excerpt == "word word word word\u{2026}")
        #expect(WidgetSnapshot.excerpt("  Jesus wept. ") == "Jesus wept.")
    }

    // MARK: The file the extension reads

    @Test func theFileRoundTripsAndIsReplaced() throws {
        let dir = Fixture.tempDirectory().appendingPathComponent("group", isDirectory: true)
        #expect(WidgetSnapshot.load(from: dir) == nil)
        let model = makeModel()
        let plan = try #require(model.readingPlan("test"))
        model.startPlan(plan)
        let first = WidgetSnapshot(model: model, dayTitle: Self.dayTitle)
        try first.save(to: dir)
        #expect(WidgetSnapshot.load(from: dir) == first)

        model.go(to: ref("ROM", 8, 28))
        let second = WidgetSnapshot(model: model, dayTitle: Self.dayTitle)
        try second.save(to: dir)
        #expect(WidgetSnapshot.load(from: dir) == second)
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        #expect(files == [WidgetSnapshot.fileName])
    }

    @Test func aNewerOrBrokenFileReadsAsMissing() throws {
        let dir = Fixture.tempDirectory()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(WidgetSnapshot.fileName)
        try Data("{ not json".utf8).write(to: url)
        #expect(WidgetSnapshot.load(from: dir) == nil)

        var future = WidgetSnapshot(model: makeModel(), dayTitle: Self.dayTitle)
        future.schemaVersion = WidgetSnapshot.currentSchemaVersion + 1
        try JSONEncoder().encode(future).write(to: url)
        #expect(WidgetSnapshot.load(from: dir) == nil)
    }

    // MARK: App Group

    @Test func theAppAndItsExtensionNameTheSameGroup() {
        #expect(AppGroup.identifier(forBundleID: "com.manugames.geneva") == "group.com.manugames.geneva")
        #expect(AppGroup.identifier(forBundleID: "com.manugames.geneva.widgets") == "group.com.manugames.geneva")
        #expect(AppGroup.identifier(forBundleID: "com.manugames.martin.widgets") == "group.com.manugames.martin")
        #expect(AppGroup.appBundleID(from: "com.manugames.diodati.widgets") == "com.manugames.diodati")
        #expect(AppGroup.appBundleID(from: "com.manugames.diodati") == "com.manugames.diodati")
    }

    // MARK: Links

    @Test func linksRoundTrip() {
        let scheme = "com.manugames.geneva"
        let links: [AppLink] = [.read(ref("PSA", 23, 1)), .read(ref("1CO", 13, 4)), .listen(nil),
                                .listen(ref("JHN", 3, 16)), .plan("mcheyne")]
        for link in links {
            #expect(AppLink(url: link.url(scheme: scheme), scheme: scheme) == link)
        }
        #expect(AppLink.read(ref("PSA", 23, 1)).url(scheme: scheme).absoluteString
                == "com.manugames.geneva://read?ref=PSA.23.1")
        #expect(AppLink.listen(nil).url(scheme: scheme).absoluteString == "com.manugames.geneva://listen")
    }

    @Test func otherLinksAreRefused() {
        let scheme = "com.manugames.geneva"
        for raw in ["com.manugames.martin://read?ref=PSA.23.1", "https://example.com/read?ref=PSA.23.1",
                    "com.manugames.geneva://delete", "com.manugames.geneva://read",
                    "com.manugames.geneva://read?ref=PSA.0.1", "com.manugames.geneva://read?ref=PSALMS.23.1",
                    "com.manugames.geneva://listen?ref=junk", "com.manugames.geneva://plan?id="] {
            #expect(AppLink(url: URL(string: raw)!, scheme: scheme) == nil, "\(raw)")
        }
    }
}
