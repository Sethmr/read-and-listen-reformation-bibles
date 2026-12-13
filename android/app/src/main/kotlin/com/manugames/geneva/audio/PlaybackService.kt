package com.manugames.geneva.audio

import android.app.PendingIntent
import android.content.Intent
import android.os.Bundle
import androidx.compose.runtime.snapshotFlow
import androidx.media3.common.ForwardingPlayer
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.Player
import androidx.media3.session.LibraryResult
import androidx.media3.session.MediaLibraryService
import androidx.media3.session.MediaSession
import com.google.common.collect.ImmutableList
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture
import com.manugames.geneva.GenevaApp
import com.manugames.geneva.MainActivity
import com.manugames.geneva.R
import com.manugames.geneva.core.ListeningModel
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

/**
 * Keeps the narration playing with the screen locked or the app in the background, and gives
 * the lock screen, the notification, headphones and Android Auto their controls and lists. Every
 * control goes through `ListeningModel`, so the page, the place and the player bar stay in step.
 * The car's lists are `CarLibrary` (the Android side of CarPlay).
 */
class PlaybackService : MediaLibraryService() {
    private var session: MediaLibrarySession? = null
    private val scope = MainScope()

    override fun onCreate() {
        super.onCreate()
        val app = application as GenevaApp
        val model = app.model ?: return
        val engine = app.engine ?: return
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val library = CarLibrary(
            model,
            CarLibrary.Words(
                oldTestament = getString(R.string.old_testament),
                newTestament = getString(R.string.new_testament),
                resume = getString(R.string.listen_resume),
                noRecording = getString(R.string.problem_no_voice),
                playing = getString(R.string.playing),
            ),
        )
        val session = MediaLibrarySession.Builder(this, SessionPlayer(engine.player, model.listening, library), Library(library))
            .setSessionActivity(open)
            .build()
        this.session = session

        // The car's rows say which chapter is heard and where Resume goes on: tell it when that
        // changes (the chapter, not the verse, so a playing session redraws only at a new chapter).
        scope.launch {
            var shown: com.manugames.geneva.core.ChapterRef? = null
            snapshotFlow {
                val l = model.listening
                Triple(l.isActive, if (l.isActive) l.currentVerse?.chapterRef else null, l.resumePoint?.verse)
            }.collect { (_, chapter, _) ->
                for (parent in (library.parentsShowing(shown) + library.parentsShowing(chapter)).distinct()) {
                    session.notifyChildrenChanged(parent, Int.MAX_VALUE, null)
                }
                shown = chapter
            }
        }
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaLibrarySession? = session

    override fun onTaskRemoved(rootIntent: Intent?) {
        // Swiped away while paused: nothing is left to keep alive.
        val player = session?.player
        if (player == null || !player.playWhenReady || player.mediaItemCount == 0) {
            (application as GenevaApp).model?.saveNow()
            stopSelf()
        }
    }

    override fun onDestroy() {
        scope.cancel()
        // The player belongs to the app and outlives this service; only the session goes.
        session?.release()
        session = null
        super.onDestroy()
    }

    /** The browse tree for Android Auto (and any other media browser on the device). */
    private class Library(private val library: CarLibrary) : MediaLibrarySession.Callback {
        override fun onGetLibraryRoot(
            session: MediaLibrarySession, browser: MediaSession.ControllerInfo, params: LibraryParams?,
        ): ListenableFuture<LibraryResult<MediaItem>> {
            val root = if (params?.isRecent == true) library.recentRoot else library.root
            return Futures.immediateFuture(LibraryResult.ofItem(root.toMediaItem(), params))
        }

        override fun onGetChildren(
            session: MediaLibrarySession, browser: MediaSession.ControllerInfo, parentId: String, page: Int, pageSize: Int,
            params: LibraryParams?,
        ): ListenableFuture<LibraryResult<ImmutableList<MediaItem>>> {
            val children = library.children(parentId)
                ?: return Futures.immediateFuture(LibraryResult.ofError(LibraryResult.RESULT_ERROR_BAD_VALUE))
            val from = (page.toLong() * pageSize).coerceAtMost(children.size.toLong()).toInt()
            val to = (from.toLong() + pageSize).coerceAtMost(children.size.toLong()).toInt()
            val items = children.subList(from, to).map { it.toMediaItem() }
            return Futures.immediateFuture(LibraryResult.ofItemList(ImmutableList.copyOf(items), params))
        }

        override fun onGetItem(
            session: MediaLibrarySession, browser: MediaSession.ControllerInfo, mediaId: String,
        ): ListenableFuture<LibraryResult<MediaItem>> {
            val node = library.item(mediaId)
                ?: return Futures.immediateFuture(LibraryResult.ofError(LibraryResult.RESULT_ERROR_BAD_VALUE))
            return Futures.immediateFuture(LibraryResult.ofItem(node.toMediaItem(), null))
        }

        // A row chosen in the car arrives as a media item with only its id. It is played by the
        // session player (`SessionPlayer.setMediaItems`), which knows the ids; nothing else is
        // looked up or fetched.
        override fun onAddMediaItems(
            mediaSession: MediaSession, controller: MediaSession.ControllerInfo, mediaItems: MutableList<MediaItem>,
        ): ListenableFuture<MutableList<MediaItem>> = Futures.immediateFuture(mediaItems)

        // The system's "resume" (Android 13 and later, and a car that starts with the last item).
        override fun onPlaybackResumption(
            mediaSession: MediaSession, controller: MediaSession.ControllerInfo, isForPlayback: Boolean,
        ): ListenableFuture<MediaSession.MediaItemsWithStartPosition> {
            val node = library.resume()
                ?: return Futures.immediateFailedFuture(UnsupportedOperationException("Nothing to resume"))
            return Futures.immediateFuture(MediaSession.MediaItemsWithStartPosition(listOf(node.toMediaItem()), 0, 0))
        }
    }
}

private fun CarLibrary.Node.toMediaItem(): MediaItem = MediaItem.Builder()
    .setMediaId(id)
    .setMediaMetadata(
        MediaMetadata.Builder()
            .setTitle(title)
            .setSubtitle(subtitle)
            .setIsBrowsable(browsable)
            .setIsPlayable(playable)
            .setMediaType(if (browsable) MediaMetadata.MEDIA_TYPE_FOLDER_AUDIO_BOOKS else MediaMetadata.MEDIA_TYPE_AUDIO_BOOK_CHAPTER)
            .setExtras(Bundle())
            .build(),
    )
    .build()

/**
 * What the system's media controls see: next and previous are chapters (or, in a plan's day,
 * its parts), and play, pause and the scrubber go through the listening model. A row chosen in
 * the car comes here as a media item to set, and is played through the model, never loaded into
 * the player as it is.
 */
private class SessionPlayer(
    player: Player,
    private val listening: ListeningModel,
    private val library: CarLibrary,
) : ForwardingPlayer(player) {
    override fun getAvailableCommands(): Player.Commands {
        val commands = super.getAvailableCommands().buildUpon()
            .add(Player.COMMAND_SEEK_TO_PREVIOUS).add(Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM)
            .add(Player.COMMAND_SET_MEDIA_ITEM).add(Player.COMMAND_CHANGE_MEDIA_ITEMS)
        // Greyed after the last part of a plan's day, and in Revelation 22.
        if (listening.canGoToNext || !listening.isActive) {
            commands.add(Player.COMMAND_SEEK_TO_NEXT).add(Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM)
        } else {
            commands.remove(Player.COMMAND_SEEK_TO_NEXT).remove(Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM)
        }
        return commands.build()
    }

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
    override fun hasNextMediaItem(): Boolean = listening.canGoToNext
    override fun hasPreviousMediaItem(): Boolean = true

    override fun seekTo(positionMs: Long) = listening.seek(positionMs.toInt())
    override fun seekTo(mediaItemIndex: Int, positionMs: Long) = listening.seek(positionMs.toInt())

    // A row chosen in Android Auto (or the system's resume): played through the model.

    override fun setMediaItem(mediaItem: MediaItem) = choose(listOf(mediaItem))
    override fun setMediaItem(mediaItem: MediaItem, resetPosition: Boolean) = choose(listOf(mediaItem))
    override fun setMediaItem(mediaItem: MediaItem, startPositionMs: Long) = choose(listOf(mediaItem))
    override fun setMediaItems(mediaItems: MutableList<MediaItem>) = choose(mediaItems)
    override fun setMediaItems(mediaItems: MutableList<MediaItem>, resetPosition: Boolean) = choose(mediaItems)
    override fun setMediaItems(mediaItems: MutableList<MediaItem>, startIndex: Int, startPositionMs: Long) =
        choose(mediaItems.drop(startIndex.coerceIn(0, mediaItems.size)))
    override fun addMediaItems(mediaItems: MutableList<MediaItem>) = choose(mediaItems)
    override fun addMediaItems(index: Int, mediaItems: MutableList<MediaItem>) = choose(mediaItems)

    // The model has already loaded what it plays; the controller's prepare after a choice is a no-op.
    override fun prepare() {
        if (wrappedPlayer.playbackState == Player.STATE_IDLE && wrappedPlayer.mediaItemCount > 0) super.prepare()
    }

    private fun choose(items: List<MediaItem>) {
        val id = items.firstOrNull()?.mediaId ?: return
        library.play(id)
    }
}
