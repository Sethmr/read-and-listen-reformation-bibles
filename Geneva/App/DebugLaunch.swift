#if DEBUG
import GenevaCore
import Foundation

/// Launch arguments honoured in DEBUG builds only, so screens can be reached without touch:
/// `-genevaJump "ps 119"`, `-genevaTheme night|black|paper`, `-genevaOpenLayout twoPages|textAndNotes`,
/// `-genevaChrome 1`, `-genevaChromeAfter <seconds>`, `-genevaSheet library|search|saved|settings`, `-genevaNotes "gen 1:1"`,
/// `-genevaSelect "jn 3:16"`. Theme and open layout are ordinary settings, so they are saved.
/// Listening and my notes: `-genevaListen "jn 3:16"` (start listening there after launch),
/// `-genevaListenPaused 1` (start, at -genevaListen or else the page, then pause about 3 seconds later),
/// `-genevaNoteEdit "jn 3:16"` (open the note editor), `-genevaSetNote "jn 3:16|some text"`
/// (store a note; it is saved like any other), `-genevaSavedTab "My notes"` (with `-genevaSheet saved`),
/// `-genevaListenRate 1.5` (speed, saved like a choice on the bar),
/// `-genevaListenAway 1` (once listening, stop following as a page turned by hand does, so the
/// bar shows "Back to the reading"),
/// `-genevaSearch "love one another"` (with `-genevaSheet search`: the search already made, keyboard down).
///
/// Seeding, for screenshots: `-genevaSeed "<ref>|<what>;<ref>|<what>;..."` adds highlights,
/// bookmarks and notes before the first display, through the model's ordinary methods, so they
/// are saved like any made by hand. `<what>` is a highlight colour (`yellow`, `green`, `blue`,
/// `rose`), `bookmark`, or `note:<text>`. For example
/// `-genevaSeed "rom 8:28|yellow;rom 8:31|green;rom 8:38|blue;rom 8:28|bookmark;rom 8:28|note:Read with verse 31."`.
/// A verse can appear more than once (a highlight, a bookmark and a note on the same verse).
/// Note text cannot hold a semicolon. An entry that cannot be read is skipped and printed.
///
/// First run and assistive modes: a launch with any `-geneva` argument above is taken as
/// scripted and skips the first run (controls shown with a hint), so every argument behaves as
/// it did before there was one. `-genevaFirstRunDone 1` skips it too and is what
/// tools/screenshots/capture.sh passes; `-genevaFirstRunDone 0` forces the first run, with other
/// arguments or after it has been completed. `-genevaAssistive 1` keeps the controls on screen
/// as VoiceOver and Switch Control do (the simulator runs neither).
///
/// The TV page of AirPlay mirroring (ExternalReadAlong.swift), where the simulator cannot attach
/// a screen: `-genevaExternalPreview tv` shows that page in place of the app, `phone` shows the
/// app with its "Showing on" line.
///
/// Older systems: `-genevaOlderChrome 1` draws the controls and the player bar as iOS 17 and 18
/// do (material, not Liquid Glass) on any system, to check that surface without an old simulator.
///
/// Study reminder: `-genevaStudyReminder "21:30|2,4,6"` turns it on at that time on those
/// weekdays (1 is Sunday; `all` for every day), as the settings page would once allowed
/// (`-genevaSheet settings -genevaStudyReminderPage 1` opens that page); the
/// notices are scheduled only if notifications are already allowed. Every reschedule prints each
/// notice it schedules, or why it could not, to the log (category `reminders`).
///
/// Verse notifications: `-genevaScripture "interval|60|anywhere"` (every hour, 8:00 to 21:00) or
/// `"daily|08:30|curated"`, `"weekdays|08:30|curated"` (Monday to Friday) turns them on as the page
/// would once allowed; `-genevaSheet settings -genevaScripturePage 1` opens their page.
///
/// Rating prompt: `-genevaAskForRating 1` asks the system for its rating prompt two seconds
/// after launch, whatever the rule says, and records nothing (RatingPrompt.swift). A launch with
/// any `-geneva…` argument is not counted as a reader's visit, so no scripted launch ever asks
/// on its own or moves a simulator's saved state towards asking.
enum DebugLaunch {
    private static var defaults: UserDefaults { .standard }

    /// The `-name value` pairs given at launch.
    private static var arguments: [String: Any] { defaults.volatileDomain(forName: UserDefaults.argumentDomain) }

