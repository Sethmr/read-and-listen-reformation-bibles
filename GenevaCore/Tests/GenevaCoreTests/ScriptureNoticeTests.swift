import Foundation
import Testing
@testable import GenevaCore

/// Scripture notifications (docs/REMINDERS.md): when the verses come, the rolling window kept
/// under iOS's 64 pending notices, which verse each one is, and the curated list against all four
/// editions' data.
@Suite struct ScriptureNoticeTests {
    static let calendar = StudyReminderTests.calendar
    static func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { StudyReminderTests.date(day, hour, minute) }

    static func notice(_ cadence: ScriptureNotice.Cadence = .daily, minutes: Int = 8 * 60,
                       every interval: Int = 180, from start: Int = 8 * 60, until end: Int = 21 * 60,
                       weekdays: Set<Int> = StudyReminder.allWeekdays) -> ScriptureNotice {
        var n = ScriptureNotice()
        n.isOn = true
        n.cadence = cadence
        n.minutes = minutes
        n.intervalMinutes = interval
        n.windowStart = start
        n.windowEnd = end
        n.weekdays = weekdays
        n.seed = 42
        return n
    }

    func hours(_ dates: [Date]) -> [Int] { dates.map { Self.calendar.component(.hour, from: $0) } }

    // MARK: Saved with the settings

