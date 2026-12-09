import Foundation
import Testing
@testable import GenevaCore

/// The repository root, from this file's place in it.
private let repoRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

/// The plans tools/build_plans.py wrote for the English edition.
private let englishPlans: ReadingPlanCatalog = {
    let url = repoRoot.appendingPathComponent("Geneva/Resources")
    return ReadingPlanCatalog.load(from: url)!
}()

private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

private func at(day: Int, hour: Int = 9) -> Date {
    utc.date(from: DateComponents(year: 2027, month: 1, day: 1))!
        .addingTimeInterval(TimeInterval(day * 86_400 + hour * 3600))
}

/// A plan from keys: one string per reading, parts separated by "|".
private func plan(_ days: [[String]], id: String = "test") -> ReadingPlan {
    ReadingPlan(id: id, revision: "r1", days: days.map { day in
        PlanDay(readings: day.map { PlanReading(parts: $0.split(separator: "|").map { PlanPart(key: String($0))! }) })
    })
}

/// Genesis 1 to 10, one chapter a day.
private let tenDays = plan((1...10).map { ["GEN \($0)"] })

@Suite struct PlanDataTests {
    @Test func partKeysReadAndWriteBack() {
        for key in ["GEN 1", "PSA 119:1-24", "1JN 4", "EXO 12:22-51"] {
            #expect(PlanPart(key: key)?.key == key)
        }
        for bad in ["GEN", "GEN x", "GEN 0", "PSA 119:24-1", "PSA 119:1", "PSA 119:1-2-3", " GEN 1", "GEN 1 2"] {
            #expect(PlanPart(key: bad) == nil, "\(bad)")
        }
        #expect(PlanPart(key: "PSA 119:1-24")?.verses == 1...24)
    }

    @Test func theEnglishPlansAreAllThere() {
        let days = englishPlans.plans.map { "\($0.id) \($0.dayCount)" }
        #expect(days == ["year 365", "nt90 90", "psalms-proverbs 31", "gospels30 30", "mcheyne 365"])
        #expect(englishPlans.edition == "Geneva Bible, 1599")
        #expect(englishPlans.plans.map(\.id) == ReadingPlan.known)
    }

    @Test func everyPartIsARealPlaceInTheText() {
        let store = Fixture.store
        for plan in englishPlans.plans {
            for day in plan.days {
                for part in day.parts {
                    let book = store.book(part.book)
                    #expect(book != nil, "\(plan.id) \(part)")
                    guard let book, book.verseCounts.indices.contains(part.chapter - 1) else {
                        Issue.record("\(plan.id) \(part)"); continue
                    }
                    if let verses = part.verses {
                        #expect(verses.upperBound <= book.verseCounts[part.chapter - 1], "\(plan.id) \(part)")
                    }
                }
            }
        }
    }

    @Test func theYearReadsEveryChapterOnceInOrder() {
        let year = englishPlans.plan("year")!
        let parts = year.days.flatMap(\.parts)
        #expect(parts.count == 1189)
        #expect(parts == parts.sorted())
        #expect(Set(parts).count == 1189)
        #expect(year.days.allSatisfy { !$0.readings.isEmpty })
    }

    @Test func mcheyneMatchesTheCalendar() {
        let m = englishPlans.plan("mcheyne")!
        let books = Fixture.store.book
        #expect(m.day(1)?.format(books: books) == "Genesis 1; Matthew 1; Ezra 1; Acts 1")
        #expect(m.day(59)?.format(books: books) == "Exodus 11:1–12:21; Luke 14; Job 29; 1 Corinthians 15")
        #expect(m.day(60)?.readings[0].format(books: books) == "Exodus 12:22–51")
        #expect(m.day(131)?.readings[2].format(books: books) == "Isaiah 9:8–10:4")
        #expect(m.day(173)?.readings[1].format(books: books) == "Psalm 119:1–24")
        #expect(m.day(220)?.readings[2].format(books: books) == "Jeremiah 36, 45")
        #expect(m.day(365)?.format(books: books) == "2 Chronicles 36; Revelation 22; Malachi 4; John 21")
        #expect(m.day(131)?.readings[1].format(books: books) == "Psalms 58–59")
        // A book of one chapter is named alone.
        #expect(m.day(343)?.format(books: books) == "2 Chronicles 9; Jude; Zephaniah 1; Luke 23")
        #expect(m.day(343)?.readings[0].format(books: books) == "2 Chronicles 9")
        #expect(m.day(173)?.readings[0].format(books: books) == "Deuteronomy 27:1–28:19")
    }

