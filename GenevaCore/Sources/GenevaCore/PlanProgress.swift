import Foundation

// What a reader has done in their reading plans, and the rules that are kind to them:
// - Progress is the readings finished, never the calendar. A missed day is not shown as a
//   failure: the plan waits where the reader left it.
// - A chapter finished by reading or by listening counts the same; the app reports both.
// - A plan can be paused, restarted or dropped at any time.
// Saved on the device in `plan-progress.json`, apart from every existing file. How it
// travels through the reader's iCloud is in docs/READING_PLANS.md ("In the reader's iCloud").

/// One piece of a plan the reader has finished (or, in `PlanEnrollment.cleared`, took back).
public struct PlanMark: Codable, Hashable, Sendable {
    /// The part's key: "GEN 1", "PSA 119:1-24".
    public let part: String
    /// Which time the part comes in the plan, counted from 1 in day order. M'Cheyne's calendar
    /// reads each psalm twice in a year; the two are `n` 1 and 2.
    public let n: Int
    /// When it was finished (or taken back).
    public let date: Date

    public init(part: String, n: Int, date: Date) {
        self.part = part
        self.n = n
        self.date = date
    }

    public var slot: PlanSlot { PlanSlot(part: part, n: n) }
}

/// A part's place in a plan, without a date: what a mark marks.
public struct PlanSlot: Hashable, Comparable, Sendable {
    public let part: String
    public let n: Int
    public init(part: String, n: Int) {
        self.part = part
        self.n = n
    }
    public static func < (a: PlanSlot, b: PlanSlot) -> Bool { (a.part, a.n) < (b.part, b.n) }
}

/// One plan the reader is following.
public struct PlanEnrollment: Codable, Equatable, Sendable {
    public let plan: String
    /// The plan's revision when this run began (diagnostics only).
    public var revision: String
    /// When this run began. A restart is a new run with a new date; two copies of the same run
    /// (two devices) share it.
    public let started: Date
    /// The day the run began on (1-based). The days run from here to the end and round again
    /// from day 1, so a reader can join M'Cheyne's calendar on today's date.
    public var firstDay: Int
    /// The date the calendar is counted from: `started`, moved later by the time spent paused.
    public var scheduleFrom: Date
    /// Set while paused.
    public var pausedAt: Date?
    /// The last time `firstDay`, the pause or the revision changed (to merge two copies).
    public var stateChanged: Date
    /// What is finished, in `PlanSlot` order, one per slot.
    public private(set) var marks: [PlanMark]
    /// What was ticked and then taken back, in `PlanSlot` order, one per slot. Kept so another
    /// copy of the progress does not bring the tick back. At most `PlanProgress.clearedLimit`.
    public private(set) var cleared: [PlanMark]

    public init(plan: String, revision: String, started: Date, firstDay: Int = 1) {
        self.plan = plan
        self.revision = revision
        self.started = started
        self.firstDay = max(1, firstDay)
        self.scheduleFrom = started
        self.pausedAt = nil
        self.stateChanged = started
        self.marks = []
        self.cleared = []
    }

    public var isPaused: Bool { pausedAt != nil }

    /// Slots finished.
    public var done: Set<PlanSlot> { Set(marks.map(\.slot)) }

    mutating func mark(_ slots: [PlanSlot], at date: Date) {
        guard !slots.isEmpty else { return }
        let new = Set(slots)
        marks = (marks.filter { !new.contains($0.slot) } + slots.map { PlanMark(part: $0.part, n: $0.n, date: date) })
            .sorted { $0.slot < $1.slot }
        cleared.removeAll { new.contains($0.slot) }
    }

    mutating func clear(_ slots: [PlanSlot], at date: Date) {
        let gone = Set(slots).intersection(done)
        guard !gone.isEmpty else { return }
        marks.removeAll { gone.contains($0.slot) }
        cleared = (cleared.filter { !gone.contains($0.slot) } + gone.map { PlanMark(part: $0.part, n: $0.n, date: date) })
            .sorted { $0.slot < $1.slot }
        if cleared.count > PlanProgress.clearedLimit {
            cleared = Array(cleared.sorted { $0.date > $1.date }.prefix(PlanProgress.clearedLimit)).sorted { $0.slot < $1.slot }
        }
    }