    @Test func offByDefaultAndAnOlderFileLoads() throws {
        #expect(ReaderSettings().scriptureNotice == ScriptureNotice())
        #expect(!ScriptureNotice().isOn)
        let old = try JSONDecoder().decode(ReaderSettings.self, from: Data(#"{"theme":"black"}"#.utf8))
        #expect(old.scriptureNotice == ScriptureNotice())
    }

    @Test func itIsSavedAndReadBack() throws {
        var settings = ReaderSettings()
        settings.scriptureNotice = Self.notice(.interval, every: 60)
        settings.scriptureNotice.position = 17
        settings.scriptureNotice.positionDate = Self.date(10, 9)
        let back = try JSONDecoder().decode(ReaderSettings.self, from: JSONEncoder().encode(settings))
        #expect(back.scriptureNotice == settings.scriptureNotice)
        #expect(back.layoutKey == ReaderSettings().layoutKey)
    }

    @Test func intervalsAreNeverShorterThanThirtyMinutes() throws {
        var n = ScriptureNotice()
        n.intervalMinutes = 5
        #expect(n.intervalMinutes == 30)
        n.intervalMinutes = 100
        #expect(n.intervalMinutes == 120)
        n.intervalMinutes = 10_000
        #expect(n.intervalMinutes == 720)
        let read = try JSONDecoder().decode(ScriptureNotice.self, from: Data(#"{"intervalMinutes":1,"position":-3}"#.utf8))
        #expect(read.intervalMinutes == 30)
        #expect(read.position == 0)
        #expect(ScriptureNotice.intervalChoices.allSatisfy { $0 >= 30 })
    }

    // MARK: When

    @Test func everyDayAtATime() {
        let dates = ScriptureSchedule.slots(after: Self.date(10, 9), limit: 3, Self.notice(minutes: 8 * 60 + 30), calendar: Self.calendar)
        #expect(dates == [Self.date(11, 8, 30), Self.date(12, 8, 30), Self.date(13, 8, 30)])
    }

    @Test func chosenWeekdays() {
        // Saturday and Sunday from Wednesday the 10th: the 13th, 14th, 20th.
        let dates = ScriptureSchedule.slots(after: Self.date(10, 6), limit: 3, Self.notice(.weekdays, weekdays: [1, 7]), calendar: Self.calendar)
        #expect(dates == [Self.date(13, 8), Self.date(14, 8), Self.date(20, 8)])
    }

    @Test func everyFewHoursWithinTheWakingHours() {
        let dates = ScriptureSchedule.slots(after: Self.date(10, 6), limit: 6, Self.notice(.interval), calendar: Self.calendar)
        #expect(hours(dates) == [8, 11, 14, 17, 20, 8])
        #expect(Self.calendar.component(.day, from: dates[5]) == 11)
    }

    @Test func everyThirtyMinutesIsTwentySevenADayAndTheWindowFitsTheBudget() {
        let n = Self.notice(.interval, every: 30)
        #expect(ScriptureSchedule.times(on: Self.date(10, 0), n, calendar: Self.calendar).count == 27)
        let budget = ScriptureSchedule.budget(others: 7)
        #expect(budget == 53)
        let dates = ScriptureSchedule.slots(after: Self.date(10, 6), limit: budget, n, calendar: Self.calendar)
        #expect(dates.count == 53)
        #expect(dates == dates.sorted())
        // 27 today and 26 tomorrow, then the app must top the window up.
        #expect(Self.calendar.component(.day, from: dates.last!) == 11)
        #expect(Self.calendar.component(.hour, from: dates.last!) == 20)
    }

    @Test func aWindowThatEndsBeforeItStartsSendsOneADay() {
        let n = Self.notice(.interval, from: 20 * 60, until: 9 * 60)
        #expect(ScriptureSchedule.times(on: Self.date(10, 0), n, calendar: Self.calendar) == [20 * 60])
    }

    @Test func noChosenDayMeansNothing() {
        #expect(ScriptureSchedule.slots(after: Self.date(10, 6), limit: 5, Self.notice(.weekdays, weekdays: []), calendar: Self.calendar).isEmpty)
    }

    @Test func theClockTimeHoldsWhenTheClocksGoForward() {
        let dates = ScriptureSchedule.slots(after: Self.date(13, 22), limit: 1, Self.notice(minutes: 9 * 60), calendar: Self.calendar)
        #expect(Self.calendar.dateComponents([.day, .hour], from: dates[0]).hour == 9)
    }

    @Test func theCountBetweenTwoMomentsMatchesTheSlots() {
        let n = Self.notice(.interval, every: 120)
        let start = Self.date(10, 9, 15), end = Self.date(12, 13, 0)
        let slots = ScriptureSchedule.slots(after: start, limit: 100, n, calendar: Self.calendar).filter { $0 <= end }
        #expect(ScriptureSchedule.count(after: start, through: end, n, calendar: Self.calendar) == slots.count)
        #expect(ScriptureSchedule.count(after: end, through: start, n, calendar: Self.calendar) == 0)
    }

    // MARK: The rolling window

    @Test func planningTwiceGivesTheSameVerses() {
        var n = Self.notice(.interval, every: 60)
        let first = ScriptureSchedule.plan(&n, now: Self.date(10, 9, 30), budget: 20, calendar: Self.calendar)
        let again = ScriptureSchedule.plan(&n, now: Self.date(10, 9, 31), budget: 20, calendar: Self.calendar)
        #expect(first == again)
        #expect(first.map(\.sequence) == Array(0..<20))
    }

    @Test func versesAlreadySentAreNotSentAgain() {
        var n = Self.notice(.interval, every: 60)
        let first = ScriptureSchedule.plan(&n, now: Self.date(10, 9, 30), budget: 20, calendar: Self.calendar)
        // Three hours later: the 10:00, 11:00 and 12:00 verses were sent.
        let later = ScriptureSchedule.plan(&n, now: Self.date(10, 12, 30), budget: 20, calendar: Self.calendar)
        #expect(later.first?.sequence == 3)
        #expect(later.first?.date == Self.date(10, 13))
        // The times both windows hold carry the same verse.
        let overlap = Set(first.map(\.date)).intersection(later.map(\.date))
        #expect(!overlap.isEmpty)
        for date in overlap {
            #expect(first.first { $0.date == date }?.sequence == later.first { $0.date == date }?.sequence)
        }
    }

    @Test func offSchedulesNothingAndDoesNotAdvanceWhileOff() {
        var n = Self.notice()
        _ = ScriptureSchedule.plan(&n, now: Self.date(10, 6), budget: 10, calendar: Self.calendar)
        n.isOn = false
        #expect(ScriptureSchedule.plan(&n, now: Self.date(15, 6), budget: 10, calendar: Self.calendar).isEmpty)
        n.isOn = true
        let back = ScriptureSchedule.plan(&n, now: Self.date(20, 6), budget: 10, calendar: Self.calendar)
        #expect(back.first?.sequence == 0)
    }

    @Test func aSeedIsChosenTheFirstTime() {
        var n = Self.notice()
        n.seed = 0
        _ = ScriptureSchedule.plan(&n, now: Self.date(10, 6), budget: 1, calendar: Self.calendar)
        #expect(n.seed != 0)
    }

    @Test func theBudgetLeavesRoomForTheReminders() {
        #expect(ScriptureSchedule.budget(others: 0) == 60)
        #expect(ScriptureSchedule.budget(others: 70) == 0)
        var n = Self.notice(.interval, every: 30)
        #expect(ScriptureSchedule.plan(&n, now: Self.date(10, 6), budget: 500, calendar: Self.calendar).count == 64)
    }

    // MARK: Which verse

    @Test func theCuratedListComesWholeBeforeAnyRepeats() {
        let list = CuratedVerses.all
        let firstRound = (0..<list.count).compactMap { ScripturePicker.curated(sequence: $0, seed: 7, list: list) }
        #expect(Set(firstRound).count == list.count)
        #expect(firstRound != list)  // shuffled
        let secondRound = (list.count..<(2 * list.count)).compactMap { ScripturePicker.curated(sequence: $0, seed: 7, list: list) }
        #expect(Set(secondRound).count == list.count)
        #expect(secondRound != firstRound)
        #expect(secondRound.first != firstRound.last)
    }

    @Test func theOrderIsTheSameForTheSameSeedAndDiffersForAnother() {
        let a = (0..<20).compactMap { ScripturePicker.curated(sequence: $0, seed: 99) }
        let b = (0..<20).compactMap { ScripturePicker.curated(sequence: $0, seed: 99) }
        let c = (0..<20).compactMap { ScripturePicker.curated(sequence: $0, seed: 100) }
        #expect(a == b)
        #expect(a != c)
        // Written out, not the standard library's shuffle: a known order for a known seed.
        #expect(ScripturePicker.shuffledIndices(5, seed: 1) == ScripturePicker.shuffledIndices(5, seed: 1))
        #expect(Set(ScripturePicker.shuffledIndices(100, seed: 3)) == Set(0..<100))
    }

    @Test func theRoundsNeverStartWithTheVerseTheLastEndedOn() {
        for seed in UInt64(1)...200 {
            let n = 3
            let end = ScripturePicker.order(round: 0, count: n, seed: seed).last
            #expect(ScripturePicker.order(round: 1, count: n, seed: seed).first != end)
        }
    }

    @Test(.enabled(if: ScriptureNoticeTests.stores["geneva"] != nil, "Geneva/Resources is not built"))
    func versesFromAnywhereStandAlone() throws {
        let store = try #require(Self.stores["geneva"])
        var seen = Set<VerseRef>()
        for sequence in 0..<30 {
            let ref = try #require(ScripturePicker.anywhere(sequence: sequence, seed: 5, store: store))
            let verse = try #require(store.verse(ref))
            #expect(ScripturePicker.standsAlone(verse.original), "\(ref): \(verse.original)")
            seen.insert(ref)
        }
        #expect(seen.count >= 28)
        #expect(Set(seen.map(\.book)).count > 10)
        #expect(ScripturePicker.anywhere(sequence: 3, seed: 5, store: store) == ScripturePicker.anywhere(sequence: 3, seed: 5, store: store))
    }

    @Test func aStoreWithNothingThatFitsGivesNoVerse() {
        // The test fixture's few verses: whatever it gives must still stand alone.
        let store = Fixture.store
        if let ref = ScripturePicker.anywhere(sequence: 0, seed: 1, store: store, tries: 50), let verse = store.verse(ref) {
            #expect(ScripturePicker.standsAlone(verse.original))
        }
    }

    @Test func theRuleForAVerseThatStandsAlone() {
        #expect(ScripturePicker.standsAlone("Jesus said unto him, I am the way, the truth, and the life."))
        #expect(ScripturePicker.standsAlone("¿Quién nos apartará del amor de Cristo? ¿tribulación, o angustia?"))
        #expect(ScripturePicker.standsAlone("Et Jésus leur dit : « Venez, et voyez. »"))
        #expect(!ScripturePicker.standsAlone("and the Lord said unto Moses, Go in unto Pharaoh."))   // mid-sentence
        #expect(!ScripturePicker.standsAlone("And God said, Let there be light: and there was light:")) // runs on
        #expect(!ScripturePicker.standsAlone("Jesus wept."))                                        // too short
        #expect(!ScripturePicker.standsAlone(String(repeating: "word ", count: 50) + "end."))       // too long
    }

    // MARK: The curated list in all four editions

    static let root: URL = SiblingExtensionsTests.root
    static let editions: [(String, String)] = [("geneva", "Geneva/Resources"), ("martin", "Editions/martin/Bundle"),
                                               ("reinavalera", "Editions/reinavalera/Bundle"), ("diodati", "Editions/diodati/Bundle")]
    static let stores: [String: BibleStore] = {
        var out: [String: BibleStore] = [:]
        for (id, path) in editions {
            let url = root.appendingPathComponent(path)
            if FileManager.default.fileExists(atPath: url.appendingPathComponent("bible-index.json").path) {
                out[id] = try? BibleStore(directory: url)
            }
        }
        return out
    }()

    @Test func theCuratedListHasNoDuplicatesAndIsInOrder() {
        let all = CuratedVerses.all
        #expect(all.count >= 365)
        #expect(Set(all).count == all.count)
        let order = Dictionary(uniqueKeysWithValues: (Self.stores["geneva"] ?? Fixture.store).books.enumerated().map { ($1.id, $0) })
        #expect(all == all.sorted { (order[$0.book] ?? 0, $0.chapter, $0.verse) < (order[$1.book] ?? 0, $1.chapter, $1.verse) })
    }

    @Test(.enabled(if: ScriptureNoticeTests.stores.count == 4, "the four editions' data is not all built"))
    func everyCuratedVerseIsTheSameVerseInAllFourEditions() throws {
        let stores = Self.stores
        for ref in CuratedVerses.all {
            var shares: [Double] = []
            var counts = Set<Int>()
            for (id, store) in stores {
                let chapter = try #require(store.chapter(ref.chapterRef), "\(ref) has no chapter in \(id)")
                let verse = try #require(chapter.verse(ref.verse), "\(ref) is not in \(id)")
                counts.insert(chapter.verses.count)
                // Words split on any space, the French no-break ones included.
                let words = chapter.verses.reduce(0) { $0 + $1.original.split(whereSeparator: \.isWhitespace).count }
                shares.append(Double(verse.original.split(whereSeparator: \.isWhitespace).count) / Double(max(words, 1)))
            }
            // The same numbering: the chapter has as many verses everywhere...
            #expect(counts.count == 1, "\(ref): the chapter's verse counts differ: \(counts)")
            // ...and the verse is about the same share of it (a title counted as verse 1 in one
            // edition would shift every verse after it).
            #expect((shares.max() ?? 0) / max(shares.min() ?? 1, 0.0001) <= 1.8, "\(ref): shares \(shares)")
        }
    }

    @Test func theRuleForAHeadingCatchesTitlesAndAcrosticLetters() {
        let heading = ScripturePicker.opensWithHeading
        #expect(heading("A Psalme of David. The Lord is my shepheard, I shall not want."))
        #expect(heading("Cantique de Mahaloth. J’élève mes yeux vers les montagnes."))
        #expect(heading("BETH. Wherewith shall a yong man redresse his waie?"))
        #expect(heading("He. Vau. Fais-moi marcher selon la vérité."))
        #expect(!heading("He healeth those that are broken in heart."))
        #expect(!heading("Chantez à l’Eternel un nouveau cantique ; vous toute la terre."))
        #expect(!heading("Praise ye the Lord. Praise ye the Lord because he is good."))
    }

    @Test(.enabled(if: ScriptureNoticeTests.stores.count == 4, "the four editions' data is not all built"))
    func noCuratedVerseOpensWithAPsalmTitleOrAnAcrosticLetter() throws {
        for ref in CuratedVerses.all {
            for (id, store) in Self.stores {
                let text = try #require(store.chapter(ref.chapterRef)?.verse(ref.verse)).original
                #expect(!ScripturePicker.opensWithHeading(text), "\(ref) opens with a heading in \(id): \(text.prefix(60))")
            }
        }
    }

    /// "Anywhere" skips a verse that opens with a title, edition by edition: Psalm 23:1 carries
    /// "A Psalme of David." in Geneva and "Psaume de David." in Martin, so it is never chosen
    /// there, while Reina-Valera's and Diodati's 23:1 and Reina-Valera's 106:1 are clean and stay.
    @Test(.enabled(if: ScriptureNoticeTests.stores.count == 4, "the four editions' data is not all built"))
    func anywhereNeverChoosesAVerseThatOpensWithATitle() throws {
        let psalm23 = VerseRef(book: "PSA", chapter: 23, verse: 1)
        let expected = ["geneva": false, "martin": false, "reinavalera": true, "diodati": true]
        for (id, store) in Self.stores {
            let text = try #require(store.verse(psalm23)).original
            #expect(ScripturePicker.standsAlone(text) == expected[id], "\(id) 23:1: \(text)")
        }
        let rv106 = try #require(Self.stores["reinavalera"]?.verse(VerseRef(book: "PSA", chapter: 106, verse: 1))).original
        #expect(ScripturePicker.standsAlone(rv106), "\(rv106)")
        // And across every psalm in every edition: whatever opens with a heading is never a candidate.
        for (id, store) in Self.stores {
            let book = try #require(store.books.first { $0.id == "PSA" })
            for chapter in 1...book.verseCounts.count {
                for verse in try #require(store.chapter(book: "PSA", chapter: chapter)).verses
                where ScripturePicker.opensWithHeading(verse.original) {
                    #expect(!ScripturePicker.standsAlone(verse.original), "\(id) PSA \(chapter):\(verse.n)")
                }
            }
        }
    }
}
