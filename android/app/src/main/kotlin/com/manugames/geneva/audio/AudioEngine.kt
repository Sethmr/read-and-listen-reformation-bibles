package com.manugames.geneva.audio

import android.content.ContentResolver
import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import com.manugames.geneva.core.AudioPlaying
import java.io.File

/**
 * Plays the narration with Media3. A store install has no audio inside the app: the narration is
 * the on-demand asset packs the reader chooses to download (docs/NARRATION_DOWNLOAD.md), and
 * `packFile` finds a recording in them (NarrationPacks.kt). A debug APK carries a few chapters in
 * its own assets (`audio/<file>.m4a`), which are played from there. Nothing here downloads
 * anything. Main thread only.
 */
class AudioEngine(
    private val context: Context,
    private val album: String,
    /** The file of a recording in a downloaded pack, or null when it is not on the device. */
    private val packFile: (String) -> File? = { null },
) : AudioPlaying {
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

    /** True when this copy of the app carries recordings in its own assets (a debug APK). */
    val hasAudioInApp: Boolean get() = files.isNotEmpty()

    /** Whether the recording is on the device: in the app, or in a downloaded pack. */
    fun has(file: String): Boolean = file in files || packFile(file) != null

    /**
     * A recording's bytes and length, from the app or a downloaded pack; null when it is not on
     * the device. For the Cast prototype's local server (src/cast/, off by default).
     */
    fun open(file: String): Pair<java.io.InputStream, Long>? {
        if (file in files) {
            val fd = context.assets.openFd("audio/$file.m4a")
            return fd.createInputStream() to fd.length
        }
        val path = packFile(file) ?: return null
        return path.inputStream() to path.length()
    }

    override fun load(file: String, title: String): Boolean {
        val uri = if (file in files) "asset:///audio/$file.m4a" else packFile(file)?.let { Uri.fromFile(it).toString() } ?: return false
        val item = MediaItem.Builder()
            .setMediaId(file)
            .setUri(uri)
            .setMediaMetadata(
                MediaMetadata.Builder().setTitle(title).setArtist(album).setAlbumTitle(album)
                    .setArtworkUri(artwork)
                    .setMediaType(MediaMetadata.MEDIA_TYPE_AUDIO_BOOK_CHAPTER).build(),
            )
            .build()
        loaded = file
        player.playWhenReady = false
        player.setMediaItem(item)
        player.prepare()
        return true
    }

    /**
     * What the lock screen, the notification and the car name: "Genesis 1", or while a plan's
     * day plays the part ("Psalm 119:1–24") with the day as its album. Changes only the loaded
     * item's metadata; the sound goes on.
     */
    fun setNowPlaying(title: String, album: String?) {
        val item = player.currentMediaItem ?: return
        val metadata = item.mediaMetadata.buildUpon().setTitle(title).setAlbumTitle(album ?: this.album).build()
        if (metadata == item.mediaMetadata) return
        player.replaceMediaItem(player.currentMediaItemIndex, item.buildUpon().setMediaMetadata(metadata).build())
    }

    /** The picture the system shows beside the title (the iOS Now Playing artwork, per edition). */
    private val artwork: Uri = Uri.Builder().scheme(ContentResolver.SCHEME_ANDROID_RESOURCE)
        .authority(context.packageName).appendPath("drawable").appendPath("now_playing_artwork").build()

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
