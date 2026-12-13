import GenevaCore
import SwiftUI
import UIKit

// Verse notifications (docs/REMINDERS.md, "Scripture notifications"): a verse from a curated list
// or from anywhere in the Bible, every day at a time, on chosen days at a time, or every so often
// through the day. Kept with the reading settings; scheduled by `PlanReminders` with the
// reminders, which leave it the rest of the system's 64 pending notices.
struct ScriptureNoticeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var refused = false

    private var reminders: PlanReminders { .shared }

    var body: some View {
        let notice = model.settings.scriptureNotice
        Form {
            Section {
                Toggle("Send me a verse", isOn: Binding(
                    get: { model.settings.scriptureNotice.isOn },
                    set: { on in
                        if on {
                            Task { refused = !(await reminders.turnOnScripture()) }
                        } else {
                            model.settings.scriptureNotice.isOn = false
                            refused = false
                            Task { await reminders.reschedule() }
                        }
                    }))
                if notice.isOn {
                    Picker("Verses", selection: binding(\.source)) {
                        Text("From a chosen list").tag(ScriptureNotice.Source.curated)
                        Text("Anywhere in the Bible").tag(ScriptureNotice.Source.anywhere)
                    }
                }
            } footer: {
                Text("A verse on this device: from a list of well-known verses, none repeated until all have come, or from anywhere in the Bible. Tap it to open the verse.")
            }
            if notice.isOn {
                Section {
                    Picker("How often", selection: binding(\.cadence)) {
                        Text("Every day").tag(ScriptureNotice.Cadence.daily)
                        Text("Chosen days").tag(ScriptureNotice.Cadence.weekdays)
                        Text("Through the day").tag(ScriptureNotice.Cadence.interval)
                    }
                    if notice.cadence == .interval {
                        Picker("Interval", selection: binding(\.intervalMinutes)) {
                            ForEach(ScriptureNotice.intervalChoices, id: \.self) { Text(Self.interval($0)).tag($0) }
                        }
                        DatePicker("From", selection: time(\.windowStart), displayedComponents: .hourAndMinute)
                        DatePicker("Until", selection: time(\.windowEnd), displayedComponents: .hourAndMinute)
                    } else {
                        DatePicker("Time", selection: time(\.minutes), displayedComponents: .hourAndMinute)
                    }
                }
                if notice.cadence == .weekdays {
                    Section("Days") {
                        WeekdayToggles(days: binding(\.weekdays))
                    }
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
        .navigationTitle("Verse notifications")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// A setting of the notice, rescheduled after each change.
    private func binding<Value>(_ key: WritableKeyPath<ScriptureNotice, Value>) -> Binding<Value> {
        Binding(
            get: { model.settings.scriptureNotice[keyPath: key] },
            set: {
                model.settings.scriptureNotice[keyPath: key] = $0
                Task { await reminders.reschedule() }
            })
    }

    /// A time of day held as minutes after midnight.
    private func time(_ key: WritableKeyPath<ScriptureNotice, Int>) -> Binding<Date> {
        Binding(
            get: { StudyReminderText.date(minutes: model.settings.scriptureNotice[keyPath: key]) },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                model.settings.scriptureNotice[keyPath: key] = (parts.hour ?? 8) * 60 + (parts.minute ?? 0)
                Task { await reminders.reschedule() }
            })
    }

    /// "Every 30 minutes", "Every hour", "Every 3 hours".
    static func interval(_ minutes: Int) -> String {
        if minutes < 60 { return String(localized: "Every \(minutes) minutes") }
        if minutes == 60 { return String(localized: "Every hour") }
        return String(localized: "Every \(minutes / 60) hours")
    }

    /// The row in Reading settings: nil while off; "Every day, 8:00", "Sat, Sun, 8:00", or
    /// "Every 3 hours".
    static func summary(_ notice: ScriptureNotice) -> String? {
        guard notice.isOn else { return nil }
        let time = StudyReminderText.time(minutes: notice.minutes)
        switch notice.cadence {
        case .daily:
            return String(localized: "Every day, \(time)")
        case .weekdays:
            let days = StudyReminderText.weekdayOrder.filter(notice.weekdays.contains)
                .map(StudyReminderText.shortWeekdayName).joined(separator: ", ")
            return "\(days), \(time)"
        case .interval:
            return interval(notice.intervalMinutes)
        }
    }
}
