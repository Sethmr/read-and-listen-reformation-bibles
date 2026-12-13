import GenevaCore
import SwiftUI

/// The first screen: carry on where you left off, today's reading of a plan you follow (kept in
/// your iCloud with the iPhone app), or choose a passage. Below, the few settings a room needs.
struct ReadAlongHome: View {
    @Environment(AppModel.self) private var model
    @Environment(ReadAlongNavigation.self) private var navigation
    @AppStorage(ReadAlongPreferences.textSizeKey) private var textSize: ReadAlongTextSize = .large
    @FocusState private var focus: String?

    private var palette: ThemePalette { model.settings.theme.palette }
    /// Every text here grows with the Text size on Apple TV (`ReadAlongScale.swift`).
    private var scale: CGFloat { textSize.interfaceScale }

    /// The same summary the iPhone's widgets show: the place, and the plan's next reading.
    private var snapshot: WidgetSnapshot {
        WidgetSnapshot(model: model, dayTitle: ReadAlongPlanText.dayTitle)
    }

    var body: some View {
        let snapshot = snapshot
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: Self.sectionSpacing) {
                header
                // A row that scrolls sideways when the cards no longer fit (the larger sizes).
                ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: Self.cardSpacing) {
                    HomeCard(id: "home.continue", symbol: "book.pages", label: "Continue", title: snapshot.place.chapterTitle,
                             detail: snapshot.place.excerpt, palette: palette, scale: scale) {
                        navigation.read(model.position.chapterRef)
                    }
                    .focused($focus, equals: "continue")
                    if let plan = snapshot.plan, let next = plan.next {
                        HomeCard(id: "home.today", symbol: "calendar", label: "Today’s reading",
                                 title: next.title,
                                 detail: "\(plan.name), \(plan.dayTitle)", palette: palette, scale: scale) {
                            model.go(to: next.start)
                            navigation.read(next.start.chapterRef)
                        }
                        .focused($focus, equals: "today")
                    }
                    HomeCard(id: "home.choose", symbol: "books.vertical", label: "Choose a passage",
                             title: String(localized: "All the books"),
                             detail: String(localized: "Pick a book and a chapter to hear it read."),
                             palette: palette, scale: scale) {
                        navigation.path = [.books]
                    }
                    .focused($focus, equals: "choose")
                }
                }
                .scrollClipDisabled()
                .tvFocusSection()
                ScrollView(.horizontal) {
                    settings
                }
                .scrollClipDisabled()
                .tvFocusSection()
            }
            .padding(.horizontal, Self.margin)
            .padding(.vertical, Self.margin * 0.6)
        }
        .scrollClipDisabled()
        .background(palette.background.color.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        // Continue is what a returning reader wants most; the system keeps the focus where it
        // was when they come back to this screen.
        .defaultFocus($focus, "continue")
        .onAppear {
            // Coming back from a passage opened at launch, nothing here has had the focus yet:
            // give it to Continue. Coming back later, the system puts it where it was.
            if focus == nil { focus = "continue" }
        }
        #if os(tvOS)
        .onPlayPauseCommand { navigation.resume(model) }
        #endif
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(model.store.edition)
                .font(.system(size: Self.titleSize * scale, weight: .semibold, design: .serif))
                .foregroundStyle(palette.text.color)
            Text("Read aloud, word by word")
                .font(.system(size: Self.titleSize * 0.45 * scale, design: .serif).italic())
                .foregroundStyle(palette.secondary.color)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var settings: some View {
        HStack(spacing: 28) {
            SettingButton(symbol: "textformat.size", name: "Text size", value: textSize.displayName, palette: palette,
                          scale: scale) {
                textSize = textSize.cycled()
            }
            .focused($focus, equals: "size")
            SettingButton(symbol: "speedometer", name: "Pace", value: ReadAlongPace(rate: model.listening.rate).displayName,
                          palette: palette, scale: scale) {
                model.listening.setRate(ReadAlongPace(rate: model.listening.rate).cycled().rawValue)
            }
            .focused($focus, equals: "pace")
            SettingButton(symbol: "circle.lefthalf.filled", name: "Theme", value: model.settings.theme.displayName,
                          palette: palette, scale: scale) {
                let all = Theme.allCases
                let at = all.firstIndex(of: model.settings.theme) ?? 0
                model.settings.theme = all[(at + 1) % all.count]
            }
            .focused($focus, equals: "theme")
        }
    }

    #if os(tvOS)
    static let margin: CGFloat = 90
    static let titleSize: CGFloat = 76
    static let cardSpacing: CGFloat = 48
    static let sectionSpacing: CGFloat = 64
    #else
    static let margin: CGFloat = 56
    static let titleSize: CGFloat = 52
    static let cardSpacing: CGFloat = 28
    static let sectionSpacing: CGFloat = 40
    #endif
}

/// One of the large choices on the first screen.
private struct HomeCard: View {
    let id: String
    let symbol: String
    let label: LocalizedStringKey
    let title: String
    let detail: String
    let palette: ThemePalette
    var scale: CGFloat = 1
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 16 * scale) {
                Label(label, systemImage: symbol)
                    .font(.readAlong(.headline, scale: scale))
                    .foregroundStyle(palette.accent.color)
                Text(title)
                    .font(.system(size: Self.titleSize * scale, weight: .semibold, design: .serif))
                    .foregroundStyle(palette.text.color)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                Text(detail)
                    .font(.system(size: Self.detailSize * scale, design: .serif))
                    .foregroundStyle(palette.secondary.color)
                    .lineLimit(4)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(Self.padding * scale)
            .frame(width: Self.width * scale, height: Self.height * scale, alignment: .topLeading)
            .background(palette.rule.color.opacity(0.55))
        }
        .accessibilityIdentifier(id)
        #if os(tvOS)
        .buttonStyle(.card)
        #else
        .buttonStyle(.plain)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .hoverEffect()
        #endif
    }

    #if os(tvOS)
    static let width: CGFloat = 520
    static let height: CGFloat = 420
    static let padding: CGFloat = 40
    static let titleSize: CGFloat = 50
    static let detailSize: CGFloat = 30
    #else
    static let width: CGFloat = 300
    static let height: CGFloat = 280
    static let padding: CGFloat = 26
    static let titleSize: CGFloat = 30
    static let detailSize: CGFloat = 19
    #endif
}

/// A setting that steps to its next value on each press, saying what it is now.
private struct SettingButton: View {
    let symbol: String
    let name: LocalizedStringKey
    let value: String
    let palette: ThemePalette
    var scale: CGFloat = 1
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label {
                Text("\(Text(name)): \(Text(value).bold())")
            } icon: {
                Image(systemName: symbol)
            }
            .readAlongFont(.headline, scale: scale, weight: .medium)
        }
        #if os(visionOS)
        .buttonStyle(.bordered)
        #endif
    }
}

/// How plan days are named, as the iPhone's plan screens name them (`PlanText` there).
enum ReadAlongPlanText {
    static func dayTitle(_ plan: ReadingPlan, day: Int) -> String {
        guard plan.calendarDay(for: .now, calendar: .current) != nil else { return String(localized: "Day \(day)") }
        // M'Cheyne's calendar: day 1 is January 1, in a year without February 29.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let start = calendar.date(from: DateComponents(year: 2027, month: 1, day: 1))!
        let date = calendar.date(byAdding: .day, value: day - 1, to: start)!
        return date.formatted(Date.FormatStyle(timeZone: .gmt).month(.wide).day())
    }
}
