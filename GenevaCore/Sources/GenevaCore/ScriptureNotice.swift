import Foundation

// Scripture notifications (docs/REMINDERS.md, "Scripture notifications"): a verse sent to the
// reader every day at a time, on chosen weekdays at a time, or every so often through the waking
// hours. Platform-neutral: the iOS app schedules what `ScriptureSchedule.plan` returns, and a
// watch or Android port can do the same. Nothing here touches the notification system.

/// The reader's choice, kept in `settings.json` with the other reading settings (on the device,
/// not in iCloud), with the little state that keeps verses from repeating.
public struct ScriptureNotice: Codable, Equatable, Sendable {
    public enum Source: String, Codable, Sendable, CaseIterable, Identifiable {
        /// `CuratedVerses`, shuffled; none repeats until all have come.
        case curated
        /// Any verse that reads on its own (`ScripturePicker.standsAlone`).
        case anywhere
        public var id: String { rawValue }
    }

    public enum Cadence: String, Codable, Sendable, CaseIterable, Identifiable {
        /// Every day at `minutes`.
        case daily
        /// On `weekdays` at `minutes`.
        case weekdays
        /// Every `intervalMinutes` from `windowStart` to `windowEnd`, every day.
        case interval
        public var id: String { rawValue }
    }

    /// The intervals offered: no shorter than 30 minutes.
    public static let intervalChoices = [30, 60, 120, 180, 240, 360, 480, 720]
    public static let defaultMinutes = 8 * 60
    public static let defaultWindow = (start: 8 * 60, end: 21 * 60)

    public var isOn = false
    public var source: Source = .curated
    public var cadence: Cadence = .daily
    /// Time of day for `.daily` and `.weekdays`, in minutes after midnight.
    public var minutes = ScriptureNotice.defaultMinutes { didSet { minutes = Self.clampDay(minutes) } }
    /// Calendar weekdays (1 Sunday ... 7 Saturday) for `.weekdays`.
    public var weekdays: Set<Int> = StudyReminder.allWeekdays {
        didSet { weekdays = weekdays.filter(StudyReminder.allWeekdays.contains) }
    }
    /// For `.interval`: one of `intervalChoices`.
    public var intervalMinutes = 180 { didSet { intervalMinutes = Self.clampInterval(intervalMinutes) } }
    /// For `.interval`: the waking hours, in minutes after midnight. The first verse comes at the
    /// start, the last no later than the end.
    public var windowStart = ScriptureNotice.defaultWindow.start { didSet { windowStart = Self.clampDay(windowStart) } }
    public var windowEnd = ScriptureNotice.defaultWindow.end { didSet { windowEnd = Self.clampDay(windowEnd) } }

    /// The shuffle: `seed` picks the order of the curated list (and the verses from anywhere);
    /// `position` is the sequence number of the next verse to send after `positionDate`. Set by
    /// `ScriptureSchedule.plan`; 0 seed means "not chosen yet".
    public var seed: UInt64 = 0
    public var position = 0
    public var positionDate: Date?

    public init() {}

    static func clampDay(_ minutes: Int) -> Int { min(max(minutes, 0), 24 * 60 - 1) }
    static func clampInterval(_ minutes: Int) -> Int {
        intervalChoices.first { $0 >= minutes } ?? intervalChoices.last!
    }

    // Missing keys take their defaults, so an older settings file loads with it off.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ScriptureNotice()
        isOn = (try? c.decodeIfPresent(Bool.self, forKey: .isOn)) ?? d.isOn
        source = (try? c.decodeIfPresent(Source.self, forKey: .source)) ?? d.source
        cadence = (try? c.decodeIfPresent(Cadence.self, forKey: .cadence)) ?? d.cadence
        minutes = Self.clampDay((try? c.decodeIfPresent(Int.self, forKey: .minutes)) ?? d.minutes)
        weekdays = Set((try? c.decodeIfPresent([Int].self, forKey: .weekdays)) ?? Array(d.weekdays))
            .filter(StudyReminder.allWeekdays.contains)
        intervalMinutes = Self.clampInterval((try? c.decodeIfPresent(Int.self, forKey: .intervalMinutes)) ?? d.intervalMinutes)
        windowStart = Self.clampDay((try? c.decodeIfPresent(Int.self, forKey: .windowStart)) ?? d.windowStart)
        windowEnd = Self.clampDay((try? c.decodeIfPresent(Int.self, forKey: .windowEnd)) ?? d.windowEnd)
        seed = (try? c.decodeIfPresent(UInt64.self, forKey: .seed)) ?? d.seed
        position = max((try? c.decodeIfPresent(Int.self, forKey: .position)) ?? d.position, 0)
        positionDate = try? c.decodeIfPresent(Date.self, forKey: .positionDate)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(isOn, forKey: .isOn)
        try c.encode(source, forKey: .source)
        try c.encode(cadence, forKey: .cadence)
        try c.encode(minutes, forKey: .minutes)
        try c.encode(weekdays.sorted(), forKey: .weekdays)
        try c.encode(intervalMinutes, forKey: .intervalMinutes)
        try c.encode(windowStart, forKey: .windowStart)
        try c.encode(windowEnd, forKey: .windowEnd)
        try c.encode(seed, forKey: .seed)
        try c.encode(position, forKey: .position)
        try c.encodeIfPresent(positionDate, forKey: .positionDate)
    }

    enum CodingKeys: String, CodingKey {
        case isOn, source, cadence, minutes, weekdays, intervalMinutes, windowStart, windowEnd, seed, position, positionDate
    }
}