    mutating func setMarks(_ marks: [PlanMark], cleared: [PlanMark]) {
        self.marks = marks.sorted { $0.slot < $1.slot }
        self.cleared = cleared.sorted { $0.slot < $1.slot }
    }

    /// A field that is missing or unreadable is taken as unset, so a file from another version
    /// still gives back what it can. `plan` and `started` are needed; without them the entry is
    /// skipped (see `PlanProgress.init(from:)`).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        plan = try c.decode(String.self, forKey: .plan)
        started = try c.decode(Date.self, forKey: .started)
        revision = (try? c.decodeIfPresent(String.self, forKey: .revision)) ?? ""
        firstDay = max(1, (try? c.decodeIfPresent(Int.self, forKey: .firstDay)) ?? 1)
        scheduleFrom = (try? c.decodeIfPresent(Date.self, forKey: .scheduleFrom)) ?? started
        pausedAt = try? c.decodeIfPresent(Date.self, forKey: .pausedAt)
        stateChanged = (try? c.decodeIfPresent(Date.self, forKey: .stateChanged)) ?? started
        func slots(_ key: CodingKeys) -> [PlanMark] {
            var seen = Set<PlanSlot>()
            return ((try? c.decodeIfPresent([PlanMark].self, forKey: key)) ?? [])
                .filter { $0.n > 0 && seen.insert($0.slot).inserted }
                .sorted { $0.slot < $1.slot }
        }
        let finished = slots(.marks)
        let ticked = Set(finished.map(\.slot))
        marks = finished
        cleared = slots(.cleared).filter { !ticked.contains($0.slot) }
    }

    enum CodingKeys: String, CodingKey {
        case plan, revision, started, firstDay, scheduleFrom, pausedAt, stateChanged, marks, cleared
    }
}

/// A plan the reader dropped, and when: kept so another copy of the progress does not bring the
/// run back.
public struct PlanDrop: Codable, Hashable, Sendable {
    public let plan: String
    public let date: Date
    public init(plan: String, date: Date) {
        self.plan = plan
        self.date = date
    }
}

