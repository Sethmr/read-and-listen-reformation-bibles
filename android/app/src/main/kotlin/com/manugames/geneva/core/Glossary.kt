package com.manugames.geneva.core

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.intOrNull

// The glossary of 1599 words, English edition only (no file, no glossary). A port of
// GenevaCore/Sources/GenevaCore/Glossary.swift; the format is docs/GLOSSARY.md.

data class GlossaryEntry(
    val word: String,
    /** The plain meaning, in the sense the Bible text uses. */
    val meaning: String,
    /** Every spelling in the text, modern letters and 1599 alike, lower case. */
    val forms: List<String>,
    val count: Int = 0,
    /** When set, the entry applies only in these verses. */
    val verses: Set<VerseRef>? = null,
    /** A verb whose other old endings may be found by taking one off ("wotteth" finds "wot"). */
    val inflects: Boolean = false,
    /** Whether Webster's 1913 dictionary gives this sense. */
    val isConfirmed: Boolean = true,
    val dictionaryHeadword: String = "",
) {
    internal fun appliesIn(verse: VerseRef?): Boolean = verses == null || (verse != null && verse in verses)
}

class Glossary(val entries: List<GlossaryEntry>) {
    private val index: Map<String, List<Int>> = HashMap<String, MutableList<Int>>().also { map ->
        entries.forEachIndexed { i, e -> e.forms.forEach { map.getOrPut(normalize(it)) { mutableListOf() }.add(i) } }
    }

    /**
     * The meaning of a word as it stands in `verse`. Its own forms first; then, for a form the
     * list does not hold, the word with an old ending taken off ("wotteth" -> "wot"). Null when
     * the word is not in the glossary. The ending is taken off only for verbs marked `inflects`.
     */
    fun entry(word: String, verse: VerseRef? = null): GlossaryEntry? {
        val key = normalize(word)
        if (key.isEmpty()) return null
        pick(index[key], verse)?.let { return it }
        for (stem in stems(key)) {
            pick(index[stem]?.filter { entries[it].inflects && entries[it].verses == null }, verse)?.let { return it }
        }
        return null
    }

    private fun pick(candidates: List<Int>?, verse: VerseRef?): GlossaryEntry? {
        if (candidates.isNullOrEmpty()) return null
        candidates.firstOrNull { entries[it].verses != null && entries[it].appliesIn(verse) }?.let { return entries[it] }
        return candidates.firstOrNull { entries[it].verses == null }?.let { entries[it] }
    }

    companion object {
        const val FILE_NAME = "glossary.json"
        const val CURRENT_SCHEMA_VERSION = 1

        /** Lower case, curly apostrophes straight, anything but letters taken off both ends. */
        fun normalize(word: String): String {
            val w = word.lowercase().replace('’', '\'').replace('‘', '\'')
            val first = w.indexOfFirst { it in 'a'..'z' }
            if (first < 0) return ""
            val last = w.indexOfLast { it in 'a'..'z' }
            return w.substring(first, last + 1)
        }

        /** Possible bases of an inflected form: "wotteth" -> "wott", "wot", "wotte". */
        internal fun stems(word: String): List<String> {
            val out = mutableListOf<String>()
            for (ending in listOf("edst", "eth", "est", "ed", "en", "ing", "es")) {
                if (!word.endsWith(ending)) continue
                val base = word.dropLast(ending.length)
                if (base.length < 3) continue
                out += base
                if (base.length >= 4 && base[base.length - 1] == base[base.length - 2]) out += base.dropLast(1)
                out += base + "e"
            }
            return out.distinct()
        }

        /** "GEN 45:6" -> GEN 45:6. */
        internal fun verseRef(text: String): VerseRef? {
            val parts = text.split(" ")
            if (parts.size != 2) return null
            val place = parts[1].split(":")
            if (place.size != 2) return null
            val c = place[0].toIntOrNull() ?: return null
            val v = place[1].toIntOrNull() ?: return null
            return VerseRef(parts[0], c, v)
        }

        /** Null when the text does not read or is of a newer schema: then there is no glossary. */
        fun decode(text: String): Glossary? = try {
            val root = Json.parseToJsonElement(text) as JsonObject
            val schema = (root["schemaVersion"] as? JsonPrimitive)?.intOrNull ?: return null
            if (schema > CURRENT_SCHEMA_VERSION) return null
            val entries = (root["entries"] as? JsonArray ?: return null).mapNotNull { element ->
                val e = element as? JsonObject ?: return@mapNotNull null
                val word = (e["word"] as? JsonPrimitive)?.content ?: return@mapNotNull null
                val meaning = (e["meaning"] as? JsonPrimitive)?.content ?: return@mapNotNull null
                val forms = (e["forms"] as? JsonArray)?.map { (it as JsonPrimitive).content } ?: return@mapNotNull null
                val verses = (e["verses"] as? JsonArray)?.let { refs ->
                    val parsed = refs.mapNotNull { verseRef((it as JsonPrimitive).content) }
                    // A limit this version cannot read would make the entry show everywhere.
                    if (parsed.size != refs.size || parsed.isEmpty()) return@mapNotNull null
                    parsed.toSet()
                }
                val source = e["source"] as? JsonObject
                GlossaryEntry(
                    word, meaning, forms,
                    count = (e["count"] as? JsonPrimitive)?.intOrNull ?: 0,
                    verses = verses,
                    inflects = (e["inflects"] as? JsonPrimitive)?.booleanOrNull ?: false,
                    isConfirmed = (source?.get("confirmed") as? JsonPrimitive)?.booleanOrNull ?: false,
                    dictionaryHeadword = (source?.get("headword") as? JsonPrimitive)?.content ?: "",
                )
            }
            Glossary(entries)
        } catch (_: Exception) {
            null
        }
    }
}