    @Test func mcheyneDaysFollowTheMonths() {
        let m = englishPlans.plan("mcheyne")!
        func day(_ y: Int, _ mo: Int, _ d: Int) -> Int? {
            m.calendarDay(for: utc.date(from: DateComponents(year: y, month: mo, day: d))!, calendar: utc)
        }
        #expect(day(2027, 1, 1) == 1)
        #expect(day(2027, 3, 1) == 60)
        #expect(day(2028, 2, 29) == 59)
        #expect(day(2028, 3, 1) == 60)
        #expect(day(2027, 12, 31) == 365)
        #expect(englishPlans.plan("year")!.calendarDay(for: at(day: 0), calendar: utc) == nil)
    }

    @Test func aFileThisVersionCannotReadGivesNoPlans() {
        #expect(ReadingPlanCatalog.decode(Data("{}".utf8)) == nil)
        let newer = #"{"schemaVersion":2,"edition":"x","plans":[]}"#
        #expect(ReadingPlanCatalog.decode(Data(newer.utf8)) == nil)
        // A plan with a part this version cannot read is left out; the others stay.
        let mixed = #"{"schemaVersion":1,"edition":"x","plans":[{"id":"a","revision":"1","days":[[["GEN 1"]]]},{"id":"b","revision":"1","days":[[["GEN one"]]]}]}"#
        #expect(ReadingPlanCatalog.decode(Data(mixed.utf8))?.plans.map(\.id) == ["a"])
    }
}

@Suite struct PlanProgressTests {
    private func started(_ p: ReadingPlan = tenDays, firstDay: Int = 1) -> PlanProgress {
        var progress = PlanProgress()
        progress.start(p, firstDay: firstDay, at: at(day: 0))
        return progress
    }

    @Test func finishingTheDaysChapterMovesTheReaderOn() {
        var progress = started()
        #expect(progress.status(of: tenDays)?.currentDay == 1)
        let changed = progress.chapterFinished(ch("GEN", 1), plans: [tenDays], at: at(day: 0))
        #expect(changed == ["test"])
        let status = progress.status(of: tenDays)!
        #expect(status.isDone(day: 1))
        #expect(status.currentDay == 2)
        #expect(status.finishedReadings == 1)
        #expect(status.fraction == 0.1)
    }

    @Test func missingDaysIsNeverFailure() {
        // Nothing done for a month: the reader's day is still day 1, and the calendar is only a
        // hint that never says "behind".
        let progress = started()
        let status = progress.status(of: tenDays)!
        #expect(status.currentDay == 1)
        #expect(status.daysAhead(now: at(day: 30), calendar: utc) == 0)
        #expect(status.openDaysBehind.isEmpty)
    }

    @Test func readingALittleAheadCountsButNotFarAhead() {
        var progress = started()
        progress.chapterFinished(ch("GEN", 9), plans: [tenDays], at: at(day: 0))   // eight days ahead: does not count
        #expect(progress.status(of: tenDays)!.finishedReadings == 0)
        progress.chapterFinished(ch("GEN", 3), plans: [tenDays], at: at(day: 0))   // two days ahead: counts
        let status = progress.status(of: tenDays)!
        #expect(status.isDone(day: 3))
        #expect(!status.isDone(day: 9))
        // The reader is now at day 4, so day 9 is in reach.
        #expect(status.currentDay == 4)
        progress.chapterFinished(ch("GEN", 9), plans: [tenDays], at: at(day: 0))
        #expect(progress.status(of: tenDays)!.isDone(day: 9))
    }