/// Everything the reader has done in reading plans. A value type: the app owns the live copy
/// and saves it after each change.
public struct PlanProgress: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1
    public static let fileName = "plan-progress.json"
    /// A chapter finished away from the plan's current day still counts when it belongs to one
    /// of the next this many days (a reader a little ahead), or to a day left open behind.
    public static let lookAhead = 7
    public static let clearedLimit = 2000

    public var schemaVersion = PlanProgress.currentSchemaVersion
    /// The plans being followed, in the order they were started.
    public private(set) var enrollments: [PlanEnrollment] = []
    /// Dropped plans, the latest drop of each.
    public private(set) var drops: [PlanDrop] = []

    public init() {}

    public func enrollment(_ planID: String) -> PlanEnrollment? { enrollments.first { $0.plan == planID } }

    public func status(of plan: ReadingPlan) -> PlanStatus? {
        enrollment(plan.id).map { PlanStatus(plan: plan, enrollment: $0) }
    }

    // MARK: Starting, pausing, dropping

    /// Begins `plan` at `firstDay`. A plan already being followed begins again: its run and
    /// everything ticked in it are replaced (that is a restart).
    public mutating func start(_ plan: ReadingPlan, firstDay: Int = 1, at date: Date) {
        let day = (1...max(1, plan.dayCount)).contains(firstDay) ? firstDay : 1
        let run = PlanEnrollment(plan: plan.id, revision: plan.revision, started: date, firstDay: day)
        if let i = enrollments.firstIndex(where: { $0.plan == plan.id }) {
            enrollments[i] = run
        } else {
            enrollments.append(run)
        }
    }

    /// Begins the plan again from its first day (or `firstDay`), with nothing ticked.
    public mutating func restart(_ plan: ReadingPlan, firstDay: Int? = nil, at date: Date) {
        start(plan, firstDay: firstDay ?? enrollment(plan.id)?.firstDay ?? 1, at: date)
    }

    /// Stops following the plan and forgets its progress.
    public mutating func drop(_ planID: String, at date: Date) {
        guard enrollment(planID) != nil else { return }
        enrollments.removeAll { $0.plan == planID }
        drops = drops.filter { $0.plan != planID } + [PlanDrop(plan: planID, date: date)]
    }

    /// While paused a plan takes no automatic ticks and its calendar stands still.
    public mutating func pause(_ planID: String, at date: Date) {
        update(planID) { run in
            guard run.pausedAt == nil else { return }
            run.pausedAt = date
            run.stateChanged = date
        }
    }

    public mutating func resume(_ planID: String, at date: Date) {
        update(planID) { run in
            guard let pausedAt = run.pausedAt else { return }
            run.scheduleFrom = run.scheduleFrom.addingTimeInterval(max(0, date.timeIntervalSince(pausedAt)))
            run.pausedAt = nil
            run.stateChanged = date
        }
    }

    private mutating func update(_ planID: String, _ change: (inout PlanEnrollment) -> Void) {
        guard let i = enrollments.firstIndex(where: { $0.plan == planID }) else { return }
        change(&enrollments[i])
    }

    // MARK: Ticking

    /// The reader ticked (or unticked) a reading by hand. Works on any day, paused or not.
    public mutating func setReading(_ done: Bool, plan: ReadingPlan, day: Int, reading: Int, at date: Date) {
        guard let status = status(of: plan), let slots = status.slots(day: day, reading: reading) else { return }
        update(plan.id) { run in
            if done { run.mark(slots, at: date) } else { run.clear(slots, at: date) }
        }
    }

    /// Ticks one part of a reading that the narration of the day played to its end
    /// (`ListeningQueue`). `key` is the part as the queue named it: a plan rebuilt since, with
    /// another part there, ticks nothing. Like every automatic tick, nothing while paused.
    /// Returns true when it ticked.
    @discardableResult
    public mutating func partHeard(plan: ReadingPlan, day: Int, reading: Int, part: Int, key: String, at date: Date) -> Bool {
        guard let status = status(of: plan), !status.enrollment.isPaused,
              plan.day(day)?.readings[safe: reading]?.parts[safe: part]?.key == key,
              let slot = status.slots(day: day, reading: reading)?[safe: part],
              !status.enrollment.done.contains(slot) else { return false }
        update(plan.id) { $0.mark([slot], at: date) }
        return true
    }

    /// Ticks or unticks a whole day.
    public mutating func setDay(_ done: Bool, plan: ReadingPlan, day: Int, at date: Date) {
        guard let readings = plan.day(day)?.readings.indices else { return }
        for reading in readings { setReading(done, plan: plan, day: day, reading: reading, at: date) }
    }

    /// The reader finished `chapter`, by reading to its end or by listening to it, or (with
    /// `throughVerse`) read it up to that verse. Ticks the matching parts in every plan being
    /// followed and not paused: first in the reader's current day and the `lookAhead` days from
    /// it, else in a day left open behind it. Each part is ticked once (in M'Cheyne's calendar
    /// the psalm of this week, not the same psalm six months on). Returns the plans that changed.
    @discardableResult
    public mutating func chapterFinished(_ chapter: ChapterRef, throughVerse: Int? = nil,
                                         plans: [ReadingPlan], at date: Date) -> [String] {
        var changed: [String] = []
        for plan in plans {
            guard let run = enrollment(plan.id), !run.isPaused else { continue }
            let status = PlanStatus(plan: plan, enrollment: run)
            guard let slots = status.slotsFinished(by: chapter, throughVerse: throughVerse), !slots.isEmpty else { continue }
            update(plan.id) { $0.mark(slots, at: date) }
            changed.append(plan.id)
        }
        return changed
    }

    // MARK: Merging two copies (iCloud on iOS; Android's backup restores the file whole)

    /// Folds another copy of the progress into this one so nothing either holds is lost. For
    /// each plan the later run wins; two copies of one run keep every tick, a tick and its
    /// taking-back are settled by date, and the pause and first day come from the copy that
    /// changed them last. A drop removes a run that began before it. The result does not depend
    /// on which copy is merged into which. Returns true when this copy changed.
    @discardableResult
    public mutating func merge(_ other: PlanProgress) -> Bool {
        let before = self
        var latestDrop: [String: Date] = [:]
        for drop in drops + other.drops {
            latestDrop[drop.plan] = max(latestDrop[drop.plan] ?? .distantPast, drop.date)
        }
        let order = (enrollments + other.enrollments).map(\.plan)
        var seen = Set<String>()
        var merged: [PlanEnrollment] = []
        for planID in order where seen.insert(planID).inserted {
            let runs = (enrollments + other.enrollments).filter { $0.plan == planID }
            let latest = runs.map(\.started).max()!
            let same = runs.filter { $0.started == latest }
            var run = same.dropFirst().reduce(same[0]) { Self.combine($0, $1) }
            if let dropped = latestDrop[planID], dropped >= run.started { continue }
            run.setMarks(run.marks, cleared: run.cleared)
            merged.append(run)
        }
        // Keep the order the plans were first started in.
        enrollments = merged.sorted { $0.started != $1.started ? $0.started < $1.started : $0.plan < $1.plan }
        drops = latestDrop.map { PlanDrop(plan: $0.key, date: $0.value) }.sorted { $0.plan < $1.plan }
        return self != before
    }

    /// Keeps only the `limit` newest takings back of each run (for a copy that must fit iCloud).
    mutating func trimCleared(to limit: Int) {
        for i in enrollments.indices where enrollments[i].cleared.count > limit {
            let kept = Array(enrollments[i].cleared.sorted { $0.date > $1.date }.prefix(limit))
            enrollments[i].setMarks(enrollments[i].marks, cleared: kept)
        }
    }

    /// Two copies of the same run.
    static func combine(_ a: PlanEnrollment, _ b: PlanEnrollment) -> PlanEnrollment {
        // The state of the copy changed last; on a tie, a fixed rule so both sides agree.
        func key(_ e: PlanEnrollment) -> (Date, Int, Double, String) {
            (e.stateChanged, e.firstDay, e.pausedAt?.timeIntervalSinceReferenceDate ?? -1, e.revision)
        }
        var run = key(a) >= key(b) ? a : b
        var events: [PlanSlot: (date: Date, done: Bool)] = [:]
        for (mark, done) in a.marks.map({ ($0, true) }) + b.marks.map({ ($0, true) })
            + a.cleared.map({ ($0, false) }) + b.cleared.map({ ($0, false) }) {
            if let held = events[mark.slot] {
                // Newer wins; on the same date a tick wins over taking it back.
                if mark.date > held.date || (mark.date == held.date && done && !held.done) {
                    events[mark.slot] = (mark.date, done)
                }
            } else {
                events[mark.slot] = (mark.date, done)
            }
        }
        let marks = events.filter { $0.value.done }.map { PlanMark(part: $0.key.part, n: $0.key.n, date: $0.value.date) }
        let cleared = events.filter { !$0.value.done }.map { PlanMark(part: $0.key.part, n: $0.key.n, date: $0.value.date) }
        run.setMarks(marks, cleared: Array(cleared.sorted { $0.date > $1.date }.prefix(clearedLimit)))
        return run
    }

    // MARK: Files

    /// Reads `plan-progress.json`. Missing: no plans. Unreadable or of a newer schema: moved aside
    /// first (`plan-progress.unreadable-<date>.json`) so the next save cannot overwrite it, as
    /// the library is. Never throws.
    public static func load(from directory: URL) -> PlanProgress {
        JSONFile.load(directory.appendingPathComponent(fileName), accept: { $0.schemaVersion <= currentSchemaVersion })
            ?? PlanProgress()
    }

    public func save(to directory: URL) throws {
        try JSONFile.write(self, to: directory.appendingPathComponent(Self.fileName))
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let version = try c.decode(Int.self, forKey: .schemaVersion)
        // One unreadable entry costs that entry, not the file.
        var runs: [PlanEnrollment] = []
        if var list = try? c.nestedUnkeyedContainer(forKey: .enrollments) {
            while !list.isAtEnd {
                if let run = try? list.decode(PlanEnrollment.self) {
                    if !runs.contains(where: { $0.plan == run.plan }) { runs.append(run) }
                } else {
                    _ = try? list.decode(Skip.self)
                }
            }
        }
        enrollments = runs
        drops = (try? c.decodeIfPresent([PlanDrop].self, forKey: .drops)) ?? []
        // Older schemas would be migrated here; a newer one is refused by `load` before use.
        schemaVersion = max(version, Self.currentSchemaVersion)
    }

    enum CodingKeys: String, CodingKey {
        case schemaVersion, enrollments, drops
    }

    private struct Skip: Decodable {}
}

