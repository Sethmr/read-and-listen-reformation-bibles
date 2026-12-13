import GenevaCore
import SwiftUI

// Reading plans (docs/READING_PLANS.md, "Screens"). Progress counts readings finished, never
// the calendar: nothing here counts days missed, and the calendar is only ever mentioned when
// the reader is ahead of it.

/// The plans: those being followed first, then the rest. Reached from Books.
struct ReadingPlansView: View {
    @Environment(AppModel.self) private var model
    /// Closes the sheet; after a reading is opened the page shows it.
    let close: () -> Void

    var body: some View {
        let followed = model.followedPlans
        let others = model.readingPlans.filter { model.planStatus($0) == nil }
        List {
            if !followed.isEmpty {
                Section("Following") {
                    ForEach(followed, id: \.plan.id) { status in
                        NavigationLink { PlanView(planID: status.plan.id, close: close) } label: {
                            FollowedPlanRow(status: status)
                        }
                    }
                }
            }
            if !others.isEmpty {
                Section {
                    ForEach(others) { plan in
                        NavigationLink { PlanView(planID: plan.id, close: close) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(plan.displayName)
                                Text(plan.summary)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                } header: {
                    if !followed.isEmpty { Text("More plans") }
                }
            }
        }
        .navigationTitle("Reading plans")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { DoneToolbarItem(action: close) }
    }
}

/// The name, where the reader is ("Day 42", "December 9", "Paused"), and readings done.
private struct FollowedPlanRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let status: PlanStatus

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Side by side, the name wrapping if it must; at the accessibility sizes the date goes
            // under the name (side by side, both were broken mid-word).
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
            layout {
                Text(status.plan.displayName)
                    .frame(maxWidth: .infinity, alignment: .leading)
                place.fixedSize()
            }
            ProgressView(value: status.fraction)
                .accessibilityHidden(true)
            Text(PlanText.readings(status))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var place: some View {
        Text(PlanText.place(status))
            .font(.footnote)
            .foregroundStyle(.secondary)
    }
}

/// One plan: today's readings, then any left open behind, the days ahead, and the rest; or, for
/// a plan not followed, what it is and how to start it.
struct PlanView: View {
    @Environment(AppModel.self) private var model
    let planID: String
    let close: () -> Void
    @State private var confirm: Confirmation?
    @State private var editingReminder = false

    private enum Confirmation: Identifiable {
        case restart, stop
        var id: Self { self }
    }

    var body: some View {
        Group {
            if let plan = model.readingPlan(planID) {
                if let status = model.planStatus(plan) {
                    followed(status)
                } else {
                    PlanStartView(plan: plan)
                }
            } else {
                ContentUnavailableView("This plan is not in this version of the app.", systemImage: "calendar")
            }
        }
        .navigationTitle(model.readingPlan(planID)?.displayName ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let plan = model.readingPlan(planID), let status = model.planStatus(plan) {
                ToolbarItem(placement: .primaryAction) { menu(plan: plan, status: status) }
            }
            DoneToolbarItem(action: close)
        }
        .confirmationDialog(confirmTitle, isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }),
                            titleVisibility: .visible, presenting: confirm) { which in
            if let plan = model.readingPlan(planID) {
                switch which {
                case .restart:
                    Button("Start again") { model.restartPlan(plan) }
                case .stop:
                    Button("Stop following", role: .destructive) { model.dropPlan(plan) }
                }
            }
        } message: { which in
            switch which {
            case .restart: Text("Every reading ticked in this plan is cleared.")
            case .stop: Text("The plan and every reading ticked in it are removed. You can start it again at any time.")
            }
        }
        .sheet(isPresented: $editingReminder) {
            if let plan = model.readingPlan(planID) { PlanReminderView(plan: plan) }
        }
    }

    private var confirmTitle: String {
        switch confirm {
        case .restart: String(localized: "Start this plan again?")
        case .stop: String(localized: "Stop following this plan?")
        case nil: ""
        }
    }

    private func menu(plan: ReadingPlan, status: PlanStatus) -> some View {
        Menu {
            if status.enrollment.isPaused {
                Button("Resume", systemImage: "play") { model.resumePlan(plan) }
            } else if !status.isFinished {
                Button("Pause", systemImage: "pause") { model.pausePlan(plan) }
            }
            if !status.enrollment.isPaused, !status.isFinished {
                Button("Daily reminder", systemImage: "bell") { editingReminder = true }
            }
            Button("Start again", systemImage: "arrow.counterclockwise") { confirm = .restart }
            Button("Stop following", systemImage: "xmark", role: .destructive) { confirm = .stop }
        } label: {
            Label("Plan options", systemImage: "ellipsis.circle")
        }
    }

    @ViewBuilder
    private func followed(_ status: PlanStatus) -> some View {
        let plan = status.plan
        List {
            if status.isFinished {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Plan finished")
                            .font(.headline)
                        if let date = status.finishedOn {
                            Text("Finished on \(date.formatted(date: .long, time: .omitted)).")
                                .foregroundStyle(.secondary)
                        }
                    }
                    Button("Start again") { model.restartPlan(plan) }
                }
            } else if let day = status.currentDay {
                Section {
                    PlanDayReadings(status: status, day: day, close: close)
                    PlanListenRow(plan: plan, day: day, close: close)
                } header: {
                    Text(PlanText.dayTitle(plan, day: day))
                } footer: {
                    let ahead = status.daysAhead(now: model.currentDate, calendar: .current)
                    if status.enrollment.isPaused {
                        Text("Paused. Readings are not ticked by themselves while a plan is paused; you can still tick them here.")
                    } else if ahead > 0 {
                        Text(ahead == 1 ? String(localized: "1 day ahead") : String(localized: "\(ahead) days ahead"))
                    }
                }
            }

            let behind = status.openDaysBehind
            if !behind.isEmpty {
                Section("Open readings") {
                    ForEach(behind, id: \.self) { day in DayGroup(status: status, day: day, close: close) }
                }
            }

            if let current = status.currentDay {
                let order = status.runOrder
                // `position` counts from 1, so it is also how many days come before the next one.
                let ahead = order.dropFirst(status.position(of: current)).prefix(7)
                if !ahead.isEmpty {
                    Section("Coming up") {
                        ForEach(Array(ahead), id: \.self) { day in DayGroup(status: status, day: day, close: close) }
                    }
                }
            }

            Section {
                NavigationLink("Every day") { PlanAllDaysView(planID: plan.id, close: close) }
                Text(PlanText.readings(status))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
    }
}

