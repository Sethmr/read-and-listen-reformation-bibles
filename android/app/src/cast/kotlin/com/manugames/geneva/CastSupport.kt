package com.manugames.geneva

import android.content.Context
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.mediarouter.media.MediaRouteSelector
import androidx.mediarouter.media.MediaRouter
import com.google.android.gms.cast.CastMediaControlIntent
import com.google.android.gms.cast.MediaInfo
import com.google.android.gms.cast.MediaLoadRequestData
import com.google.android.gms.cast.MediaMetadata
import com.google.android.gms.cast.framework.CastContext
import com.google.android.gms.cast.framework.CastOptions
import com.google.android.gms.cast.framework.CastSession
import com.google.android.gms.cast.framework.OptionsProvider
import com.google.android.gms.cast.framework.SessionManagerListener
import com.google.android.gms.cast.framework.SessionProvider
import com.manugames.geneva.core.AppModel
import com.manugames.geneva.core.VerseRef
import com.manugames.geneva.ui.PlanButton
import java.util.concurrent.Executors

/**
 * The Google Cast prototype (docs/CASTING.md), compiled only with `-Pgeneva.cast=true`. Never in a
 * release while the policy says the apps carry no third-party SDKs and make no network requests.
 *
 * On the "Show on a TV" page: the Cast devices on the network; choosing one sends the chapter
 * being heard (else the reader's chapter) to Google's Default Media Receiver, from where the phone
 * had got to, and pauses the phone. The TV fetches the recording from the phone (AudioServer).
 * Sound only: words on the TV would need a custom receiver (a web page Google's Cast devices load),
 * which is not built. Its words are English only, being a prototype.
 */
object CastSupport {
    const val available = true

    private var app: GenevaApp? = null
    private var server: AudioServer? = null
    private val selector: MediaRouteSelector = MediaRouteSelector.Builder()
        .addControlCategory(CastMediaControlIntent.categoryForCast(CastMediaControlIntent.DEFAULT_MEDIA_RECEIVER_APPLICATION_ID))
        .build()

    fun start(context: Context) {
        if (app != null) return
        app = context.applicationContext as? GenevaApp ?: return
        CastContext.getSharedInstance(context.applicationContext, Executors.newSingleThreadExecutor()).addOnSuccessListener { cast ->
            cast.sessionManager.addSessionManagerListener(sessions, CastSession::class.java)
        }
    }

    private val sessions = object : SessionManagerListener<CastSession> {
        override fun onSessionStarted(session: CastSession, sessionId: String) = castCurrent(session)
        override fun onSessionResumed(session: CastSession, wasSuspended: Boolean) = Unit
        override fun onSessionEnded(session: CastSession, error: Int) { server?.close(); server = null }
        override fun onSessionStarting(session: CastSession) = Unit
        override fun onSessionStartFailed(session: CastSession, error: Int) = Unit
        override fun onSessionEnding(session: CastSession) = Unit
        override fun onSessionResuming(session: CastSession, sessionId: String) = Unit
        override fun onSessionResumeFailed(session: CastSession, error: Int) = Unit
        override fun onSessionSuspended(session: CastSession, reason: Int) = Unit
    }

    /** Sends the chapter the phone has loaded (else the reader's) to the TV, from where it had got to. */
    private fun castCurrent(session: CastSession) {
        val app = app ?: return
        val engine = app.engine ?: return
        val model = app.model ?: return
        if (engine.player.currentMediaItem == null) {
            val at = model.position
            model.listening.start(VerseRef(at.book, at.chapter, 1))
        }
        val item = engine.player.currentMediaItem ?: return
        val from = engine.player.currentPosition
        model.listening.pause()
        val server = server ?: AudioServer(engine::open).also { server = it }
        val url = server.url(item.mediaId) ?: return
        val metadata = MediaMetadata(MediaMetadata.MEDIA_TYPE_GENERIC).apply {
            putString(MediaMetadata.KEY_TITLE, item.mediaMetadata.title?.toString() ?: item.mediaId)
            putString(MediaMetadata.KEY_SUBTITLE, item.mediaMetadata.albumTitle?.toString() ?: "")
        }
        val info = MediaInfo.Builder(url).setStreamType(MediaInfo.STREAM_TYPE_BUFFERED).setContentType("audio/mp4").setMetadata(metadata).build()
        session.remoteMediaClient?.load(MediaLoadRequestData.Builder().setMediaInfo(info).setAutoplay(true).setCurrentTime(from).build())
    }

    /** The Cast devices on the network, each a button; and Stop casting while one is chosen. */
    @Composable
    fun Button(model: AppModel) {
        val context = LocalContext.current
        val router = remember { MediaRouter.getInstance(context) }
        var routes by remember { mutableStateOf(emptyList<MediaRouter.RouteInfo>()) }
        var selected by remember { mutableStateOf<MediaRouter.RouteInfo?>(null) }
        DisposableEffect(Unit) {
            start(context)
            fun refresh() {
                routes = router.routes.filter { !it.isDefault && it.isEnabled && it.matchesSelector(selector) }
                selected = router.selectedRoute.takeIf { it.matchesSelector(selector) && !it.isDefault }
            }
            val callback = object : MediaRouter.Callback() {
                override fun onRouteAdded(router: MediaRouter, route: MediaRouter.RouteInfo) = refresh()
                override fun onRouteRemoved(router: MediaRouter, route: MediaRouter.RouteInfo) = refresh()
                override fun onRouteChanged(router: MediaRouter, route: MediaRouter.RouteInfo) = refresh()
                override fun onRouteSelected(router: MediaRouter, route: MediaRouter.RouteInfo, reason: Int) = refresh()
                override fun onRouteUnselected(router: MediaRouter, route: MediaRouter.RouteInfo, reason: Int) = refresh()
            }
            router.addCallback(selector, callback, MediaRouter.CALLBACK_FLAG_REQUEST_DISCOVERY)
            refresh()
            onDispose { router.removeCallback(callback) }
        }
        Text("Google Cast (prototype): the sound only")
        selected?.let { route ->
            PlanButton("Stop casting to ${route.name}") { router.unselect(MediaRouter.UNSELECT_REASON_STOPPED) }
            return
        }
        if (routes.isEmpty()) Text("Looking for Cast devices on this network…")
        for (route in routes) PlanButton(route.name) { router.selectRoute(route) }
    }
}

/** Google Cast's options: the Default Media Receiver, Google's own player for a media URL. */
class GenevaCastOptions : OptionsProvider {
    override fun getCastOptions(context: Context): CastOptions =
        CastOptions.Builder().setReceiverApplicationId(CastMediaControlIntent.DEFAULT_MEDIA_RECEIVER_APPLICATION_ID).build()

    override fun getAdditionalSessionProviders(context: Context): List<SessionProvider>? = null
}
