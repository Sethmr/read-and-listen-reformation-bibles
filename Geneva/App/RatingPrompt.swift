import GenevaCore
import StoreKit
import SwiftUI

/// Asking for a rating. The app uses the system's own prompt and nothing else: no dialog of its
/// own, no link out, and the app sends nothing anywhere. Whether the prompt shows is the
/// system's decision (it shows at most three times in 365 days, and never if the reader turned
/// "In-App Ratings & Reviews" off); the app is not told.
///
/// `RatingGate` in GenevaCore holds the rule for when the app may ask at all, and `AppModel`
/// names the calm moments (`ratingMoment`). This file is the last step: wait for the page to
/// settle, look again, ask.
enum RatingPrompt {
    /// "1.0.2". The prompt is asked for once in each version.
    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    /// Whether this launch is a reader's visit. A scripted debug launch (any `-geneva…`
    /// argument) is not: it counts nothing towards the prompt and never asks on its own.
    static var countsVisits: Bool {
        #if DEBUG
        !DebugLaunch.isScripted
        #else
        true
        #endif
    }

    /// From the moment to the prompt, so the turned page is at rest and read before anything
    /// comes over it.
    static let settle: Duration = .milliseconds(1200)
}

extension View {
    /// Asks for a rating at the model's calm moments. `isCalm` is what only the interface
    /// knows: nothing is over the page (no sheet, so no keyboard either, and no first-run hint).
    func asksForRating(isCalm: Bool) -> some View {
        modifier(RatingPromptModifier(isCalm: isCalm))
    }
}

private struct RatingPromptModifier: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.requestReview) private var requestReview
    @Environment(\.scenePhase) private var scenePhase
    let isCalm: Bool
    @State private var pending: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .onChange(of: model.ratingMoment) { askSoon() }
            // Anything that comes over the page while waiting calls the ask off. The model's
            // next calm moment tries again; nothing is recorded until the prompt is asked for.
            .onChange(of: isCalm) { if !isCalm { pending?.cancel() } }
            .onChange(of: scenePhase) { if scenePhase != .active { pending?.cancel() } }
            #if DEBUG
            .task {
                guard DebugLaunch.asksForRating else { return }
                try? await Task.sleep(for: .seconds(2))
                requestReview()
            }
            #endif
    }

    private func askSoon() {
        pending?.cancel()
        guard isCalm, scenePhase == .active else { return }
        pending = Task {
            try? await Task.sleep(for: RatingPrompt.settle)
            // Looked at again after the wait: narration may have started, or a verse been held.
            guard !Task.isCancelled, model.canAskForRatingNow else { return }
            requestReview()
            model.ratingWasAsked()
        }
    }
}
