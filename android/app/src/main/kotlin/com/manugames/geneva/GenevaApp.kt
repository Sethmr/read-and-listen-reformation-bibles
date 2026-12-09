package com.manugames.geneva

import android.app.Application
import android.content.ComponentName
import androidx.compose.runtime.snapshotFlow
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import com.google.common.util.concurrent.ListenableFuture
import com.manugames.geneva.audio.AudioEngine
import com.manugames.geneva.ui.Strings
import com.manugames.geneva.audio.PlaybackService
import com.manugames.geneva.core.AppModel
import com.manugames.geneva.core.BibleStore
import com.manugames.geneva.core.Glossary
import com.manugames.geneva.core.ReadingPlanCatalog
import com.manugames.geneva.core.SaveFiles
import com.manugames.geneva.core.TimingStore
import java.io.File
import java.io.IOException
import java.util.concurrent.Executors
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.launch

/** Builds the one model and the one player, and keeps them for as long as the process lives. */
class GenevaApp : Application() {
    /** null only when the Bible text is missing from this copy of the app. */
    var model: AppModel? = null
        private set
    var engine: AudioEngine? = null
        private set

    private val scope = MainScope()
    private val background = Executors.newSingleThreadExecutor()
    private var controller: ListenableFuture<MediaController>? = null

    override fun onCreate() {
        super.onCreate()
        Strings.resources = resources
        val assets = assets
        val model = try {
            val names = (assets.list("data") ?: emptyArray()).toHashSet()
            val store = BibleStore { name ->
                try {
                    assets.open("data/$name")
                } catch (_: IOException) {
                    null
                }
            }
            val timing = TimingStore.of(store) { it in names }
            fun text(name: String): String? = if (name in names) assets.open("data/$name").bufferedReader().use { it.readText() } else null
            // Both are optional: an edition without them has no plans, or no glossary.
            val plans = text(ReadingPlanCatalog.FILE_NAME)?.let(ReadingPlanCatalog::decode)
            val glossary = text(Glossary.FILE_NAME)?.let(Glossary::decode)
            AppModel(
                store, timing, SaveFiles(File(filesDir, "save")), io = { work -> background.execute(work) },
                plans = plans, glossary = glossary,
            ).also { model ->
                model.listening.preloader = { book -> background.execute { timing.preload(book) } }
            }
        } catch (_: Exception) {
            return
        }
        val engine = AudioEngine(this, model.store.edition)
        val listening = model.listening
        listening.audioFileAvailable = engine::has
        listening.attach(engine)
        engine.onPlayWhenReadyChanged = { playing ->
            // Another app took the sound for good, or the headphones came out.
            if (!playing && listening.isPlaying) listening.pause()
        }
        this.model = model
        this.engine = engine
        // A reading plan's daily reminder follows the plans: reading, pausing or stopping a
        // plan moves or removes its alarm.
        model.onPlansChange = { PlanReminders.reschedule(this) }
        PlanReminders.reschedule(this)

        // While a listening session is open: the clock that moves the word mark runs, and the
        // playback service is bound so the sound carries on behind the lock screen.
        scope.launch {
            snapshotFlow { listening.isActive }.collect { active ->
                if (active) {
                    engine.startTicking { listening.tick() }
                    if (controller == null) {
                        val token = SessionToken(this@GenevaApp, ComponentName(this@GenevaApp, PlaybackService::class.java))
                        controller = MediaController.Builder(this@GenevaApp, token).buildAsync()
                    }
                } else {
                    engine.stopTicking()
                    controller?.let { MediaController.releaseFuture(it) }
                    controller = null
                }
            }
        }
    }
}
