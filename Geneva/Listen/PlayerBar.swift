import GenevaCore
import SwiftUI

/// The listening controls. Fills the width it is given and is exactly
/// `PlayerBarMetrics.height` tall. Less used controls fold into a "More" menu when the width
/// is short; nothing here looks at the device.
struct PlayerBar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ChromeGlassContainer(spacing: 8) {
            // Picks the first row whose controls fit the width given; the last always fits.
            ViewThatFits(in: .horizontal) {
                row(.full)
                row(.folded)
                row(.narrow)
            }
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity)
        .frame(height: PlayerBarMetrics.height)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .transaction { if reduceMotion { $0.animation = nil; $0.disablesAnimations = true } }
    }

    /// full: every control in the row. folded: speed and timer in "More". narrow: "My note"
    /// joins them there, so the reference keeps some room.
    private enum Fit { case full, folded, narrow }

    private func row(_ fit: Fit) -> some View {
        HStack(spacing: 2) {
            BarButton(systemImage: "xmark", label: String(localized: "Close player")) { model.listening.stop() }
            PlayControls()
            CentreSlot(style: fit == .full ? .full : .short, idealWidth: fit == .full ? 96 : 64)
                .layoutPriority(1)
            if fit == .full {
                SpeedMenu()
                SleepMenu()
            }
            if fit != .narrow {
                NoteButton()
            }
            if fit != .full {
                MoreMenu(includesNote: fit == .narrow)
            }
        }
        .padding(.horizontal, 6)
        .frame(height: 52)
        .chromeGlass(in: .capsule)
    }
}

/// Minimum hit target for every control in the bar.
private let barHitSize: CGFloat = 44

private extension View {
    /// The bar is a fixed height and its type stops growing at xxLarge, so its controls stay
    /// small at the accessibility text sizes. There a long press shows the control large in
    /// the middle of the screen, under this name.
    func barLargeContent(_ title: String, systemImage: String) -> some View {
        accessibilityShowsLargeContentViewer {
            Label(title, systemImage: systemImage)
        }
    }
}

private struct BarButton: View {
    let systemImage: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.medium))
                .frame(minWidth: barHitSize, minHeight: barHitSize)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .accessibilityLabel(label)
        .barLargeContent(label, systemImage: systemImage)
    }
}

private struct PlayControls: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let listening = model.listening
        let playing = listening.isPlaying
        HStack(spacing: 0) {
            BarButton(systemImage: "backward.end", label: String(localized: "Back one verse")) { listening.skipVerse(-1) }
            BarButton(systemImage: playing ? "pause.fill" : "play.fill", label: playing ? String(localized: "Pause") : String(localized: "Play")) {
                if listening.isPlaying {
                    listening.pause()
                } else {
                    listening.playOrStart(from: model.position)
                }
            }
            .font(.title3)
            // The label names what a tap does; the value says what is happening now, or why
            // the last Play did not start (the centre of the bar may be showing something else).
            .accessibilityValue(playing ? String(localized: "Playing") : (listening.problem?.message ?? String(localized: "Paused")))
            BarButton(systemImage: "forward.end", label: String(localized: "Forward one verse")) { listening.skipVerse(1) }
        }
    }
}

/// The reference being read, a problem, or "Back to the reading" while the page is not
/// following the audio.
private struct CentreSlot: View {
    @Environment(AppModel.self) private var model
    let style: ReferenceStyle
    /// What the slot asks for when the row is measured; it takes any spare room after that,
    /// and the text shrinks a little before it is cut.
    let idealWidth: CGFloat

    var body: some View {
        content
            .frame(minWidth: 0, idealWidth: idealWidth, maxWidth: .infinity)
    }

    @ViewBuilder private var content: some View {
        let listening = model.listening
        if listening.isActive && !listening.following {
            // In the folded rows the slot is about 90 points wide on a 393-point phone: the arrow
            // and wider padding left the words too little room, and "Back to the reading" was
            // cut. There the words take the whole slot in two lines; the full row keeps the arrow.
            Button { listening.returnToReading() } label: {
                Group {
                    if style == .full {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.uturn.backward")
                                .accessibilityHidden(true)
                            Text("Back to the reading")
                                .lineLimit(2)
                                .minimumScaleFactor(0.7)
                                .multilineTextAlignment(.leading)
                        }
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 8)
                    } else {
                        // Two-line text shrinks only when it runs out of height, and wraps "the
                        // reading" onto a third line it is not allowed rather than shrinking, so
                        // it was cut. Here the type steps down until the words, wrapped at the
                        // slot's own width, take two lines at most (the narrowest phone at the
                        // bar's largest text size needs the smaller steps).
                        ViewThatFits(in: .vertical) {
                            BackToReadingText(font: .subheadline)
                            BackToReadingText(font: .footnote)
                            Text("Back to the reading")
                                .font(.caption.weight(.semibold))
                                .lineLimit(2)
                                .minimumScaleFactor(0.7)
                                .multilineTextAlignment(.center)
                        }
                        // The height the test is made against: two lines at the bar's largest
                        // text size, inside the 52-point bar. Without it nothing above limits
                        // the height and the first, tallest choice always passes.
                        .frame(height: 48)
                        .padding(.horizontal, 4)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: barHitSize)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.tint)
            .accessibilityLabel("Back to the reading")
            .accessibilityValue(reference)
            .barLargeContent(String(localized: "Back to the reading"), systemImage: "arrow.uturn.backward")
        } else if let problem = listening.problem {
            Text(problem.message)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .multilineTextAlignment(.center)
                .accessibilityShowsLargeContentViewer()
        } else {
            Text(listening.currentVerse.map { model.format($0, style: style) } ?? "")
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .accessibilityLabel("Reading")
                .accessibilityValue(reference)
                .accessibilityShowsLargeContentViewer { Text(reference) }
        }
    }

    private var reference: String {
        model.listening.currentVerse.map { model.format($0) } ?? ""
    }
}

