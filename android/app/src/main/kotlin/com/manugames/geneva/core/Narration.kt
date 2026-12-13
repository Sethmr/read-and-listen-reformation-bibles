package com.manugames.geneva.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

// The narration as a download (docs/NARRATION_DOWNLOAD.md). A port of
// GenevaCore/Sources/GenevaCore/Narration.swift, kept close to it so the two apps behave the same.
// The text is in the app; the audio is in on-demand asset packs the reader chooses to download.
// Nothing here talks to Google Play: the app hands over a `NarrationFetching` that does (Play
// Asset Delivery, audio/NarrationPacks.kt), and tests hand over a fake. Main thread only.
//
// The differences from iOS: Apple serves one pack per book, Android two packs, one per testament
// (`narration_ot`, `narration_nt`), fetched one after the other with the testament being read
// first, so a book is playable once its testament is down. And Google Play holds a download of
// more than 200 MB on mobile data until the phone is on Wi-Fi or the reader allows it
// (`NarrationPhase.WaitingForWifi`).

/** Where the audio of a build comes from. */
enum class NarrationSource {
    /** Every track is inside the app (a debug APK with its sample chapters). Nothing to download, nothing to offer. */
    InApp,

    /** On-demand asset packs. */
    Download,

    /** No narration at all in this build. */
    None,
}

/** The reader's answer to "Download the narration?". Saved under the names the iOS narration.json uses. */
@Serializable
enum class NarrationChoice {
    /** Not asked yet: the first-run card is due. */
    @SerialName("undecided") Undecided,

    /** Yes: download every pack, and carry on after a relaunch until all are on the device. */
    @SerialName("wanted") Wanted,

    /** Not now. Listen buttons and Settings still offer it. */
    @SerialName("declined") Declined,
}

/** Why a download stopped, as the reader is told. */
enum class NarrationFailure {
    /** No connection, or Google Play could not be reached. */
    Offline,

    /** This copy of the app cannot use Google Play's download (not installed from Play, no Play Store). */
    NoPlay,
    Other,
}

/** What the download is doing. */
sealed interface NarrationPhase {
    data object Idle : NarrationPhase
    data object Downloading : NarrationPhase

    /**
     * Google Play is holding the download until the phone is on Wi-Fi; it carries on by itself
     * then, or at once if the reader allows mobile data. `needsConfirmation`: Play does not
     * recognise this copy of the app and waits for the reader's yes instead. Android only.
     */
    data class WaitingForWifi(val needsConfirmation: Boolean = false) : NarrationPhase

    /** Stopped for want of space: `needed` more bytes must be free. */
    data class NeedsSpace(val needed: Long) : NarrationPhase

    /** Stopped by an error. "Try again" restarts. */
    data class Failed(val failure: NarrationFailure) : NarrationPhase

    /** Every pack is on the device. */
    data object Complete : NarrationPhase
}

/** Why a fetch failed, as far as the interface cares. */
class NarrationFetchException(val kind: Kind) : Exception(kind.name) {
    enum class Kind { NotEnoughSpace, Offline, NoPlay, Other }
}

/** A pack's download as it goes. */
sealed interface NarrationFetchEvent {
    /** The fraction (0..1) of this pack that has arrived. */
    data class Progress(val fraction: Double) : NarrationFetchEvent

    /** Play is holding it for Wi-Fi, or for the reader's yes (`needsConfirmation`). */
    data class Waiting(val needsConfirmation: Boolean) : NarrationFetchEvent
}

/** The system side of the download: Play Asset Delivery in the app, a fake in tests. */
interface NarrationFetching {
    /** True when the pack is on the device now. A local lookup, no network; called at launch. */
    fun isOnDevice(pack: String): Boolean

    /**
     * Downloads the pack and returns when it is on the device. `event` gets its progress, and a
     * note when Play holds it. A pack already on the device returns at once. Throws
     * `NarrationFetchException` when it fails.
     */
    suspend fun fetch(pack: String, event: (NarrationFetchEvent) -> Unit)

