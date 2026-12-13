import Foundation

/// Passages read aloud one after another: a reading plan's day ("Listen to these readings").
/// M'Cheyne's day of Genesis 1, Matthew 1, Ezra 1 and Acts 1 is four entries; the narration
/// plays each to its end and then goes to the start of the next, and the lock screen's next
/// and previous move between them. `ListeningModel` plays it; `AppModel` ticks each entry heard
/// out in the plan (docs/READING_PLANS.md, "Listening to a day").
///
/// Saved with the listening place, so play after a relaunch carries on through the same day.
public struct ListeningQueue: Codable, Equatable, Sendable {
    /// One part of the day: a chapter, or verses of one chapter.
    public struct Entry: Codable, Equatable, Sendable {
        /// The plan part's key: "GEN 1", "PSA 119:1-24".
        public let part: String
        /// Where the part is in the plan's day, to tick it.
        public let reading: Int
        public let partIndex: Int
        /// The first and last verse of the part as this edition numbers them.
        public let first: VerseRef
        public let last: VerseRef
        /// For the lock screen: "Genesis 1", "Psalm 119:1–24".
        public let title: String
        /// The whole chapter (nil `verses` in the plan), not a portion of it.
        public let wholeChapter: Bool

        public init(part: String, reading: Int, partIndex: Int, first: VerseRef, last: VerseRef,
                    title: String, wholeChapter: Bool) {
            self.part = part
            self.reading = reading
            self.partIndex = partIndex
            self.first = first
            self.last = last
            self.title = title
            self.wholeChapter = wholeChapter
        }

        public var chapter: ChapterRef { first.chapterRef }

        public func contains(_ ref: VerseRef) -> Bool {
            ref.chapterRef == chapter && ref.verse >= first.verse && ref.verse <= last.verse
        }
    }

    public let plan: String
    public let day: Int
    /// For the lock screen: "M'Cheyne's calendar, December 9".
    public let title: String
    public let entries: [Entry]
    /// The entry being heard.
    public internal(set) var index: Int

    public init(plan: String, day: Int, title: String, entries: [Entry], index: Int = 0) {
        self.plan = plan
        self.day = day
        self.title = title
        self.entries = entries
        self.index = min(max(0, index), max(0, entries.count - 1))
    }

    /// The day `day` of `plan` as a queue, from its first part. nil for a day that is not in the
    /// plan or has no part this edition's Bible holds.
    public init?(plan: ReadingPlan, day: Int, title: String, store: BibleStore) {
        guard let readings = plan.day(day)?.readings else { return nil }
        var entries: [Entry] = []
        for (r, reading) in readings.enumerated() {
            for (p, part) in reading.parts.enumerated() {
                guard store.book(part.book) != nil else { continue }
                let chapterFirst = store.firstVerse(of: part.chapterRef)
                let chapterLast = store.lastVerse(of: part.chapterRef)
                let first = part.verses.map { VerseRef(book: part.book, chapter: part.chapter, verse: $0.lowerBound) } ?? chapterFirst
                let last = part.verses.map { VerseRef(book: part.book, chapter: part.chapter, verse: min($0.upperBound, chapterLast.verse)) } ?? chapterLast
                let title = PlanReading(parts: [part]).format(books: store.book)
                entries.append(Entry(part: part.key, reading: r, partIndex: p, first: first, last: last,
                                     title: title, wholeChapter: part.verses == nil))
            }
        }
        guard !entries.isEmpty else { return nil }
        self.init(plan: plan.id, day: day, title: title, entries: entries)
    }

    public var current: Entry { entries[index] }
    public var hasNext: Bool { index + 1 < entries.count }
    public var hasPrevious: Bool { index > 0 }

    /// The entry holding `ref`, the current one first.
    public func entryIndex(of ref: VerseRef) -> Int? {
        if entries.indices.contains(index), entries[index].contains(ref) { return index }
        return entries.firstIndex { $0.contains(ref) }
    }

    /// The same queue standing on entry `i`.
    public func at(_ i: Int) -> ListeningQueue {
        ListeningQueue(plan: plan, day: day, title: title, entries: entries, index: i)
    }

    enum CodingKeys: String, CodingKey { case plan, day, title, entries, index }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        plan = try c.decode(String.self, forKey: .plan)
        day = try c.decode(Int.self, forKey: .day)
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        entries = try c.decode([Entry].self, forKey: .entries)
        guard !entries.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .entries, in: c, debugDescription: "empty queue")
        }
        index = min(max(0, (try? c.decodeIfPresent(Int.self, forKey: .index)) ?? 0), entries.count - 1)
    }
}
