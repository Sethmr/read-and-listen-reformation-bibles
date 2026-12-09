package com.manugames.geneva.core

import java.time.LocalDate
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonPrimitive

// Reading plans: the plans themselves (bundled `reading-plans.json`, written for each edition by
// tools/build_plans.py) and how a day's reading is written out. A port of
// GenevaCore/Sources/GenevaCore/ReadingPlans.swift; the format is docs/READING_PLANS.md.

/** One piece of a day's reading: a whole chapter ("GEN 1") or verses of one ("PSA 119:1-24"). */
data class PlanPart(val book: String, val chapter: Int, val verses: IntRange? = null) : Comparable<PlanPart> {
    val key: String get() = if (verses == null) "$book $chapter" else "$book $chapter:${verses.first}-${verses.last}"
    val chapterRef: ChapterRef get() = ChapterRef(book, chapter)

    /** Whether reading `chapter` to its end (`throughVerse` null), or up to `throughVerse`, finishes this part. */
    fun isFinishedBy(chapter: ChapterRef, throughVerse: Int?): Boolean {
        if (chapter != chapterRef) return false
        if (throughVerse == null) return true
        return verses != null && throughVerse >= verses.last
    }

    override fun compareTo(other: PlanPart): Int {
        val c = chapterRef.compareTo(other.chapterRef)
        return if (c != 0) c else (verses?.first ?: 0).compareTo(other.verses?.first ?: 0)
    }

    override fun toString(): String = key

    companion object {
        private val pattern = Regex("""([^\s]+) ([1-9]\d*)(?::([1-9]\d*)-([1-9]\d*))?""")

        /** Reads "GEN 1" or "PSA 119:1-24"; null for anything else. */
        fun parse(key: String): PlanPart? {
            val m = pattern.matchEntire(key) ?: return null
            val (book, chapter, first, last) = m.destructured
            if (first.isEmpty()) return PlanPart(book, chapter.toInt())
            val a = first.toInt()
            val b = last.toInt()
            return if (a <= b) PlanPart(book, chapter.toInt(), a..b) else null
        }
    }
}

/** One reading of a day: the parts of one book read together. */
data class PlanReading(val parts: List<PlanPart>) {
    val book: String get() = parts.firstOrNull()?.book ?: ""

    /** Where to open the reader for this reading. */
    val start: VerseRef
        get() = parts.firstOrNull()?.let { VerseRef(it.book, it.chapter, it.verses?.first ?: 1) } ?: VerseRef("GEN", 1, 1)

    /** "Genesis 1–3", "Psalm 119:1–24", "Exodus 11:1–12:21", "Jeremiah 36, 45". */
    fun format(books: (String) -> BookInfo?): String {
        val first = parts.firstOrNull() ?: return ""
        val info = books(first.book)
        fun last(chapter: Int): Int? = info?.verseCounts?.getOrNull(chapter - 1)

        class Run(var c1: Int, val v1: Int?, var c2: Int, var v2: Int?)
        val runs = mutableListOf<Run>()
        for (part in parts) {
            val v1 = part.verses?.first?.takeIf { it != 1 }
            val v2 = part.verses?.last?.takeIf { it != last(part.chapter) }
            val run = runs.lastOrNull()
            if (run != null && run.v2 == null && part.chapter == run.c2 + 1 && v1 == null) {
                run.c2 = part.chapter
                run.v2 = v2
            } else {
                runs.add(Run(part.chapter, v1, part.chapter, v2))
            }
        }
        val pieces = runs.map { run ->
            if (run.v1 == null && run.v2 == null) {
                if (run.c1 == run.c2) "${run.c1}" else "${run.c1}–${run.c2}"
            } else {
                val v1 = run.v1 ?: 1
                val v2 = run.v2 ?: last(run.c2) ?: 0
                if (run.c1 == run.c2) "${run.c1}:$v1–$v2" else "${run.c1}:$v1–${run.c2}:$v2"
            }
        }
        val oneChapter = runs.size == 1 && runs[0].c1 == runs[0].c2
        // A book of one chapter is named alone: "Jude", not "Jude 1".
        if (oneChapter && info?.chapterCount == 1 && runs[0].v1 == null && runs[0].v2 == null) return info.name
        val name = if (oneChapter) info?.chapterTitleName ?: first.book else info?.name ?: first.book
        return "$name ${pieces.joinToString(", ")}"
    }
}

