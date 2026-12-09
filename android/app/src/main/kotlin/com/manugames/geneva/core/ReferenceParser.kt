package com.manugames.geneva.core

/** A typed reference: the chapter, the verse if one was given, and where to go. */
data class ParsedReference(val chapter: ChapterRef, val verse: Int?, val target: VerseRef)

/**
 * Reads "jn 3:16", "1 cor 13", "ps 23", "rev 22 21", "1jn 4.8", "gen", "jude 5" and
 * "john 3:16-18" (the range end is ignored). Rejects plain words ("love"), ambiguous
 * prefixes ("jo 3") and chapters or verses that do not exist. A port of
 * GenevaCore/Sources/GenevaCore/ReferenceParser.swift.
 */
class ReferenceParser(private val store: BibleStore) {
    private val exact = HashMap<String, String>()
    private val names = ArrayList<Pair<String, String>>()

    init {
        for (book in store.books) {
            // An edition that lists its own abbreviations uses only those; the English index lists none
            // and takes the built-in English ones and the book ids ("rev", "ezr"), English abbreviations too.
            val own = book.aliases?.map { key(it) }
            val aliases = (own ?: ((commonAliases[book.id] ?: emptyList()) + book.id.lowercase())) + key(book.name) + key(book.abbrev)
            for (alias in aliases) {
                if (alias.isEmpty()) continue
                exact.putIfAbsent(alias, book.id)
                names += alias to book.id
            }
        }
    }

    fun parse(input: String): ParsedReference? {
        var s = plain(input.lowercase()).trim()
        if (s.isEmpty() || s.length > 40) return null
        s = digitSeparator.replace(s) { "${it.groupValues[1]}:${it.groupValues[2]}" }
        s = s.replace(".", " ")
        s = spaces.replace(s, " ").trim()
        s = colon.replace(s, ":")
        val m = pattern.matchEntire(s) ?: return null
        val namePart = m.groupValues[1]
        val first = m.groupValues[2].toIntOrNull()
        val second = m.groupValues[3].toIntOrNull()
        val bookID = resolveBook(namePart, hasNumber = first != null) ?: return null
        val book = store.book(bookID) ?: return null
        var chapterNumber = first ?: 1
        var verseNumber = second
        // "Jude 5" means verse 5 of a one-chapter book.
        if (book.chapterCount == 1 && first != null && second == null && first > 1 && ':' !in s) {
            chapterNumber = 1
            verseNumber = first
        }
        if (chapterNumber < 1 || chapterNumber > book.chapterCount) return null
        val chapterRef = ChapterRef(bookID, chapterNumber)
        if (verseNumber != null) {
            val chapter = store.chapter(chapterRef)
            if (chapter != null) {
                if (chapter.verse(verseNumber) == null) return null
            } else if (verseNumber < 1 || verseNumber > book.verseCounts[chapterNumber - 1]) {
                return null
            }
            return ParsedReference(chapterRef, verseNumber, VerseRef(bookID, chapterNumber, verseNumber))
        }
        return ParsedReference(chapterRef, null, store.firstVerse(chapterRef))
    }

    private fun resolveBook(raw: String, hasNumber: Boolean): String? {
        val tokens = raw.split(' ').filter { it.isNotEmpty() }.toMutableList()
        if (tokens.isEmpty()) return null
        if (tokens.size > 1) (store.ordinals ?: ordinalWords)[tokens[0]]?.let { tokens[0] = it }
        val key = key(tokens.joinToString(""))
        val letters = key.count { it.isLetter() }
        // Without a chapter number, short words like "is" or "am" must stay word searches.
        if (letters < (if (hasNumber) 1 else 3)) return null
        exact[key]?.let { return it }
        if (letters < 2) return null
        val candidates = names.filter { it.first.startsWith(key) }.map { it.second }.toSet()
        return candidates.singleOrNull()
    }

