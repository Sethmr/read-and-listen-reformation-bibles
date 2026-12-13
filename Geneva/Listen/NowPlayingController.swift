import GenevaCore
import MediaPlayer
import UIKit

/// The lock screen, Control Centre, headphone and CarPlay side of listening.
final class NowPlayingController {
    private let model: AppModel
    /// Apple TV: the title names the verse being read ("Psalm 23:4"), skip back and forward move
    /// a verse (the iPhone keeps next and previous chapter on its lock screen instead), and play
    /// with no session goes through `start`, which fetches the book's narration first.
    private let verseByVerse: Bool
    private let start: (@MainActor (VerseRef) -> Void)?
    private var commandTargets: [(MPRemoteCommand, Any)] = []
    private lazy var artwork: MPMediaItemArtwork? = Self.makeArtwork()

    init(model: AppModel, verseByVerse: Bool = false, start: (@MainActor (VerseRef) -> Void)? = nil) {
        self.model = model
        self.verseByVerse = verseByVerse
        self.start = start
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
            MPMediaItemPropertyTitle: verseByVerse ? model.format(verse) : info.title,
            // The Bible's own name ("Geneva Bible, 1599"; a sibling app's is its edition's).
            MPMediaItemPropertyArtist: model.store.edition,
            // While a plan's day plays, the day ("M'Cheyne's calendar, December 9"); else the book.
            MPMediaItemPropertyAlbumTitle: info.queueTitle ?? model.store.book(verse.book)?.name ?? info.album,
            MPMediaItemPropertyPlaybackDuration: Double(info.durationMs) / 1000,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: Double(output.currentMs) / 1000,
            MPNowPlayingInfoPropertyPlaybackRate: info.isPlaying ? info.rate : 0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        if let artwork { dict[MPMediaItemPropertyArtwork] = artwork }
        // A plan's day: which of its parts this is ("2 of 4" where the system shows it).
        if let index = info.queueIndex, let count = info.queueCount {
            dict[MPNowPlayingInfoPropertyPlaybackQueueIndex] = index
            dict[MPNowPlayingInfoPropertyPlaybackQueueCount] = count
        }
        center.nowPlayingInfo = dict
        setCommandsEnabled(sessionOpen: true)
    }

    // MARK: Remote commands

    func installCommands() {
        removeCommands()
        let center = MPRemoteCommandCenter.shared()
        let start = self.start
        let play: @MainActor (AppModel) -> Void = { model in
            if let start, !model.listening.isActive {
                // Carry on where listening stopped if its narration is here, else start afresh.
                if !model.listening.resume() { start(model.position) }
            } else {
                model.listening.playOrStart(from: model.position)
            }
        }
        add(center.playCommand) { play($0) }
        add(center.pauseCommand) { $0.listening.pause() }
        add(center.togglePlayPauseCommand) { model in
            if model.listening.isPlaying { model.listening.pause() } else { play(model) }
        }
        if verseByVerse {
            center.skipForwardCommand.preferredIntervals = [1]
            center.skipBackwardCommand.preferredIntervals = [1]
            add(center.skipForwardCommand) { $0.listening.skipVerse(1) }
            add(center.skipBackwardCommand) { $0.listening.skipVerse(-1) }
        }
        // In a plan's day these move between its parts (`ListeningModel.nextChapter`).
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
        center.skipForwardCommand.isEnabled = verseByVerse && sessionOpen
        center.skipBackwardCommand.isEnabled = verseByVerse && sessionOpen
        center.playCommand.isEnabled = model.listening.isAvailable
        center.togglePlayPauseCommand.isEnabled = model.listening.isAvailable
        for command in [center.pauseCommand, center.previousTrackCommand, center.changePlaybackPositionCommand] {
            command.isEnabled = sessionOpen
        }
        // Greyed after the last part of a plan's day, and in Revelation 22.
        center.nextTrackCommand.isEnabled = sessionOpen && model.listening.canGoToNext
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
