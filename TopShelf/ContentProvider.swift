import GenevaCore
@preconcurrency import TVServices
import UIKit
import os

nonisolated private let shelfLog = Logger(subsystem: "com.manugames.geneva", category: "top-shelf")

/// The Apple TV Top Shelf, shown when the app sits in the top row of the Home Screen: "Continue"
/// at the reader's place, and today's plan reading when a plan is followed. Each opens straight
/// into the reader (`AppLink`, the app's own scheme); Play starts the voice there. It reads only
/// the summary the app writes to the App Group (`WidgetSnapshot`) and draws a card for each.
nonisolated final class ContentProvider: TVTopShelfContentProvider {
    override func loadTopShelfContent() async -> (any TVTopShelfContent)? {
        let app = Self.appBundleID
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group." + app) else {
            shelfLog.error("No App Group container for \(app, privacy: .public)")
            return nil
        }
        guard let snapshot = WidgetSnapshot.load(from: container) else {
            shelfLog.notice("No summary from the app yet")
            return nil
        }
        shelfLog.notice("Top Shelf for \(snapshot.place.chapterTitle, privacy: .public)")
        let palette = (Theme(rawValue: snapshot.theme) ?? .night).palette
        var items = [Self.item(id: "continue", label: String(localized: "Continue"), title: snapshot.place.chapterTitle,
                               detail: snapshot.place.excerpt, ref: snapshot.place.ref, scheme: app, palette: palette)]
        if let plan = snapshot.plan, !plan.isPaused, !plan.isFinished, let next = plan.next {
            items.append(Self.item(id: "today", label: String(localized: "Today’s reading"), title: next.title,
                                   detail: plan.name, ref: next.start, scheme: app, palette: palette))
        }
        let section = TVTopShelfItemCollection(items: items)
        section.title = snapshot.edition
        return TVTopShelfSectionedContent(sections: [section])
    }

    /// The app's bundle id (and link scheme), from the extension's `<app>.TopShelf`.
    static var appBundleID: String {
        let own = Bundle.main.bundleIdentifier ?? "com.manugames.geneva.TopShelf"
        return own.hasSuffix(".TopShelf") ? String(own.dropLast(".TopShelf".count)) : own
    }

    private static func item(id: String, label: String, title: String, detail: String, ref: VerseRef, scheme: String,
                             palette: ThemePalette) -> TVTopShelfSectionedItem {
        let item = TVTopShelfSectionedItem(identifier: id)
        item.title = title
        item.imageShape = .hdtv
        if let url = card(id: id, label: label, title: title, detail: detail, palette: palette) {
            item.setImageURL(url, for: [.screenScale1x, .screenScale2x])
        }
        item.displayAction = TVTopShelfAction(url: AppLink.read(ref).url(scheme: scheme))
        item.playAction = TVTopShelfAction(url: AppLink.listen(ref).url(scheme: scheme))
        return item
    }

    /// A card in the app's own colours: what it is in the accent colour, the passage large in serif,
    /// a line of the text below. Written to Caches as a PNG the system loads.
    private static func card(id: String, label: String, title: String, detail: String, palette: ThemePalette) -> URL? {
        let size = CGSize(width: 1096, height: 616)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            palette.background.uiColor.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let inset: CGFloat = 64
            let width = size.width - inset * 2
            (label as NSString).draw(in: CGRect(x: inset, y: 70, width: width, height: 60), withAttributes: [
                .font: UIFont.systemFont(ofSize: 40, weight: .semibold),
                .foregroundColor: palette.accent.uiColor,
            ])
            (title as NSString).draw(in: CGRect(x: inset, y: 140, width: width, height: 150), withAttributes: [
                .font: serif(96, weight: .semibold),
                .foregroundColor: palette.text.uiColor,
            ])
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byWordWrapping
            paragraph.lineSpacing = 6
            (detail as NSString).draw(with: CGRect(x: inset, y: 310, width: width, height: 240),
                                      options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: [
                .font: serif(44, weight: .regular),
                .foregroundColor: palette.secondary.uiColor,
                .paragraphStyle: paragraph,
            ], context: nil)
        }
        guard let data = image.pngData() else { return nil }
        let url = URL.cachesDirectory.appendingPathComponent("topshelf-\(id)-\(abs(title.hashValue ^ detail.hashValue)).png")
        if !FileManager.default.fileExists(atPath: url.path) { try? data.write(to: url, options: .atomic) }
        return url
    }

    private static func serif(_ size: CGFloat, weight: UIFont.Weight) -> UIFont {
        let system = UIFont.systemFont(ofSize: size, weight: weight)
        return system.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: size) } ?? system
    }
}

private extension GenevaCore.RGBColor {
    nonisolated var uiColor: UIColor { UIColor(red: red, green: green, blue: blue, alpha: 1) }
}
