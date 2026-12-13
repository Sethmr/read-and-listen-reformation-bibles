import GenevaCore
import SwiftUI

/// Asked once, before the first narration download on this device: each book is downloaded when
/// it is chosen, and books not used lately are removed again. States the size, as App Review
/// asks (4.2.3) and as the iPhone's card does.
struct NarrationConsentCard: View {
    let book: String

    @Environment(AppModel.self) private var model
    @Environment(ReadAlongRuntime.self) private var runtime
    @AppStorage(ReadAlongPreferences.textSizeKey) private var textSize: ReadAlongTextSize = .large

    private var palette: ThemePalette { model.settings.theme.palette }
    private var scale: CGFloat { textSize.interfaceScale }

    var body: some View {
        let name = model.store.book(book)?.name ?? book
        let bookSize = runtime.books.size(of: book).map(\.narrationSizeText)
        let budget = runtime.books.budget.narrationSizeText
        ScrollView(.vertical) {
        VStack(alignment: .leading, spacing: 28) {
            Text("Listen on this device?")
                .font(.readAlong(.title2, scale: scale, weight: .semibold))
                .foregroundStyle(palette.text.color)
            Text("The narration of each book is downloaded from the App Store when you choose it. Books you have not listened to lately are removed again, so the narration never takes more than about \(budget) here.")
                .foregroundStyle(palette.text.color)
                .fixedSize(horizontal: false, vertical: true)
            if let bookSize {
                Text("\(name) is \(bookSize).")
                    .foregroundStyle(palette.secondary.color)
            }
            Text("Reading needs no download.")
                .foregroundStyle(palette.secondary.color)
            HStack(spacing: 28) {
                Button("Download as needed") { runtime.allowDownloads() }
                    .buttonStyle(.borderedProminent)
                Button("Not now") { runtime.declineDownloads() }
            }
            .padding(.top, 8)
        }
        // The body text and buttons at the Text size on Apple TV (`ReadAlongScale.swift`).
        .readAlongFont(.body, scale: scale)
        .frame(maxWidth: 1100 * min(scale, 1.6), alignment: .leading)
        .padding(60)
        }
        .scrollClipDisabled()
    }
}
