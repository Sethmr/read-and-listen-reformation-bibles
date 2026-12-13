package com.manugames.geneva.audio

import android.content.Context
import android.os.storage.StorageManager
import androidx.activity.result.ActivityResultLauncher
import androidx.activity.result.IntentSenderRequest
import com.google.android.play.core.assetpacks.AssetPackManager
import com.google.android.play.core.assetpacks.AssetPackManagerFactory
import com.google.android.play.core.assetpacks.AssetPackException
import com.google.android.play.core.assetpacks.AssetPackState
import com.google.android.play.core.assetpacks.AssetPackStateUpdateListener
import com.google.android.play.core.assetpacks.model.AssetPackErrorCode
import com.google.android.play.core.assetpacks.model.AssetPackStatus
import com.google.android.play.core.ktx.requestRemovePack
import com.manugames.geneva.core.NarrationFetchEvent
import com.manugames.geneva.core.NarrationFetchException
import com.manugames.geneva.core.NarrationFetchException.Kind
import com.manugames.geneva.core.NarrationFetching
import java.io.File
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.suspendCancellableCoroutine

/**
 * The narration's two on-demand asset packs (`narration_ot`, `narration_nt`), through Google's Play
 * Asset Delivery library. Google Play downloads them; the app has no network code of its own and
 * no INTERNET permission. A pack's files land in the app's internal storage, at
 * `getPackLocation(pack).assetsPath()/audio/<BOOK>-<NNN>.m4a`.
 *
 * Play keeps a pack until the app removes it or is uninstalled (or the reader clears the app's
 * data). An app update invalidates the packs and Play patches them; the app asks for them again
 * at launch (`Narration.refresh`). Locations are looked up afresh in each process, never saved.
 */
class NarrationPacks(context: Context) : NarrationFetching {
    private val appContext = context.applicationContext
    val manager: AssetPackManager = AssetPackManagerFactory.getInstance(appContext)

    /** The assets folder of each pack found on the device in this process. */
    private val locations = HashMap<String, File>()

    override fun isOnDevice(pack: String): Boolean = assetsDir(pack) != null

    /** The pack's assets folder, or null when the pack is not on the device. Main thread. */
    fun assetsDir(pack: String): File? {
        locations[pack]?.let { if (it.isDirectory) return it else locations.remove(pack) }
        val path = runCatching { manager.getPackLocation(pack)?.assetsPath() }.getOrNull() ?: return null
        return File(path).takeIf { it.isDirectory }?.also { locations[pack] = it }
    }

    /** The file of one recording in a pack on the device, or null. */
    fun audioFile(pack: String, file: String): File? = assetsDir(pack)?.let { File(it, "audio/$file.m4a") }?.takeIf { it.isFile }

    override suspend fun fetch(pack: String, event: (NarrationFetchEvent) -> Unit) {
        if (isOnDevice(pack)) return
        suspendCancellableCoroutine { continuation ->
            var done = false
            lateinit var listener: AssetPackStateUpdateListener
            fun finish(result: Result<Unit>) {
                if (done) return
                done = true
                manager.unregisterListener(listener)
                result.fold({ continuation.resume(Unit) }, { continuation.resumeWithException(it) })
            }
            // Listen first, then ask, so no update is missed between the two. Both call back on
            // the main thread.
            listener = AssetPackStateUpdateListener { state -> if (state.name() == pack) outcome(state, event)?.let(::finish) }
            manager.registerListener(listener)
            continuation.invokeOnCancellation {
                // Not now, or Remove: Play stops too.
                manager.unregisterListener(listener)
                runCatching { manager.cancel(listOf(pack)) }
            }
            manager.fetch(listOf(pack))
                // The answer is also a state: a pack already complete, or one that failed at once,
                // sends no further update.
                .addOnSuccessListener { states -> states.packStates()[pack]?.let { outcome(it, event)?.let(::finish) } }
                .addOnFailureListener { finish(Result.failure(NarrationFetchException(kindOf(errorCodeOf(it))))) }
        }
        locations.remove(pack)
        if (!isOnDevice(pack)) throw NarrationFetchException(Kind.Other)
    }

    /** null while the pack is still on its way; a result once it is down or has failed. */
    private fun outcome(state: AssetPackState, event: (NarrationFetchEvent) -> Unit): Result<Unit>? {
        when (state.status()) {
            AssetPackStatus.PENDING -> event(NarrationFetchEvent.Progress(0.0))
            AssetPackStatus.DOWNLOADING, AssetPackStatus.TRANSFERRING -> {
                val total = state.totalBytesToDownload()
                // Downloading counts to 90%, unpacking into the app's storage the rest.
                val fraction = if (state.status() == AssetPackStatus.TRANSFERRING) {
                    0.9 + 0.1 * state.transferProgressPercentage() / 100.0
                } else if (total > 0) {
                    0.9 * state.bytesDownloaded() / total
                } else {
                    0.0
                }
                event(NarrationFetchEvent.Progress(fraction))
            }
            AssetPackStatus.WAITING_FOR_WIFI -> event(NarrationFetchEvent.Waiting(needsConfirmation = false))
            AssetPackStatus.REQUIRES_USER_CONFIRMATION -> event(NarrationFetchEvent.Waiting(needsConfirmation = true))
            AssetPackStatus.COMPLETED -> return Result.success(Unit)
            AssetPackStatus.FAILED -> return Result.failure(NarrationFetchException(kindOf(state.errorCode())))
            AssetPackStatus.CANCELED -> return Result.failure(NarrationFetchException(Kind.Other))
            else -> Unit
        }
        return null
    }

    override suspend fun remove(pack: String) {
        manager.requestRemovePack(pack)
        locations.remove(pack)
    }

    /** The bytes Android would make free for this app's files, clearing caches if it must. */
    override fun availableCapacity(): Long? = runCatching {
        val storage = appContext.getSystemService(StorageManager::class.java)
        storage.getAllocatableBytes(storage.getUuidForPath(appContext.filesDir))
    }.getOrNull()

    /**
     * Asks the reader to let Play use mobile data (WAITING_FOR_WIFI), or to confirm a copy of the
     * app Play does not recognise (REQUIRES_USER_CONFIRMATION). Play shows its own dialog; Google's
     * sample uses this one call for both (showCellularDataConfirmation is deprecated).
     */
    fun showConfirmation(launcher: ActivityResultLauncher<IntentSenderRequest>): Boolean =
        runCatching { manager.showConfirmationDialog(launcher) }.getOrDefault(false)

    private fun errorCodeOf(error: Exception): Int =
        (error as? AssetPackException)?.errorCode ?: AssetPackErrorCode.INTERNAL_ERROR

    private fun kindOf(code: Int): Kind = when (code) {
        AssetPackErrorCode.INSUFFICIENT_STORAGE -> Kind.NotEnoughSpace
        AssetPackErrorCode.NETWORK_ERROR -> Kind.Offline
        // Not installed from Google Play, no Play Store, or a build Play has no packs for.
        AssetPackErrorCode.API_NOT_AVAILABLE, AssetPackErrorCode.APP_NOT_OWNED, AssetPackErrorCode.APP_UNAVAILABLE,
        AssetPackErrorCode.UNRECOGNIZED_INSTALLATION, AssetPackErrorCode.PACK_UNAVAILABLE,
        -> Kind.NoPlay
        else -> Kind.Other
    }
}
