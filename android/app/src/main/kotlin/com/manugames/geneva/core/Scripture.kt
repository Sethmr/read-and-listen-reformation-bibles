package com.manugames.geneva.core

import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZonedDateTime
import kotlin.random.Random
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

/**
 * Scripture notifications (docs/SCRIPTURE_NOTIFICATIONS.md): a verse on the device, from the
 * curated list or any verse that reads on its own, daily at a time, on chosen weekdays, or every
 * few hours inside a waking window. The rules, kept apart from the alarm so they can be tested;
 * the Android side is ScriptureNotifications.kt.
 */

/** One to three verses of one chapter: "PSA.91.1-2". */
data class VerseSpan(val book: String, val chapter: Int, val first: Int, val last: Int = first) {
    val start: VerseRef get() = VerseRef(book, chapter, first)
    val verses: IntRange get() = first..last
    val id: String get() = if (last == first) "$book.$chapter.$first" else "$book.$chapter.$first-$last"

    companion object {
        fun parse(raw: String): VerseSpan? {
            val pieces = raw.trim().split('.')
            if (pieces.size != 3 || pieces[0].length != 3) return null
            val chapter = pieces[1].toIntOrNull()?.takeIf { it > 0 } ?: return null
            val range = pieces[2].split('-')
            val first = range[0].toIntOrNull()?.takeIf { it > 0 } ?: return null
            val last = if (range.size == 2) range[1].toIntOrNull() ?: return null else first
            if (range.size > 2 || last < first || last - first > 2) return null
            return VerseSpan(pieces[0].uppercase(), chapter, first, last)
        }
    }
}

/** `scripture-verses.json` (Editions/, shared by every edition). */
object ScriptureList {
    const val FILE_NAME = "scripture-verses.json"

    fun decode(text: String): List<VerseSpan> =
        Json.parseToJsonElement(text).jsonObject["verses"]?.jsonArray?.mapNotNull { VerseSpan.parse(it.jsonPrimitive.content) } ?: emptyList()
}

/** Which verses: from the curated list, or anywhere in the Bible (iOS's `ScriptureNotice.Source`). */
enum class ScriptureSource { curated, anywhere }

/** How often, as on iOS (`ScriptureNotice.Cadence`). */
enum class ScriptureCadence {
    /** Every day at `minutes`. */
    daily,
    /** On `days` at `minutes`. */
    weekdays,
    /** Every `interval` minutes from `from` to `until`, every day. */
    interval,
}

data class ScriptureSettings(
    val source: ScriptureSource = ScriptureSource.curated,
    val cadence: ScriptureCadence = ScriptureCadence.daily,
    /** Every day and chosen days: minutes after midnight. */
    val minutes: Int = 8 * 60,
    /** Chosen days: the days it comes. Never empty. Kept while another cadence is chosen. */
    val days: Set<DayOfWeek> = DayOfWeek.entries.toSet(),
    /** Through the day: the gap, one of `INTERVALS`. */
    val interval: Int = 3 * 60,
    /** Through the day: the waking window, minutes after midnight; the last verse comes at or before `until`. */
    val from: Int = 8 * 60,
    val until: Int = 21 * 60,
) {
    /** The days a verse comes: the chosen days, or every day. */
    val activeDays: Set<DayOfWeek> get() = if (cadence == ScriptureCadence.weekdays) days else DayOfWeek.entries.toSet()

    companion object {
        /** The gaps offered, in minutes: never shorter than half an hour (iOS's `intervalChoices`). */
        val INTERVALS = listOf(30, 60, 2 * 60, 3 * 60, 4 * 60, 6 * 60, 8 * 60, 12 * 60)
    }
}

object ScriptureSchedule {
    private fun at(date: LocalDate, minutes: Int, zone: ZoneId): ZonedDateTime =
        date.atStartOfDay(zone).withHour(minutes / 60).withMinute(minutes % 60)

    /** The moments of one day a verse comes, in order. */
    fun slots(settings: ScriptureSettings): List<Int> = when (settings.cadence) {
        ScriptureCadence.daily, ScriptureCadence.weekdays -> listOf(settings.minutes)
        ScriptureCadence.interval -> {
            val gap = settings.interval.coerceAtLeast(30)
            val end = if (settings.until > settings.from) settings.until else settings.from
            generateSequence(settings.from) { it + gap }.takeWhile { it <= end }.toList()
        }
    }

    /** The next verse after `now`: the first slot still ahead on a chosen day. null when no day is chosen. */
    fun next(now: Long, settings: ScriptureSettings, zone: ZoneId): Long? {
        if (settings.activeDays.isEmpty()) return null
        val nowAt = Instant.ofEpochMilli(now).atZone(zone)
        val slots = slots(settings)
        for (offset in 0L..7L) {
            val date = nowAt.toLocalDate().plusDays(offset)
            if (date.dayOfWeek !in settings.activeDays) continue
            for (minutes in slots) {
                val time = at(date, minutes, zone)
                if (time.isAfter(nowAt)) return time.toInstant().toEpochMilli()
            }
        }
        return null
    }

    /**
     * Whether an alarm going off at `now` is one of today's verses: a chosen day, at or after a
     * slot and before the next one (or within an hour of the last). A verse held back by the
     * system past its turn, or set before a change of clock or zone, is not shown; the next is set.
     */
    fun due(now: Long, settings: ScriptureSettings, zone: ZoneId): Boolean {
        val nowAt = Instant.ofEpochMilli(now).atZone(zone)
        if (nowAt.dayOfWeek !in settings.activeDays) return false
        val slots = slots(settings).map { at(nowAt.toLocalDate(), it, zone).toInstant().toEpochMilli() }
        for ((i, slot) in slots.withIndex()) {
            val end = slots.getOrNull(i + 1) ?: (slot + LATEST_MS)
            if (now >= slot && now < minOf(end, slot + LATEST_MS)) return true
        }
        return false
    }