    @Test func aDayLeftOpenDoesNotHoldTheReaderBack() {
        var progress = started()
        for c in [1, 3, 4] { progress.chapterFinished(ch("GEN", c), plans: [tenDays], at: at(day: c)) }
        var status = progress.status(of: tenDays)!
        #expect(status.currentDay == 5)
        #expect(status.firstOpenDay == 2)
        #expect(status.openDaysBehind == [2])
        // Reading on keeps counting from where the reader is...
        for c in 5...10 { progress.chapterFinished(ch("GEN", c), plans: [tenDays], at: at(day: c)) }
        status = progress.status(of: tenDays)!
        #expect(status.finishedReadings == 9)
        #expect(status.currentDay == 2)     // only the open day is left
        // ...and the open day is filled when its chapter is read.
        progress.chapterFinished(ch("GEN", 2), plans: [tenDays], at: at(day: 11))
        status = progress.status(of: tenDays)!
        #expect(status.isFinished)
        #expect(status.currentDay == nil)
        #expect(status.finishedOn == at(day: 11))
    }

    @Test func listeningAndReadingCountTheSame() {
        // The app reports a chapter heard to its end the same way: no separate path.
        var read = started(), heard = started()
        read.chapterFinished(ch("GEN", 1), plans: [tenDays], at: at(day: 0))
        heard.chapterFinished(ch("GEN", 1), throughVerse: nil, plans: [tenDays], at: at(day: 0))
        #expect(read == heard)
    }

    @Test func partsOfAChapterNeedTheirVerses() {
        let psalm = plan([["PSA 119:1-24"], ["PSA 119:25-48"], ["PSA 119:49-72"]])
        var progress = started(psalm)
        progress.chapterFinished(ch("PSA", 119), throughVerse: 20, plans: [psalm], at: at(day: 0))
        #expect(!progress.status(of: psalm)!.isDone(day: 1))
        progress.chapterFinished(ch("PSA", 119), throughVerse: 24, plans: [psalm], at: at(day: 0))
        #expect(progress.status(of: psalm)!.isDone(day: 1))
        #expect(!progress.status(of: psalm)!.isDone(day: 2))
        // The whole psalm read: every portion in reach is done.
        progress.chapterFinished(ch("PSA", 119), plans: [psalm], at: at(day: 1))
        #expect(progress.status(of: psalm)!.isFinished)
        // A whole-chapter part is not finished by reading only part of the chapter.
        var whole = started()
        whole.chapterFinished(ch("GEN", 1), throughVerse: 10, plans: [tenDays], at: at(day: 0))
        #expect(whole.status(of: tenDays)!.finishedReadings == 0)
    }

    @Test func aPartReadTwiceInThePlanIsTickedWhereTheReaderIs() {
        // Psalm 1 comes on day 1 and again on day 20.
        let twice = plan((1...20).map { $0 == 1 || $0 == 20 ? ["PSA 1"] : ["GEN \($0)"] })
        var progress = started(twice)
        for d in 1...19 {
            progress.setReading(true, plan: twice, day: d, reading: 0, at: at(day: d))
        }
        progress.chapterFinished(ch("PSA", 1), plans: [twice], at: at(day: 20))
        let status = progress.status(of: twice)!
        #expect(status.isFinished)
        #expect(progress.enrollment("test")!.marks.contains { $0.part == "PSA 1" && $0.n == 2 })
    }

    @Test func mcheyneTicksThisWeeksPsalmNotTheOneMonthsAway() {
        let m = englishPlans.plan("mcheyne")!
        var progress = PlanProgress()
        // Joined on July 1 (day 182): Psalms 126-128 that day, and again in December.
        progress.start(m, firstDay: 182, at: at(day: 0))
        progress.chapterFinished(ch("PSA", 127), plans: [m], at: at(day: 0))
        let marks = progress.enrollment("mcheyne")!.marks
        #expect(marks.map(\.slot) == [PlanSlot(part: "PSA 127", n: 1)])
        let status = progress.status(of: m)!
        #expect(status.isDone(day: 182, reading: 1, part: 1))
        #expect(!status.isDone(day: 182, reading: 1))
    }

