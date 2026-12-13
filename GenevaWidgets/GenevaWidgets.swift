import GenevaCore
import SwiftUI
import WidgetKit

// The widget extension (docs/WIDGETS.md). It reads the file the app writes into the App Group
// container (`WidgetSnapshot`) and nothing else: no Bible text, no network. A tap opens the
// app through its own links (`AppLink`).

@main
struct GenevaWidgetBundle: WidgetBundle {
    var body: some Widget {
        ReadingWidget()
    }
}

struct ReadingWidget: Widget {
    static let kind = "GenevaReading"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: ReadingProvider()) { entry in
            ReadingWidgetView(entry: entry)
        }
        .configurationDisplayName("Today's Reading")
        .description("Your next reading plan reading, or where you are reading, with a button to listen.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline])
        .contentMarginsDisabled()
    }
}

// MARK: - Timeline

struct ReadingEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

struct ReadingProvider: TimelineProvider {
    /// The app's bundle id: the links' scheme and the App Group's name.
    static var appBundleID: String { AppGroup.appBundleID(from: Bundle.main.bundleIdentifier ?? "com.manugames.geneva.widgets") }

    func placeholder(in context: Context) -> ReadingEntry { ReadingEntry(date: .now, snapshot: .sample) }

    func getSnapshot(in context: Context, completion: @escaping (ReadingEntry) -> Void) {
        completion(ReadingEntry(date: .now, snapshot: context.isPreview ? .sample : Self.current()))
    }

    /// Now, and again at midnight, when "Read today" no longer holds. The app asks for a new
    /// timeline whenever the place or the plans change.
    func getTimeline(in context: Context, completion: @escaping (Timeline<ReadingEntry>) -> Void) {
        let snapshot = Self.current()
        let now = Date.now
        let midnight = Calendar.current.startOfDay(for: now).addingTimeInterval(86_400 + 60)
        completion(Timeline(entries: [ReadingEntry(date: now, snapshot: snapshot),
                                      ReadingEntry(date: midnight, snapshot: snapshot)],
                            policy: .atEnd))
    }

    /// The app's latest file, or the opening of Genesis before the app has written one.
    static func current() -> WidgetSnapshot {
        AppGroup.containerURL(bundleID: appBundleID).flatMap(WidgetSnapshot.load(from:)) ?? .firstLaunch
    }
}

extension WidgetSnapshot {
    /// Before the app has been opened: the edition's own (`widget-samples.json`, a sibling
    /// edition), else the English.
    static var firstLaunch: WidgetSnapshot { EditionSamples.bundled?.firstLaunch ?? englishFirstLaunch }

    /// For the widget gallery.
    static var sample: WidgetSnapshot { EditionSamples.bundled?.sample ?? englishSample }

    static let englishFirstLaunch = WidgetSnapshot(
        edition: "Geneva Bible, 1599", theme: Theme.night.rawValue,
        place: WidgetPlace(ref: VerseRef(book: "GEN", chapter: 1, verse: 1), title: "Genesis 1:1",
                           chapterTitle: "Genesis 1",
                           excerpt: "In the beginning God created the heaven and the earth."))

    static let englishSample = WidgetSnapshot(
        edition: "Geneva Bible, 1599", theme: Theme.night.rawValue,
        place: WidgetPlace(ref: VerseRef(book: "PSA", chapter: 23, verse: 1), title: "Psalm 23:1",
                           chapterTitle: "Psalm 23", excerpt: "The Lord is my shepheard, I shall not want."),
        plan: WidgetPlan(id: "mcheyne", name: "M'Cheyne's calendar", dayTitle: "December 9",
                         readings: [WidgetReading(title: "1 Chronicles 4", start: VerseRef(book: "1CH", chapter: 4, verse: 1), done: true),
                                    WidgetReading(title: "Revelation 9", start: VerseRef(book: "REV", chapter: 9, verse: 1), done: false),
                                    WidgetReading(title: "Haggai 1", start: VerseRef(book: "HAG", chapter: 1, verse: 1), done: false),
                                    WidgetReading(title: "John 19", start: VerseRef(book: "JHN", chapter: 19, verse: 1), done: false)],
                         finishedReadings: 1373, totalReadings: 1460))
}

/// A sibling edition's two snapshots in its own language and text, written by
/// tools/edition_strings.py into Editions/<id>/Widgets/widget-samples.json. The sample's plan
/// day is left empty there and named here, as the plans screen names a day of M'Cheyne's
/// calendar, in the edition's language.
struct EditionSamples: Decodable {
    let firstLaunch: WidgetSnapshot
    let sample: WidgetSnapshot