    /** Deletes the pack from the device. */
    suspend fun remove(pack: String)

    /** Free space the app may fill, in bytes; null if unknown. */
    fun availableCapacity(): Long?
}

/** One downloadable pack and the books whose audio it holds. */
data class NarrationPack(val name: String, val books: List<String>) {
    companion object {
        /** The New Testament books (the rest are the Old). The same list as tools/link_audio.sh. */
        val newTestament = listOf(
            "MAT", "MRK", "LUK", "JHN", "ACT", "ROM", "1CO", "2CO", "GAL", "EPH", "PHP", "COL", "1TH", "2TH",
            "1TI", "2TI", "TIT", "PHM", "HEB", "JAS", "1PE", "2PE", "1JN", "2JN", "3JN", "JUD", "REV",
        )

        /** The app's two packs, `narration_ot` and `narration_nt`, over these books (in order). */
        fun testaments(books: List<String>): List<NarrationPack> {
            val nt = newTestament.toHashSet()
            return listOf(
                NarrationPack("narration_ot", books.filter { it !in nt }),
                NarrationPack("narration_nt", books.filter { it in nt }),
            ).filter { it.books.isNotEmpty() }
        }
    }
}

/**
 * `narration-sizes.json` beside the Bible data: the bytes of each book's audio and the length of
 * all of it, written at build time (the Gradle task `narrationSizes<Edition>`; on iOS
 * tools/build_asset_packs.py), so the app can state the size before anything is downloaded.
 */
@Serializable
data class NarrationSizes(
    val voice: String = "",
    /** Book id to the bytes of all its audio files. */
    val books: Map<String, Long> = emptyMap(),
    /** The length of all the audio, in seconds. */
    val seconds: Long? = null,
) {
    val total: Long get() = books.values.sum()

    /** Whole hours of audio, rounded down to ten ("more than 80 hours"); null when unknown or under ten hours. */
    val roundedHours: Int?
        get() {
            val s = seconds ?: return null
            if (s < 36_000) return null
            return (s / 36_000 * 10).toInt()
        }

    companion object {
        const val FILE_NAME = "narration-sizes.json"
        private val json = Json { ignoreUnknownKeys = true }
        fun decode(text: String): NarrationSizes? = runCatching { json.decodeFromString<NarrationSizes>(text) }.getOrNull()
    }
}

/**
 * `narration.json` in the save directory: the reader's choice, the books last found on the device
 * (so a play at launch, from the lock screen, works before Play has been asked again), and
 * whether this install came from a version with the narration inside the app. The same shape as
 * the iOS file.
 */
@Serializable
data class NarrationRecord(
    val choice: NarrationChoice = NarrationChoice.Undecided,
    val onDevice: List<String>? = null,
    val updatedFromInApp: Boolean? = null,
) {
    companion object {
        const val FILE_NAME = "narration.json"
    }
}

/**
 * The narration download: the reader's choice, which packs are on the device, and the download
 * itself. Owned by `AppModel` as `model.narration`.
 *
 * `books`: the books that have word timings (and so a recording), in listening order.
 * `foundOlderState`: the save directory already held a reading state from an earlier version
 * when the app started.
 */
