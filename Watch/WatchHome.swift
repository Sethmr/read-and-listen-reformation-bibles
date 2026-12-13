import GenevaCore
import SwiftUI
import WatchKit

/// One scrolling list: the verse of the day, where you left off, today's reading, and Now
/// Playing. A row opens the chapter on the wrist; swiping it offers "Listen on iPhone".
struct WatchHome: View {
    @Environment(PhoneLink.self) private var phone
    @Environment(WatchBible.self) private var bible

    private let palette = ThemePalette.night

    var body: some View {
        ScrollViewReader { proxy in
        List {
            if let today = bible.today {
                Section {
                    verseOfTheDay(today)
                } header: {
                    Text("Verse of the day")
                }
            }
            if let snapshot = phone.snapshot {
                Section {
                    place(snapshot.listening ?? snapshot.place, listened: snapshot.listening != nil)
                } header: {
                    Text("Continue")
                }
                if let plan = snapshot.plan, !plan.isFinished {
                    Section {
                        today(plan)
                    } header: {
                        Text("Today’s reading")
                    }
                    .id("today")
                }
            } else {
                Text("Open the app on your iPhone once, and your place shows here.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section {
                NavigationLink(value: WatchRoute.nowPlaying) {
                    Label("Now Playing", systemImage: "play.circle")
                }
            }
            if phone.unreachable {
                Text("Your iPhone could not be reached. Open the app there and try again.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle(Self.appName)
        .tint(palette.accent.watchColor)
        #if DEBUG
        .onAppear {
            // `-watchScrollTo today`: for a screenshot of the plan's day.
            if let id = UserDefaults.standard.string(forKey: "watchScrollTo") { proxy.scrollTo(id, anchor: .top) }
        }
        #endif
        }
    }

    /// The name under the app's icon ("Geneva"), short enough for the watch's title.
    static let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Bible"

    private func verseOfTheDay(_ day: WatchFeed.Day) -> some View {
        NavigationLink(value: WatchRoute.reader(day.ref)) {
            VStack(alignment: .leading, spacing: 4) {
                Text(day.title)
                    .font(.headline)
                    .foregroundStyle(palette.accent.watchColor)
                Text(day.text)
                    .font(.system(.body, design: .serif))
                    .lineLimit(6)
            }
        }
        .swipeActions { listenAction(from: day.ref) }
    }

    private func place(_ place: WidgetPlace, listened: Bool) -> some View {
        NavigationLink(value: WatchRoute.reader(place.ref)) {
            VStack(alignment: .leading, spacing: 4) {
                Text(place.title)
                    .font(.headline)
                Text(place.excerpt)
                    .font(.system(.footnote, design: .serif))
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
        }
        .swipeActions { listenAction(from: listened ? nil : place.ref) }
    }

    /// Swipe a row: the iPhone plays from there (nil: where listening stopped).
    private func listenAction(from ref: VerseRef?) -> some View {
        Button {
            phone.listen(from: ref)
            WKInterfaceDevice.current().play(.click)
        } label: {
            Label("Listen on iPhone", systemImage: "iphone.radiowaves.left.and.right")
        }
        .tint(palette.accent.watchColor)
    }

    @ViewBuilder
    private func today(_ plan: WidgetPlan) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(plan.name).font(.footnote.weight(.semibold))
            Text(plan.dayTitle).font(.caption2).foregroundStyle(.secondary)
        }
        ForEach(Array(plan.readings.enumerated()), id: \.offset) { _, reading in
            NavigationLink(value: WatchRoute.reader(reading.start)) {
                Label {
                    Text(reading.title)
                        .strikethrough(reading.done)
                        .foregroundStyle(reading.done ? .secondary : .primary)
                } icon: {
                    Image(systemName: reading.done ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(reading.done ? palette.accent.watchColor : .secondary)
                }
            }
            .swipeActions { listenAction(from: reading.start) }
            .accessibilityValue(reading.done ? Text("Read") : Text("Not read yet"))
        }
    }
}

extension RGBColor {
    var watchColor: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: 1) }
}