    companion object {
        private val digitSeparator = Regex("""(\d)\s*[.,]\s*(\d)""")
        private val spaces = Regex("""\s+""")
        private val colon = Regex("""\s*:\s*""")
        private val pattern = Regex("""(.*?[a-z])\s*(\d+)?(?:\s*[:\s]\s*(\d+))?(?:\s*[-–]\s*\d+)?""")

        fun key(s: String): String = plain(s.lowercase()).filter { it.isLetterOrDigit() }

        private val marks = Regex("\\p{Mn}+")

        /** Accents off ("génesis" and "genesis" are one name), so a book can be typed either way. */
        fun plain(s: String): String =
            if (s.all { it.code < 128 }) s else marks.replace(java.text.Normalizer.normalize(s, java.text.Normalizer.Form.NFD), "")

        private val ordinalWords = mapOf(
            "1" to "1", "2" to "2", "3" to "3", "i" to "1", "ii" to "2", "iii" to "3",
            "first" to "1", "second" to "2", "third" to "3", "1st" to "1", "2nd" to "2", "3rd" to "3",
        )

        private val commonAliases: Map<String, List<String>> = mapOf(
            "GEN" to listOf("gen", "ge", "gn", "genesis"),
            "EXO" to listOf("exo", "ex", "exod", "exodus"),
            "LEV" to listOf("lev", "le", "lv", "leviticus"),
            "NUM" to listOf("num", "nu", "nm", "nb", "numbers"),
            "DEU" to listOf("deu", "deut", "de", "dt", "deuteronomy"),
            "JOS" to listOf("jos", "josh", "jsh", "joshua"),
            "JDG" to listOf("jdg", "judg", "jg", "jdgs", "judges"),
            "RUT" to listOf("rut", "ru", "rth", "ruth"),
            "1SA" to listOf("1sa", "1sam", "1sm", "1samuel"),
            "2SA" to listOf("2sa", "2sam", "2sm", "2samuel"),
            "1KI" to listOf("1ki", "1kgs", "1kg", "1kin", "1kings"),
            "2KI" to listOf("2ki", "2kgs", "2kg", "2kin", "2kings"),
            "1CH" to listOf("1ch", "1chr", "1chron", "1chronicles"),
            "2CH" to listOf("2ch", "2chr", "2chron", "2chronicles"),
            "EZR" to listOf("ezr", "ezra"),
            "NEH" to listOf("neh", "ne", "nehemiah"),
            "EST" to listOf("est", "esth", "es", "esther"),
            "JOB" to listOf("job", "jb"),
            "PSA" to listOf("psa", "ps", "psalm", "psalms", "pss", "psm", "pslm"),
            "PRO" to listOf("pro", "prov", "pr", "prv", "proverbs"),
            "ECC" to listOf("ecc", "eccl", "eccles", "ec", "qoh", "ecclesiastes"),
            "SNG" to listOf("sng", "song", "sos", "canticles", "cant", "songofsolomon", "songofsongs"),
            "ISA" to listOf("isa", "is", "isaiah"),
            "JER" to listOf("jer", "je", "jr", "jeremiah"),
            "LAM" to listOf("lam", "la", "lamentations"),
            "EZK" to listOf("ezk", "ezek", "eze", "ezekiel"),
            "DAN" to listOf("dan", "da", "dn", "daniel"),
            "HOS" to listOf("hos", "ho", "hosea"),
            "JOL" to listOf("jol", "joel", "jl"),
            "AMO" to listOf("amo", "amos", "am"),
            "OBA" to listOf("oba", "obad", "ob", "obadiah"),
            "JON" to listOf("jon", "jnh", "jonah"),
            "MIC" to listOf("mic", "mi", "micah"),
            "NAM" to listOf("nam", "nah", "na", "nahum"),
            "HAB" to listOf("hab", "hb", "habakkuk"),
            "ZEP" to listOf("zep", "zeph", "zp", "zephaniah"),
            "HAG" to listOf("hag", "hg", "haggai"),
            "ZEC" to listOf("zec", "zech", "zc", "zechariah"),
            "MAL" to listOf("mal", "ml", "malachi"),
            "MAT" to listOf("mat", "matt", "mt", "matthew"),
            "MRK" to listOf("mrk", "mark", "mk", "mr"),
            "LUK" to listOf("luk", "luke", "lk"),
            "JHN" to listOf("jhn", "john", "jn"),
            "ACT" to listOf("act", "acts", "ac"),
            "ROM" to listOf("rom", "ro", "rm", "romans"),
            "1CO" to listOf("1co", "1cor", "1corinthians"),
            "2CO" to listOf("2co", "2cor", "2corinthians"),
            "GAL" to listOf("gal", "ga", "galatians"),
            "EPH" to listOf("eph", "ephes", "ephesians"),
            "PHP" to listOf("php", "phil", "philippians"),
            "COL" to listOf("col", "colossians"),
            "1TH" to listOf("1th", "1thess", "1thes", "1thessalonians"),
            "2TH" to listOf("2th", "2thess", "2thes", "2thessalonians"),
            "1TI" to listOf("1ti", "1tim", "1timothy"),
            "2TI" to listOf("2ti", "2tim", "2timothy"),
            "TIT" to listOf("tit", "titus"),
            "PHM" to listOf("phm", "philem", "phlm", "philemon"),
            "HEB" to listOf("heb", "hebrews"),
            "JAS" to listOf("jas", "jam", "jm", "james"),
            "1PE" to listOf("1pe", "1pet", "1pt", "1peter"),
            "2PE" to listOf("2pe", "2pet", "2pt", "2peter"),
            "1JN" to listOf("1jn", "1jo", "1joh", "1jhn", "1john"),
            "2JN" to listOf("2jn", "2jo", "2joh", "2jhn", "2john"),
            "3JN" to listOf("3jn", "3jo", "3joh", "3jhn", "3john"),
            "JUD" to listOf("jud", "jude", "jd"),
            "REV" to listOf("rev", "re", "rv", "revelation", "revelations"),
        )
    }
}
