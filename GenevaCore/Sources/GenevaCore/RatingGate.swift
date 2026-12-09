import Foundation

/// What the rating prompt remembers between launches. It is saved in the reading-state file on
/// the device and nowhere else: never in the library that goes to iCloud.
public struct RatingRecord: Codable, Equatable, Sendable {
    /// When the app was first brought to the front with this record. nil before that.
    public var firstUse: Date?
    /// The chapters finished since the prompt was last asked for, each once, oldest first.
    /// Never more than `RatingGate.chaptersNeeded`.
    public var finished: [ChapterRef] = []
    /// The app version the prompt was last asked for in ("1.0.2").
    public var askedVersion: String?
    public var askedOn: Date?

    public init(firstUse: Date? = nil, finished: [ChapterRef] = [], askedVersion: String? = nil,
                askedOn: Date? = nil) {
        self.firstUse = firstUse
        self.finished = finished
        self.askedVersion = askedVersion
        self.askedOn = askedOn
    }

    /// A field that is missing or cannot be read is taken as never set, so a record written by
    /// another version of the app never stops the reading place beside it from loading.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        firstUse = try? c.decodeIfPresent(Date.self, forKey: .firstUse)
        let chapters = (try? c.decodeIfPresent([ChapterRef].self, forKey: .finished)) ?? []
        finished = Array(chapters.prefix(RatingGate.chaptersNeeded))
        askedVersion = try? c.decodeIfPresent(String.self, forKey: .askedVersion)
        askedOn = try? c.decodeIfPresent(Date.self, forKey: .askedOn)
    }
}

/// Decides when the app may ask for a rating with the system's prompt. Dates and chapters go
/// in and a yes or a no comes out; it reads no clock and touches no file.
///
/// The rule:
/// - Never in the first visit, and never in a visit that began on the day of the first use.
/// - Only after `chaptersNeeded` different chapters were finished: read to the end by turning
///   the page into the next chapter after at least `minimumReadingSeconds` in it, or heard to
///   the end by the narration running on into the next.
/// - Once for an app version, and never within `daysBetweenAsks` days of the last time.
///
/// A visit runs from the app coming to the front until it has been away for `sameVisitGap`;
/// a look at another app and back is the same visit. Nothing is counted outside a visit, so an
/// app that never calls `cameToFront` (a preview, a scripted debug launch) never asks.
public struct RatingGate: Sendable {
    /// One chapter may be a first look. Three, with a return on another day, is a reader who
    /// uses the app, and someone reading a chapter a day gets there in the first week.
    public static let chaptersNeeded = 3
    /// Leafing through to find a place is not reading: a chapter left sooner does not count.
    public static let minimumReadingSeconds: TimeInterval = 10
    /// Apple shows its prompt at most three times in 365 days; this spreads those out.
    public static let daysBetweenAsks = 120
    public static let sameVisitGap: TimeInterval = 30 * 60

    public private(set) var record: RatingRecord
    /// When the visit now open began. nil when none is open.
    public private(set) var visitBegan: Date?
    private var leftAt: Date?

    public init(record: RatingRecord = RatingRecord()) {
        self.record = record
    }

    /// The app came to the front (a launch, or a return from the background).
    public mutating func cameToFront(at now: Date) {
        if record.firstUse == nil { record.firstUse = now }
        defer { leftAt = nil }
        if visitBegan != nil {
            // Never away (Control Centre, a call sheet), or back within the gap: the same
            // visit. A clock set back reads as back at once.
            guard let leftAt, now.timeIntervalSince(leftAt) >= Self.sameVisitGap else { return }
        }
        visitBegan = now
    }

    /// The app went to the background.
    public mutating func wentAway(at now: Date) {
        guard visitBegan != nil else { return }
        leftAt = now
    }

    /// The page was turned by hand from `chapter` into the chapter after it, `seconds` after
    /// `chapter` was opened. Returns true when that counts as reading the chapter to its end.
    @discardableResult
    public mutating func chapterRead(_ chapter: ChapterRef, openFor seconds: TimeInterval) -> Bool {
        guard visitBegan != nil, seconds >= Self.minimumReadingSeconds else { return false }
        finish(chapter)
        return true
    }

    /// The narration played to the end of `chapter` and on into the next.
    public mutating func chapterHeard(_ chapter: ChapterRef) {
        guard visitBegan != nil else { return }
        finish(chapter)
    }

    private mutating func finish(_ chapter: ChapterRef) {
        guard record.finished.count < Self.chaptersNeeded, !record.finished.contains(chapter) else { return }
        record.finished.append(chapter)
    }

    /// Whether the prompt may be asked for now. The caller still has to pick a calm moment.
    public func mayAsk(version: String, now: Date, calendar: Calendar) -> Bool {
        guard let firstUse = record.firstUse, let visitBegan,
              record.finished.count >= Self.chaptersNeeded, record.askedVersion != version else { return false }
        guard calendar.startOfDay(for: visitBegan) > calendar.startOfDay(for: firstUse) else { return false }
        if let askedOn = record.askedOn {
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: askedOn),
                                               to: calendar.startOfDay(for: now)).day ?? 0
            if days < Self.daysBetweenAsks { return false }
        }
        return true
    }

    /// The prompt was asked for. Whether the system showed it is the system's own decision and
    /// the app is not told; either way this version does not ask again, and the next version
    /// asks only after `chaptersNeeded` more chapters.
    public mutating func asked(version: String, at now: Date) {
        record.askedVersion = version
        record.askedOn = now
        record.finished = []
    }
}