data class PlanDay(val readings: List<PlanReading>) {
    val parts: List<PlanPart> get() = readings.flatMap { it.parts }

    /** The day's readings, each written out, joined with "; ". */
    fun format(books: (String) -> BookInfo?): String = readings.joinToString("; ") { it.format(books) }
}

/** One reading plan: a fixed list of days. Day 1 is `days[0]`. */
data class ReadingPlan(val id: String, val revision: String, val days: List<PlanDay>) {
    val dayCount: Int get() = days.size

    fun day(number: Int): PlanDay? = days.getOrNull(number - 1)

    /**
     * The plan's name in English. The wiring phase moves these into strings.xml so a sibling
     * shows its own language; an id this version does not know reads as itself.
     */
    val displayName: String
        get() = when (id) {
            "year" -> "The whole Bible in a year"
            "nt90" -> "The New Testament in 90 days"
            "psalms-proverbs" -> "Psalms and Proverbs in a month"
            "gospels30" -> "The four Gospels in 30 days"
            "mcheyne" -> "M'Cheyne's calendar"
            else -> id
        }

    /** One line under the name (English until the wiring phase). */
    val summary: String
        get() = when (id) {
            "year" -> "From Genesis to Revelation, a few chapters a day."
            "nt90" -> "Matthew to Revelation in three months."
            "psalms-proverbs" -> "A few psalms and a chapter of Proverbs each day."
            "gospels30" -> "Matthew, Mark, Luke and John in a month."
            "mcheyne" -> "Robert Murray M'Cheyne's plan of 1842: four readings a day, the Old Testament once and the New Testament and Psalms twice in a year."
            else -> ""
        }

    /**
     * M'Cheyne's calendar is laid out on the months (day 1 is January 1, day 365 December 31).
     * The plan day for a date; February 29 gives February 28's. Null for the other plans.
     */
    fun calendarDay(date: LocalDate): Int? {
        if (id != "mcheyne" || dayCount != 365) return null
        val before = intArrayOf(0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334)
        return before[date.monthValue - 1] + minOf(date.dayOfMonth, if (date.monthValue == 2) 28 else 31)
    }

    companion object {
        /** The plans this version knows how to name, in the order to offer them. */
        val known = listOf("year", "nt90", "psalms-proverbs", "gospels30", "mcheyne")
    }
}

/** Every plan of the edition, as bundled. */
data class ReadingPlanCatalog(val edition: String, val plans: List<ReadingPlan>) {
    fun plan(id: String): ReadingPlan? = plans.firstOrNull { it.id == id }

    companion object {
        const val FILE_NAME = "reading-plans.json"
        const val CURRENT_SCHEMA_VERSION = 1

        /** Null when the text does not read or is of a newer schema: the app then offers no plans. */
        fun decode(text: String): ReadingPlanCatalog? = try {
            val root = Json.parseToJsonElement(text) as JsonObject
            val schema = root["schemaVersion"]?.jsonPrimitive?.intOrNull ?: return null
            if (schema > CURRENT_SCHEMA_VERSION) return null
            val edition = root["edition"]?.jsonPrimitive?.content ?: return null
            val plans = (root["plans"] as? JsonArray ?: return null).mapNotNull { element ->
                val plan = element as? JsonObject ?: return@mapNotNull null
                val id = plan["id"]?.jsonPrimitive?.content ?: return@mapNotNull null
                val revision = plan["revision"]?.jsonPrimitive?.content ?: ""
                // A part this version cannot read makes the plan unusable, not the app.
                val days = plan["days"]?.jsonArray?.map { day ->
                    PlanDay(day.jsonArray.map { reading ->
                        PlanReading(reading.jsonArray.map { PlanPart.parse(it.jsonPrimitive.content) ?: return@mapNotNull null })
                    })
                } ?: return@mapNotNull null
                if (days.isEmpty() || days.any { d -> d.readings.any { it.parts.isEmpty() } }) null
                else ReadingPlan(id, revision, days)
            }
            ReadingPlanCatalog(edition, plans)
        } catch (_: Exception) {
            null
        }
    }
}
