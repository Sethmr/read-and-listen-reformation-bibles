import GenevaCore
import Observation
import SwiftUI
import UIKit
import UserNotifications

/// The optional daily reminder for a reading plan (docs/READING_PLANS.md, "The optional daily
/// reminder"): off unless the reader turns it on for a plan, and the system's permission is
/// asked for only then. A notification made on this device; nothing leaves it.
///
/// The reminders are not a repeating notification: each one names the reader's current day's
/// readings, which only change when the reader reads. So the next seven are scheduled ahead,
/// all naming the day the reader stands at, and scheduled again whenever the plans change and
/// whenever the app comes to the front. A day on which the reader has already finished a reading
/// of the plan gets no reminder.
@MainActor @Observable
final class PlanReminders: NSObject, UNUserNotificationCenterDelegate {
    static let shared = PlanReminders()

    /// UserDefaults: plan id -> minutes after midnight. Kept on this device; the plans' own
    /// file (and its later backup) does not carry it, as a reminder belongs to a device.
    private static let defaultsKey = "genevaPlanReminders"
    private static let idPrefix = "geneva-plan-"
    private static let daysAhead = 7
    /// 7:00 in the morning.
    static let defaultMinutes = 7 * 60

    /// The plan a tapped reminder asked to open; RootView shows it and clears it.
    var planToOpen: String?
    /// What is set, read by the reminder screen.
    private(set) var times: [String: Int] = UserDefaults.standard.dictionary(forKey: defaultsKey) as? [String: Int] ?? [:]

    @ObservationIgnored private weak var model: AppModel?

    func attach(_ model: AppModel) {
        self.model = model
        UNUserNotificationCenter.current().delegate = self
        // Reminders of a plan the reader has stopped following go with it.
        times = times.filter { id, _ in model.readingPlan(id).flatMap(model.planStatus) != nil }
        save()
    }

    func minutes(for plan: ReadingPlan) -> Int? { times[plan.id] }

    /// Turns the reminder on at `minutes`, asking for permission the first time. Returns false
    /// when notifications are not allowed; the reminder then stays off.
    func turnOn(_ plan: ReadingPlan, minutes: Int) async -> Bool {
        let center = UNUserNotificationCenter.current()
        var status = await center.notificationSettings().authorizationStatus
        if status == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            status = await center.notificationSettings().authorizationStatus
        }
        guard status == .authorized || status == .provisional || status == .ephemeral else {
            times[plan.id] = nil
            save()
            return false
        }
        times[plan.id] = minutes
        save()
        await reschedule()
        return true
    }

    func turnOff(_ plan: ReadingPlan) {
        times[plan.id] = nil
        save()
        Task { await reschedule() }
    }

    private func save() {
        UserDefaults.standard.set(times, forKey: Self.defaultsKey)
    }

    /// Replaces every pending reminder with the ones the plans now call for.
    func reschedule() async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(Self.idPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        guard let model, !times.isEmpty else { return }
        let calendar = Calendar.current
        let now = Date.now
        for (id, minutes) in times.sorted(by: { $0.key < $1.key }) {
            guard let plan = model.readingPlan(id), let status = model.planStatus(plan),
                  !status.enrollment.isPaused, !status.isFinished, let day = status.currentDay else { continue }
            let readToday = status.enrollment.marks.contains { calendar.isDate($0.date, inSameDayAs: now) }
            let content = UNMutableNotificationContent()
            content.title = plan.displayName
            content.body = String(localized: "\(PlanText.dayTitle(plan, day: day)): \(PlanText.readingsOfDay(plan, day: day, books: model.store.book))")
            content.userInfo = ["plan": id]
            content.threadIdentifier = Self.idPrefix + id
            for ahead in 0..<Self.daysAhead {
                guard let date = calendar.date(byAdding: .day, value: ahead, to: calendar.startOfDay(for: now))
                    .flatMap({ calendar.date(byAdding: .minute, value: minutes, to: $0) }),
                      date > now, !(ahead == 0 && readToday) else { continue }
                let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
                let request = UNNotificationRequest(identifier: "\(Self.idPrefix)\(id)-\(ahead)", content: content,
                                                    trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
                try? await center.add(request)
            }
        }
    }

    // MARK: UNUserNotificationCenterDelegate

    /// With the app in front the reader is already here: no banner.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification)
        async -> UNNotificationPresentationOptions { [] }

    /// A tapped reminder opens its plan.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let id = response.notification.request.content.userInfo["plan"] as? String else { return }
        await MainActor.run { self.planToOpen = id }
    }
}

/// "Daily reminder" for one plan: a switch and a time.
struct PlanReminderView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let plan: ReadingPlan
    @State private var isOn = false
    @State private var time = Date.now
    @State private var refused = false
    @State private var loaded = false

    private var reminders: PlanReminders { .shared }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Daily reminder", isOn: $isOn)
                    if isOn {
                        DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute)
                    }
                } footer: {
                    Text("A notice on this device at this time, naming your next readings. None comes on a day you have already read in this plan.")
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
            .navigationTitle("Daily reminder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { DoneToolbarItem { dismiss() } }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            let minutes = reminders.minutes(for: plan)
            isOn = minutes != nil
            time = Calendar.current.date(byAdding: .minute, value: minutes ?? PlanReminders.defaultMinutes,
                                         to: Calendar.current.startOfDay(for: .now)) ?? .now
            loaded = true
        }
        .onChange(of: isOn) { _, on in
            guard loaded else { return }
            if on { apply() } else { reminders.turnOff(plan) }
        }
        .onChange(of: time) {
            if isOn, loaded { apply() }
        }
    }

    private func apply() {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
        let minutes = (parts.hour ?? 7) * 60 + (parts.minute ?? 0)
        Task {
            let allowed = await reminders.turnOn(plan, minutes: minutes)
            refused = !allowed
            if !allowed { isOn = false }
        }
    }
}
