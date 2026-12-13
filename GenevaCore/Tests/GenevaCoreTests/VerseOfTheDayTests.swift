import Foundation
import Testing
@testable import GenevaCore

@Suite struct VerseOfTheDayTests {
    private static func calendar(_ zone: String) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: zone)!
        return c
    }

    private static func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 9, in calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    @Test func oneVerseAllDayInAnyTimeZone() {
        let ny = Self.calendar("America/New_York"), tokyo = Self.calendar("Asia/Tokyo")
        let morning = VerseOfTheDay.verse(on: Self.date(2026, 12, 10, 0, in: ny), calendar: ny)
        let night = VerseOfTheDay.verse(on: Self.date(2026, 12, 10, 23, in: ny), calendar: ny)
        #expect(morning != nil)
        #expect(morning == night)
        // The same date elsewhere gives the same verse: it follows the date, not the moment.
        #expect(VerseOfTheDay.verse(on: Self.date(2026, 12, 10, 12, in: tokyo), calendar: tokyo) == morning)
        #expect(VerseOfTheDay.verse(on: Self.date(2026, 12, 11, in: ny), calendar: ny) != morning)
    }

    @Test func aClockChangeDoesNotSkipADay() {
        let ny = Self.calendar("America/New_York")
        // Daylight saving ends on 1 November 2026 in New York.
        let days = (30...31).map { Self.date(2026, 10, $0, in: ny) } + (1...3).map { Self.date(2026, 11, $0, in: ny) }
        let numbers = days.map { VerseOfTheDay.dayNumber($0, calendar: ny) }
        #expect(zip(numbers, numbers.dropFirst()).allSatisfy { $1 == $0 + 1 })
    }

    @Test func everyCuratedVerseComesOnceARound() {
        let utc = Self.calendar("UTC")
        let n = CuratedVerses.all.count
        // A round of the shuffle starts on a day number that is a multiple of the list's length.
        let first = Self.date(2027, 1, 1, in: utc)
        let skip = (n - VerseOfTheDay.dayNumber(first, calendar: utc) % n) % n
        let start = utc.date(byAdding: .day, value: skip, to: first)!
        let verses = (0..<n).compactMap { VerseOfTheDay.verse(on: utc.date(byAdding: .day, value: $0, to: start)!, calendar: utc) }
        #expect(verses.count == n)
        #expect(Set(verses).count == n)
    }

    @Test func theFeedCarriesEachDaysWords() throws {
        let utc = Self.calendar("UTC")
        let list = [VerseRef(book: "GEN", chapter: 1, verse: 1), VerseRef(book: "GEN", chapter: 1, verse: 2),
                    VerseRef(book: "GEN", chapter: 1, verse: 3)]
        let now = Self.date(2026, 12, 10, 15, in: utc)
        let feed = WatchFeed.make(snapshot: nil, received: nil, from: now, calendar: utc, count: 3,
                                  store: Fixture.store, modernLetters: true, list: list)
        #expect(feed.days.count == 3)
        #expect(Set(feed.days.map(\.ref)) == Set(list))
        let today = try #require(feed.day(for: now, calendar: utc))
        #expect(today.date == utc.startOfDay(for: now))
        #expect(today.ref == VerseOfTheDay.verse(on: now, calendar: utc, list: list))
        #expect(today.text == Fixture.store.verse(today.ref)?.text(modernLetters: true))
        #expect(today.title.contains("1:"))
        #expect(feed.day(for: Self.date(2026, 12, 20, in: utc), calendar: utc) == nil)

        let dir = Fixture.tempDirectory()
        try feed.save(to: dir)
        #expect(WatchFeed.load(from: dir) == feed)
    }

    @Test func todaysPlanOnlyIfTheIPhoneSentItToday() {
        let utc = Self.calendar("UTC")
        let plan = WidgetPlan(id: "mcheyne", name: "M'Cheyne", dayTitle: "December 10",
                              readings: [WidgetReading(title: "John 2", start: VerseRef(book: "JHN", chapter: 2, verse: 1), done: false)],
                              finishedReadings: 0, totalReadings: 1460)
        let snapshot = WidgetSnapshot(edition: "Geneva", theme: "night",
                                      place: WidgetPlace(ref: VerseRef(book: "JHN", chapter: 1, verse: 1), title: "John 1:1",
                                                         chapterTitle: "John 1", excerpt: "In the beginning"),
                                      listening: nil, plan: plan)
        let received = Self.date(2026, 12, 10, 7, in: utc)
        let feed = WatchFeed(snapshot: snapshot, received: received, days: [])
        #expect(feed.plan(on: Self.date(2026, 12, 10, 22, in: utc), calendar: utc) == plan)
        #expect(feed.plan(on: Self.date(2026, 12, 11, 8, in: utc), calendar: utc) == nil)
        var paused = snapshot
        paused.plan?.isPaused = true
        #expect(WatchFeed(snapshot: paused, received: received, days: []).plan(on: received, calendar: utc) == nil)
    }

    @Test func theWatchSharesTheIPhonesAppGroup() {
        #expect(WatchFeed.appGroup(forBundleID: "com.manugames.geneva.watchkitapp") == "group.com.manugames.geneva")
        #expect(WatchFeed.appGroup(forBundleID: "com.manugames.martin.watchkitapp.widgets") == "group.com.manugames.martin")
    }

    @Test func aVerseNotificationSaysWhichVerse() {
        let ref = VerseRef(book: "1JN", chapter: 4, verse: 8)
        let info: [AnyHashable: Any] = WatchLink.notificationInfo(for: ref)
        #expect(WatchLink.verse(inNotification: info) == ref)
        #expect(WatchLink.verse(inNotification: ["plan": "mcheyne"]) == nil)
        #expect(WatchLink.verse(inNotification: ["verse": ["JHN", "x", "1"]]) == nil)
    }
}
