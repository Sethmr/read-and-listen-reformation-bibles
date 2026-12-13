package com.manugames.geneva

import com.manugames.geneva.core.AppModel
import com.manugames.geneva.core.AudioPlaying
import com.manugames.geneva.core.BibleStore
import com.manugames.geneva.core.DataSource
import com.manugames.geneva.core.ListeningProblem
import com.manugames.geneva.core.Narration
import com.manugames.geneva.core.NarrationChoice
import com.manugames.geneva.core.NarrationFailure
import com.manugames.geneva.core.NarrationFetchEvent
import com.manugames.geneva.core.NarrationFetchException
import com.manugames.geneva.core.NarrationFetching
import com.manugames.geneva.core.NarrationPack
import com.manugames.geneva.core.NarrationPhase
import com.manugames.geneva.core.NarrationRecord
import com.manugames.geneva.core.NarrationSizes
import com.manugames.geneva.core.NarrationSource
import com.manugames.geneva.core.SaveFiles
import com.manugames.geneva.core.TimingStore
import com.manugames.geneva.core.VerseRef
import java.io.File
import java.nio.file.Files
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * A port of GenevaCore/Tests/GenevaCoreTests/NarrationTests.swift. Most tests give each book a pack
 * of its own, as iOS does, so the two suites read alike; the app's own two testament packs have
 * tests of their own at the end. Android fetches one pack at a time, so where iOS checks the two
 * books started together, these check the order.
 */
@OptIn(ExperimentalCoroutinesApi::class)
class NarrationTests {
    /** A stand-in for Play's asset packs: packs on the device, packs that fail, free space. */
    private class FakePacks(here: Set<String> = emptySet(), val capacity: Long? = 10_000_000_000) : NarrationFetching {
        val here = here.toMutableSet()
        val failing = HashMap<String, NarrationFetchException.Kind>()

        /** Packs whose fetch waits until `release` (to look at the state mid-download). */
        val held = HashMap<String, CompletableDeferred<Unit>>()

        /** Packs that report Play waiting for Wi-Fi before they arrive. */
        val waitForWifi = HashSet<String>()
        val fetched = ArrayList<String>()
        val removed = ArrayList<String>()

        fun hold(pack: String) { held[pack] = CompletableDeferred() }
        fun release(pack: String) { held.remove(pack)?.complete(Unit) }
        fun isWaiting(pack: String) = held[pack] != null && pack in fetched

        override fun isOnDevice(pack: String) = pack in here

        override suspend fun fetch(pack: String, event: (NarrationFetchEvent) -> Unit) {
            fetched += pack
            if (pack in here) return
            event(NarrationFetchEvent.Progress(0.5))
            if (pack in waitForWifi) event(NarrationFetchEvent.Waiting(needsConfirmation = false))
            held[pack]?.await()
            failing[pack]?.let { throw NarrationFetchException(it) }
            here += pack
            event(NarrationFetchEvent.Progress(1.0))
        }

        override suspend fun remove(pack: String) {
            removed += pack
            here -= pack
        }

        override fun availableCapacity() = capacity
    }

    private val books = listOf("GEN", "EXO", "LEV", "NUM", "DEU")
    private val sizes = NarrationSizes("test", mapOf("GEN" to 100L, "EXO" to 200L, "LEV" to 300L, "NUM" to 400L, "DEU" to 500L), 290_000)

    /** One pack per book, named after it, as on iOS. */
    private val perBook = books.map { NarrationPack(it, listOf(it)) }

    private fun tempFiles() = SaveFiles(Files.createTempDirectory("narration").toFile())

    private fun narration(files: SaveFiles = SaveFiles(null), foundOlderState: Boolean = false) =
        Narration(books, sizes, files, foundOlderState, perBook)

    private fun TestScope.configure(n: Narration, packs: FakePacks, askIfUndecided: Boolean = true) =
        n.configure(NarrationSource.Download, packs, this, askIfUndecided)

    @Test fun orderStartsAtTheReadersBookAndWrapsRound() {
        val missing = setOf("GEN", "LEV", "NUM", "DEU")
        assertEquals(listOf("NUM", "DEU", "GEN", "LEV"), Narration.order(books, missing, "NUM"))
        assertEquals(listOf("GEN", "LEV", "NUM", "DEU"), Narration.order(books, missing, null))
        // A first book already on the device: plain order.
        assertEquals(listOf("GEN", "LEV", "NUM", "DEU"), Narration.order(books, missing, "EXO"))
    }

