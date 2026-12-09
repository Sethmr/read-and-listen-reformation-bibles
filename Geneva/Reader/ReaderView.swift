import GenevaCore
import SwiftUI
import UIKit

/// The reading surface: paginated text, one page or a two-page spread depending on the window.
/// Fills the whole window; the text keeps to the safe area. Talks to the controls only through
/// `AppModel`.
struct ReaderView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openMyNote) private var openMyNote
    @Environment(ReaderReport.self) private var report

    var body: some View {
        ReaderControllerRepresentable(
            model: model,
            openMyNote: openMyNote,
            report: report,
            inputs: ReaderInputs(settings: model.settings, jumpToken: model.jumpToken,
                                 contentRevision: model.contentRevision, selection: model.selection,
                                 reduceMotion: reduceMotion, chromeVisible: model.chromeVisible,
                                 chromeTop: model.keepsChromeVisible ? report.chromeTop : 0,
                                 chromeBottom: model.keepsChromeVisible ? report.chromeBottom : 0))
            .background(model.settings.theme.palette.background.color)
            .ignoresSafeArea()
    }
}

private struct ReaderControllerRepresentable: UIViewControllerRepresentable {
    let model: AppModel
    let openMyNote: OpenMyNoteAction
    let report: ReaderReport
    let inputs: ReaderInputs

    func makeUIViewController(context: Context) -> ReaderHostController {
        let controller = ReaderHostController(model: model)
        controller.openMyNote = openMyNote
        controller.report = report
        controller.apply(inputs)
        return controller
    }

    func updateUIViewController(_ controller: ReaderHostController, context: Context) {
        controller.openMyNote = openMyNote
        controller.report = report
        controller.apply(inputs)
    }
}

#Preview {
    ReaderView()
        .environment(AppModel.preview())
        .environment(ReaderReport())
}