    static let bundled: EditionSamples? = {
        guard let url = Bundle.main.url(forResource: "widget-samples", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              var samples = try? JSONDecoder().decode(EditionSamples.self, from: data) else { return nil }
        if var plan = samples.sample.plan, plan.dayTitle.isEmpty {
            let language = Bundle.main.preferredLocalizations.first ?? "en"
            plan.dayTitle = Date.now.formatted(Date.FormatStyle(locale: Locale(identifier: language)).month(.wide).day())
            var sample = samples.sample
            sample.plan = plan
            samples = EditionSamples(firstLaunch: samples.firstLaunch, sample: sample)
        }
        return samples
    }()
}

// MARK: - What a widget says

/// The words and links one entry shows, worked out once for every size.
struct ReadingContent {
    let snapshot: WidgetSnapshot
    let date: Date

    private var scheme: String { ReadingProvider.appBundleID }
    private var plan: WidgetPlan? { snapshot.plan }
    /// A plan with a reading still to do today, and not paused.
    private var due: WidgetReading? { plan.flatMap { $0.isPaused ? nil : $0.next } }

    var palette: ThemePalette { ThemePalette.palette(for: Theme(rawValue: snapshot.theme) ?? .night) }
    var isDark: Bool { (Theme(rawValue: snapshot.theme) ?? .night).isDark }

    /// "Today's reading", "Read today", or "Reading".
    var label: String {
        if due != nil { return String(localized: "Today's reading") }
        if let plan, !plan.isPaused, !plan.isFinished, plan.readOn(date, calendar: .current) {
            return String(localized: "Read today")
        }
        return String(localized: "Reading")
    }

    /// "Revelation 9", or "Psalm 23".
    var title: String { due?.title ?? snapshot.place.chapterTitle }

    /// "December 9 · M'Cheyne's calendar", or the verse's opening words.
    var subtitle: String {
        if let plan, due != nil { return "\(plan.dayTitle) \u{00B7} \(plan.name)" }
        return snapshot.place.excerpt
    }

    /// The reading or verse opened by a tap.
    var openURL: URL { AppLink.read(due?.start ?? snapshot.place.ref).url(scheme: scheme) }

    /// Listen to the reading, or carry on where listening stopped.
    var listenURL: URL { AppLink.listen(due?.start).url(scheme: scheme) }

    var listenLabel: String {
        due == nil && snapshot.listening != nil ? String(localized: "Continue") : String(localized: "Listen")
    }

    /// The Listen button read aloud with where it goes: "Continue listening, Psalm 23, verse 4",
    /// or "Listen, Revelation 9".
    var listenSpoken: Text {
        if due == nil, let place = snapshot.listening {
            return Text("Continue listening, \(place.chapterTitle), verse \(place.ref.verse)")
        }
        return Text("Listen, \(title)")
    }

    /// The day's readings with their ticks, when a plan is being read.
    var readings: [WidgetReading] { due != nil ? plan?.readings ?? [] : [] }

    /// Readings done of all, for the round Lock Screen widget; nil with no plan.
    var progress: Double? {
        guard let plan, plan.totalReadings > 0 else { return nil }
        return Double(plan.finishedReadings) / Double(plan.totalReadings)
    }
}

// MARK: - Views

struct ReadingWidgetView: View {
    let entry: ReadingEntry
    @Environment(\.widgetFamily) private var family

    private var content: ReadingContent { ReadingContent(snapshot: entry.snapshot, date: entry.date) }

    var body: some View {
        switch family {
        case .accessoryInline:
            Label(content.title, systemImage: "book.closed")
                .widgetURL(content.openURL)
                .containerBackground(.clear, for: .widget)
        case .accessoryCircular:
            CircularView(content: content)
                .widgetURL(content.openURL)
                .containerBackground(.clear, for: .widget)
        case .accessoryRectangular:
            RectangularView(content: content)
                .widgetURL(content.openURL)
                .containerBackground(.clear, for: .widget)
        case .systemMedium:
            MediumView(content: content)
                .widgetURL(content.openURL)
                .containerBackground(content.palette.background.swiftUI, for: .widget)
        default:
            SmallView(content: content)
                .widgetURL(content.openURL)
                .containerBackground(content.palette.background.swiftUI, for: .widget)
        }
    }
}

extension GenevaCore.RGBColor {
    var swiftUI: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: 1) }
}