    /// True for a scripted launch that did not say what to do about the first run.
    static var skipsFirstRun: Bool {
        let given = arguments
        if given[FirstRun.doneKey] != nil { return false }
        return given.keys.contains { $0.hasPrefix("geneva") }
    }

    /// `-genevaExternalPreview tv|phone`, see above.
    static var externalPreview: String? {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        defaults.string(forKey: "genevaExternalPreview")
        #else
        nil
        #endif
    }

    /// True when any `-geneva…` argument was given. A scripted launch seeds highlights and
    /// notes for screenshots, so it stays out of iCloud.
    static var isScripted: Bool { arguments.keys.contains { $0.hasPrefix("geneva") } }

    /// `-genevaStartPlan "mcheyne|40"`: follow a plan from that day (the day may be left out),
    /// then `-genevaTickPlanDays 12` ticks its first twelve days by hand. `-genevaOpenPlan mcheyne`
    /// (with `-genevaSheet plans`) opens that plan's page.
    static var openPlan: String? { defaults.string(forKey: "genevaOpenPlan") }

    /// `-genevaOlderChrome 1`: the controls' surface as iOS 17 and 18 draw it (ChromeGlass.swift).
    static let olderChrome = UserDefaults.standard.bool(forKey: "genevaOlderChrome")

    /// `-genevaAskForRating 1`: ask for the system's rating prompt shortly after launch.
    static var asksForRating: Bool { defaults.bool(forKey: "genevaAskForRating") }

    /// `-genevaAssistive 1`: hold the controls on screen as an assistive mode would.
    static var assistive: Bool { defaults.bool(forKey: "genevaAssistive") }

    /// `-genevaTallSheets 1`: open the half-height sheets at full height, so the accessibility
    /// audit in GenevaUITests sees them whole rather than scaled behind the page.
    static var tallSheets: Bool { defaults.bool(forKey: "genevaTallSheets") }

