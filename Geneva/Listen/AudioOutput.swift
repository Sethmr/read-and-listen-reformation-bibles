import AVFoundation
import GenevaCore
import os

/// The audio output the core drives: one `AVAudioPlayer` per track, the next track prepared
/// ahead so a chapter change has no audible gap.
final class AudioOutput: NSObject, AudioPlaying {
    var onTrackFinished: (@MainActor () -> Void)?
    /// Called before `play()` so the audio session is active when sound starts.
    var willPlay: (() -> Void)?

    private(set) var isPlaying = false
    /// 0...1, for a sleep timer's fade (the read-along); 1 otherwise.
    var volume: Float = 1 {
        didSet {
            player?.volume = volume
            prepared?.player.volume = volume
        }
    }
    private var player: AVAudioPlayer?
    private var loadedFile: String?
    private var rate: Double = 1
    private var lastMs = 0
    /// The loaded track played to its end. AVAudioPlayer rewinds itself to 0 then, so the time
    /// is held at the end until the next load, seek or play.
    private var playedOut = false
    /// The track expected next, already decoded and ready.
    private var prepared: (file: String, player: AVAudioPlayer)?
    /// The file of a track (name without extension), or nil when it is not on the device: in
    /// the bundle, or in a downloaded narration pack (`NarrationPacks`).
    private let locate: (String) -> URL?
    private let log = Logger(subsystem: "com.manugames.geneva", category: "listening")

    init(locate: @escaping (String) -> URL?) {
        self.locate = locate
    }

    // MARK: AudioPlaying

    func load(file: String) -> Bool {
        player?.stop()
        player = nil
        loadedFile = nil
        isPlaying = false
        let next: AVAudioPlayer
        if let prepared, prepared.file == file {
            next = prepared.player
            self.prepared = nil
        } else if let made = makePlayer(file: file) {
            next = made
        } else {
            return false
        }
        next.currentTime = 0
        next.rate = Float(rate)
        next.volume = volume
        lastMs = 0
        playedOut = false
        player = next
        loadedFile = file
        return true
    }

    @discardableResult
    func play() -> Bool {
        guard let player else { return false }
        willPlay?()
        playedOut = false
        player.rate = Float(rate)
        isPlaying = player.play()
        if !isPlaying { log.error("The player did not start for \(self.loadedFile ?? "?", privacy: .public)") }
        return isPlaying
    }

    func pause() {
        player?.pause()
        isPlaying = false
    }

    func seek(toMs ms: Int) {
        guard let player else { return }
        let seconds = Double(max(ms, 0)) / 1000
        playedOut = false
        player.currentTime = min(seconds, player.duration)
        lastMs = Int((player.currentTime * 1000).rounded())
    }

    func setRate(_ rate: Double) {
        self.rate = rate
        // Changing `rate` on a paused AVAudioPlayer does not start it.
        player?.rate = Float(rate)
        prepared?.player.rate = Float(rate)
    }

    var currentMs: Int {
        guard let player else { return 0 }
        if playedOut { return lastMs }
        // A track that has just played out rewinds itself to 0 before the finish callback
        // arrives; hold the last time so the spoken verse does not jump back to the start.
        if isPlaying, !player.isPlaying { return lastMs }
        lastMs = Int((player.currentTime * 1000).rounded())
        return lastMs
    }

    // MARK: App side

    var currentFile: String? { loadedFile }

    /// Decodes `file` now so that loading it later is instant. Missing files are ignored here;
    /// `load(file:)` reports them when they are actually needed.
    func prepare(file: String) {
        guard file != loadedFile, prepared?.file != file else { return }
        prepared = makePlayer(file: file).map { (file, $0) }
    }

    /// True when `<file>.m4a` is where `load(file:)` opens it from. Does not open it.
    func hasAudio(file: String) -> Bool {
        locate(file) != nil
    }

    /// After the system's media services restart every player object is dead. Drops them all
    /// without asking them anything: a dead player may report any time. Nothing is loaded
    /// afterwards; `ListeningModel.audioOutputWasReset()` then loads the track again at the
    /// place the model saved.
    func discardPlayers() {
        player?.delegate = nil
        prepared?.player.delegate = nil
        player?.stop()
        player = nil
        prepared = nil
        loadedFile = nil
        isPlaying = false
        playedOut = false
        lastMs = 0
    }

    /// The system stopped the sound on its own (an interruption).
    func noteSystemPaused() {
        isPlaying = false
    }

    private func makePlayer(file: String) -> AVAudioPlayer? {
        guard let url = locate(file) else {
            log.error("Missing audio file \(file, privacy: .public).m4a")
            return nil
        }
        do {
            let made = try AVAudioPlayer(contentsOf: url)
            // enableRate must be set before prepareToPlay; AVAudioPlayer keeps pitch at any rate.
            made.enableRate = true
            made.rate = Float(rate)
            made.delegate = self
            made.prepareToPlay()
            return made
        } catch {
            log.error("Could not open \(file, privacy: .public).m4a: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private func didFinish(_ finished: AVAudioPlayer, successfully: Bool) {
        // A stale callback from a player already replaced is ignored. The callback holds the
        // player it came from, so a new player can never be at the same address.
        guard let player, player === finished else { return }
        if !successfully { log.error("Decoding stopped early in \(self.loadedFile ?? "?", privacy: .public)") }
        if successfully { lastMs = Int((player.duration * 1000).rounded()) }
        playedOut = true
        isPlaying = false
        onTrackFinished?()
    }
}

extension AudioOutput: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let finished = FinishedPlayer(player: player)
        Task { @MainActor [weak self] in self?.didFinish(finished.player, successfully: flag) }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: (any Error)?) {
        let finished = FinishedPlayer(player: player)
        Task { @MainActor [weak self] in self?.didFinish(finished.player, successfully: false) }
    }
}

/// Carries the player to the main actor only to compare its identity there.
nonisolated private struct FinishedPlayer: @unchecked Sendable {
    let player: AVAudioPlayer
}
