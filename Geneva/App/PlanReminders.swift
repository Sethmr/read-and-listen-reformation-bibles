import GenevaCore
import Observation
import SwiftUI
import UIKit
import UserNotifications
import os

private let reminderLog = Logger(subsystem: "com.manugames.geneva", category: "reminders")

/// The optional reminders (docs/REMINDERS.md): a reading plan's daily reminder
/// (docs/READING_PLANS.md) and the study reminder in Reading settings. Both are off unless the
/// reader turns them on, and the system's permission is asked for only then. Notifications made
/// on this device; nothing leaves it.
///
/// They are not repeating notifications: each names the reader's current day or place, which
/// only change when the reader reads. So the next seven days are scheduled ahead and scheduled
/// again whenever the plans change and whenever the app comes to the front or leaves it.
/// `ReminderSchedule` (GenevaCore) decides which notices the week gets: on a day the study
/// reminder covers it is the only one, naming today's plan reading; on other days each plan
/// with a reminder gets its own. A day on which the reader has already finished a plan reading
/// gets none.
@MainActor @Observable
final class PlanReminders: NSObject, UNUserNotificationCenterDelegate {
    static let shared = PlanReminders()

    /// UserDefaults: plan id -> minutes after midnight. Kept on this device; the plans' own
    /// file (and its later backup) does not carry it, as a reminder belongs to a device.
    private static let defaultsKey = "genevaPlanReminders"
    private static let idPrefix = "geneva-plan-"
    private static let studyPrefix = "geneva-study-"
    private static let scripturePrefix = "geneva-scripture-"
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
        guard await allowed() else {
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

    /// Turns the study reminder on, asking for permission the first time. Returns false when
    /// notifications are not allowed; the reminder then stays off.
    func turnOnStudy() async -> Bool {
        guard let model else { return false }
        guard await allowed() else {
            model.settings.studyReminder.isOn = false
            return false
        }
        model.settings.studyReminder.isOn = true
        await reschedule()
        return true
    }

    /// Turns the scripture notifications on, asking for permission the first time. Returns false
    /// when notifications are not allowed; they then stay off.
    func turnOnScripture() async -> Bool {
        guard let model else { return false }
        guard await allowed() else {
            model.settings.scriptureNotice.isOn = false
            return false
        }
        model.settings.scriptureNotice.isOn = true
        await reschedule()
        return true
    }

    /// Asks for permission when it has never been asked; true when notices may be shown.
    private func allowed() async -> Bool {
        let center = UNUserNotificationCenter.current()
        var status = await center.notificationSettings().authorizationStatus
        if status == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            status = await center.notificationSettings().authorizationStatus
        }
        return status == .authorized || status == .provisional || status == .ephemeral
    }