/// A plan and the reader's run of it, read together: what is done, where the reader is.
public struct PlanStatus: Sendable {
    public let plan: ReadingPlan
    public let enrollment: PlanEnrollment
    /// For each day, for each reading, the slots of its parts.
    private let slotsByDay: [[[PlanSlot]]]
    private let done: Set<PlanSlot>

    public init(plan: ReadingPlan, enrollment: PlanEnrollment) {
        self.plan = plan
        self.enrollment = enrollment
        var count: [String: Int] = [:]
        slotsByDay = plan.days.map { day in
            day.readings.map { reading in
                reading.parts.map { part in
                    count[part.key, default: 0] += 1
                    return PlanSlot(part: part.key, n: count[part.key]!)
                }
            }
        }
        done = enrollment.done
    }

    public var dayCount: Int { plan.dayCount }
    private var firstDay: Int { min(max(1, enrollment.firstDay), max(1, dayCount)) }

    func slots(day: Int, reading: Int) -> [PlanSlot]? {
        guard slotsByDay.indices.contains(day - 1), slotsByDay[day - 1].indices.contains(reading) else { return nil }
        return slotsByDay[day - 1][reading]
    }

    // MARK: Done

    public func isDone(day: Int, reading: Int) -> Bool {
        slots(day: day, reading: reading).map { $0.allSatisfy(done.contains) } ?? false
    }

