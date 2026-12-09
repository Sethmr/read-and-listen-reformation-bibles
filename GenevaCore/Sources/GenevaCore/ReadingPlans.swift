import Foundation

// Reading plans: the plans themselves (bundled data, `reading-plans.json`, written for each
// edition by tools/build_plans.py) and how a day's reading is written out. What the reader has
// done is in PlanProgress.swift. The format and the reasons are in docs/READING_PLANS.md.

/// One piece of a day's reading: a whole chapter ("GEN 1") or verses of one chapter
/// ("PSA 119:1-24"). Its `key` is how the plan file and the saved progress name it.
public struct PlanPart: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let book: String
    public let chapter: Int
    /// nil for the whole chapter.
    public let verses: ClosedRange<Int>?

    public init(book: String, chapter: Int, verses: ClosedRange<Int>? = nil) {
        self.book = book
        self.chapter = chapter
        self.verses = verses
    }

    /// Reads "GEN 1" or "PSA 119:1-24". nil for anything else.
    public init?(key: String) {
        let halves = key.split(separator: " ", omittingEmptySubsequences: false)
        guard halves.count == 2, !halves[0].isEmpty else { return nil }
        let place = halves[1].split(separator: ":", omittingEmptySubsequences: false)
        guard let chapter = Int(place[0]), chapter > 0 else { return nil }
        var verses: ClosedRange<Int>?
        if place.count == 2 {
            let span = place[1].split(separator: "-", omittingEmptySubsequences: false)
            guard span.count == 2, let first = Int(span[0]), let last = Int(span[1]),
                  first > 0, first <= last else { return nil }
            verses = first...last
        } else if place.count != 1 {
            return nil
        }
        self.init(book: String(halves[0]), chapter: chapter, verses: verses)
    }

    public var key: String {
        guard let verses else { return "\(book) \(chapter)" }
        return "\(book) \(chapter):\(verses.lowerBound)-\(verses.upperBound)"
    }

    public var description: String { key }
    public var chapterRef: ChapterRef { ChapterRef(book: book, chapter: chapter) }

    /// Whether reading `chapter` to its end (`throughVerse` nil), or up to `throughVerse`,
    /// finishes this part. A whole-chapter part needs the chapter's end.
    public func isFinished(by chapter: ChapterRef, throughVerse: Int?) -> Bool {
        guard chapter == chapterRef else { return false }
        guard let throughVerse else { return true }
        guard let verses else { return false }
        return throughVerse >= verses.upperBound
    }

    public static func < (a: PlanPart, b: PlanPart) -> Bool {
        if a.chapterRef != b.chapterRef { return a.chapterRef < b.chapterRef }
        return (a.verses?.lowerBound ?? 0) < (b.verses?.lowerBound ?? 0)
    }
}

/// One reading of a day: the parts of one book read together ("Exodus 11:1-12:21").
public struct PlanReading: Hashable, Sendable {
    public let parts: [PlanPart]
    public init(parts: [PlanPart]) { self.parts = parts }
    public var book: String { parts.first?.book ?? "" }
    /// Where to open the reader for this reading.
    public var start: VerseRef {
        let first = parts.first ?? PlanPart(book: "GEN", chapter: 1)
        return VerseRef(book: first.book, chapter: first.chapter, verse: first.verses?.lowerBound ?? 1)
    }
}

public struct PlanDay: Hashable, Sendable {
    public let readings: [PlanReading]
    public init(readings: [PlanReading]) { self.readings = readings }
    public var parts: [PlanPart] { readings.flatMap(\.parts) }
}

/// One reading plan: a fixed list of days.
public struct ReadingPlan: Hashable, Sendable, Identifiable {
    /// "year", "nt90", "psalms-proverbs", "gospels30", "mcheyne". See `ReadingPlan.known`.
    public let id: String
    /// Changes when the plan's days change (a rebuilt data file). Saved with the reader's
    /// progress for diagnostics only: progress is kept by part, so it outlives a rebuild.
    public let revision: String
    /// Day 1 is `days[0]`.
    public let days: [PlanDay]

    public init(id: String, revision: String, days: [PlanDay]) {
        self.id = id
        self.revision = revision
        self.days = days
    }

    public var dayCount: Int { days.count }

    /// The day (1-based), or nil outside the plan.
    public func day(_ number: Int) -> PlanDay? {
        days.indices.contains(number - 1) ? days[number - 1] : nil
    }

    /// The plans this version knows how to name, in the order to offer them.
    public static let known = ["year", "nt90", "psalms-proverbs", "gospels30", "mcheyne"]

    /// The plan's name in the app's language. An id this version does not know (a newer data
    /// file) reads as itself.
    public var displayName: String {
        switch id {
        case "year": phrase("The whole Bible in a year")
        case "nt90": phrase("The New Testament in 90 days")
        case "psalms-proverbs": phrase("Psalms and Proverbs in a month")
        case "gospels30": phrase("The four Gospels in 30 days")
        case "mcheyne": phrase("M'Cheyne's calendar")
        default: id
        }
    }

    /// One line under the name.
    public var summary: String {
        switch id {
        case "year": phrase("From Genesis to Revelation, a few chapters a day.")
        case "nt90": phrase("Matthew to Revelation in three months.")
        case "psalms-proverbs": phrase("A few psalms and a chapter of Proverbs each day.")
        case "gospels30": phrase("Matthew, Mark, Luke and John in a month.")
        case "mcheyne": phrase("Robert Murray M'Cheyne's plan of 1842: four readings a day, the Old Testament once and the New Testament and Psalms twice in a year.")
        default: ""
        }
    }

