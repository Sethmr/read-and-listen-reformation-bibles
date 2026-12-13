import GenevaCore
import SwiftUI
import UIKit

// The study reminder's page in Reading settings (docs/REMINDERS.md): a switch, a time, and every
// day or chosen weekdays. The setting is kept with the other reading settings; the notices are
// scheduled by `PlanReminders`, which also decides how they combine with a plan's reminder.

/// The row in Reading settings: "Study reminder", with "Off" or when it comes.
struct StudyReminderRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationLink {
            StudyReminderView()
        } label: {
            // No value while it is off, so no word for "off" has to agree with the row's name.
            // (An empty value left the row with no name for VoiceOver.)
            if let summary = StudyReminderText.summary(model.settings.studyReminder) {
                LabeledContent("Study reminder", value: summary)
            } else {
                Text("Study reminder")
            }
        }
        NavigationLink {
            ScriptureNoticeView()
        } label: {
            if let summary = ScriptureNoticeView.summary(model.settings.scriptureNotice) {
                LabeledContent("Verse notifications", value: summary)
            } else {
                Text("Verse notifications")
            }
        }
    }
}

struct StudyReminderView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var refused = false

    private var reminders: PlanReminders { .shared }

    var body: some View {
        let reminder = model.settings.studyReminder
        Form {
            Section {
                Toggle("Remind me to read", isOn: Binding(
                    get: { model.settings.studyReminder.isOn },
                    set: { on in
                        if on {
                            Task { refused = !(await reminders.turnOnStudy()) }
                        } else {
                            model.settings.studyReminder.isOn = false
                            refused = false
                            Task { await reminders.reschedule() }
                        }
                    }))
                if reminder.isOn {
                    DatePicker("Time", selection: Binding(
                        get: { StudyReminderText.date(minutes: model.settings.studyReminder.minutes) },
                        set: { changed($0) }), displayedComponents: .hourAndMinute)
                    Picker("Repeat", selection: Binding(
                        get: { model.settings.studyReminder.isEveryDay },
                        set: { everyDay in
                            // "Chosen days" starts from Monday to Friday, which the reader then changes.
                            model.settings.studyReminder.weekdays = everyDay ? StudyReminder.allWeekdays : [2, 3, 4, 5, 6]
                            Task { await reminders.reschedule() }
                        })) {
                        Text("Every day").tag(true)
                        Text("Chosen days").tag(false)
                    }
                    .largeTextPickerStyle()
                }
            } footer: {
                Text("A notice on this device at this time, naming today's reading in your plan, or where you are reading. On the days it comes, it takes the place of a plan's daily reminder. None comes on a day you have already finished a plan reading.")
            }
            if reminder.isOn && !reminder.isEveryDay {
                Section("Days") {
                    WeekdayToggles(days: Binding(
                        get: { model.settings.studyReminder.weekdays },
                        set: {
                            model.settings.studyReminder.weekdays = $0
                            Task { await reminders.reschedule() }
                        }))
                }
            }
            if refused {
                Section {
                    Text("Reminders are off in Settings.")
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                    }
                }
            }
        }
        .navigationTitle("Study reminder")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func changed(_ time: Date) {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
        model.settings.studyReminder.minutes = (parts.hour ?? 7) * 60 + (parts.minute ?? 0)
        Task { await reminders.reschedule() }
    }
}

/// A switch for each weekday, from the phone's first day of the week. The last day chosen cannot
/// be turned off here.
struct WeekdayToggles: View {
    @Binding var days: Set<Int>

    var body: some View {
        ForEach(StudyReminderText.weekdayOrder, id: \.self) { day in
            Toggle(StudyReminderText.weekdayName(day), isOn: Binding(
                get: { days.contains(day) },
                set: { on in
                    var chosen = days
                    if on { chosen.insert(day) } else { chosen.remove(day) }
                    guard !chosen.isEmpty else { return }
                    days = chosen
                }))
        }
    }
}

/// How the reminder is put in words. Weekday names are in the app's own language, not the
/// phone's: a sibling edition is one language whatever the phone is set to (docs/SIBLINGS.md).
enum StudyReminderText {
    static var calendar: Calendar {
        var calendar = Calendar.current
        calendar.locale = appLocale
        return calendar
    }

    static var appLocale: Locale { Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en") }

    /// The weekdays from the phone's first day of the week (Monday in most of Europe).
    static var weekdayOrder: [Int] {
        let first = Calendar.current.firstWeekday
        return (0..<7).map { (first - 1 + $0) % 7 + 1 }
    }

    static func weekdayName(_ day: Int) -> String {
        let names = calendar.standaloneWeekdaySymbols
        return names.indices.contains(day - 1) ? names[day - 1].capitalized(with: appLocale) : ""
    }

    static func shortWeekdayName(_ day: Int) -> String {
        let names = calendar.shortStandaloneWeekdaySymbols
        return names.indices.contains(day - 1) ? names[day - 1].capitalized(with: appLocale) : ""
    }

    static func date(minutes: Int) -> Date {
        Calendar.current.date(byAdding: .minute, value: minutes, to: Calendar.current.startOfDay(for: .now)) ?? .now
    }

    static func time(minutes: Int) -> String {
        date(minutes: minutes).formatted(date: .omitted, time: .shortened)
    }

    /// "Every day, 7:00", or "Mon, Wed, Fri, 7:00"; nil while it is off.
    static func summary(_ reminder: StudyReminder) -> String? {
        guard reminder.isOn else { return nil }
        let time = time(minutes: reminder.minutes)
        if reminder.isEveryDay { return String(localized: "Every day, \(time)") }
        let days = weekdayOrder.filter(reminder.weekdays.contains).map(shortWeekdayName).joined(separator: ", ")
        return "\(days), \(time)"
    }
}
