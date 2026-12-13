import Foundation

/// The optional study reminder (docs/REMINDERS.md): a notice on this device at one time of day,
/// every day or on the weekdays the reader chose. Off until the reader turns it on. Kept in
/// `settings.json` with the other reading settings, so it stays on this device (that file is not
/// synced to iCloud).
public struct StudyReminder: Codable, Equatable, Sendable {
    /// 7:00 in the morning, as for a reading plan's reminder.
    public static let defaultMinutes = 7 * 60
    /// Calendar weekdays: 1 is Sunday, 7 is Saturday (`Calendar.component(.weekday, …)`).
    public static let allWeekdays: Set<Int> = Set(1...7)

    public var isOn = false
    /// Minutes after midnight, local time. Clamped to a day.
    public var minutes: Int = StudyReminder.defaultMinutes {
        didSet { minutes = Self.clamp(minutes) }
    }
    /// The weekdays it comes on. All seven is "every day". The time and the days are kept while
    /// it is off, so turning it on again brings back what the reader chose.
    public var weekdays: Set<Int> = StudyReminder.allWeekdays {
        didSet { weekdays = weekdays.filter(Self.allWeekdays.contains) }
    }

    public init(isOn: Bool = false, minutes: Int = StudyReminder.defaultMinutes,
                weekdays: Set<Int> = StudyReminder.allWeekdays) {
        self.isOn = isOn
        self.minutes = Self.clamp(minutes)
        self.weekdays = weekdays.filter(Self.allWeekdays.contains)
    }

    public var isEveryDay: Bool { weekdays == Self.allWeekdays }

    /// Whether it comes on the day that starts at `dayStart`.
    public func comes(on dayStart: Date, calendar: Calendar) -> Bool {
        isOn && weekdays.contains(calendar.component(.weekday, from: dayStart))
    }

    private static func clamp(_ minutes: Int) -> Int { min(max(minutes, 0), 24 * 60 - 1) }

    // Missing keys take their defaults; days outside 1...7 are dropped.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = StudyReminder()
        isOn = (try? c.decodeIfPresent(Bool.self, forKey: .isOn)) ?? d.isOn
        minutes = Self.clamp((try? c.decodeIfPresent(Int.self, forKey: .minutes)) ?? d.minutes)
        let days = (try? c.decodeIfPresent([Int].self, forKey: .weekdays)) ?? Array(d.weekdays)
        weekdays = Set(days).filter(Self.allWeekdays.contains)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(isOn, forKey: .isOn)
        try c.encode(minutes, forKey: .minutes)
        try c.encode(weekdays.sorted(), forKey: .weekdays)
    }

    enum CodingKeys: String, CodingKey { case isOn, minutes, weekdays }
}

// MARK: - How the two kinds of reminder combine

/// What a scheduled notice is for.
public enum ReminderKind: Hashable, Sendable {
    /// The study reminder.
    case study
    /// A reading plan's daily reminder (the plan's id).
    case plan(String)
}

/// One notice to schedule: its kind, when, and which day ahead it is (0 is today).
public struct ScheduledReminder: Hashable, Sendable {
    public let kind: ReminderKind
    public let date: Date
    public let daysAhead: Int
}

/// A reading plan's reminder as the schedule needs it.
public struct PlanReminderInput: Sendable {
    public let planID: String
    public let minutes: Int
    /// The plan can call for reading: followed, not paused, not finished.
    public let isActive: Bool
    /// A reading of this plan was finished today.
    public let readToday: Bool

    public init(planID: String, minutes: Int, isActive: Bool, readToday: Bool) {
        self.planID = planID
        self.minutes = minutes
        self.isActive = isActive
        self.readToday = readToday
    }
}

/// The notices for the next `days` days (docs/REMINDERS.md, "How they combine"):
///
/// - On a day the study reminder covers, it is the one notice of that day: the plans' reminders
///   are not scheduled that day (the study reminder names today's plan reading instead). So the
///   reader is never reminded twice in a day.
/// - On the other days each plan with a reminder gets its own, as before the study reminder.
/// - Nothing is scheduled for a time already past.
/// - Today's study reminder is left out when the reader has finished a plan reading today
///   (`readToday`); a plan's is left out when that plan was read today.
/// - A paused, finished or dropped plan has no reminder.
public enum ReminderSchedule {
    public static let daysAhead = 7

    public static func make(study: StudyReminder, plans: [PlanReminderInput], readToday: Bool,
                            now: Date, calendar: Calendar, days: Int = daysAhead) -> [ScheduledReminder] {
        var out: [ScheduledReminder] = []
        let today = calendar.startOfDay(for: now)
        for ahead in 0..<max(days, 0) {
            guard let dayStart = calendar.date(byAdding: .day, value: ahead, to: today) else { continue }
            func at(_ minutes: Int) -> Date? {
                // Through hour and minute, not seconds added to midnight, so a day that gains or
                // loses an hour still rings at the clock time chosen.
                calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: dayStart)
            }
            if study.comes(on: dayStart, calendar: calendar) {
                if let date = at(study.minutes), date > now, !(ahead == 0 && readToday) {
                    out.append(ScheduledReminder(kind: .study, date: date, daysAhead: ahead))
                }
                continue
            }
            for plan in plans where plan.isActive {
                guard let date = at(plan.minutes), date > now, !(ahead == 0 && plan.readToday) else { continue }
                out.append(ScheduledReminder(kind: .plan(plan.planID), date: date, daysAhead: ahead))
            }
        }
        return out.sorted { ($0.date, $0.kind.sortKey) < ($1.date, $1.kind.sortKey) }
    }
}

extension ReminderKind {
    var sortKey: String {
        switch self {
        case .study: ""
        case .plan(let id): id
        }
    }
}
