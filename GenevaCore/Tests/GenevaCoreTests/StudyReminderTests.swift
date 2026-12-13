import Foundation
import Testing
@testable import GenevaCore

/// The study reminder (docs/REMINDERS.md): what is saved, and how it and the reading plans'
/// reminders combine into the notices of the coming week.
@Suite struct StudyReminderTests {
    /// New York, so a day that loses an hour (2027-03-14) is in range.
    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }()

    /// 2027-03-10 is a Wednesday (weekday 4).
    static func date(_ day: Int, _ hour: Int, _ minute: Int = 0, month: Int = 3) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: month, day: day, hour: hour, minute: minute))!
    }

    static func plan(_ id: String, at minutes: Int, active: Bool = true, readToday: Bool = false) -> PlanReminderInput {
        PlanReminderInput(planID: id, minutes: minutes, isActive: active, readToday: readToday)
    }

    func schedule(_ study: StudyReminder, plans: [PlanReminderInput] = [], readToday: Bool = false,
                  now: Date = date(10, 6)) -> [ScheduledReminder] {
        ReminderSchedule.make(study: study, plans: plans, readToday: readToday, now: now, calendar: Self.calendar)
    }

    // MARK: Saved with the settings

    @Test func offByDefaultEveryDayAtSeven() {
        let reminder = ReaderSettings().studyReminder
        #expect(!reminder.isOn)
        #expect(reminder.minutes == 7 * 60)
        #expect(reminder.isEveryDay)
    }

    @Test func aSettingsFileFromBeforeTheReminderLoadsWithItOff() throws {
        let old = Data(#"{"theme":"paper","fontSize":22}"#.utf8)
        let settings = try JSONDecoder().decode(ReaderSettings.self, from: old)
        #expect(settings.theme == .paper)
        #expect(settings.studyReminder == StudyReminder())
    }

    @Test func itIsSavedAndReadBack() throws {
        let dir = Fixture.tempDirectory()
        var settings = ReaderSettings()
        settings.studyReminder = StudyReminder(isOn: true, minutes: 21 * 60 + 30, weekdays: [2, 4, 6])
        try settings.save(to: dir)
        let back = ReaderSettings.load(from: dir)
        #expect(back.studyReminder == settings.studyReminder)
        let json = try String(contentsOf: dir.appendingPathComponent(ReaderSettings.fileName), encoding: .utf8)
        #expect(json.contains(#""weekdays":[2,4,6]"#))
    }

    @Test func itDoesNotChangeTheLayout() {
        var settings = ReaderSettings()
        let before = settings.layoutKey
        settings.studyReminder.isOn = true
        settings.studyReminder.minutes = 60
        #expect(settings.layoutKey == before)
    }

    @Test func badValuesAreMadeSafe() throws {
        let read = try JSONDecoder().decode(StudyReminder.self,
                                            from: Data(#"{"isOn":true,"minutes":5000,"weekdays":[0,1,8,7]}"#.utf8))
        #expect(read.isOn)
        #expect(read.minutes == 24 * 60 - 1)
        #expect(read.weekdays == [1, 7])
        var reminder = StudyReminder()
        reminder.minutes = -5
        #expect(reminder.minutes == 0)
    }

    // MARK: The study reminder alone

    @Test func offSchedulesNothing() {
        #expect(schedule(StudyReminder()).isEmpty)
    }

    @Test func everyDayIsOneNoticeADayForAWeek() {
        let notices = schedule(StudyReminder(isOn: true, minutes: 8 * 60))
        #expect(notices.count == 7)
        #expect(notices.allSatisfy { $0.kind == .study })
        #expect(notices.first?.date == Self.date(10, 8))
        #expect(notices.map(\.daysAhead) == Array(0..<7))
    }

    @Test func chosenWeekdaysOnly() {
        // Monday, Wednesday, Friday from Wednesday the 10th: the 10th, 12th, 15th.
        let notices = schedule(StudyReminder(isOn: true, minutes: 8 * 60, weekdays: [2, 4, 6]))
        #expect(notices.map(\.date) == [Self.date(10, 8), Self.date(12, 8), Self.date(15, 8)])
    }

    @Test func aTimeAlreadyPastTodayStartsTomorrow() {
        let notices = schedule(StudyReminder(isOn: true, minutes: 8 * 60), now: Self.date(10, 9))
        #expect(notices.first?.date == Self.date(11, 8))
        #expect(notices.count == 6)
    }

    @Test func todayIsSkippedWhenAPlanReadingIsAlreadyDone() {
        let notices = schedule(StudyReminder(isOn: true, minutes: 20 * 60), readToday: true)
        #expect(notices.first?.date == Self.date(11, 20))
    }

    @Test func noChosenDayMeansNoNotice() {
        #expect(schedule(StudyReminder(isOn: true, weekdays: [])).isEmpty)
    }

    @Test func itRingsAtTheClockTimeOnTheDayTheClocksGoForward() throws {
        // 2027-03-14 loses an hour in New York at 2:00.
        let notices = schedule(StudyReminder(isOn: true, minutes: 21 * 60), now: Self.date(13, 6))
        let sunday = notices.first { Self.calendar.isDate($0.date, inSameDayAs: Self.date(14, 12)) }
        let parts = try #require(sunday.map { Self.calendar.dateComponents([.hour, .minute], from: $0.date) })
        #expect(parts.hour == 21 && parts.minute == 0)
    }

    // MARK: With the plans' reminders

    @Test func withTheStudyReminderOffThePlansKeepTheirOwn() {
        let notices = schedule(StudyReminder(), plans: [Self.plan("mcheyne", at: 7 * 60), Self.plan("year", at: 19 * 60)])
        #expect(notices.count == 14)
        #expect(notices.first?.kind == .plan("mcheyne"))
        #expect(Set(notices.map(\.kind)) == [.plan("mcheyne"), .plan("year")])
    }

    @Test func onAStudyDayThePlansAreNotRemindedToo() {
        let notices = schedule(StudyReminder(isOn: true, minutes: 21 * 60),
                               plans: [Self.plan("mcheyne", at: 7 * 60)])
        #expect(notices.count == 7)
        #expect(notices.allSatisfy { $0.kind == .study })
    }

    @Test func onOtherDaysThePlansStillRemind() {
        // Study on Monday to Friday; the plan's own reminder on Saturday and Sunday.
        let notices = schedule(StudyReminder(isOn: true, minutes: 21 * 60, weekdays: [2, 3, 4, 5, 6]),
                               plans: [Self.plan("mcheyne", at: 7 * 60)])
        let byDay = Dictionary(grouping: notices) { Self.calendar.component(.weekday, from: $0.date) }
        #expect(byDay.values.allSatisfy { $0.count == 1 })
        #expect(byDay[7]?.first?.kind == .plan("mcheyne"))
        #expect(byDay[1]?.first?.kind == .plan("mcheyne"))
        #expect(byDay[2]?.first?.kind == .study)
        #expect(notices.count == 7)
    }

    @Test func aPausedOrFinishedPlanHasNoReminder() {
        let notices = schedule(StudyReminder(), plans: [Self.plan("mcheyne", at: 7 * 60, active: false)])
        #expect(notices.isEmpty)
    }

    @Test func aPlanReadTodayIsNotRemindedToday() {
        let notices = schedule(StudyReminder(), plans: [Self.plan("mcheyne", at: 20 * 60, readToday: true),
                                                         Self.plan("year", at: 20 * 60)])
        let today = notices.filter { $0.daysAhead == 0 }
        #expect(today.map(\.kind) == [.plan("year")])
    }

    @Test func theNoticesComeInTimeOrder() {
        let notices = schedule(StudyReminder(isOn: true, minutes: 9 * 60, weekdays: [1]),
                               plans: [Self.plan("b", at: 8 * 60), Self.plan("a", at: 8 * 60)])
        #expect(notices == notices.sorted { ($0.date, $0.kind.sortKey) < ($1.date, $1.kind.sortKey) })
        #expect(notices.prefix(2).map(\.kind) == [.plan("a"), .plan("b")])
    }
}
