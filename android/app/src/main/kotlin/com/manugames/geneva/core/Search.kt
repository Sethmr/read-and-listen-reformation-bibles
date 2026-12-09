package com.manugames.geneva.core

import kotlin.coroutines.coroutineContext
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/** One verse that matches, with where the words are in `text` (start, end exclusive). */
data class SearchHit(val ref: VerseRef, val text: String, val ranges: List<IntRange>)

data class SearchResults(val query: String, val hits: List<SearchHit>, val totalCount: Int) {
    val isTruncated: Boolean get() = totalCount > hits.size
}

/**
 * Word search over the whole Bible. Case-insensitive, with u/v and i/j folded ("love" finds
 * "loue"), whole-phrase and whole-word; a trailing `*` matches word endings ("lov*"). Runs off
 * the main thread and stops when its coroutine is cancelled. A port of
 * GenevaCore/Sources/GenevaCore/Search.swift.
 *
 * An edition whose index says `"searchFold": "accents"` is folded the other way: accents are
 * ignored and u/v, i/j are left alone, so "jehova" finds "Jehová".
 */
class BibleSearch(private val store: BibleStore) {
    private class Entry(val ref: VerseRef, val verse: Verse, val folded: String)

    private var corpus: List<Entry>? = null
    private val loading = Mutex()

    /** Warms the index (the first search loads all books). */
    suspend fun prepare() {
        loadCorpus()
    }

    suspend fun search(query: String, modernLetters: Boolean = true, limit: Int = 500): SearchResults =
        withContext(Dispatchers.Default) {
            val trimmed = query.trim()
            var q = trimmed.lowercase().replace(Regex("""\s+"""), " ").trim { it != '*' && !it.isLetterOrDigit() && it != ' ' }
            val prefixMatch = q.endsWith("*")
            if (prefixMatch) q = q.dropLast(1)
            val accents = store.foldsAccents
            val needle = if (accents) foldAccents(q).first.trim() else fold(q.trim())
            if (needle.isEmpty()) return@withContext SearchResults(trimmed, emptyList(), 0)
            val entries = loadCorpus()
            val hits = ArrayList<SearchHit>()
            var total = 0
            entries.forEachIndexed { i, entry ->
                if (i % 2048 == 0) coroutineContext.ensureActive()
                val offsets = matches(needle, entry.folded, wholeWordEnd = !prefixMatch)
                if (offsets.isEmpty()) return@forEachIndexed
                total += 1
                if (hits.size >= limit) return@forEachIndexed
                // The modern-letters text swaps single letters only, so the offsets found in
                // the folded 1599 text are the same offsets in either spelling.
                val text = entry.verse.text(modernLetters)
                hits += SearchHit(
                    entry.ref, text,
                    if (accents) accentRanges(needle, text, wholeWordEnd = !prefixMatch)
                    else offsets.map { it until (it + needle.length).coerceAtMost(text.length) },
                )
            }
            SearchResults(trimmed, hits, total)
        }

    private suspend fun loadCorpus(): List<Entry> = loading.withLock {
        corpus?.let { return it }
        val entries = ArrayList<Entry>(31_200)
        for (book in store.books) {
            coroutineContext.ensureActive()
            val text = store.text(book.id) ?: continue
            for (chapter in text.chapters) {
                for (verse in chapter.verses) {
                    val folded = if (store.foldsAccents) foldAccents(verse.original).first else fold(verse.original)
                    entries += Entry(VerseRef(book.id, chapter.n, verse.n), verse, folded)
                }
            }
        }
        corpus = entries
        entries
    }

    companion object {
        /** Lower case, with v read as u and j as i. One character in, one out. */
        fun fold(s: String): String {
            val out = CharArray(s.length)
            for (i in s.indices) {
                var c = s[i]
                if (c in 'A'..'Z') c += 32
                if (c == 'v') c = 'u'
                if (c == 'j') c = 'i'
                out[i] = c
            }
            return String(out)
        }

        /**
         * Folding for an edition that ignores accents: lower case, accents and other marks
         * dropped, and everything that is not a letter or digit turned into one space (so
         * "¿Con" starts a word and a phrase matches across a comma). The second value gives,
         * for each folded character, the index in `s` of the character it came from; the
         * length is not kept, which is why matches are mapped back through it.
         */
        fun foldAccents(s: String): Pair<String, IntArray> {
            val out = StringBuilder(s.length)
            var origin = IntArray(s.length + 8)
            fun put(c: Char, at: Int) {
                if (out.length == origin.size) origin = origin.copyOf(origin.size * 2)
                origin[out.length] = at
                out.append(c)
            }
            for (i in s.indices) {
                val c = s[i]
                when {
                    c in 'A'..'Z' -> put(c + 32, i)
                    c in 'a'..'z' || c in '0'..'9' -> put(c, i)
                    c.code < 128 -> if (out.isEmpty() || out[out.length - 1] != ' ') put(' ', i)
                    Character.getType(c) == Character.NON_SPACING_MARK.toInt() -> {}
                    !c.isLetterOrDigit() -> if (out.isEmpty() || out[out.length - 1] != ' ') put(' ', i)
                    else -> for (d in java.text.Normalizer.normalize(c.lowercase(), java.text.Normalizer.Form.NFD)) {
                        if (Character.getType(d) != Character.NON_SPACING_MARK.toInt()) put(d, i)
                    }
                }
            }
            return out.toString() to origin.copyOf(out.length)
        }

        /** Where the needle sits in the text as shown, for an edition that ignores accents. */
        fun accentRanges(needle: String, text: String, wholeWordEnd: Boolean): List<IntRange> {
            val (folded, origin) = foldAccents(text)
            return matches(needle, folded, wholeWordEnd).map { off ->
                var end = origin[off + needle.length - 1] + 1
                // Take in any marks that follow the last letter (text in decomposed form).
                while (end < text.length && Character.getType(text[end]) == Character.NON_SPACING_MARK.toInt()) end += 1
                origin[off] until end
            }
        }

        private fun isWordChar(c: Char): Boolean = c.isLetterOrDigit()

        /** Where `needle` starts in `hay` as whole words (or word starts, for a prefix search). */
        fun matches(needle: String, hay: String, wholeWordEnd: Boolean): List<Int> {
            val n = needle.length
            val h = hay.length
            if (n == 0 || n > h) return emptyList()
            val result = ArrayList<Int>()
            var i = 0
            while (i <= h - n) {
                if (hay[i] == needle[0] && (i == 0 || !isWordChar(hay[i - 1])) && hay.startsWith(needle, i) &&
                    (!wholeWordEnd || i + n == h || !isWordChar(hay[i + n]))
                ) {
                    result += i
                    i += n
                } else {
                    i += 1
                }
            }
            return result
        }
    }
}
