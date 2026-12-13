import Foundation
import Testing
@testable import GenevaCore

/// Reading-plan progress in the reader's iCloud key-value store (`PlanCloudSync`), beside the
/// library and merged the same way: nothing either device holds is lost.
@MainActor @Suite struct PlanCloudSyncTests {
    let clock = ManualClock()

    /// Day 1: Genesis 1; day 2: Genesis 2; day 3: Genesis 3.
    static let catalog = ReadingPlanCatalog(edition: "test", plans: [
        ReadingPlan(id: "test", revision: "r1", days: (1...3).map { n in
            PlanDay(readings: [PlanReading(parts: [PlanPart(key: "GEN \(n)")!])])
        }),
        ReadingPlan(id: "year", revision: "r1", days: [
            PlanDay(readings: [PlanReading(parts: [PlanPart(key: "EXO 1")!])]),
        ]),
    ])

    func device(_ dir: URL = Fixture.tempDirectory()) -> AppModel {
        let clock = clock
        return AppModel(store: Fixture.store, saveDirectory: dir, now: { clock.now }, plans: Self.catalog)
    }

    func plan(_ model: AppModel, _ id: String = "test") throws -> ReadingPlan { try #require(model.readingPlan(id)) }
    func status(_ model: AppModel, _ id: String = "test") throws -> PlanStatus {
        try #require(model.planStatus(try plan(model, id)))
    }

    @Test func aNewDeviceGetsItsPlaceBack() throws {
        let cloud = FakeCloud()
        let phone = device()
        let phoneSync = PlanCloudSync(model: phone, store: cloud)
        phoneSync.pull()
        let plan = try plan(phone)
        phone.startPlan(plan, firstDay: 2)
        clock.advance(60)
        phone.setPlanReading(true, plan: plan, day: 2, reading: 0)
        phoneSync.push()

        // The phone is lost; a new one installs the app with no plans.
        let dir = Fixture.tempDirectory()
        let newPhone = device(dir)
        let newSync = PlanCloudSync(model: newPhone, store: cloud)
        var rescheduled = 0
        newPhone.onPlansChange = { rescheduled += 1 }
        let writes = cloud.writes
        newSync.pull()
        #expect(newPhone.planProgress == phone.planProgress)
        #expect(try status(newPhone).isDone(day: 2) && status(newPhone).enrollment.firstDay == 2)
        #expect(try status(newPhone).currentDay == 3)
        #expect(cloud.writes == writes) // nothing new to write back
        #expect(rescheduled == 1) // the reminders follow the plans that came back
        // Saved on the new device, not only held in memory.
        #expect(PlanProgress.load(from: dir) == phone.planProgress)
    }

    @Test func twoDevicesKeepEveryTick() throws {
        let cloud = FakeCloud()
        let phone = device(), tablet = device()
        let phoneSync = PlanCloudSync(model: phone, store: cloud)
        let tabletSync = PlanCloudSync(model: tablet, store: cloud)
        phone.startPlan(try plan(phone))
        phoneSync.push()
        tabletSync.pull() // the tablet follows the same run

        // Offline, each ticks a different day; one unticks what the other has not seen.
        clock.advance(60)
        phone.setPlanReading(true, plan: try plan(phone), day: 1, reading: 0)
        clock.advance(60)
        tablet.setPlanReading(true, plan: try plan(tablet), day: 2, reading: 0)
        tablet.setPlanReading(true, plan: try plan(tablet), day: 3, reading: 0)
        clock.advance(60)
        tablet.setPlanReading(false, plan: try plan(tablet), day: 3, reading: 0)

        phoneSync.push()
        tabletSync.pull()
        phoneSync.pull()
        #expect(phone.planProgress == tablet.planProgress)
        #expect(try status(phone).isDone(day: 1) && status(phone).isDone(day: 2))
        #expect(try !status(phone).isDone(day: 3))
        #expect(PlanCloudSync.decode(try #require(cloud.values[PlanCloudSync.key])) == phone.planProgress)
    }

    @Test func aRestartOrADropOnOneDeviceReachesTheOther() throws {
        let cloud = FakeCloud()
        let phone = device(), tablet = device()
        let phoneSync = PlanCloudSync(model: phone, store: cloud)
        let tabletSync = PlanCloudSync(model: tablet, store: cloud)
        phone.startPlan(try plan(phone))
        phone.startPlan(try plan(phone, "year"))
        phone.setPlanReading(true, plan: try plan(phone), day: 1, reading: 0)
        phoneSync.push()
        tabletSync.pull()

        clock.advance(60)
        tablet.restartPlan(try plan(tablet))
        tablet.dropPlan(try plan(tablet, "year"))
        tabletSync.push()
        phoneSync.pull()
        #expect(phone.planStatus(try plan(phone, "year")) == nil)
        #expect(try status(phone).finishedReadings == 0)
        // A tick the phone made in the old run, after the restart, does not bring that run back.
        #expect(phone.planProgress == tablet.planProgress)
    }

    @Test func aFreshInstallNeverWritesOverTheCloudCopy() throws {
        let cloud = FakeCloud()
        let fresh = device()
        let sync = PlanCloudSync(model: fresh, store: cloud)
        sync.push()
        sync.pull()
        #expect(cloud.writes == 0 && cloud.values.isEmpty)
    }

    @Test func aCopyThisVersionCannotReadIsLeftAlone() throws {
        let cloud = FakeCloud()
        let phone = device()
        phone.startPlan(try plan(phone))
        let sync = PlanCloudSync(model: phone, store: cloud)

        // Damaged, or written by a newer version: kept as it is, even by a device with plans.
        cloud.values[PlanCloudSync.key] = Data("not plans".utf8)
        sync.pull()
        sync.push()
        #expect(cloud.writes == 0 && cloud.values[PlanCloudSync.key] == Data("not plans".utf8))

        var newer = phone.planProgress
        newer.schemaVersion = PlanProgress.currentSchemaVersion + 1
        let encoder = JSONEncoder()
        let json = try encoder.encode(newer)
        let data = try (json as NSData).compressed(using: .zlib) as Data
        cloud.values[PlanCloudSync.key] = data
        sync.pull()
        #expect(cloud.values[PlanCloudSync.key] == data)
        #expect(phone.planStatus(try plan(phone)) != nil)
    }

    @Test func plansAndLibraryKeepTheirOwnKeys() throws {
        let cloud = FakeCloud()
        let phone = device()
        let library = LibraryCloudSync(model: phone, store: cloud)
        let plans = PlanCloudSync(model: phone, store: cloud)
        phone.addBookmark(ref("GEN", 1, 1))
        phone.startPlan(try plan(phone))
        library.push()
        plans.push()
        #expect(Set(cloud.values.keys) == [LibraryCloudSync.key, PlanCloudSync.key])
        // A plan change does not rewrite the library, nor a bookmark the plans.
        let writes = cloud.writes
        phone.setPlanReading(true, plan: try plan(phone), day: 1, reading: 0)
        library.push()
        #expect(cloud.writes == writes)
    }

    @Test func aLocalChangeIsWrittenShortlyAfter() async throws {
        let cloud = FakeCloud()
        let phone = device()
        let sync = PlanCloudSync(model: phone, store: cloud)
        phone.startPlan(try plan(phone))
        #expect(cloud.values.isEmpty) // gathered for a moment
        sync.flush()
        #expect(cloud.values[PlanCloudSync.key] != nil)
    }

    /// The worst a reader can do: all five bundled plans followed, every reading ticked, and as
    /// many takings back as are kept. It must fit the plans' share of the store.
    @Test func everyPlanFullyTickedFitsItsShareOfTheStore() throws {
        let resources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Geneva/Resources")
        let catalog = try #require(ReadingPlanCatalog.load(from: resources))
        #expect(catalog.plans.count == 5)
        var progress = PlanProgress()
        var date = Date(timeIntervalSinceReferenceDate: 800_000_000)
        for plan in catalog.plans {
            progress.start(plan, at: date)
            for day in 1...plan.dayCount {
                date += 86_400 + 0.123
                progress.setDay(true, plan: plan, day: day, at: date)
            }
        }
        // And the year plan's days ticked, then taken back, then a different half ticked again:
        // marks and takings back both full.
        let year = try #require(catalog.plan("year"))
        for day in 1...year.dayCount {
            date += 7.5
            progress.setDay(false, plan: year, day: day, at: date)
        }
        for day in stride(from: 1, through: year.dayCount, by: 2) {
            date += 7.5
            progress.setDay(true, plan: year, day: day, at: date)
        }
        let whole = try #require(PlanCloudSync.encode(progress))
        let json = try JSONEncoder().encode(progress)
        let fitted = try #require(PlanCloudSync.fitting(progress))
        #expect(fitted.count <= PlanCloudSync.byteLimit)
        #expect(LibraryCloudSync.byteLimit + PlanCloudSync.byteLimit < 1_048_576)
        // Recorded for docs/READING_PLANS.md.
        print("plans worst case: \(json.count) bytes of JSON, \(whole.count) compressed")
        #expect(PlanCloudSync.decode(fitted) != nil)
    }

    @Test func aCopyTooLargeKeepsTheNewestTakingsBack() throws {
        var progress = PlanProgress()
        let plan = ReadingPlan(id: "big", revision: "r", days: (1...3000).map { n in
            PlanDay(readings: [PlanReading(parts: [PlanPart(key: "GEN \(n)")!])])
        })
        var date = Date(timeIntervalSinceReferenceDate: 0)
        progress.start(plan, at: date)
        for day in 1...3000 {
            date += 1
            progress.setDay(true, plan: plan, day: day, at: date)
        }
        for day in 1...2000 {
            date += 1
            progress.setDay(false, plan: plan, day: day, at: date)
        }
        let trimmed = progress.trimmingCleared(to: 100)
        #expect(trimmed.enrollment("big")?.cleared.count == 100)
        #expect(trimmed.enrollment("big")?.cleared.map(\.part).contains("GEN 2000") == true)
        #expect(trimmed.enrollment("big")?.marks == progress.enrollment("big")?.marks)
    }
}
