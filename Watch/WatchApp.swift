import GenevaCore
import Observation
import SwiftUI
import UserNotifications
import WatchConnectivity
import WatchKit

/// The Apple Watch companion: the verse of the day, the place you left off and today's reading of
/// the plan you follow, each readable on the wrist; the iPhone's narration in Now Playing; the
/// iPhone's verse notifications drawn large; and watch-face widgets (docs/APPLE_PLATFORMS.md).
/// The place and the plan come from the iPhone app (`WatchLink`), kept for when the phone is away.
@main
struct GenevaWatchApp: App {
    @WKApplicationDelegateAdaptor private var delegate: WatchAppDelegate
    @State private var phone = PhoneLink.shared
    @State private var bible = WatchBible.shared
    @State private var routes = WatchRoutes.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            NavigationStack(path: $routes.path) {
                root
            }
            .environment(phone)
            .environment(bible)
            .onOpenURL { routes.open($0, scheme: phone.scheme) }
            #if DEBUG
            .onAppear {
                // `-watchRead JHN.3.16`: opens that verse on the wrist, for screenshots.
                if let raw = UserDefaults.standard.string(forKey: "watchRead"),
                   case let parts = raw.split(separator: "."), parts.count == 3,
                   let chapter = Int(parts[1]), let verse = Int(parts[2]) {
                    routes.open(VerseRef(book: String(parts[0]), chapter: chapter, verse: verse))
                }
            }
            #endif
            .task(id: phone.received) { bible.publish(snapshot: phone.snapshot, received: phone.received) }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { bible.publish(snapshot: phone.snapshot, received: phone.received) }
            }
        }
        // The iPhone's verse notifications, passed on to the watch, in large type.
        WKNotificationScene(controller: VerseNotificationController.self, category: WatchLink.verseCategory)
    }

    @ViewBuilder
    private var root: some View {
        #if DEBUG
        // `-watchNoticePreview 1`: the verse notification's long look as the app's screen. The
        // simulator will not show a pushed notification for an app that never asked permission;
        // a real watch shows the iPhone's without it.
        if UserDefaults.standard.bool(forKey: "watchNoticePreview") {
            ScrollView { VerseNotificationView.sample }
        } else {
            home
        }
        #else
        home
        #endif
    }

    private var home: some View {
        WatchHome()
            .navigationDestination(for: WatchRoute.self) { route in
                switch route {
                case .reader(let ref): WristReader(start: ref)
                case .nowPlaying: NowPlayingView()
                }
            }
    }
}

/// Opens the verse of a tapped verse notification, and takes the phone's summary when it
/// arrives with the app in the background, so the watch-face widgets stay current.
final class WatchAppDelegate: NSObject, WKApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching() {
        UNUserNotificationCenter.current().delegate = self
        _ = PhoneLink.shared
    }

    func handle(_ backgroundTasks: Set<WKRefreshBackgroundTask>) {
        for task in backgroundTasks {
            guard let connectivity = task as? WKWatchConnectivityRefreshBackgroundTask else {
                task.setTaskCompletedWithSnapshot(false)
                continue
            }
            // The session delivers what is pending once it is active; give it a moment, then the
            // feed is written (PhoneLink.take) and the task can end.
            PhoneLink.shared.whenDelivered { connectivity.setTaskCompletedWithSnapshot(false) }
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let ref = WatchLink.verse(inNotification: response.notification.request.content.userInfo) else { return }
        await MainActor.run { WatchRoutes.shared.open(ref) }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification)
        async -> UNNotificationPresentationOptions { [.banner, .sound] }
}

/// The watch's side of WatchConnectivity: the latest summary from the phone (kept on the watch),
/// and requests to the phone to start listening.
@MainActor @Observable
final class PhoneLink: NSObject {
    private(set) var snapshot: WidgetSnapshot?
    /// When the snapshot came, to know whether its plan day is today's.
    private(set) var received: Date?
    /// The last request could not reach the phone.
    private(set) var unreachable = false

