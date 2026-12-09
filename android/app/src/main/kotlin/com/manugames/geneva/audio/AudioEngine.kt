package com.manugames.geneva.audio

import android.content.Context
import android.os.Handler
import android.os.Looper
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import com.manugames.geneva.core.AudioPlaying

/**
 * Plays the bundled narration with Media3. The audio is in the app's assets (`audio/<file>.m4a`):
 * in a store install it arrives in the install-time asset packs, which Android merges into the
 * same asset manager, so nothing here downloads anything. Main thread only.
 */
class AudioEngine(private val context: Context, private val album: String) : AudioPlaying {
    val player: ExoPlayer = ExoPlayer.Builder(context)
        // Spoken audio: Android pauses it for calls and other apps' sound, and when headphones
        // are unplugged.
        .setAudioAttributes(
            AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_SPEECH).build(),
            /* handleAudioFocus = */ true,
        )
        .setHandleAudioBecomingNoisy(true)
        .setWakeMode(C.WAKE_MODE_LOCAL)
        .build()

    override var onTrackFinished: (() -> Unit)? = null

    /** The system stopped or started playback itself (another app took the sound, headphones came out). */
    var onPlayWhenReadyChanged: ((Boolean) -> Unit)? = null

    private var loaded: String? = null
    private val files: Set<String> by lazy {
        (context.assets.list("audio") ?: emptyArray()).filter { it.endsWith(".m4a") }.map { it.removeSuffix(".m4a") }.toHashSet()
    }

    init {
        player.addListener(object : Player.Listener {
            override fun onPlaybackStateChanged(playbackState: Int) {
                // Only for the file still loaded: a late event from a file already replaced
                // would otherwise skip a chapter.
                if (playbackState == Player.STATE_ENDED && player.currentMediaItem?.mediaId == loaded) {
                    onTrackFinished?.invoke()
                }
            }

            override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) {
                onPlayWhenReadyChanged?.invoke(playWhenReady)
            }
        })
    }

    /** Whether the recording is in this copy of the app. */
    fun has(file: String): Boolean = file in files

    override fun load(file: String, title: String): Boolean {
        if (!has(file)) return false
        val item = MediaItem.Builder()
            .setMediaId(file)
            .setUri("asset:///audio/$file.m4a")
            .setMediaMetadata(
                MediaMetadata.Builder().setTitle(title).setArtist(album).setAlbumTitle(album)
                    .setMediaType(MediaMetadata.MEDIA_TYPE_AUDIO_BOOK_CHAPTER).build(),
            )
            .build()
        loaded = file
        player.playWhenReady = false
        player.setMediaItem(item)
        player.prepare()
        return true
    }

    override fun play(): Boolean {
        if (player.playbackState == Player.STATE_IDLE) player.prepare()
        player.play()
        return true
    }

    override fun pause() = player.pause()

    override fun seek(toMs: Int) = player.seekTo(toMs.toLong())

    override fun setRate(rate: Float) = player.setPlaybackSpeed(rate)

    override val currentMs: Int get() = player.currentPosition.toInt()

    // The clock that moves the word mark. Fast while the app is on screen, slow behind the
    // lock screen, where only the sleep timer and saving the place need it.

    private val handler = Handler(Looper.getMainLooper())
    private var tick: (() -> Unit)? = null
    private var interval = FOREGROUND_TICK_MS
    private val ticker = object : Runnable {
        override fun run() {
            tick?.invoke()
            if (tick != null) handler.postDelayed(this, interval)
        }
    }

    fun startTicking(onTick: () -> Unit) {
        if (tick != null) return
        tick = onTick
        handler.post(ticker)
    }

    fun stopTicking() {
        tick = null
        handler.removeCallbacks(ticker)
    }

    fun setOnScreen(onScreen: Boolean) {
        interval = if (onScreen) FOREGROUND_TICK_MS else BACKGROUND_TICK_MS
        if (tick != null) {
            handler.removeCallbacks(ticker)
            handler.post(ticker)
        }
    }

    companion object {
        const val FOREGROUND_TICK_MS = 40L
        const val BACKGROUND_TICK_MS = 500L
    }
}