    @Test func aRunCanBeginPartWayAndGoRound() {
        var progress = started(firstDay: 9)
        var status = progress.status(of: tenDays)!
        #expect(status.runOrder == [9, 10, 1, 2, 3, 4, 5, 6, 7, 8])
        #expect(status.currentDay == 9)
        #expect(status.position(of: 1) == 3)
        for c in [9, 10] { progress.chapterFinished(ch("GEN", c), plans: [tenDays], at: at(day: 0)) }
        status = progress.status(of: tenDays)!
        #expect(status.currentDay == 1)
        #expect(status.calendarDay(now: at(day: 2), calendar: utc) == 1)
    }

    @Test func pausingStopsAutomaticTicksAndTheCalendar() {
        var progress = started()
        progress.pause("test", at: at(day: 1))
        progress.chapterFinished(ch("GEN", 1), plans: [tenDays], at: at(day: 2))
        #expect(progress.status(of: tenDays)!.finishedReadings == 0)
        // A tick by hand still works while paused.
        progress.setReading(true, plan: tenDays, day: 1, reading: 0, at: at(day: 2))
        #expect(progress.status(of: tenDays)!.isDone(day: 1))
        // Ten days paused: the calendar picks up where it stood.
        #expect(progress.status(of: tenDays)!.calendarDay(now: at(day: 11), calendar: utc) == 2)
        progress.resume("test", at: at(day: 11))
        let status = progress.status(of: tenDays)!
        #expect(!status.enrollment.isPaused)
        #expect(status.calendarDay(now: at(day: 11), calendar: utc) == 2)
        #expect(status.calendarDay(now: at(day: 12), calendar: utc) == 3)
    }

    @Test func aheadOfTheCalendarIsCounted() {
        var progress = started()
        for d in 1...3 { progress.setReading(true, plan: tenDays, day: d, reading: 0, at: at(day: 0)) }
        #expect(progress.status(of: tenDays)!.daysAhead(now: at(day: 0), calendar: utc) == 2)
        #expect(progress.status(of: tenDays)!.daysAhead(now: at(day: 5), calendar: utc) == 0)
    }

    @Test func restartAndDrop() {
        var progress = started()
        progress.setDay(true, plan: tenDays, day: 1, at: at(day: 0))
        progress.restart(tenDays, at: at(day: 3))
        #expect(progress.status(of: tenDays)!.finishedReadings == 0)
        #expect(progress.enrollment("test")!.started == at(day: 3))
        progress.drop("test", at: at(day: 4))
        #expect(progress.enrollment("test") == nil)
        #expect(progress.drops == [PlanDrop(plan: "test", date: at(day: 4))])
    }

    @Test func untickingTakesItBack() {
        var progress = started()
        progress.setReading(true, plan: tenDays, day: 2, reading: 0, at: at(day: 0))
        progress.setReading(false, plan: tenDays, day: 2, reading: 0, at: at(day: 1))
        let run = progress.enrollment("test")!
        #expect(run.marks.isEmpty)
        #expect(run.cleared == [PlanMark(part: "GEN 2", n: 1, date: at(day: 1))])
    }

    @Test func severalPlansAtOnce() {
        let gospels = englishPlans.plan("gospels30")!
        let m = englishPlans.plan("mcheyne")!
        var progress = PlanProgress()
        progress.start(gospels, at: at(day: 0))
        progress.start(m, at: at(day: 0))
        let changed = progress.chapterFinished(ch("MAT", 1), plans: [gospels, m], at: at(day: 0))
        #expect(changed == ["gospels30", "mcheyne"])
        #expect(progress.status(of: m)!.isDone(day: 1, reading: 1))
    }
}

@Suite struct PlanProgressFileTests {
    @Test func savesAndLoads() throws {
        let dir = Fixture.tempDirectory()
        #expect(PlanProgress.load(from: dir) == PlanProgress())
        var progress = PlanProgress()
        progress.start(tenDays, at: at(day: 0))
        progress.chapterFinished(ch("GEN", 1), plans: [tenDays], at: at(day: 0))
        progress.pause("test", at: at(day: 1))
        try progress.save(to: dir)
        #expect(PlanProgress.load(from: dir) == progress)
    }