    private static let savedKey = "watch.snapshot"
    private static let receivedKey = "watch.snapshotReceived"
    /// The iPhone app's bundle id, which is also its link scheme.
    let scheme = WatchLink.companionBundleID(of: Bundle.main.bundleIdentifier ?? "com.manugames.geneva.watchkitapp")

    static let shared = PhoneLink()
    @ObservationIgnored private var waiting: [() -> Void] = []

    private override init() {
        super.init()
        snapshot = UserDefaults.standard.data(forKey: Self.savedKey).flatMap(WidgetSnapshot.decode)
        received = UserDefaults.standard.object(forKey: Self.receivedKey) as? Date
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "watchSample") {
            snapshot = Self.sample
            received = .now
        }
        #endif
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Asks the phone to listen: from a verse, or with nil where listening last stopped.
    func listen(from ref: VerseRef?) {
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else {
            unreachable = true
            return
        }
        unreachable = false
        session.sendMessage(WatchLink.message(for: .listen(ref), scheme: scheme), replyHandler: nil) { [weak self] _ in
            Task { @MainActor in self?.unreachable = true }
        }
    }

    fileprivate func take(_ context: [String: Any]) {
        guard let new = WatchLink.snapshot(in: context) else { return }
        snapshot = new
        received = .now
        if let data = try? JSONEncoder().encode(new) { UserDefaults.standard.set(data, forKey: Self.savedKey) }
        UserDefaults.standard.set(received, forKey: Self.receivedKey)
        WatchBible.shared.publish(snapshot: new, received: received)
        finishWaiting()
    }

    /// Runs `done` once a delivered context has been taken, or after a few seconds if none comes.
    func whenDelivered(_ done: @escaping () -> Void) {
        waiting.append(done)
        Task {
            try? await Task.sleep(for: .seconds(5))
            finishWaiting()
        }
    }

    private func finishWaiting() {
        let all = waiting
        waiting = []
        all.forEach { $0() }
    }

    #if DEBUG
    /// `-watchSample 1`: a place and a plan day, for the simulator, which has no paired phone app.
    static let sample = WidgetSnapshot(
        edition: "Geneva Bible, 1599", theme: "night",
        place: WidgetPlace(ref: VerseRef(book: "PSA", chapter: 23, verse: 4), title: "Psalm 23:4", chapterTitle: "Psalm 23",
                           excerpt: "Yea, though I should walke through the valley of the shadowe of death, I will feare no evill"),
        listening: WidgetPlace(ref: VerseRef(book: "PSA", chapter: 23, verse: 4), title: "Psalm 23:4", chapterTitle: "Psalm 23",
                               excerpt: "Yea, though I should walke through the valley"),
        plan: WidgetPlan(id: "mcheyne", name: "M'Cheyne's calendar", dayTitle: "December 10",
                         readings: [WidgetReading(title: "Ezra 1", start: VerseRef(book: "EZR", chapter: 1, verse: 1), done: true),
                                    WidgetReading(title: "John 2", start: VerseRef(book: "JHN", chapter: 2, verse: 1), done: false),
                                    WidgetReading(title: "1 Chronicles 4", start: VerseRef(book: "1CH", chapter: 4, verse: 1), done: false),
                                    WidgetReading(title: "Hebrews 9", start: VerseRef(book: "HEB", chapter: 9, verse: 1), done: false)],
                         finishedReadings: 1376, totalReadings: 1460))
    #endif
}

extension PhoneLink: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: (any Error)?) {
        let box = ContextBox(session.receivedApplicationContext)
        Task { @MainActor in self.take(box.context) }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        let box = ContextBox(context)
        Task { @MainActor in self.take(box.context) }
    }
}

/// Carries a received dictionary (data and strings only) to the main actor.
nonisolated private struct ContextBox: @unchecked Sendable {
    let context: [String: Any]
    init(_ context: [String: Any]) { self.context = context }
}