    @Test fun sizesGiveTheTotalAndRoundedHours() {
        assertEquals(1500L, sizes.total)
        assertEquals(80, sizes.roundedHours)
        assertNull(NarrationSizes("", emptyMap(), 30_000).roundedHours)
    }

    @Test fun aBuildWithTheAudioInsideNeverAsks() {
        val n = narration()
        n.configure(NarrationSource.InApp)
        assertFalse(n.shouldAskAtLaunch)
        assertFalse(n.offerShown)
        assertTrue(n.isOnDevice("DEU"))
        assertEquals(NarrationPhase.Complete, n.phase)
        n.offer()
        assertFalse(n.offerShown)
    }

    @Test fun aFreshInstallAsksOnceAndStatesTheSize() = runTest {
        val files = tempFiles()
        val n = narration(files)
        configure(n, FakePacks())
        assertTrue(n.shouldAskAtLaunch)
        assertTrue(n.offerShown)
        assertFalse(n.hadNarrationInApp)
        assertEquals(1500L, n.remainingBytes)
        assertFalse(n.isOnDevice("GEN"))

        n.decline()
        assertEquals(NarrationChoice.Declined, n.choice)
        // Declining is remembered: the next launch does not ask again.
        val next = narration(files)
        configure(next, FakePacks())
        assertFalse(next.shouldAskAtLaunch)
        assertFalse(next.offerShown)
        // A listen button still offers it.
        next.offer()
        assertTrue(next.offerShown)
    }

    @Test fun anUpdateFromTheBundledNarrationSaysSo() = runTest {
        val n = narration(tempFiles(), foundOlderState = true)
        configure(n, FakePacks())
        assertTrue(n.hadNarrationInApp)
        n.download()
        assertFalse(n.hadNarrationInApp)
        n.waitForDownload()
    }

    @Test fun aScriptedLaunchDoesNotShowTheCard() = runTest {
        val n = narration()
        configure(n, FakePacks(), askIfUndecided = false)
        assertTrue(n.shouldAskAtLaunch)
        assertFalse(n.offerShown)
    }

    @Test fun yesDownloadsEveryBookFromTheReadersPlace() = runTest {
        val packs = FakePacks()
        val n = narration(tempFiles())
        configure(n, packs)
        n.download("LEV")
        assertEquals(NarrationPhase.Downloading, n.phase)
        n.waitForDownload()
        assertEquals(NarrationPhase.Complete, n.phase)
        assertTrue(n.isComplete)
        assertEquals(1.0, n.fraction, 0.0)
        assertEquals(1500L, n.bytesDone)
        // One at a time from LEV, then round to the start; every book once.
        assertEquals(listOf("LEV", "NUM", "DEU", "GEN", "EXO"), packs.fetched)
    }

    @Test fun aBookCanBePlayedAsSoonAsItArrives() = runTest {
        val packs = FakePacks()
        packs.hold("EXO")
        val n = narration()
        configure(n, packs)
        n.download("GEN")
        runCurrent()
        assertTrue(packs.isWaiting("EXO"))
        // GEN came down while EXO is still on its way, and half of EXO is counted.
        assertTrue(n.isOnDevice("GEN"))
        assertFalse(n.isOnDevice("EXO"))
        assertEquals(NarrationPhase.Downloading, n.phase)
        assertEquals(200L, n.bytesDone)
        packs.release("EXO")
        n.waitForDownload()
        assertEquals(NarrationPhase.Complete, n.phase)
    }

    @Test fun aRelaunchCarriesOnAWantedDownload() = runTest {
        val files = tempFiles()
        // First launch: yes, then the app is killed after two books.
        val firstPacks = FakePacks(setOf("GEN", "EXO"))
        firstPacks.hold("LEV")
        val first = narration(files)
        configure(first, firstPacks)
        first.download()
        runCurrent()
        // (The first run is left waiting: a kill leaves the choice saved and the packs half there.)

        val packs = FakePacks(setOf("GEN", "EXO"))
        val second = narration(files)
        assertEquals(NarrationChoice.Wanted, second.choice)
        configure(second, packs)
        assertFalse(second.offerShown)
        assertEquals(NarrationPhase.Downloading, second.phase)
        second.waitForDownload()
        assertEquals(NarrationPhase.Complete, second.phase)
        // Only what was missing is asked for.
        assertEquals(setOf("LEV", "NUM", "DEU"), packs.fetched.toSet())
        first.decline()
    }

