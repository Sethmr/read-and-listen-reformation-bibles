import GenevaCore
import MediaPlayer
import UIKit

/// The lock screen, Control Centre, headphone and CarPlay side of listening.
final class NowPlayingController {
    private let model: AppModel
    private var commandTargets: [(MPRemoteCommand, Any)] = []
    private lazy var artwork: MPMediaItemArtwork? = Self.makeArtwork()

    init(model: AppModel) {
        self.model = model
    }

    // MARK: Now Playing

    func refresh(output: AudioOutput) {
        let listening = model.listening
        let center = MPNowPlayingInfoCenter.default()
        guard let info = listening.nowPlaying, let verse = listening.currentVerse else {
            center.nowPlayingInfo = nil
            setCommandsEnabled(sessionOpen: false)
            return
        }
        var dict: [String: Any] = [
            MPMediaItemPropertyTitle: info.title,
            // The Bible's own name ("Geneva Bible, 1599"; a sibling app's is its edition's).
            MPMediaItemPropertyArtist: model.store.edition,
            MPMediaItemPropertyAlbumTitle: model.store.book(verse.book)?.name ?? info.album,
            MPMediaItemPropertyPlaybackDuration: Double(info.durationMs) / 1000,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: Double(output.currentMs) / 1000,
            MPNowPlayingInfoPropertyPlaybackRate: info.isPlaying ? info.rate : 0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        if let artwork { dict[MPMediaItemPropertyArtwork] = artwork }
        center.nowPlayingInfo = dict
        setCommandsEnabled(sessionOpen: true)
    }

    // MARK: Remote commands

    func installCommands() {
        removeCommands()
        let center = MPRemoteCommandCenter.shared()
        add(center.playCommand) { $0.listening.playOrStart(from: $0.position) }
        add(center.pauseCommand) { $0.listening.pause() }
        add(center.togglePlayPauseCommand) { model in
            if model.listening.isPlaying { model.listening.pause() } else { model.listening.playOrStart(from: model.position) }
        }
        add(center.nextTrackCommand) { $0.listening.nextChapter() }
        add(center.previousTrackCommand) { $0.listening.previousChapter() }
        // No skip commands: with them enabled the lock screen shows a seconds-interval skip
        // pair in place of next and previous chapter, and a verse is not a fixed number of
        // seconds. Skip by verse stays on the player bar.
        let position = center.changePlaybackPositionCommand
        let target = position.addTarget { @Sendable [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let ms = Int((event.positionTime * 1000).rounded())
            Self.onMain { self?.model.listening.seek(toTrackMs: ms) }
            return .success
        }
        commandTargets.append((position, target))
        setCommandsEnabled(sessionOpen: model.listening.isActive)
    }

    private func add(_ command: MPRemoteCommand, _ action: @escaping @MainActor (AppModel) -> Void) {
        let target = command.addTarget { @Sendable [weak self] _ in
            Self.onMain {
                guard let model = self?.model else { return }
                action(model)
            }
            return .success
        }
        commandTargets.append((command, target))
    }

    private func removeCommands() {
        for (command, target) in commandTargets { command.removeTarget(target) }
        commandTargets.removeAll()
    }

    /// Play stays available after the bar is closed so headphones can pick up where it was.
    private func setCommandsEnabled(sessionOpen: Bool) {
        let center = MPRemoteCommandCenter.shared()
        center.skipForwardCommand.isEnabled = false
        center.skipBackwardCommand.isEnabled = false
        center.playCommand.isEnabled = model.listening.isAvailable
        center.togglePlayPauseCommand.isEnabled = model.listening.isAvailable
        for command in [center.pauseCommand, center.nextTrackCommand, center.previousTrackCommand,
                        center.changePlaybackPositionCommand] {
            command.isEnabled = sessionOpen
        }
    }

    /// Remote command handlers arrive on the main thread in practice; this does not rely on it.
    private nonisolated static func onMain(_ work: @escaping @MainActor () -> Void) {
        if Thread.isMainThread {
            MainActor.assumeIsolated { work() }
        } else {
            DispatchQueue.main.async { work() }
        }
    }

    // MARK: Artwork

    private static func makeArtwork() -> MPMediaItemArtwork? {
        guard let image = appIcon() else { return nil }
        return makeArtwork(image)
    }

    /// The request handler can run on any thread, so it must not inherit main-actor isolation.
    private nonisolated static func makeArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { @Sendable _ in image }
    }

    /// The icon's flat artwork, an ordinary PNG among the app's resources (tools/make_app_icon.swift
    /// writes it; each Bible in the family carries its own). The app icon itself is an Icon Composer
    /// file, and UIKit cannot load one as an image: `UIImage(named: "AppIcon")` raises an exception
    /// on iOS 26 and later and returns nil on iOS 17.
    private static func appIcon() -> UIImage? {
        UIImage(named: "NowPlayingArtwork")
    }
}

extension ListeningModel {
    /// Play with or without a session: carry on, or resume where listening stopped, or else
    /// start at `fallback` (the first verse on the page).
    func playOrStart(from fallback: VerseRef) {
        if isActive {
            resume()
        } else if !resume() {
            start(at: fallback)
        }
    }
}