/// "Back to the reading" wrapped at the width it is given, as tall as that makes it, so a
/// `ViewThatFits(in: .vertical)` can tell whether it takes more lines than the bar has room for.
private struct BackToReadingText: View {
    let font: Font

    var body: some View {
        Text("Back to the reading")
            .font(font.weight(.semibold))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct NoteButton: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openMyNote) private var openMyNote

    var body: some View {
        let verse = model.listening.currentVerse
        let hasNote = verse.flatMap { model.note(for: $0) } != nil
        BarButton(systemImage: hasNote ? "note.text" : "square.and.pencil", label: String(localized: "My note")) {
            if let verse { openMyNote(verse) }
        }
        .disabled(verse == nil)
        .accessibilityValue(verse.map { model.format($0) } ?? "")
    }
}

// MARK: Speed and sleep timer

private func rateText(_ rate: Double) -> String {
    rate.formatted(.number.precision(.fractionLength(0...2))) + "x"
}

private struct SpeedMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let rate = model.listening.rate
        Menu {
            SpeedPicker()
        } label: {
            Text(rateText(rate))
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 6)
                .frame(minWidth: barHitSize, minHeight: barHitSize)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .accessibilityLabel("Speed")
        .accessibilityValue(rateText(rate))
        .barLargeContent(String(localized: "Speed \(rateText(rate))"), systemImage: "gauge.with.dots.needle.33percent")
    }
}

private struct SpeedPicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Picker("Speed", selection: Binding(get: { model.listening.rate },
                                           set: { model.listening.setRate($0) })) {
            ForEach(ListeningModel.rates, id: \.self) { rate in
                Text(rateText(rate)).tag(rate)
            }
        }
    }
}

private struct SleepMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        // Re-read now and then so "N minutes left" counts down; nothing else changes as time passes.
        TimelineView(.periodic(from: .now, by: 15)) { _ in menu }
    }

    private var menu: some View {
        let armed = model.listening.sleepTimer != .off
        return Menu {
            SleepChoices()
        } label: {
            Image(systemName: armed ? "moon.zzz.fill" : "moon.zzz")
                .font(.body.weight(.medium))
                .foregroundStyle(armed ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                .frame(minWidth: barHitSize, minHeight: barHitSize)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Sleep timer")
        .accessibilityValue(sleepTimerDescription(model.listening))
        .barLargeContent(armed ? String(localized: "Sleep timer: \(sleepTimerDescription(model.listening))") : String(localized: "Sleep timer"),
                         systemImage: armed ? "moon.zzz.fill" : "moon.zzz")
    }
}

private func sleepTimerDescription(_ listening: ListeningModel) -> String {
    switch listening.sleepTimer {
    case .off: return String(localized: "Off")
    case .endOfChapter: return String(localized: "End of chapter")
    case .until:
        let minutes = Int(((listening.sleepTimeRemaining ?? 0) / 60).rounded(.up))
        return minutes == 1 ? String(localized: "1 minute left") : String(localized: "\(minutes) minutes left")
    }
}

private struct SleepChoices: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let listening = model.listening
        let timer = listening.sleepTimer
        if case .until = timer {
            Text(sleepTimerDescription(listening))
        }
        choice(String(localized: "Off"), checked: timer == .off) { listening.setSleepTimer(.off) }
        choice(String(localized: "End of chapter"), checked: timer == .endOfChapter) { listening.setSleepTimer(.endOfChapter) }
        // The choice the running timer was set from keeps its check mark while it counts
        // down (the line above the choices says how long is left); choosing it again starts
        // it over.
        let activeMinutes = listening.activeSleepMinutes
        ForEach(ListeningModel.sleepTimerMinutes, id: \.self) { minutes in
            choice(String(localized: "\(minutes) minutes"), checked: activeMinutes == minutes) { listening.setSleepTimer(minutes: minutes) }
        }
    }

    private func choice(_ title: String, checked: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if checked {
                Label(title, systemImage: "checkmark")
            } else {
                Text(title)
            }
        }
    }
}

/// Speed and sleep timer (and on the narrowest bar "My note") in one menu.
private struct MoreMenu: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openMyNote) private var openMyNote
    let includesNote: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { _ in menu }
    }

    private var menu: some View {
        let listening = model.listening
        let armed = listening.sleepTimer != .off
        return Menu {
            if let verse = listening.currentVerse {
                Text("Reading \(model.format(verse))")
                if includesNote {
                    Button("My note", systemImage: "square.and.pencil") { openMyNote(verse) }
                }
            }
            Menu {
                SpeedPicker()
            } label: {
                Label("Speed: \(rateText(listening.rate))", systemImage: "gauge.with.dots.needle.33percent")
            }
            Menu {
                SleepChoices()
            } label: {
                Label("Sleep timer: \(sleepTimerDescription(listening))", systemImage: armed ? "moon.zzz.fill" : "moon.zzz")
            }
        } label: {
            Image(systemName: armed ? "moon.zzz.fill" : "ellipsis")
                .font(.body.weight(.medium))
                .foregroundStyle(armed ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                .frame(minWidth: barHitSize, minHeight: barHitSize)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("More")
        .accessibilityValue("Speed \(rateText(listening.rate)), sleep timer \(sleepTimerDescription(listening))")
        .barLargeContent(String(localized: "More"), systemImage: "ellipsis")
    }
}

#Preview {
    PlayerBar()
        .environment(AppModel.preview())
        .padding()
}
