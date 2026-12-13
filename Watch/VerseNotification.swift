import GenevaCore
import SwiftUI
import UserNotifications
import WatchKit

/// The long look of the iPhone's verse notifications on the watch: the reference in the accent
/// colour and the verse in large serif type, which the Digital Crown scrolls if it is long. The
/// phone writes both (Geneva/App/PlanReminders.swift); a tap opens the chapter on the wrist.
final class VerseNotificationController: WKUserNotificationHostingController<VerseNotificationView> {
    private var title = ""
    private var verse = ""

    override var body: VerseNotificationView {
        VerseNotificationView(title: title, verse: verse)
    }

    override func didReceive(_ notification: UNNotification) {
        title = notification.request.content.title
        verse = notification.request.content.body
    }
}

struct VerseNotificationView: View {
    let title: String
    let verse: String

    private let accent = ThemePalette.night.accent.watchColor

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(.headline, design: .serif))
                .foregroundStyle(accent)
            Text(verse)
                .font(.system(.title3, design: .serif))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
extension VerseNotificationView {
    static let sample = VerseNotificationView(
        title: "John 3:16",
        verse: "For God so loved the world, that he hath given his only begotten Son, that whosoever beleeveth in him, should not perish, but have everlasting life.")
}

#Preview { VerseNotificationView.sample }
#endif
