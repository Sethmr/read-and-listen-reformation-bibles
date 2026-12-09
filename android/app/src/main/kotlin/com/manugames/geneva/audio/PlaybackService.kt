package com.manugames.geneva.audio

import android.app.PendingIntent
import android.content.Intent
import androidx.media3.common.ForwardingPlayer
import androidx.media3.common.Player
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import com.manugames.geneva.GenevaApp
import com.manugames.geneva.MainActivity
import com.manugames.geneva.core.ListeningModel

/**
 * Keeps the narration playing with the screen locked or the app in the background, and gives
 * the lock screen, the notification, headphones and cars their controls. Every control goes
 * through `ListeningModel`, so the page, the place and the player bar stay in step.
 */
class PlaybackService : MediaSessionService() {
    private var session: MediaSession? = null

    override fun onCreate() {
        super.onCreate()
        val app = application as GenevaApp
        val model = app.model ?: return
        val engine = app.engine ?: return
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        session = MediaSession.Builder(this, SessionPlayer(engine.player, model.listening))
            .setSessionActivity(open)
            .build()
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaSession? = session

    override fun onTaskRemoved(rootIntent: Intent?) {
        // Swiped away while paused: nothing is left to keep alive.
        val player = session?.player
        if (player == null || !player.playWhenReady || player.mediaItemCount == 0) {
            (application as GenevaApp).model?.saveNow()
            stopSelf()
        }
    }

    override fun onDestroy() {
        // The player belongs to the app and outlives this service; only the session goes.
        session?.release()
        session = null
        super.onDestroy()
    }
}

/**
 * What the system's media controls see: next and previous are chapters, and play, pause and
 * the scrubber go through the listening model.
 */
private class SessionPlayer(player: Player, private val listening: ListeningModel) : ForwardingPlayer(player) {
    override fun getAvailableCommands(): Player.Commands = super.getAvailableCommands().buildUpon()
        .add(Player.COMMAND_SEEK_TO_NEXT).add(Player.COMMAND_SEEK_TO_PREVIOUS)
        .add(Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM).add(Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM)
        .build()

    override fun isCommandAvailable(command: Int): Boolean = availableCommands.contains(command)

    override fun play() {
        listening.resume()
    }

    override fun pause() = listening.pause()

    override fun setPlayWhenReady(playWhenReady: Boolean) = if (playWhenReady) play() else pause()

    override fun seekToNext() = listening.nextChapter()
    override fun seekToNextMediaItem() = listening.nextChapter()
    override fun seekToPrevious() = listening.previousChapter()
    override fun seekToPreviousMediaItem() = listening.previousChapter()
    override fun hasNextMediaItem(): Boolean = true
    override fun hasPreviousMediaItem(): Boolean = true

    override fun seekTo(positionMs: Long) = listening.seek(positionMs.toInt())
    override fun seekTo(mediaItemIndex: Int, positionMs: Long) = listening.seek(positionMs.toInt())
}