/// A plan not being followed: what it is, its first days, and how to begin.
private struct PlanStartView: View {
    @Environment(AppModel.self) private var model
    let plan: ReadingPlan

    var body: some View {
        List {
            Section {
                Text(plan.summary)
                Text(PlanText.dayCount(plan))
                    .foregroundStyle(.secondary)
            }
            Section("The first days") {
                ForEach(1...min(3, max(plan.dayCount, 1)), id: \.self) { day in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(PlanText.dayTitle(plan, day: day))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Text(PlanText.readingsOfDay(plan, day: day, books: model.store.book))
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            Section {
                if let today = plan.calendarDay(for: model.currentDate, calendar: .current), today != 1 {
                    Button("Start with today's readings (\(PlanText.calendarDate(day: today)))") {
                        model.startPlan(plan, firstDay: today)
                    }
                    Button("Start at January 1") { model.startPlan(plan) }
                } else {
                    Button("Start this plan") { model.startPlan(plan) }
                }
            } footer: {
                Text("There is no schedule to keep. The plan counts the readings you finish, by reading or by listening, whenever you do them.")
            }
        }
    }
}

/// Every day of a plan, the days done included.
private struct PlanAllDaysView: View {
    @Environment(AppModel.self) private var model
    let planID: String
    let close: () -> Void

    var body: some View {
        Group {
            if let plan = model.readingPlan(planID), let status = model.planStatus(plan) {
                List {
                    ForEach(status.runOrder, id: \.self) { day in DayGroup(status: status, day: day, close: close) }
                }
            }
        }
        .navigationTitle("Every day")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { DoneToolbarItem(action: close) }
    }
}

/// A day folded to one line ("Day 43 · Genesis 4, 5"), opening to its readings.
private struct DayGroup: View {
    @Environment(AppModel.self) private var model
    let status: PlanStatus
    let day: Int
    let close: () -> Void
    @State private var expanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            PlanDayReadings(status: status, day: day, close: close)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: status.isDone(day: day) ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(status.isDone(day: day) ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(PlanText.dayTitle(status.plan, day: day))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text(PlanText.readingsOfDay(status.plan, day: day, books: model.store.book))
                        .lineLimit(2)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityValue(status.isDone(day: day) ? String(localized: "Done") : "")
        }
    }
}

/// A day's readings, each with its tick.
private struct PlanDayReadings: View {
    @Environment(AppModel.self) private var model
    let status: PlanStatus
    let day: Int
    let close: () -> Void

    var body: some View {
        let readings = status.plan.day(day)?.readings ?? []
        ForEach(readings.indices, id: \.self) { index in
            ReadingRow(status: status, day: day, index: index, reading: readings[index], close: close)
        }
    }
}

/// "Listen to these readings": the narration plays the day's readings one after another, ticking
/// each as it is heard to its end (`AppModel.listen(to:day:title:)`). While that day is playing
/// the row pauses and resumes it.
private struct PlanListenRow: View {
    @Environment(AppModel.self) private var model
    let plan: ReadingPlan
    let day: Int
    let close: () -> Void
    @State private var problem: String?

