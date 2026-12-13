package com.manugames.geneva.core

/**
 * The rules of the TV read-along (docs/ANDROID_TV.md), kept apart from the screen so they can be
 * tested. The screen (ui/tv/ReadAlongScreen.kt) shows one chapter in large type, plays its
 * narration and marks the word being spoken.
 */
object ReadAlong {
    /** The chapter on the screen: the one being heard while a session is open, else the reader's place. */
    fun shownChapter(currentVerse: VerseRef?, position: VerseRef): ChapterRef = (currentVerse ?: position).chapterRef

    sealed interface PlayAction {
        /** A session is open: play or pause it. */
        data object Toggle : PlayAction

        /** Carry on from where listening stopped, which is in the chapter on the screen. */
        data object Resume : PlayAction

        /** Start the chapter on the screen from its first verse. */
        data class Start(val ref: VerseRef) : PlayAction
    }

    /** What Play does: the open session, else where listening stopped if that is this chapter, else this chapter from the top. */
    fun playAction(isActive: Boolean, resumePoint: VerseRef?, shown: ChapterRef): PlayAction = when {
        isActive -> PlayAction.Toggle
        resumePoint != null && resumePoint.chapterRef == shown -> PlayAction.Resume
        else -> PlayAction.Start(VerseRef(shown.book, shown.chapter, 1))
    }

    /**
     * Start and end (exclusive) in `text` of word `word`, counting words split on single spaces as
     * the word timings do (`ListeningModel.currentWord`). null when there is no such word.
     */
    fun wordRange(text: String, word: Int): IntRange? {
        if (word < 0) return null
        var start = 0
        var index = 0
        for (i in 0..text.length) {
            if (i == text.length || text[i] == ' ') {
                if (index == word) return if (i > start) start until i else null
                index++
                start = i + 1
            }
        }
        return null
    }

    /**
     * Where to scroll so the line being spoken sits a third of the way down the screen, leaving
     * the lines to come in view. Clamped to the text.
     */
    fun scrollTarget(lineTop: Int, viewport: Int, maxScroll: Int): Int =
        (lineTop - viewport / 3).coerceIn(0, maxScroll.coerceAtLeast(0))

    /** The picker's books: the Old Testament's, then the New's, in the edition's order. */
    fun booksByTestament(books: List<BookInfo>): Pair<List<BookInfo>, List<BookInfo>> =
        books.filter { it.isOldTestament } to books.filter { !it.isOldTestament }
}