    static func apply(to model: AppModel) {
        if let raw = defaults.string(forKey: "genevaTheme"), let theme = Theme(rawValue: raw) {
            model.settings.theme = theme
        }
        if let raw = defaults.string(forKey: "genevaOpenLayout"), let layout = OpenLayout(rawValue: raw) {
            model.settings.openLayout = layout
        }
        if let text = defaults.string(forKey: "genevaScripture") {
            let parts = text.split(separator: "|").map(String.init)
            if parts.count == 3, let cadence = ScriptureNotice.Cadence(rawValue: parts[0]),
               let source = ScriptureNotice.Source(rawValue: parts[2]) {
                var notice = model.settings.scriptureNotice
                notice.cadence = cadence
                notice.source = source
                let clock = parts[1].split(separator: ":").compactMap { Int($0) }
                if cadence == .interval, let every = Int(parts[1]) {
                    notice.intervalMinutes = every
                } else if clock.count == 2 {
                    notice.minutes = clock[0] * 60 + clock[1]
                }
                if cadence == .weekdays { notice.weekdays = [2, 3, 4, 5, 6] }
                notice.isOn = true
                model.settings.scriptureNotice = notice
            }
        }
        if let text = defaults.string(forKey: "genevaStudyReminder") {
            let parts = text.split(separator: "|").map(String.init)
            let clock = (parts.first ?? "").split(separator: ":").compactMap { Int($0) }
            if clock.count == 2 {
                model.settings.studyReminder.minutes = clock[0] * 60 + clock[1]
                if parts.count > 1, parts[1] != "all" {
                    model.settings.studyReminder.weekdays = Set(parts[1].split(separator: ",").compactMap { Int($0) })
                } else {
                    model.settings.studyReminder.weekdays = StudyReminder.allWeekdays
                }
                model.settings.studyReminder.isOn = true
            }
        }
        if let text = defaults.string(forKey: "genevaJump"), let parsed = model.parseReference(text) {
            model.go(to: parsed)
        }
        if defaults.bool(forKey: "genevaChrome") { model.chromeVisible = true }
        // Shows the controls after the first layout, as a tap would, to check nothing reflows.
        let delay = defaults.double(forKey: "genevaChromeAfter")
        if delay > 0 {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(delay))
                model.chromeVisible = true
            }
        }
        if let text = defaults.string(forKey: "genevaNotes"), let parsed = model.parseReference(text) {
            model.notesRequest = parsed.target
        }
        if let text = defaults.string(forKey: "genevaSelect"), let parsed = model.parseReference(text) {
            model.selection = parsed.target
        }
        if let raw = defaults.string(forKey: "genevaSetNote"), let bar = raw.firstIndex(of: "|"),
           let parsed = model.parseReference(String(raw[..<bar])) {
            model.setNote(String(raw[raw.index(after: bar)...]), for: parsed.target)
        }
        if let raw = defaults.string(forKey: "genevaSeed") { seed(raw, into: model) }
        if let raw = defaults.string(forKey: "genevaStartPlan") {
            let parts = raw.split(separator: "|")
            if let plan = parts.first.flatMap({ model.readingPlan(String($0)) }) {
                let first = parts.count > 1 ? Int(parts[1]) ?? 1 : 1
                model.startPlan(plan, firstDay: first)
                let ticks = defaults.integer(forKey: "genevaTickPlanDays")
                if ticks > 0, let status = model.planStatus(plan) {
                    for day in status.runOrder.prefix(ticks) { model.setPlanDay(true, plan: plan, day: day) }
                }
            } else {
                print("genevaStartPlan: no plan \"\(raw)\"")
            }
        }
    }

    /// `-genevaSeed`: see the header. Each entry is `<ref>|<what>`.
    private static func seed(_ raw: String, into model: AppModel) {
        for entry in raw.split(separator: ";") {
            let entry = entry.trimmingCharacters(in: .whitespaces)
            guard !entry.isEmpty else { continue }
            guard let bar = entry.firstIndex(of: "|"),
                  let parsed = model.parseReference(String(entry[..<bar]).trimmingCharacters(in: .whitespaces)) else {
                print("genevaSeed: cannot read \"\(entry)\" (want <ref>|<what>)")
                continue
            }
            let ref = parsed.target
            let what = entry[entry.index(after: bar)...].trimmingCharacters(in: .whitespaces)
            let notePrefix = "note:"
            if what.lowercased().hasPrefix(notePrefix) {
                model.setNote(String(what.dropFirst(notePrefix.count)).trimmingCharacters(in: .whitespaces), for: ref)
            } else if what.lowercased() == "bookmark" {
                model.addBookmark(ref)
            } else if let color = HighlightColor(rawValue: what.lowercased()) {
                model.highlight(ref, color: color)
            } else {
                let colours = HighlightColor.allCases.map(\.rawValue).joined(separator: ", ")
                print("genevaSeed: \"\(what)\" in \"\(entry)\" is not one of \(colours), bookmark or note:<text>")
            }
        }
    }

    /// Call after the audio output is attached. Goes to the verse first so the reader is
    /// already on its page, then starts once the first layout has happened.
    static func startListening(model: AppModel) {
        let rate = defaults.double(forKey: "genevaListenRate")
        if rate > 0 { model.listening.setRate(rate) }
        let pauseAfter = defaults.bool(forKey: "genevaListenPaused")
        let away = defaults.bool(forKey: "genevaListenAway")
        let target: VerseRef
        if let text = defaults.string(forKey: "genevaListen"), let parsed = model.parseReference(text) {
            target = parsed.target
            model.go(to: target)
        } else if pauseAfter {
            target = model.position
        } else {
            return
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            if !model.listening.start(at: target) {
                print("genevaListen: \(model.listening.problem?.message ?? "could not start")")
                return
            }
            if away {
                try? await Task.sleep(for: .seconds(1))
                model.listening.stopFollowing()
            }
            guard pauseAfter else { return }
            try? await Task.sleep(for: .seconds(3))
            model.listening.pause()
        }
    }

    /// The verse whose note editor `-genevaNoteEdit` asks for.
    static func noteEdit(in model: AppModel) -> VerseRef? {
        defaults.string(forKey: "genevaNoteEdit").flatMap(model.parseReference).map(\.target)
    }

    /// The saved list's tab, by its title ("Bookmarks", "Highlights", "My notes").
    static var savedTab: String? { defaults.string(forKey: "genevaSavedTab") }

    /// `-genevaSearch "love one another"` (with `-genevaSheet search`): the words already searched for.
    static var searchText: String? { defaults.string(forKey: "genevaSearch") }

    static var sheet: ChromeRoute? {
        defaults.string(forKey: "genevaSheet").flatMap(ChromeRoute.init(rawValue:))
    }
}
#endif