    var body: some View {
        let listening = model.listening
        let thisDay = listening.isActive && listening.queue?.plan == plan.id && listening.queue?.day == day
        if model.canListen(to: plan, day: day) {
            Button {
                if thisDay {
                    listening.togglePlay()
                } else if model.listen(to: plan, day: day, title: PlanText.listeningTitle(plan, day: day)) {
                    problem = nil
                    close()
                } else {
                    problem = listening.problem?.message
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: thisDay && listening.isPlaying ? "pause.fill" : "play.fill")
                        .accessibilityHidden(true)
                    if thisDay {
                        Text(listening.isPlaying ? "Pause" : "Resume")
                    } else {
                        Text("Listen to these readings")
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 6)
                .frame(minHeight: chromeHitSize)
                .contentShape(.rect)
            }
            if let problem {
                Text(problem)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// "Exodus 11:1–12:21" with a tick circle. The text opens the reader there; the circle ticks or
/// unticks by hand. A reading of two chapters with one done shows half a circle.
private struct ReadingRow: View {
    @Environment(AppModel.self) private var model
    let status: PlanStatus
    let day: Int
    let index: Int
    let reading: PlanReading
    let close: () -> Void

    var body: some View {
        let done = status.isDone(day: day, reading: index)
        let partsDone = reading.parts.indices.filter { status.isDone(day: day, reading: index, part: $0) }.count
        let text = reading.format(books: model.store.book)
        HStack(spacing: 4) {
            Button {
                model.setPlanReading(!done, plan: status.plan, day: day, reading: index)
            } label: {
                Image(systemName: done ? "checkmark.circle.fill" : partsDone > 0 ? "circle.lefthalf.filled" : "circle")
                    .font(.title3)
                    .foregroundStyle(done ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .frame(width: chromeHitSize, height: chromeHitSize)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Button {
                model.go(to: reading.start)
                close()
            } label: {
                Text(text)
                    .frame(maxWidth: .infinity, minHeight: chromeHitSize, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        // One element for VoiceOver: the reading and whether it is done; activating it opens
        // the reading, and the tick is an action.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityValue(done ? String(localized: "Done") : partsDone > 0 ? String(localized: "Partly done") : "")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens the reading")
        .accessibilityAction {
            model.go(to: reading.start)
            close()
        }
        .accessibilityAction(named: done ? Text("Mark as not done") : Text("Mark as done")) {
            model.setPlanReading(!done, plan: status.plan, day: day, reading: index)
        }
    }
}

/// The words the plan screens use, in one place.
enum PlanText {
    /// "Day 42", or for M'Cheyne's calendar the date it belongs to: "December 9".
    static func dayTitle(_ plan: ReadingPlan, day: Int) -> String {
        plan.calendarDay(for: .now, calendar: .current) != nil
            ? calendarDate(day: day)
            : String(localized: "Day \(day)")
    }

    /// The date of a day of M'Cheyne's calendar (day 1 is January 1, in a year without February 29).
    static func calendarDate(day: Int) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let start = calendar.date(from: DateComponents(year: 2027, month: 1, day: 1))!
        let date = calendar.date(byAdding: .day, value: day - 1, to: start)!
        return date.formatted(Date.FormatStyle(timeZone: .gmt).month(.wide).day())
    }

    /// Where the reader stands, for the list of plans.
    static func place(_ status: PlanStatus) -> String {
        if status.isFinished { return String(localized: "Finished") }
        if status.enrollment.isPaused { return String(localized: "Paused") }
        return status.currentDay.map { dayTitle(status.plan, day: $0) } ?? ""
    }

    /// What the lock screen names while a day is heard: "M'Cheyne's calendar, December 9".
    static func listeningTitle(_ plan: ReadingPlan, day: Int) -> String {
        "\(plan.displayName), \(dayTitle(plan, day: day))"
    }

    /// "212 of 1,460 readings".
    static func readings(_ status: PlanStatus) -> String {
        String(localized: "\(status.finishedReadings) of \(status.totalReadings) readings")
    }

    static func dayCount(_ plan: ReadingPlan) -> String {
        String(localized: "\(plan.dayCount) days")
    }

    /// A day's readings on one line: "Genesis 1; Matthew 1; Ezra 1; Acts 1".
    static func readingsOfDay(_ plan: ReadingPlan, day: Int, books: (String) -> BookInfo?) -> String {
        (plan.day(day)?.readings ?? []).map { $0.format(books: books) }.joined(separator: "; ")
    }
}