// MARK: - When

/// One verse to schedule: when, and its place in the reader's sequence (which verse it is).
public struct ScheduledVerse: Hashable, Sendable {
    public let date: Date
    public let sequence: Int
}

public enum ScriptureSchedule {
    /// iOS keeps at most 64 pending local notifications for an app.
    public static let systemLimit = 64
    /// Room kept for the reminders and anything else the app schedules.
    public static let reserve = 4
    /// How far ahead `slots` looks before giving up (a choice with no day in it).
    static let horizonDays = 400

    /// The times of day (minutes after midnight) a verse comes on the day starting at `dayStart`.
    public static func times(on dayStart: Date, _ notice: ScriptureNotice, calendar: Calendar) -> [Int] {
        switch notice.cadence {
        case .daily:
            return [notice.minutes]
        case .weekdays:
            return notice.weekdays.contains(calendar.component(.weekday, from: dayStart)) ? [notice.minutes] : []
        case .interval:
            let end = max(notice.windowEnd, notice.windowStart)
            return Array(stride(from: notice.windowStart, through: end, by: notice.intervalMinutes))
        }
    }

    /// The next `limit` times strictly after `date`, in order.
    public static func slots(after date: Date, limit: Int, _ notice: ScriptureNotice, calendar: Calendar) -> [Date] {
        guard limit > 0 else { return [] }
        var out: [Date] = []
        let first = calendar.startOfDay(for: date)
        for ahead in 0..<horizonDays {
            guard let day = calendar.date(byAdding: .day, value: ahead, to: first) else { continue }
            for minutes in times(on: day, notice, calendar: calendar) {
                // Hour and minute on that day, so a day the clocks change keeps the clock time.
                guard let at = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day),
                      at > date else { continue }
                out.append(at)
                if out.count == limit { return out }
            }
        }
        return out
    }

    /// How many times fall in (`start`, `end`]: the verses sent between two schedulings.
    public static func count(after start: Date, through end: Date, _ notice: ScriptureNotice, calendar: Calendar) -> Int {
        guard end > start else { return 0 }
        var n = 0
        let first = calendar.startOfDay(for: start)
        for ahead in 0..<horizonDays {
            guard let day = calendar.date(byAdding: .day, value: ahead, to: first), day <= end else { break }
            for minutes in times(on: day, notice, calendar: calendar) {
                guard let at = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day) else { continue }
                if at > start && at <= end { n += 1 }
            }
        }
        return n
    }

    /// The verses to schedule now, a rolling window of at most `budget` (the pending notices left
    /// once the reminders are counted). Updates the reader's place in the sequence: every time
    /// that has passed since the last call was a verse sent, so the window starts after them and
    /// a verse already sent is not sent again. Calling it twice in a row gives the same verses.
    /// Off: nothing, and the place is kept but not advanced while it is off.
    public static func plan(_ notice: inout ScriptureNotice, now: Date, budget: Int, calendar: Calendar) -> [ScheduledVerse] {
        guard notice.isOn else {
            notice.positionDate = nil
            return []
        }
        if notice.seed == 0 { notice.seed = UInt64.random(in: 1...UInt64.max) }
        if let since = notice.positionDate {
            notice.position += count(after: since, through: now, notice, calendar: calendar)
        }
        notice.positionDate = now
        let dates = slots(after: now, limit: min(max(budget, 0), systemLimit), notice, calendar: calendar)
        return dates.enumerated().map { ScheduledVerse(date: $1, sequence: notice.position + $0) }
    }

    /// The budget for verses when `others` notices of the app's own are pending (reminders).
    public static func budget(others: Int) -> Int { max(systemLimit - reserve - others, 0) }
}

// MARK: - Which verse

public enum ScripturePicker {
    /// The verse for a place in the sequence. nil only when the store has no verse that fits.
    public static func verse(for sequence: Int, _ notice: ScriptureNotice, store: BibleStore) -> VerseRef? {
        switch notice.source {
        case .curated:
            // Every reference is in every edition (ScriptureNoticeTests); the caller skips a
            // verse the store does not have rather than this loading every book to check.
            return curated(sequence: sequence, seed: notice.seed)
        case .anywhere:
            return anywhere(sequence: sequence, seed: notice.seed, store: store)
        }
    }

    /// The curated list in a shuffled order that changes each time round: sequences 0 to n-1 are
    /// every verse once, n to 2n-1 every verse once again in another order, and so on; a new
    /// round never starts with the verse the last one ended on.
    public static func curated(sequence: Int, seed: UInt64, list: [VerseRef] = CuratedVerses.all) -> VerseRef? {
        guard !list.isEmpty else { return nil }
        let n = list.count
        let round = max(sequence, 0) / n
        return list[order(round: round, count: n, seed: seed)[max(sequence, 0) % n]]
    }

