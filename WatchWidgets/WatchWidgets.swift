import GenevaCore
import SwiftUI
import WidgetKit

/// The watch-face and Smart Stack widgets: the verse of the day, and today's plan reading. They
/// read only the feed the watch app keeps in the App Group (`WatchFeed`): the verses of the
/// coming days with their words, and the iPhone's last summary. A tap opens the verse or the
/// reading on the wrist.
@main
struct WatchWidgetBundle: WidgetBundle {
    var body: some Widget {
        VerseOfTheDayWidget()
        TodaysReadingWidget()
    }
}

struct FeedEntry: TimelineEntry {
    let date: Date
    let day: WatchFeed.Day?
    let plan: WidgetPlan?

    static let sample = FeedEntry(
        date: .now,
        day: WatchFeed.Day(date: .now, ref: VerseRef(book: "PSA", chapter: 119, verse: 105), title: "Psalm 119:105",
                           text: "Thy word is a lantern unto my feet, and a light unto my path."),
        plan: WidgetPlan(id: "mcheyne", name: "M'Cheyne", dayTitle: "",
                         readings: [WidgetReading(title: "Genesis 1", start: VerseRef(book: "GEN", chapter: 1, verse: 1), done: true),
                                    WidgetReading(title: "Matthew 1", start: VerseRef(book: "MAT", chapter: 1, verse: 1), done: false)],
                         finishedReadings: 1, totalReadings: 1460))
}

struct FeedProvider: TimelineProvider {
    func placeholder(in context: Context) -> FeedEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (FeedEntry) -> Void) {
        completion(context.isPreview ? .sample : entries(from: .now).first ?? FeedEntry(date: .now, day: nil, plan: nil))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FeedEntry>) -> Void) {
        let list = entries(from: .now)
        // One entry a day; past the last, ask again (the app writes the feed three weeks ahead).
        completion(Timeline(entries: list.isEmpty ? [FeedEntry(date: .now, day: nil, plan: nil)] : list,
                            policy: .after(list.last.map { Calendar.current.date(byAdding: .day, value: 1, to: $0.date) ?? $0.date }
                                           ?? .now.addingTimeInterval(3_600))))
    }

    private func entries(from now: Date) -> [FeedEntry] {
        guard let id = Bundle.main.bundleIdentifier,
              let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: WatchFeed.appGroup(forBundleID: id)),
              let feed = WatchFeed.load(from: container) else { return [] }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        return feed.days.filter { $0.date >= today }.map { day in
            let at = max(day.date, now)
            return FeedEntry(date: at, day: day, plan: feed.plan(on: at, calendar: calendar))
        }
    }
}

/// The iPhone app's link scheme (its bundle id), which the watch app reads too.
private let scheme = WatchLink.companionBundleID(of: AppGroup.appBundleID(from: Bundle.main.bundleIdentifier ?? ""))

// MARK: - Verse of the day

struct VerseOfTheDayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "verse-of-the-day", provider: FeedProvider()) { entry in
            VerseOfTheDayView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName(Text("Verse of the day"))
        .description(Text("A verse each day, from the list the verse notifications draw on."))
        .supportedFamilies([.accessoryRectangular, .accessoryInline])
    }
}

struct VerseOfTheDayView: View {
    let entry: FeedEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let day = entry.day {
            switch family {
            case .accessoryInline:
                Text(day.title)
                    .widgetURL(AppLink.read(day.ref).url(scheme: scheme))
            default:
                VStack(alignment: .leading, spacing: 1) {
                    Text(day.title)
                        .font(.headline)
                        .widgetAccentable()
                    Text(day.text)
                        .font(.system(.footnote, design: .serif))
                        .lineLimit(3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .widgetURL(AppLink.read(day.ref).url(scheme: scheme))
            }
        } else {
            Text("Verse of the day")
        }
    }
}

// MARK: - Today's reading

struct TodaysReadingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "todays-reading", provider: FeedProvider()) { entry in
            TodaysReadingView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName(Text("Today’s reading"))
        .description(Text("Today’s readings of the plan you follow, as your iPhone last sent them."))
        .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

struct TodaysReadingView: View {
    let entry: FeedEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let plan = entry.plan {
            let done = plan.readings.filter(\.done).count
            let link = (plan.next ?? plan.readings.first).map { AppLink.read($0.start).url(scheme: scheme) }
            switch family {
            case .accessoryCircular:
                Gauge(value: Double(done), in: 0...Double(max(plan.readings.count, 1))) {
                    Image(systemName: "book")
                } currentValueLabel: {
                    Text(verbatim: "\(done)/\(plan.readings.count)")
                }
                .gaugeStyle(.accessoryCircular)
                // Said as words, not "3 slash 5".
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Today’s reading"))
                .accessibilityValue(Text("\(done) of \(plan.readings.count) readings"))
                .widgetURL(link)
            case .accessoryInline:
                if let next = plan.next {
                    Label(next.title, systemImage: "book")
                        .widgetURL(link)
                } else {
                    Label("Today’s reading", systemImage: "checkmark.circle")
                }
            default:
                VStack(alignment: .leading, spacing: 1) {
                    Text(plan.name)
                        .font(.headline)
                        .widgetAccentable()
                        .lineLimit(1)
                    ForEach(Array(plan.readings.prefix(3).enumerated()), id: \.offset) { _, reading in
                        Label {
                            Text(reading.title).lineLimit(1)
                        } icon: {
                            Image(systemName: reading.done ? "checkmark.circle.fill" : "circle")
                        }
                        .font(.footnote)
                        .foregroundStyle(reading.done ? .secondary : .primary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .widgetURL(link)
            }
        } else if let day = entry.day, family != .accessoryCircular {
            // No plan today: the verse of the day keeps the slot useful.
            VerseOfTheDayView(entry: entry)
                .widgetURL(AppLink.read(day.ref).url(scheme: scheme))
        } else {
            Image(systemName: "book")
                .font(.title3)
        }
    }
}