    /// M'Cheyne's calendar is laid out on the months: day 1 is January 1 and day 365 is
    /// December 31. The plan day for a date, so a reader can start on today's readings; February
    /// 29 has no readings of its own and gives February 28's. nil for the other plans.
    public func calendarDay(for date: Date, calendar: Calendar) -> Int? {
        guard id == "mcheyne", dayCount == 365 else { return nil }
        let parts = calendar.dateComponents([.month, .day], from: date)
        guard let month = parts.month, let day = parts.day else { return nil }
        let before = [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334]
        return before[month - 1] + min(day, month == 2 ? 28 : 31)
    }
}

/// Every plan of the edition, as bundled.
public struct ReadingPlanCatalog: Sendable {
    public static let fileName = "reading-plans.json"
    public static let currentSchemaVersion = 1

    public let edition: String
    public let plans: [ReadingPlan]

    public init(edition: String, plans: [ReadingPlan]) {
        self.edition = edition
        self.plans = plans
    }

    public func plan(_ id: String) -> ReadingPlan? { plans.first { $0.id == id } }

    /// Reads `reading-plans.json` from a directory (the app bundle's resources). nil when the file
    /// is missing, is of a newer schema, or does not read: the app then offers no plans.
    public static func load(from directory: URL) -> ReadingPlanCatalog? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent(fileName)) else { return nil }
        return decode(data)
    }

    public static func decode(_ data: Data) -> ReadingPlanCatalog? {
        struct File: Decodable {
            struct Plan: Decodable {
                let id: String
                let revision: String
                let days: [[[String]]]
            }
            let schemaVersion: Int
            let edition: String
            let plans: [Plan]
        }
        guard let file = try? JSONDecoder().decode(File.self, from: data),
              file.schemaVersion <= currentSchemaVersion else { return nil }
        var plans: [ReadingPlan] = []
        for plan in file.plans {
            var days: [PlanDay] = []
            for day in plan.days {
                let readings = day.map { keys in PlanReading(parts: keys.compactMap(PlanPart.init(key:))) }
                // A part this version cannot read makes the plan unusable, not the app.
                guard readings.allSatisfy({ !$0.parts.isEmpty }),
                      readings.map(\.parts.count) == day.map(\.count) else { days = []; break }
                days.append(PlanDay(readings: readings))
            }
            if !days.isEmpty { plans.append(ReadingPlan(id: plan.id, revision: plan.revision, days: days)) }
        }
        return ReadingPlanCatalog(edition: file.edition, plans: plans)
    }
}

// MARK: - Writing a reading out

extension PlanReading {
    /// "Genesis 1–3", "Psalm 119:1–24", "Exodus 11:1–12:21", "Jeremiah 36, 45". Pieces that
    /// touch are joined; `book` gives the edition's names and verse counts.
    public func format(books: (String) -> BookInfo?) -> String {
        guard let first = parts.first else { return "" }
        let info = books(first.book)
        func last(of chapter: Int) -> Int? {
            guard let counts = info?.verseCounts, counts.indices.contains(chapter - 1) else { return nil }
            return counts[chapter - 1]
        }
        // A run: from (chapter, verse) to (chapter, verse); a nil verse is the chapter's edge.
        struct Run { var c1: Int; var v1: Int?; var c2: Int; var v2: Int? }
        var runs: [Run] = []
        for part in parts {
            let v1 = part.verses.map { $0.lowerBound == 1 ? nil : $0.lowerBound } ?? nil
            let v2 = part.verses.map { $0.upperBound == last(of: part.chapter) ? nil : $0.upperBound } ?? nil
            if var run = runs.last, run.v2 == nil, part.chapter == run.c2 + 1, v1 == nil {
                run.c2 = part.chapter
                run.v2 = v2
                runs[runs.count - 1] = run
            } else {
                runs.append(Run(c1: part.chapter, v1: v1, c2: part.chapter, v2: v2))
            }
        }
        let pieces = runs.map { run -> String in
            if run.v1 == nil, run.v2 == nil {
                return run.c1 == run.c2 ? "\(run.c1)" : "\(run.c1)–\(run.c2)"
            }
            let v1 = run.v1 ?? 1
            let v2 = run.v2 ?? last(of: run.c2) ?? 0
            return run.c1 == run.c2 ? "\(run.c1):\(v1)–\(v2)" : "\(run.c1):\(v1)–\(run.c2):\(v2)"
        }
        let oneChapter = runs.count == 1 && runs[0].c1 == runs[0].c2
        // A book of one chapter is named alone: "Jude", not "Jude 1".
        if oneChapter, info?.chapterCount == 1, runs[0].v1 == nil, runs[0].v2 == nil { return info?.name ?? first.book }
        let name = oneChapter ? (info?.chapterTitleName ?? first.book) : (info?.name ?? first.book)
        return "\(name) \(pieces.joined(separator: ", "))"
    }
}

extension PlanDay {
    /// The day's readings, each written out, joined with "; ".
    public func format(books: (String) -> BookInfo?) -> String {
        readings.map { $0.format(books: books) }.joined(separator: "; ")
    }
}