/// The label, title and subtitle, in the reader's typeface family (serif) and colours.
private struct Heading: View {
    let content: ReadingContent
    var subtitleLines: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(content.label.uppercased())
                .font(.caption2.weight(.semibold))
                .tracking(0.8)
                .foregroundStyle(content.palette.accent.swiftUI)
                .widgetAccentable()
                // Read as words: VoiceOver may spell out a word set in capitals.
                .accessibilityLabel(Text(content.label))
            Text(content.title)
                .font(.system(.title3, design: .serif).weight(.semibold))
                .foregroundStyle(content.palette.text.swiftUI)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            Text(content.subtitle)
                .font(.system(.footnote, design: .serif))
                .foregroundStyle(content.palette.secondary.swiftUI)
                .lineLimit(subtitleLines)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct SmallView: View {
    let content: ReadingContent
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // At the accessibility text sizes the title and one line under it fill the widget;
        // the whole widget opens the app, so "Open" goes.
        let large = dynamicTypeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: 0) {
            Heading(content: content, subtitleLines: large ? 1 : 3)
            Spacer(minLength: 6)
            if !large {
                HStack(spacing: 4) {
                    Image(systemName: "book.closed")
                    Text("Open")
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(content.palette.accent.swiftUI)
                .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(16)
    }
}

private struct MediumView: View {
    let content: ReadingContent
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // At the accessibility text sizes: the heading and Listen only. The day's list would be
        // cut to a few letters a line, and the whole widget already opens the reading.
        let large = dynamicTypeSize.isAccessibilitySize
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                Heading(content: content, subtitleLines: large ? 1 : content.readings.isEmpty ? 4 : 2)
                Spacer(minLength: 6)
                HStack(spacing: 8) {
                    Link(destination: content.listenURL) {
                        ActionLabel(title: content.listenLabel, systemImage: "play.fill", content: content, filled: true)
                    }
                    .accessibilityLabel(content.listenSpoken)
                    if !large {
                        Link(destination: content.openURL) {
                            ActionLabel(title: String(localized: "Open"), systemImage: "book.closed", content: content, filled: false)
                        }
                        .accessibilityLabel(Text("Open \(content.title)"))
                    }
                }
                .fixedSize()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !content.readings.isEmpty && !large {
                ReadingList(content: content)
                    .frame(width: 128, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(16)
    }
}

private struct ActionLabel: View {
    let title: String
    let systemImage: String
    let content: ReadingContent
    let filled: Bool

    var body: some View {
        Label(title, systemImage: systemImage)
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .foregroundStyle(filled ? content.palette.background.swiftUI : content.palette.accent.swiftUI)
            .background(filled ? content.palette.accent.swiftUI : content.palette.rule.swiftUI, in: Capsule())
    }
}

/// The day's readings, each with its tick.
private struct ReadingList: View {
    let content: ReadingContent

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(content.readings.prefix(4).enumerated()), id: \.offset) { _, reading in
                HStack(spacing: 6) {
                    Image(systemName: reading.done ? "checkmark.circle.fill" : "circle")
                        .font(.caption2)
                        .foregroundStyle(reading.done ? content.palette.accent.swiftUI : content.palette.secondary.swiftUI)
                    Text(reading.title)
                        .font(.system(.caption, design: .serif))
                        .foregroundStyle(reading.done ? content.palette.secondary.swiftUI : content.palette.text.swiftUI)
                        .strikethrough(reading.done, color: content.palette.secondary.swiftUI)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(reading.done ? Text("\(reading.title), read") : Text(reading.title))
            }
        }
        .padding(.top, 2)
    }
}

private struct RectangularView: View {
    let content: ReadingContent

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(content.label)
                .font(.caption2.weight(.semibold))
                .widgetAccentable()
            Text(content.title)
                .font(.system(.headline, design: .serif))
                .lineLimit(1)
            Text(content.subtitle)
                .font(.system(.caption, design: .serif))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct CircularView: View {
    let content: ReadingContent

    var body: some View {
        if let progress = content.progress {
            Gauge(value: progress) {
                Image(systemName: "book.closed")
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .accessibilityLabel(Text(content.title))
            .accessibilityValue(Text("\(Int((progress * 100).rounded())) percent of the plan read"))
        } else {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "book.closed")
                    .font(.title2)
            }
            .accessibilityLabel(Text(content.title))
        }
    }
}

#if DEBUG
#Preview("Small", as: .systemSmall) {
    ReadingWidget()
} timeline: {
    ReadingEntry(date: .now, snapshot: .sample)
    ReadingEntry(date: .now, snapshot: .firstLaunch)
}

#Preview("Medium", as: .systemMedium) {
    ReadingWidget()
} timeline: {
    ReadingEntry(date: .now, snapshot: .sample)
    ReadingEntry(date: .now, snapshot: .firstLaunch)
}
#endif