    /// The order of round `round`: a seeded shuffle of 0..<count.
    static func order(round: Int, count: Int, seed: UInt64) -> [Int] {
        var order = shuffledIndices(count, seed: seed &+ UInt64(round) &* 0x9E37_79B9_7F4A_7C15)
        if round > 0, count > 1,
           order.first == shuffledIndices(count, seed: seed &+ UInt64(round - 1) &* 0x9E37_79B9_7F4A_7C15).last {
            order.swapAt(0, 1)
        }
        return order
    }

    /// 0..<count in a Fisher-Yates order drawn from `seed`. Written out rather than the standard
    /// library's `shuffled(using:)`, whose algorithm is not promised to stay the same, so every
    /// platform and every later build gives the reader the same order.
    static func shuffledIndices(_ count: Int, seed: UInt64) -> [Int] {
        var generator = SeededGenerator(seed: seed)
        var order = Array(0..<count)
        guard count > 1 else { return order }
        for i in stride(from: count - 1, to: 0, by: -1) {
            order.swapAt(i, generator.below(i + 1))
        }
        return order
    }

    /// A verse from anywhere in the Bible that reads on its own, the same one for the same
    /// sequence and seed. Every verse is equally likely to be tried; one that does not stand alone
    /// is passed over for another.
    public static func anywhere(sequence: Int, seed: UInt64, store: BibleStore, tries: Int = 400) -> VerseRef? {
        var generator = SeededGenerator(seed: seed ^ (UInt64(max(sequence, 0)) &* 0xD1B5_4A32_D192_ED03 &+ 1))
        let total = store.books.reduce(0) { $0 + $1.verseCounts.reduce(0, +) }
        guard total > 0 else { return nil }
        for _ in 0..<tries {
            var pick = generator.below(total)
            for book in store.books {
                let inBook = book.verseCounts.reduce(0, +)
                guard pick < inBook else { pick -= inBook; continue }
                for (index, count) in book.verseCounts.enumerated() {
                    guard pick < count else { pick -= count; continue }
                    guard let chapter = store.chapter(book: book.id, chapter: index + 1),
                          chapter.verses.indices.contains(pick) else { break }
                    let verse = chapter.verses[pick]
                    if standsAlone(verse.original) { return VerseRef(book: book.id, chapter: index + 1, verse: verse.n) }
                    break
                }
                break
            }
        }
        return nil
    }

    /// The rule for "anywhere": a verse that reads on its own. It has from 6 to 45 words, its
    /// first letter is a capital (it does not continue a sentence begun in the verse before), it
    /// ends a sentence (. ! or ?, before any closing quotation mark or bracket), so it does not
    /// run on into the next verse, and it does not open with a psalm's title or an acrostic's
    /// letter (`opensWithHeading`). Works for all four editions' punctuation (¿ ¡ « » ’ ”).
    public static func standsAlone(_ text: String) -> Bool {
        guard !opensWithHeading(text) else { return false }
        let words = text.split(whereSeparator: \.isWhitespace)
        guard (6...45).contains(words.count) else { return false }
        guard let first = text.first(where: \.isLetter), first.isUppercase else { return false }
        let closing = CharacterSet(charactersIn: "»”’\"')]\u{00A0}\u{202F} ").union(.whitespacesAndNewlines)
        let trimmed = text.unicodeScalars.reversed().drop { closing.contains($0) }
        guard let last = trimmed.first else { return false }
        return ".!?".unicodeScalars.contains(last)
    }

    /// Whether a verse's text opens with something a reader would not quote as the verse: a
    /// psalm's title kept inside verse 1 ("A Psalme of David.", "Psaume de David.", "Cantique de
    /// Mahaloth.") or the Hebrew letter of an acrostic ("BETH.", "He. Vau."). Geneva and Martin
    /// have both; Reina-Valera and Diodati keep their titles apart from the verses, so their
    /// Psalm 23:1 is clean. The curated list is checked with this too, and Android uses the same
    /// pattern; change them together.
    public static func opensWithHeading(_ text: String) -> Bool {
        heading.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    private static let heading = try! NSRegularExpression(pattern: """
        ^\\s*(?:(?:Aleph|Beth|Gimel|Daleth|He|Vau|Zain|Cheth|Heth|Teth|Jod|Iod|Caph|Lamed|Mem|Nun|Samech|Ain|\
        Pe|Tsade|Koph|Resh|Schin|Shin|Tau|Thau)\\.\\s+|A Psalme\\b|A song\\b|Psaume\\b|Cantique de\\b|Salmo de\\b|\
        Salmo di\\b|Cántico\\b|Al Vincitore\\b|Al Músico\\b)
        """, options: [.caseInsensitive])
}

/// SplitMix64: a small generator that gives the same numbers for the same seed on every platform,
/// so a verse chosen for a time is the same each time the window is scheduled again.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// A number in 0..<bound (the bias of a plain remainder is far too small to matter here).
    mutating func below(_ bound: Int) -> Int { Int(next() % UInt64(max(bound, 1))) }
}