    /// Replaces every pending reminder with the ones the plans and the study reminder now call for.
    func reschedule() async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().map(\.identifier)
            .filter { $0.hasPrefix(Self.idPrefix) || $0.hasPrefix(Self.studyPrefix) || $0.hasPrefix(Self.scripturePrefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        guard let model else { return }
        let study = model.settings.studyReminder
        guard study.isOn || !times.isEmpty || model.settings.scriptureNotice.isOn || model.settings.scriptureNotice.positionDate != nil
        else { return }
        let calendar = Calendar.current
        let now = Date.now
        let readToday: (PlanStatus) -> Bool = { status in
            status.enrollment.marks.contains { calendar.isDate($0.date, inSameDayAs: now) }
        }
        let plans = times.sorted(by: { $0.key < $1.key }).map { id, minutes in
            let status = model.readingPlan(id).flatMap(model.planStatus)
            return PlanReminderInput(planID: id, minutes: minutes,
                                     isActive: status.map { !$0.enrollment.isPaused && !$0.isFinished && $0.currentDay != nil } ?? false,
                                     readToday: status.map(readToday) ?? false)
        }
        let notices = ReminderSchedule.make(study: study, plans: plans,
                                            readToday: model.followedPlans.contains(where: readToday),
                                            now: now, calendar: calendar)
        var requests: [UNNotificationRequest] = []
        for notice in notices {
            let content: UNMutableNotificationContent
            let identifier: String
            switch notice.kind {
            case .study:
                content = studyContent(model)
                identifier = "\(Self.studyPrefix)\(notice.daysAhead)"
            case .plan(let id):
                guard let plan = model.readingPlan(id), let day = model.planStatus(plan)?.currentDay else { continue }
                content = UNMutableNotificationContent()
                content.title = plan.displayName
                content.body = String(localized: "\(PlanText.dayTitle(plan, day: day)): \(PlanText.readingsOfDay(plan, day: day, books: model.store.book))")
                content.userInfo = ["plan": id]
                content.threadIdentifier = Self.idPrefix + id
                identifier = "\(Self.idPrefix)\(id)-\(notice.daysAhead)"
            }
            requests.append(Self.request(identifier, content, at: notice.date, calendar: calendar))
        }
        // The verses fill what is left of the system's 64 pending notices, a rolling window
        // topped up whenever this runs (docs/REMINDERS.md, "Scripture notifications").
        var scripture = model.settings.scriptureNotice
        let verses = ScriptureSchedule.plan(&scripture, now: now, budget: ScriptureSchedule.budget(others: requests.count),
                                            calendar: calendar)
        if scripture != model.settings.scriptureNotice { model.settings.scriptureNotice = scripture }
        for verse in verses {
            guard let ref = ScripturePicker.verse(for: verse.sequence, scripture, store: model.store),
                  let text = model.store.verse(ref).map(model.text(for:)) else { continue }
            let content = UNMutableNotificationContent()
            content.title = model.format(ref)
            content.body = text
            content.userInfo = WatchLink.notificationInfo(for: ref)
            content.threadIdentifier = Self.scripturePrefix
            // A paired Apple Watch draws it with its own long look (Watch/VerseNotification.swift).
            content.categoryIdentifier = WatchLink.verseCategory
            requests.append(Self.request("\(Self.scripturePrefix)\(verse.sequence)", content, at: verse.date, calendar: calendar))
        }
        for request in requests {
            let identifier = request.identifier, content = request.content
            #if DEBUG
            let when = (request.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() ?? .distantPast
            reminderLog.notice("notice \(identifier, privacy: .public) at \(when, privacy: .public): \(content.title, privacy: .public) / \(content.body, privacy: .public)")
            #endif
            do {
                try await center.add(request)
            } catch {
                reminderLog.error("\(identifier, privacy: .public) could not be scheduled: \(String(describing: error), privacy: .public)")
            }
        }
    }

    private static func request(_ identifier: String, _ content: UNNotificationContent, at date: Date,
                                calendar: Calendar) -> UNNotificationRequest {
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return UNNotificationRequest(identifier: identifier, content: content,
                                     trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
    }

    /// The study reminder's words: today's reading of the plan being followed, or the place.
    private func studyContent(_ model: AppModel) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Time to read")
        if let today = AppLinks.shared.todaysReading, let day = model.planStatus(today.plan)?.currentDay {
            content.body = String(localized: "\(today.plan.displayName), \(PlanText.dayTitle(today.plan, day: day)): \(PlanText.readingsOfDay(today.plan, day: day, books: model.store.book))")
        } else {
            content.body = String(localized: "Carry on from \(model.store.format(model.position, style: .full)).")
        }
        content.userInfo = ["study": true]
        content.threadIdentifier = Self.studyPrefix
        return content
    }

    // MARK: UNUserNotificationCenterDelegate

    /// With the app in front the reader is already here: no banner.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification)
        async -> UNNotificationPresentationOptions { [] }

    /// A tapped plan reminder opens its plan. A tapped study reminder opens the reader at
    /// today's plan reading, or with none at the reader's place.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        if let ref = WatchLink.verse(inNotification: info) {
            await MainActor.run { AppLinks.shared.perform(.read(ref)) }
            return
        }
        if info["study"] as? Bool == true {
            await MainActor.run { self.openStudy() }
            return
        }
        guard let id = info["plan"] as? String else { return }
        await MainActor.run { self.planToOpen = id }
    }

    private func openStudy() {
        let links = AppLinks.shared
        if let today = links.todaysReading {
            links.perform(.read(today.start))
        } else if let model {
            links.perform(.read(model.position))
        }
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
        .halfSheetDetents()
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