    /// Whether one part of a reading is done (a reading of two chapters may be half done).
    public func isDone(day: Int, reading: Int, part: Int) -> Bool {
        guard let slots = slots(day: day, reading: reading), slots.indices.contains(part) else { return false }
        return done.contains(slots[part])
    }

    public func isDone(day: Int) -> Bool {
        guard slotsByDay.indices.contains(day - 1) else { return false }
        return slotsByDay[day - 1].allSatisfy { $0.allSatisfy(done.contains) }
    }

    /// Whether anything of the day is done.
    public func isStarted(day: Int) -> Bool {
        guard slotsByDay.indices.contains(day - 1) else { return false }
        return slotsByDay[day - 1].contains { $0.contains(where: done.contains) }
    }

    public var totalReadings: Int { slotsByDay.reduce(0) { $0 + $1.count } }
    public var finishedReadings: Int {
        slotsByDay.reduce(0) { $0 + $1.filter { $0.allSatisfy(done.contains) }.count }
    }
    public var finishedDays: Int { (1...max(1, dayCount)).filter(isDone(day:)).count }
    /// 0...1: readings finished out of all readings.
    public var fraction: Double { totalReadings == 0 ? 0 : Double(finishedReadings) / Double(totalReadings) }
    public var isFinished: Bool { dayCount > 0 && finishedReadings == totalReadings }
    /// When the last reading was ticked, once every reading is done.
    public var finishedOn: Date? { isFinished ? enrollment.marks.map(\.date).max() : nil }

