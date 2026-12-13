import GenevaCore
import SwiftUI

// The narration as a download (docs/NARRATION_DOWNLOAD.md): the card that asks, and the
// Narration section of Reading settings. Shown only when the build's narration is a download
// (`NarrationSource.download`); a build with the audio inside the app never shows either.

/// Asks whether to download the narration and states its size, before anything is downloaded
/// (App Review Guideline 4.2.3). Shown at the first launch, and whenever a listen button finds
/// the book missing. While the download runs it shows how far it has got instead.
struct NarrationOfferView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let narration = model.narration
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Image(systemName: "headphones")
                        .font(.largeTitle)
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                    Text("Hear the whole Bible read aloud")
                        .font(.title2.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    switch narration.phase {
                    case .downloading:
                        downloading(narration)
                    case .complete:
                        Text("The narration is on this device. Press Listen on any page.")
                    default:
                        offer(narration)
                    }
                }
                .frame(maxWidth: 560, alignment: .leading)
                .padding(24)
                .frame(maxWidth: .infinity)
            }
            .toolbar {
                // While it asks, the two buttons are the answer (a swipe down is "ask me later").
                if narration.phase == .downloading || narration.phase == .complete {
                    DoneToolbarItem { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
    }

    @ViewBuilder
    private func offer(_ narration: Narration) -> some View {
        let size = narration.remainingBytes.narrationSizeText
        if narration.hadNarrationInApp {
            Text("This update made the app smaller by moving the narration into a separate download of \(size). Download it again to keep listening.")
        } else {
            Text(introduction(narration, size: size))
        }
        Text("Reading works without it. A Wi-Fi connection is best for a download this size. You can also download it later in Reading settings, or by pressing Listen.")
            .foregroundStyle(.secondary)
        NarrationProblemText(phase: narration.phase)
        VStack(spacing: 12) {
            Button {
                narration.download(startingWith: model.position.book)
                if narration.phase == .downloading { dismiss() }
            } label: {
                Text("Download \(size)")
                    .frame(maxWidth: .infinity, minHeight: chromeHitSize)
            }
            .buttonStyle(.borderedProminent)
            Button {
                narration.decline()
                dismiss()
            } label: {
                Text("Not now")
                    .frame(maxWidth: .infinity, minHeight: chromeHitSize)
            }
            .buttonStyle(.bordered)
        }
        .padding(.top, 6)
    }

    private func downloading(_ narration: Narration) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("The narration is downloading. The book you were reading comes first, and each book can be played as soon as it arrives.")
            NarrationProgress(narration: narration)
            Button {
                dismiss()
            } label: {
                Text("OK")
                    .frame(maxWidth: .infinity, minHeight: chromeHitSize)
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private func introduction(_ narration: Narration, size: String) -> String {
        if let hours = narration.sizes?.roundedHours {
            return String(localized: "The narration, more than \(hours) hours of audio, is a separate download of \(size). It downloads in the background and stays on this device, so afterwards it plays with no internet connection.")
        }
        return String(localized: "The narration is a separate download of \(size). It downloads in the background and stays on this device, so afterwards it plays with no internet connection.")
    }
}

/// The Narration section of Reading settings.
struct NarrationSettingsSection: View {
    @Environment(AppModel.self) private var model
    @State private var confirmRemove = false

    var body: some View {
        let narration = model.narration
        if narration.source == .download {
            Section {
                status(narration)
            } header: {
                Text("Narration")
            } footer: {
                Text("The narration downloads once and stays on this device. Reading never needs it.")
            }
            .confirmationDialog("Remove the narration from this device?", isPresented: $confirmRemove, titleVisibility: .visible) {
                Button("Remove narration", role: .destructive) {
                    Task { await narration.removeAll() }
                }
            } message: {
                Text("This frees \(narration.bytesDone.narrationSizeText). You can download it again at any time.")
            }
        }
    }

    @ViewBuilder
    private func status(_ narration: Narration) -> some View {
        let total = narration.books.count
        let here = narration.booksOnDevice
        switch narration.phase {
        case .complete:
            LabeledContent("On this device", value: narration.totalBytes.narrationSizeText)
            removeButton
        case .downloading:
            NarrationProgress(narration: narration)
            Button("Stop downloading") { narration.decline() }
        default:
            if here > 0 {
                LabeledContent("Books on this device", value: "\(here) / \(total)")
            } else {
                LabeledContent("Not downloaded", value: narration.totalBytes.narrationSizeText)
            }
            NarrationProblemText(phase: narration.phase)
            Button {
                narration.download(startingWith: model.position.book)
            } label: {
                if narration.choice == .wanted {
                    Text("Try again")
                } else if here > 0 {
                    Text("Download the rest (\(narration.remainingBytes.narrationSizeText))")
                } else {
                    Text("Download narration (\(narration.remainingBytes.narrationSizeText))")
                }
            }
            if here > 0 { removeButton }
        }
    }

    private var removeButton: some View {
        Button("Remove narration", role: .destructive) { confirmRemove = true }
    }
}

/// A progress bar with what has arrived out of the whole.
private struct NarrationProgress: View {
    let narration: Narration

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ProgressView(value: narration.fraction)
            Text("\(narration.bytesDone.narrationSizeText) of \(narration.totalBytes.narrationSizeText)")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Narration download")
        .accessibilityValue(Text("\(Int((narration.fraction * 100).rounded())) percent, \(narration.bytesDone.narrationSizeText) of \(narration.totalBytes.narrationSizeText)"))
    }
}

/// Why the download stopped, when it did.
private struct NarrationProblemText: View {
    let phase: NarrationPhase

    var body: some View {
        switch phase {
        case .needsSpace(let needed):
            Text("There is not enough free space. Free up \(needed.narrationSizeText) and try again.")
                .foregroundStyle(.red)
        case .failed(let message):
            Text(message)
                .foregroundStyle(.red)
        default:
            EmptyView()
        }
    }
}
