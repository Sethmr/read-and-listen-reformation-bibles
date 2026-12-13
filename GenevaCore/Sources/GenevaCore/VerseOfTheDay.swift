import Foundation

/// One verse a day from the curated list the verse notifications draw on (`CuratedVerses`), the
/// same on every device and in every edition on a given date: the Apple Watch shows it in its app
/// and on the watch face. The days run in rounds as long as the list, each verse once a round
/// (`ScripturePicker.curated`, with a seed of its own, so it is not the notifications' order).
public enum VerseOfTheDay {
    /// Fixed, so two devices agree on the day's verse.
    static let seed: UInt64 = 0x5645_5253_4544_4159

    /// Days since 1 January 2001 by the calendar's own date, so a time zone change or a clock
    /// change moves the verse only when the date changes.
    public static func dayNumber(_ date: Date, calendar: Calendar = .current) -> Int {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = TimeZone(identifier: "UTC")!
        let day = gregorian.date(from: DateComponents(year: parts.year, month: parts.month, day: parts.day)) ?? date
        return Int((day.timeIntervalSinceReferenceDate / 86_400).rounded(.down))
    }

    /// The verse for the day of `date`.
    public static func verse(on date: Date, calendar: Calendar = .current, list: [VerseRef] = CuratedVerses.all) -> VerseRef? {
        ScripturePicker.curated(sequence: dayNumber(date, calendar: calendar), seed: seed, list: list)
    }
}

/// What the Apple Watch app keeps in the App Group for its watch-face widgets: the last summary
/// from the iPhone and the verses of the coming days with their words, so a widget needs no Bible
/// of its own (docs/APPLE_PLATFORMS.md).
public struct WatchFeed: Codable, Equatable, Sendable {
    public struct Day: Codable, Equatable, Sendable {
        /// The start of the day.
        public var date: Date
        public var ref: VerseRef
        /// "John 3:16", in the edition's language.
        public var title: String
        public var text: String

        public init(date: Date, ref: VerseRef, title: String, text: String) {
            self.date = date
            self.ref = ref
            self.title = title
            self.text = text
        }
    }

    public static let fileName = "watch-feed.json"
    /// Days written ahead: a widget keeps showing the right verse for this long without the app.
    public static let daysAhead = 21

    public var snapshot: WidgetSnapshot?
    /// When the snapshot came from the iPhone.
    public var received: Date?
    public var days: [Day]

    public init(snapshot: WidgetSnapshot?, received: Date?, days: [Day]) {
        self.snapshot = snapshot
        self.received = received
        self.days = days
    }

    /// The feed from `date` on: the verse of each day and its words from `store`.
    public static func make(snapshot: WidgetSnapshot?, received: Date?, from date: Date, calendar: Calendar = .current,
                            count: Int = daysAhead, store: BibleStore, modernLetters: Bool,
                            list: [VerseRef] = CuratedVerses.all) -> WatchFeed {
        var days: [Day] = []
        var day = calendar.startOfDay(for: date)
        for _ in 0..<count {
            if let ref = VerseOfTheDay.verse(on: day, calendar: calendar, list: list), let verse = store.verse(ref) {
                days.append(Day(date: day, ref: ref, title: store.format(ref), text: verse.text(modernLetters: modernLetters)))
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return WatchFeed(snapshot: snapshot, received: received, days: days)
    }

    /// The verse of the day of `date`, if the feed reaches it.
    public func day(for date: Date, calendar: Calendar = .current) -> Day? {
        days.first { calendar.isDate($0.date, inSameDayAs: date) }
    }

    /// Today's plan readings, only if the iPhone sent them that same day: a plan day from
    /// yesterday is not today's reading. nil with no plan, or one paused or finished.
    public func plan(on date: Date, calendar: Calendar = .current) -> WidgetPlan? {
        guard let received, calendar.isDate(received, inSameDayAs: date),
              let plan = snapshot?.plan, !plan.isPaused, !plan.isFinished else { return nil }
        return plan
    }

    public static func load(from directory: URL) -> WatchFeed? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent(fileName)) else { return nil }
        return try? JSONDecoder().decode(WatchFeed.self, from: data)
    }

    public func save(to directory: URL) throws {
        try JSONEncoder().encode(self).write(to: directory.appendingPathComponent(Self.fileName), options: .atomic)
    }

    /// The App Group the watch app and its widgets share: the iPhone app's own
    /// (`group.com.manugames.geneva`), from the watch app's or its widgets' bundle id.
    public static func appGroup(forBundleID bundleID: String) -> String {
        AppGroup.identifier(forBundleID: WatchLink.companionBundleID(of: AppGroup.appBundleID(from: bundleID)))
    }
}