    @Test fun everythingAlreadyHereIsComplete() = runTest {
        val n = narration()
        configure(n, FakePacks(books.toSet()))
        assertEquals(NarrationPhase.Complete, n.phase)
        assertFalse(n.offerShown)
        assertTrue(n.isOnDevice("DEU"))
    }

    @Test fun tooLittleSpaceStopsBeforeStartingAndSaysHowMuch() = runTest {
        val packs = FakePacks(capacity = 1000)
        val n = narration()
        configure(n, packs)
        n.download()
        assertEquals(NarrationPhase.NeedsSpace(1500 + Narration.SPACE_MARGIN - 1000), n.phase)
        assertTrue(packs.fetched.isEmpty())
        assertEquals(NarrationChoice.Wanted, n.choice)
    }

    @Test fun spaceRunningOutMidwayStopsWithWhatArrived() = runTest {
        val packs = FakePacks()
        packs.failing["NUM"] = NarrationFetchException.Kind.NotEnoughSpace
        val n = narration()
        configure(n, packs)
        n.download()
        n.waitForDownload()
        assertTrue("expected NeedsSpace, got ${n.phase}", n.phase is NarrationPhase.NeedsSpace)
        assertTrue(n.isOnDevice("GEN"))
        assertFalse(n.isOnDevice("NUM"))
        // Try again once space is freed.
        packs.failing.remove("NUM")
        n.resume()
        n.waitForDownload()
        assertEquals(NarrationPhase.Complete, n.phase)
    }

    @Test fun goingOfflineSaysSoAndTryAgainCarriesOn() = runTest {
        val packs = FakePacks()
        packs.failing["GEN"] = NarrationFetchException.Kind.Offline
        val n = narration()
        configure(n, packs)
        n.download("GEN")
        n.waitForDownload()
        assertEquals(NarrationPhase.Failed(NarrationFailure.Offline), n.phase)
        assertEquals(NarrationChoice.Wanted, n.choice)
        packs.failing.remove("GEN")
        n.download()
        n.waitForDownload()
        assertEquals(NarrationPhase.Complete, n.phase)
    }

    @Test fun notNowStopsTheDownloadAndKeepsWhatArrived() = runTest {
        val packs = FakePacks()
        packs.hold("EXO")
        val n = narration()
        configure(n, packs)
        n.download("GEN")
        runCurrent()
        assertTrue(packs.isWaiting("EXO"))
        n.decline()
        assertEquals(NarrationPhase.Idle, n.phase)
        assertEquals(NarrationChoice.Declined, n.choice)
        assertTrue(n.isOnDevice("GEN"))
        packs.release("EXO")
        runCurrent()
        // The cancelled run does not bring the phase back.
        assertEquals(NarrationPhase.Idle, n.phase)
        assertFalse(n.isOnDevice("EXO"))
    }

    @Test fun removeAllGivesTheSpaceBack() = runTest {
        val packs = FakePacks(books.toSet())
        val n = narration()
        configure(n, packs)
        n.removeAll()
        assertEquals(0, n.booksOnDevice)
        assertEquals(0L, n.bytesDone)
        assertEquals(NarrationChoice.Declined, n.choice)
        assertEquals(NarrationPhase.Idle, n.phase)
        assertEquals(books.toSet(), packs.removed.toSet())
    }

    @Test fun listeningRefusesABookNotDownloadedAndOffersIt() {
        val resources = File(System.getProperty("geneva.resources") ?: error("geneva.resources is not set"))
        val store = BibleStore(DataSource.directory(resources))
        val model = AppModel(store, TimingStore.of(store) { File(resources, it).isFile })
        model.listening.attach(SilentPlayer())
        model.narration.configure(NarrationSource.Download, FakePacks(), askIfUndecided = false)
        val verse = VerseRef("GEN", 1, 1)
        assertTrue(model.needsNarrationDownload(verse))
        assertFalse(model.listening.canListen(verse))
        assertFalse(model.listening.start(verse))
        assertEquals(ListeningProblem.NotDownloaded, model.listening.problem)
        assertTrue(model.narration.offerShown)
    }

    // The record (narration.json)

    @Test fun theBooksOnTheDeviceAreKnownAtOnceAfterARelaunch() = runTest {
        val files = tempFiles()
        val first = narration(files)
        configure(first, FakePacks(setOf("GEN", "EXO")))
        // Before the next launch has asked Play anything, a play at launch (lock screen) already
        // finds Genesis.
        val next = narration(files)
        assertEquals(setOf("GEN", "EXO"), next.onDevice)
        // Play is still the judge once asked.
        configure(next, FakePacks(setOf("GEN")))
        assertEquals(setOf("GEN"), next.onDevice)
    }