    @Test func aDamagedEntryCostsOnlyThatEntry() throws {
        let dir = Fixture.tempDirectory()
        let json = #"""
        {"schemaVersion":1,"enrollments":[
          {"plan":"year","started":100,"marks":[{"part":"GEN 1","n":1,"date":100},{"part":"GEN 1","n":1,"date":101},{"part":"GEN 2","n":0,"date":1}],"futureField":true},
          {"started":5},
          {"plan":"nt90","started":"not a date"},
          {"plan":"gospels30","started":200,"firstDay":"x","pausedAt":"x"}
        ]}
        """#
        try Data(json.utf8).write(to: dir.appendingPathComponent(PlanProgress.fileName))
        let progress = PlanProgress.load(from: dir)
        #expect(progress.enrollments.map(\.plan) == ["year", "gospels30"])
        #expect(progress.enrollment("year")?.marks.map(\.slot) == [PlanSlot(part: "GEN 1", n: 1)])
        #expect(progress.enrollment("year")?.firstDay == 1)
        #expect(progress.enrollment("gospels30")?.isPaused == false)
        #expect(progress.drops.isEmpty)
    }

    @Test func aNewerFileIsSetAsideNotOverwritten() throws {
        let dir = Fixture.tempDirectory()
        let url = dir.appendingPathComponent(PlanProgress.fileName)
        try Data(#"{"schemaVersion":9,"enrollments":[]}"#.utf8).write(to: url)
        #expect(PlanProgress.load(from: dir) == PlanProgress())
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        #expect(names.contains { $0.hasPrefix("plan-progress.unreadable-") })
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }
}

@Suite struct PlanMergeTests {
    private func base() -> PlanProgress {
        var p = PlanProgress()
        p.start(tenDays, at: at(day: 0))
        return p
    }

    @Test func twoDevicesKeepEveryTick() {
        var phone = base(), pad = base()
        phone.chapterFinished(ch("GEN", 1), plans: [tenDays], at: at(day: 1))
        pad.chapterFinished(ch("GEN", 2), plans: [tenDays], at: at(day: 1, hour: 20))
        var a = phone, b = pad
        let aChanged = a.merge(pad)
        let bChanged = b.merge(phone)
        #expect(aChanged && bChanged)
        #expect(a == b)
        #expect(a.status(of: tenDays)!.finishedReadings == 2)
        let again = a.merge(b)
        #expect(!again)
    }

    @Test func aTickAndItsTakingBackAreSettledByDate() {
        var phone = base(), pad = base()
        phone.setReading(true, plan: tenDays, day: 1, reading: 0, at: at(day: 1))
        pad.merge(phone)
        pad.setReading(false, plan: tenDays, day: 1, reading: 0, at: at(day: 2))
        var a = phone, b = pad
        a.merge(pad)
        b.merge(phone)
        #expect(a == b)
        #expect(!a.status(of: tenDays)!.isDone(day: 1))
        // Ticked again later on the phone: the tick wins.
        phone.setReading(true, plan: tenDays, day: 1, reading: 0, at: at(day: 3))
        a.merge(phone)
        #expect(a.status(of: tenDays)!.isDone(day: 1))
    }

    @Test func theLaterRunWinsAndADropRemovesOnlyOlderRuns() {
        var phone = base(), pad = base()
        phone.setDay(true, plan: tenDays, day: 1, at: at(day: 1))
        pad.restart(tenDays, at: at(day: 2))
        var a = phone
        a.merge(pad)
        #expect(a.enrollment("test")?.started == at(day: 2))
        #expect(a.status(of: tenDays)!.finishedReadings == 0)
        // Dropped on the phone after the pad's restart: gone on both.
        phone.drop("test", at: at(day: 3))
        var b = pad
        b.merge(phone)
        #expect(b.enrollment("test") == nil)
        // Started again after the drop: back.
        var c = b
        c.start(tenDays, at: at(day: 4))
        var d = phone
        d.merge(c)
        #expect(d.enrollment("test")?.started == at(day: 4))
    }

    @Test func pauseComesFromTheCopyChangedLast() {
        var phone = base(), pad = base()
        phone.pause("test", at: at(day: 1))
        pad.pause("test", at: at(day: 2))
        pad.resume("test", at: at(day: 3))
        var a = phone, b = pad
        a.merge(pad)
        b.merge(phone)
        #expect(a == b)
        #expect(a.enrollment("test")?.isPaused == false)
    }
}