class Narration(
    val books: List<String>,
    val sizes: NarrationSizes?,
    private val files: SaveFiles = SaveFiles(null),
    foundOlderState: Boolean = false,
    /** The packs, over `books`: the app's two testaments unless a test says otherwise. */
    val packs: List<NarrationPack> = NarrationPack.testaments(books),
    /** Runs a file write; the app passes its background thread, tests run it in place. */
    private val io: (() -> Unit) -> Unit = { it() },
) {
    var source by mutableStateOf(NarrationSource.InApp)
        private set
    var choice by mutableStateOf(NarrationChoice.Undecided)
        private set
    var phase by mutableStateOf<NarrationPhase>(NarrationPhase.Idle)
        private set

    /** Books whose audio is on the device (download source only; `InApp` counts every book). */
    var onDevice by mutableStateOf<Set<String>>(emptySet())
        private set

    /** Bytes on the device or arrived so far, for the progress bar. */
    var bytesDone by mutableLongStateOf(0L)
        private set

    /** Set when a listen button was pressed on a book that is not here: the app shows the card. */
    var offerShown by mutableStateOf(false)

    /** True when this install had the narration inside the app before: the card says the update moved it to a download. */
    var hadNarrationInApp by mutableStateOf(false)
        private set

    private var fetcher: NarrationFetching? = null
    private var scope: CoroutineScope? = null
    private var run: Job? = null

    /** Bumped for every download started, so a cancelled one finishing late changes nothing. */
    private var runID = 0

    /** The bytes of each pack in flight. */
    private val inFlight = HashMap<String, Long>()

    /** Read once at launch, so a later save of the reading place does not make a new install look like an update. */
    private val foundOlderState: Boolean

    private val packOfBook: Map<String, NarrationPack> = packs.flatMap { pack -> pack.books.map { it to pack } }.toMap()

    init {
        val record = files.load<NarrationRecord?>(NarrationRecord.FILE_NAME, null)
        choice = record?.choice ?: NarrationChoice.Undecided
        // Decided once, at the first launch of a version with this record: later launches of a
        // fresh install also find a reading state, and must not take it for an update.
        this.foundOlderState = record?.updatedFromInApp ?: foundOlderState
        onDevice = (record?.onDevice ?: emptyList()).toSet().intersect(books.toSet())
        if (record == null) save()
        recount()
    }

    // Setup

    /**
     * The app calls this once at launch: `start`, then `refresh`. `askIfUndecided`: show the
     * first-run card when the reader has not answered (false for a scripted debug launch).
     */
    fun configure(
        source: NarrationSource, fetcher: NarrationFetching? = null, scope: CoroutineScope? = null,
        askIfUndecided: Boolean = true,
    ) {
        start(source, fetcher, scope)
        refresh(askIfUndecided)
    }

    /**
     * Sets where the audio comes from, at once, before anything can play: until `refresh` has
     * asked Play, the books saved in narration.json count as on the device, so a play at launch
     * works. `scope` runs the download (the app's main scope).
     */
    fun start(source: NarrationSource, fetcher: NarrationFetching? = null, scope: CoroutineScope? = null) {
        this.source = source
        this.fetcher = fetcher
        this.scope = scope
        hadNarrationInApp = source == NarrationSource.Download && foundOlderState && choice == NarrationChoice.Undecided
        phase = when (source) {
            NarrationSource.InApp -> NarrationPhase.Complete
            NarrationSource.None -> NarrationPhase.Idle
            NarrationSource.Download -> if (isComplete) NarrationPhase.Complete else NarrationPhase.Idle
        }
    }

    /**
     * Asks Play which packs are on the device (a local lookup, no network), then carries on a
     * download the reader asked for in an earlier launch, or shows the card if they have not
     * answered. Also called when the app comes back to the front, since Play may have finished a
     * pack while it was away.
     */
    fun refresh(askIfUndecided: Boolean = true) {
        val fetcher = fetcher ?: return
        if (source != NarrationSource.Download || run?.isActive == true) return
        onDevice = packs.filter { fetcher.isOnDevice(it.name) }.flatMap { it.books }.toSet()
        recount()
        save()
        when {
            isComplete -> phase = NarrationPhase.Complete
            choice == NarrationChoice.Wanted -> resume()
            askIfUndecided && shouldAskAtLaunch -> offerShown = true
        }
    }

    // State

    /** The total size of the narration, in bytes (0 when the sizes file is missing). */
    val totalBytes: Long get() = sizes?.let { s -> books.sumOf { s.books[it] ?: 0L } } ?: 0L

    /** What is still to download, in bytes. */
    val remainingBytes: Long get() = (totalBytes - bytesDone).coerceAtLeast(0)

    /** 0..1 for the progress bar. */
    val fraction: Double
        get() {
            if (totalBytes <= 0) return if (isComplete) 1.0 else 0.0
            return (bytesDone.toDouble() / totalBytes).coerceAtMost(1.0)
        }

    val isComplete: Boolean
        get() = when (source) {
            NarrationSource.InApp -> true
            NarrationSource.None -> false
            NarrationSource.Download -> books.all { it in onDevice }
        }

    /** True when the reader may play this book now. */
    fun isOnDevice(book: String): Boolean = when (source) {
        NarrationSource.InApp -> true
        NarrationSource.None -> false
        NarrationSource.Download -> book in onDevice
    }

    /** The first-run card is due: a downloadable narration the reader has not answered about. */
    val shouldAskAtLaunch: Boolean
        get() = source == NarrationSource.Download && choice == NarrationChoice.Undecided && !isComplete

    /** A listen button that finds the book missing calls this; the app shows the card. */
    fun offer() {
        if (source != NarrationSource.Download) return
        offerShown = true
    }

    /** How many books are on the device (download source). */
    val booksOnDevice: Int get() = books.count { it in onDevice }

    // Actions

    /** Yes: download every pack, starting with the one that holds `firstBook` (the book being read). */
    fun download(firstBook: String? = null) {
        if (source != NarrationSource.Download) return
        choose(NarrationChoice.Wanted)
        resume(firstBook)
    }

    /** Not now. Nothing on the device is removed. */
    fun decline() {
        if (source != NarrationSource.Download) return
        stop()
        choose(NarrationChoice.Declined)
        if (phase == NarrationPhase.Downloading || phase is NarrationPhase.WaitingForWifi) phase = NarrationPhase.Idle
    }

    /** Stops the download and deletes every pack from the device, to give the space back. */
    suspend fun removeAll() {
        val fetcher = fetcher ?: return
        if (source != NarrationSource.Download) return
        stop()
        choose(NarrationChoice.Declined)
        for (pack in packs) {
            if (pack.books.none { it in onDevice }) continue
            try {
                fetcher.remove(pack.name)
                onDevice = onDevice - pack.books.toSet()
                save()
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                // What could not be removed stays listed as on the device, and playable.
            }
        }
        inFlight.clear()
        recount()
        phase = if (isComplete) NarrationPhase.Complete else NarrationPhase.Idle
    }

    /** Carries on a wanted download (after "Try again", a relaunch, or space freed). */
    fun resume(firstBook: String? = null) {
        val fetcher = fetcher ?: return
        val scope = scope ?: return
        if (source != NarrationSource.Download || choice != NarrationChoice.Wanted || run?.isActive == true) return
        val missing = packs.filter { pack -> pack.books.any { it !in onDevice } }.map { it.name }.toSet()
        val order = order(packs.map { it.name }, missing, firstBook?.let { packOfBook[it]?.name })
        if (order.isEmpty()) {
            phase = NarrationPhase.Complete
            return
        }
        shortfall(order, fetcher.availableCapacity())?.let {
            phase = NarrationPhase.NeedsSpace(it)
            return
        }
        phase = NarrationPhase.Downloading
        runID += 1
        val id = runID
        run = scope.launch { fetchAll(order, fetcher, id) }
    }

    /** Waits for the download now running, if any (tests). */
    suspend fun waitForDownload() {
        run?.join()
    }

    // Space (tested)

    /** The bytes of a pack's audio. */
    fun bytes(pack: String): Long =
        packs.firstOrNull { it.name == pack }?.books?.sumOf { sizes?.books?.get(it) ?: 0L } ?: 0L

    /**
     * Bytes that must be freed before `packs` can come down, or null when there is room (or the
     * free space is unknown). Keeps a margin of 200 MB for the rest of the phone.
     */
    fun shortfall(packs: List<String>, capacity: Long?): Long? {
        if (capacity == null || sizes == null) return null
        val need = packs.sumOf { bytes(it) } + SPACE_MARGIN
        return if (capacity >= need) null else need - capacity
    }

    // Private

    private fun stop() {
        run?.cancel()
        run = null
        runID += 1
        inFlight.clear()
        recount()
    }

    private fun choose(new: NarrationChoice) {
        if (choice == new) return
        choice = new
        hadNarrationInApp = false
        save()
    }

    private fun save() {
        val record = NarrationRecord(choice, books.filter { it in onDevice }, foundOlderState)
        io { files.save(NarrationRecord.FILE_NAME, record) }
    }

    private fun recount() {
        val sizes = sizes
        bytesDone = if (sizes == null) 0 else onDevice.sumOf { sizes.books[it] ?: 0L } + inFlight.values.sum()
    }

    private suspend fun fetchAll(order: List<String>, fetcher: NarrationFetching, id: Int) {
        var failure: NarrationFetchException.Kind? = null
        for (pack in order) {
            val size = bytes(pack)
            try {
                fetcher.fetch(pack) { event -> onEvent(id, pack, size, event) }
            } catch (e: CancellationException) {
                throw e
            } catch (e: NarrationFetchException) {
                failure = e.kind
            } catch (_: Exception) {
                failure = NarrationFetchException.Kind.Other
            }
            // A download that was cancelled (Not now, Remove) leaves the state to what cancelled it.
            if (id != runID) return
            inFlight.remove(pack)
            if (failure != null) break
            onDevice = onDevice + packs.first { it.name == pack }.books
            save()
            recount()
            if (phase is NarrationPhase.WaitingForWifi) phase = NarrationPhase.Downloading
        }
        run = null
        recount()
        phase = when {
            isComplete -> NarrationPhase.Complete
            failure != null -> phase(failure, remainingBytes + SPACE_MARGIN - (fetcher.availableCapacity() ?: 0))
            else -> NarrationPhase.Idle
        }
    }

    private fun onEvent(id: Int, pack: String, size: Long, event: NarrationFetchEvent) {
        if (id != runID) return
        when (event) {
            is NarrationFetchEvent.Progress -> {
                inFlight[pack] = (size * event.fraction.coerceIn(0.0, 1.0)).toLong()
                recount()
                if (phase is NarrationPhase.WaitingForWifi && event.fraction > 0) phase = NarrationPhase.Downloading
            }
            is NarrationFetchEvent.Waiting -> phase = NarrationPhase.WaitingForWifi(event.needsConfirmation)
        }
    }

    companion object {
        /** Kept free for the rest of the phone. */
        const val SPACE_MARGIN = 200_000_000L

        /**
         * The packs still to fetch: `first` and the packs after it in order, then the ones before
         * it, so the reader's place comes first and the rest follow the Bible's order.
         */
        fun order(packs: List<String>, missing: Set<String>, first: String?): List<String> {
            val wanted = packs.filter { it in missing }
            val at = first?.let { wanted.indexOf(it) } ?: -1
            if (at < 0) return wanted
            return wanted.subList(at, wanted.size) + wanted.subList(0, at)
        }

        fun phase(kind: NarrationFetchException.Kind, needed: Long): NarrationPhase = when (kind) {
            NarrationFetchException.Kind.NotEnoughSpace -> NarrationPhase.NeedsSpace(needed.coerceAtLeast(1))
            NarrationFetchException.Kind.Offline -> NarrationPhase.Failed(NarrationFailure.Offline)
            NarrationFetchException.Kind.NoPlay -> NarrationPhase.Failed(NarrationFailure.NoPlay)
            NarrationFetchException.Kind.Other -> NarrationPhase.Failed(NarrationFailure.Other)
        }
    }
}
