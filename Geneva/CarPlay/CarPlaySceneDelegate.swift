import CarPlay
import GenevaCore

/// What the CarPlay scene needs from the app. `GenevaApp` sets it at launch, before any scene
/// connects; it stays nil only when the Bible data could not be opened.
enum CarPlayHost {
    static var model: AppModel?
}

/// The car screen (CarPlay Audio entitlement, granted 2026-12-09). It shows the books of the
/// Bible and their chapters with "Continue listening" at the top, and the system Now Playing screen. It shows
/// no Bible text, notes or settings, and nothing that needs reading while driving.
///
/// It plays through the same `ListeningModel` as the phone, so the place heard in the car is the
/// phone's place: the reader opens at that verse after the drive, and Now Playing, the lock
/// screen and the steering-wheel buttons all come from `NowPlayingController` as before.
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var library: CarPlayLibrary?

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didConnect interfaceController: CPInterfaceController) {
        let library = CarPlayLibrary(model: CarPlayHost.model, interface: interfaceController)
        self.library = library
        interfaceController.setRootTemplate(library.root, animated: false, completion: nil)
    }

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        library?.close()
        library = nil
        // The phone app may not be in front to save on its way out.
        CarPlayHost.model?.saveNow()
    }
}