    const val LATEST_MS = 60 * 60 * 1000L
}

/**
 * The curated list in a shuffled order, each verse once before any comes again. The state is the
 * shuffle's seed and the position in it; when the list is used up a new order starts, and its first
 * verse is never the one just shown.
 */
data class ScriptureOrder(val seed: Long, val position: Int = 0) {
    /** The index into a list of `size` this turn shows, and the order after it. */
    fun take(size: Int): Pair<Int, ScriptureOrder> {
        require(size > 0)
        if (position >= size) {
            val last = permutation(seed, size).last()
            val fresh = ScriptureOrder(Random(seed).nextLong())
            val first = fresh.permutation(fresh.seed, size).first()
            // A new round never opens with the verse that closed the last.
            return if (first == last && size > 1) ScriptureOrder(fresh.seed + 1).take(size) else fresh.take(size)
        }
        return permutation(seed, size)[position] to copy(position = position + 1)
    }

    private fun permutation(seed: Long, size: Int): List<Int> = (0 until size).shuffled(Random(seed))
}

/**
 * Any verse that reads on its own, for "Any verse": a verse that starts a sentence and ends one,
 * of a readable length, and does not open with a word that leans on the verse before ("And",
 * "But", "For", "Then" and their equivalents in the edition's language). Never verse 1 of a psalm,
 * which in some editions holds the psalm's title.
 */
object ScriptureRandom {
    private val leaning = mapOf(
        "en" to setOf("and", "but", "for", "then", "therefore", "wherefore", "so", "or", "nor", "that", "because", "yet", "also", "now", "neither", "which", "who", "whom", "when", "thus", "to", "moreover", "howbeit", "notwithstanding", "furthermore", "after", "likewise", "saying"),
        "es" to setOf("y", "e", "pero", "mas", "porque", "pues", "entonces", "o", "ni", "que", "también", "asimismo", "por", "cuando", "así", "a", "además", "diciendo", "después"),
        "it" to setOf("e", "ed", "ma", "perché", "perciocché", "imperocché", "poi", "onde", "o", "né", "che", "allora", "anche", "ancora", "quando", "così", "a", "inoltre", "dicendo", "poscia", "dopo"),
        "fr" to setOf("et", "mais", "car", "puis", "or", "donc", "ni", "que", "alors", "aussi", "quand", "ainsi", "c’est", "c'est", "lequel", "laquelle", "à", "pour", "disant", "après", "de"),
    )

    /**
     * A psalm's title or an acrostic's Hebrew letter at the start of a verse ("A Psalme of David.",
     * "BETH.", "He. Vau."), which some editions print inside the verse without numbering it. Read on
     * each edition's own text, so Psalm 23:1 is skipped where the title is inside it (Geneva, Martin)
     * and kept where it is not. The same pattern as iOS's `ScripturePicker.opensWithHeading`.
     */
    fun opensWithHeading(text: String): Boolean = heading.containsMatchIn(text)

    private val heading = Regex(
        "^\\s*(?:(?:Aleph|Beth|Gimel|Daleth|He|Vau|Zain|Cheth|Heth|Teth|Jod|Iod|Caph|Lamed|Mem|Nun|Samech|Ain|" +
            "Pe|Tsade|Koph|Resh|Schin|Shin|Tau|Thau)\\.\\s+|A Psalme\\b|A song\\b|Psaume\\b|Cantique de\\b|Salmo de\\b|" +
            "Salmo di\\b|Cántico\\b|Al Vincitore\\b|Al Músico\\b)",
        RegexOption.IGNORE_CASE,
    )

    fun standsAlone(text: String, language: String): Boolean {
        if (opensWithHeading(text)) return false
        val t = text.trim().trimEnd('»', '”', '"', '’', ' ', ' ')
        if (t.isEmpty()) return false
        val first = t.first()
        if (!first.isUpperCase()) return false
        if (t.last() !in ".!?") return false
        val words = t.split(' ').filter { it.isNotBlank() }
        if (words.size !in 6..45) return false
        val lead = words.first().lowercase().trim(',', ';', ':', '.', '¿', '¡', '«', '“', '"', '(')
        val set = leaning[language] ?: leaning.getValue("en")
        return lead !in set
    }

    /**
     * A random verse that stands alone, not among `recent`: a book drawn with a chance in
     * proportion to its verses, then one of that book's verses that stand alone. One book is read
     * per draw (a book of the Bible is up to about a megabyte of text), so a pick stays quick.
     * null after `draws` books with none (an edition with no text loaded).
     */
    fun pick(
        books: List<BookInfo>, text: (VerseRef) -> String?, language: String, recent: Set<String>, random: Random, draws: Int = 8,
    ): VerseSpan? {
        val total = books.sumOf { it.verseCounts.sum() }
        if (total == 0) return null
        repeat(draws) {
            var n = random.nextInt(total)
            val book = books.first { b -> val inBook = b.verseCounts.sum(); (n < inBook).also { if (!it) n -= inBook } }
            val candidates = ArrayList<VerseSpan>()
            for ((i, count) in book.verseCounts.withIndex()) {
                for (v in 1..count) {
                    val span = VerseSpan(book.id, i + 1, v)
                    if (span.id in recent) continue
                    val verse = text(span.start) ?: continue
                    if (standsAlone(verse, language)) candidates += span
                }
            }
            if (candidates.isNotEmpty()) return candidates[random.nextInt(candidates.size)]
        }
        return null
    }
}
