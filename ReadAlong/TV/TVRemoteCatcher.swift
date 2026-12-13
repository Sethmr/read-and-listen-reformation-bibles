#if os(tvOS)
import SwiftUI
import UIKit

/// What the Siri Remote does in the reader while the bar is away (docs/APPLE_PLATFORMS.md,
/// "The Siri Remote").
struct TVRemoteActions {
    /// A click, or up or down: the bar comes back.
    var show: () -> Void
    /// Left or right, pressed or swiped: a verse back (-1) or on (1).
    var verse: (Int) -> Void
    /// Left or right held: a chapter back (-1) or on (1).
    var chapter: (Int) -> Void
    var playPause: () -> Void
}

/// Holds the focus while the bar is away and turns the remote's presses into reading moves.
/// UIKit, because SwiftUI's move command cannot tell a press of the clickpad's ring from a
/// press held down. Back (Menu) is left to the system, so it always goes back one screen; the
/// TV button and Siri never reach an app.
struct TVRemoteCatcher: UIViewRepresentable {
    let actions: TVRemoteActions
    /// For VoiceOver: what a click does, and where the voice is.
    let label: String
    let value: String

    func makeUIView(context: Context) -> TVRemoteCatcherView {
        let view = TVRemoteCatcherView()
        updateUIView(view, context: context)
        return view
    }

    func updateUIView(_ view: TVRemoteCatcherView, context: Context) {
        view.actions = actions
        view.accessibilityLabel = label
        view.accessibilityValue = value
    }
}

final class TVRemoteCatcherView: UIView {
    var actions: TVRemoteActions?

    /// How long left or right must be held to mean a chapter rather than a verse.
    static let holdTime: TimeInterval = 0.5

    private var hold: Timer?
    private var heldFired = false

    private static let handled: Set<UIPress.PressType> = [.leftArrow, .rightArrow, .upArrow, .downArrow, .select, .playPause]

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityIdentifier = "readalong.catcher"
        for direction in [UISwipeGestureRecognizer.Direction.left, .right, .up, .down] {
            let swipe = UISwipeGestureRecognizer(target: self, action: #selector(swiped(_:)))
            swipe.direction = direction
            addGestureRecognizer(swipe)
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var canBecomeFocused: Bool { true }

    @objc private func swiped(_ swipe: UISwipeGestureRecognizer) {
        switch swipe.direction {
        case .left: actions?.verse(-1)
        case .right: actions?.verse(1)
        default: actions?.show()
        }
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        for press in presses where press.type == .leftArrow || press.type == .rightArrow {
            let step = press.type == .leftArrow ? -1 : 1
            hold?.invalidate()
            heldFired = false
            hold = Timer.scheduledTimer(withTimeInterval: Self.holdTime, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.heldFired = true
                    self?.actions?.chapter(step)
                }
            }
        }
        passOn(presses) { super.pressesBegan($0, with: event) }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        for press in presses where Self.handled.contains(press.type) {
            switch press.type {
            case .leftArrow, .rightArrow:
                hold?.invalidate()
                hold = nil
                if !heldFired { actions?.verse(press.type == .leftArrow ? -1 : 1) }
                heldFired = false
            case .playPause:
                actions?.playPause()
            default:
                actions?.show()
            }
        }
        passOn(presses) { super.pressesEnded($0, with: event) }
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if presses.contains(where: { $0.type == .leftArrow || $0.type == .rightArrow }) {
            hold?.invalidate()
            hold = nil
            heldFired = false
        }
        passOn(presses) { super.pressesCancelled($0, with: event) }
    }

    override func pressesChanged(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        passOn(presses) { super.pressesChanged($0, with: event) }
    }

    /// Everything this view does not handle (Back, above all) goes on up the responder chain.
    private func passOn(_ presses: Set<UIPress>, _ send: (Set<UIPress>) -> Void) {
        let others = presses.filter { !Self.handled.contains($0.type) }
        if !others.isEmpty { send(others) }
    }

    override func accessibilityActivate() -> Bool {
        actions?.show()
        return true
    }
}
#endif