    @Test fun aFreshInstallRelaunchedBeforeAnsweringIsNotAnUpdate() = runTest {
        val files = tempFiles()
        // First launch of a new install: no reading state yet.
        val first = narration(files, foundOlderState = false)
        configure(first, FakePacks(), askIfUndecided = false)
        assertFalse(first.hadNarrationInApp)
        // The second launch finds the reading state the first one saved.
        val second = narration(files, foundOlderState = true)
        configure(second, FakePacks(), askIfUndecided = false)
        assertFalse(second.hadNarrationInApp)
    }

    @Test fun anUpdateIsStillAnUpdateOnItsSecondLaunch() = runTest {
        val files = tempFiles()
        val first = narration(files, foundOlderState = true)
        configure(first, FakePacks(), askIfUndecided = false)
        assertTrue(first.hadNarrationInApp)
        val second = narration(files, foundOlderState = true)
        configure(second, FakePacks(), askIfUndecided = false)
        assertTrue(second.hadNarrationInApp)
    }

    @Test fun theRecordKeepsTheIosShape() = runTest {
        val files = tempFiles()
        val n = narration(files)
        configure(n, FakePacks(setOf("GEN")))
        n.download()
        n.waitForDownload()
        val text = files.file(NarrationRecord.FILE_NAME)!!.readText()
        assertTrue(text, text.contains("\"choice\":\"wanted\""))
        assertTrue(text, text.contains("\"onDevice\":[\"GEN\",\"EXO\",\"LEV\",\"NUM\",\"DEU\"]"))
        assertTrue(text, text.contains("\"updatedFromInApp\":false"))
    }

    // Android only: the two testament packs, and Play waiting for Wi-Fi

    @Test fun theTestamentBeingReadComesFirst() = runTest {
        val all = listOf("GEN", "PSA", "MAT", "REV")
        val n = Narration(all, NarrationSizes("t", mapOf("GEN" to 10L, "PSA" to 20L, "MAT" to 30L, "REV" to 40L)))
        assertEquals(listOf(NarrationPack("narration_ot", listOf("GEN", "PSA")), NarrationPack("narration_nt", listOf("MAT", "REV"))), n.packs)
        val packs = FakePacks()
        packs.hold("narration_ot")
        n.configure(NarrationSource.Download, packs, this, askIfUndecided = false)
        n.download("MAT")
        runCurrent()
        // Reading Matthew: the New Testament first, playable while the Old is still coming.
        assertEquals(listOf("narration_nt", "narration_ot"), packs.fetched)
        assertTrue(n.isOnDevice("REV"))
        assertFalse(n.isOnDevice("GEN"))
        assertEquals(70L + 15L, n.bytesDone)
        packs.release("narration_ot")
        n.waitForDownload()
        assertEquals(NarrationPhase.Complete, n.phase)
        assertEquals(100L, n.totalBytes)
    }

    @Test fun waitingForWifiShowsAndCarriesOnWhenTheDownloadMoves() = runTest {
        val packs = FakePacks()
        packs.waitForWifi += "GEN"
        packs.hold("GEN")
        val n = narration()
        configure(n, packs)
        n.download("GEN")
        runCurrent()
        assertEquals(NarrationPhase.WaitingForWifi(needsConfirmation = false), n.phase)
        // Play carries on (on Wi-Fi, or the reader allowed mobile data): the bar moves again.
        packs.release("GEN")
        n.waitForDownload()
        assertEquals(NarrationPhase.Complete, n.phase)
    }

    @Test fun theBuildsSizeFileStatesTheWholeNarration() {
        val resources = File(System.getProperty("geneva.resources") ?: error("geneva.resources is not set"))
        val file = File(resources, NarrationSizes.FILE_NAME)
        if (!file.isFile) return
        val sizes = NarrationSizes.decode(file.readText())!!
        assertEquals(66, sizes.books.size)
        assertEquals(80, sizes.roundedHours)
        assertTrue(sizes.total > 1_000_000_000)
    }

    private class SilentPlayer : AudioPlaying {
        override fun load(file: String, title: String) = true
        override fun play() = true
        override fun pause() {}
        override fun seek(toMs: Int) {}
        override fun setRate(rate: Float) {}
        override val currentMs: Int get() = 0
        override var onTrackFinished: (() -> Unit)? = null
    }
}