    // MARK: Where the reader is

    /// The plan's days in the order this run reads them: from `firstDay` to the end, then from
    /// day 1 up to the day before `firstDay`.
    public var runOrder: [Int] {
        guard dayCount > 0 else { return [] }
        return Array(firstDay...dayCount) + Array(1..<firstDay)
    }

    /// Where `day` comes in this run, 1-based.
    public func position(of day: Int) -> Int {
        guard dayCount > 0 else { return 0 }
        return (day - firstDay + dayCount) % dayCount + 1
    }

    private func day(atPosition position: Int) -> Int { (firstDay - 1 + position - 1) % dayCount + 1 }

    /// The first day of the run with something left: the earliest open day. nil when finished.
    public var firstOpenDay: Int? { runOrder.first { !isDone(day: $0) } }

    /// The reader's day: the first day with something left at or after the furthest day they
    /// have ticked anything in. This is the "today" marker. It does not follow the calendar, and
    /// a day left open behind does not hold it back (the screen lists such days quietly as
    /// open, never as missed). With nothing ticked yet, the run's first day. nil when finished.
    public var currentDay: Int? {
        guard dayCount > 0 else { return nil }
        let furthest = runOrder.lastIndex(where: isStarted(day:)).map { $0 + 1 } ?? 1
        for position in furthest...dayCount where !isDone(day: day(atPosition: position)) {
            return day(atPosition: position)
        }
        return firstOpenDay
    }

    /// Days before the reader's day with something left, in run order.
    public var openDaysBehind: [Int] {
        guard let current = currentDay else { return [] }
        return runOrder.prefix(position(of: current) - 1).filter { !isDone(day: $0) }
    }

    /// The day the calendar has reached since the run began (time paused does not count). For
    /// a gentle "you are ahead" only: the screen never shows how far behind the calendar a
    /// reader is.
    public func calendarDay(now: Date, calendar: Calendar) -> Int? {
        guard dayCount > 0 else { return nil }
        let until = enrollment.pausedAt.map { min($0, now) } ?? now
        let elapsed = calendar.dateComponents([.day], from: calendar.startOfDay(for: enrollment.scheduleFrom),
                                              to: calendar.startOfDay(for: until)).day ?? 0
        return day(atPosition: min(max(0, elapsed), dayCount - 1) + 1)
    }

    /// How many days ahead of the calendar the reader is: 0 when on or behind it.
    public func daysAhead(now: Date, calendar: Calendar) -> Int {
        guard let today = calendarDay(now: now, calendar: calendar) else { return 0 }
        let reached = currentDay.map { position(of: $0) - 1 } ?? dayCount
        return max(0, reached - position(of: today))
    }

    // MARK: Automatic ticks

    /// The slots that finishing `chapter` (to its end, or through a verse) ticks: see
    /// `PlanProgress.chapterFinished`.
    func slotsFinished(by chapter: ChapterRef, throughVerse: Int?) -> [PlanSlot]? {
        guard let current = currentDay else { return nil }
        let start = position(of: current)
        let ahead = (start...min(dayCount, start + PlanProgress.lookAhead - 1)).map(day(atPosition:))
        let behind = runOrder.prefix(start - 1)
        var chosen: [String: PlanSlot] = [:]
        for days in [ahead, Array(behind)] {
            for d in days {
                for (r, reading) in plan.days[d - 1].readings.enumerated() {
                    for (p, part) in reading.parts.enumerated() where chosen[part.key] == nil {
                        let slot = slotsByDay[d - 1][r][p]
                        if !done.contains(slot), part.isFinished(by: chapter, throughVerse: throughVerse) {
                            chosen[part.key] = slot
                        }
                    }
                }
            }
        }
        return chosen.values.sorted()
    }
}
