package com.manugames.geneva.core

import java.net.URLDecoder
import java.net.URLEncoder

/**
 * A link the widget, an app shortcut (or anything else on the device) opens the app with. The
 * scheme is the application id, so each edition answers only its own links:
 * `com.manugames.geneva://read?ref=PSA.23.1`, `…://listen` (carry on where listening stopped),
 * `…://listen?ref=JHN.3.16`, `…://plan?id=mcheyne`. The same contract as iOS (`AppLink` in
 * GenevaCore's WidgetSnapshot.swift): add to these URLs, never rename them.
 */
sealed interface AppLink {
    /** Open the reader at a verse. */
    data class Read(val ref: VerseRef) : AppLink

    /** Start listening at a verse, or with null carry on where listening stopped. */
    data class Listen(val ref: VerseRef?) : AppLink

    /** Open a reading plan's page. */
    data class Plan(val id: String) : AppLink

    /**
     * Android only, for the "Today's reading" app shortcut (`…://today`): the reader at the next
     * reading of the first plan being read, or with none the list of plans. iOS does this in its
     * App Shortcut, which needs no link.
     */
    data object Today : AppLink

    fun url(scheme: String): String = when (this) {
        is Read -> "$scheme://read?ref=${encode(ref)}"
        is Listen -> if (ref == null) "$scheme://listen" else "$scheme://listen?ref=${encode(ref)}"
        is Plan -> "$scheme://plan?id=${URLEncoder.encode(id, "UTF-8")}"
        Today -> "$scheme://today"
    }

    companion object {
        /** The link a URL names, or null when it is not one of this app's. */
        fun parse(url: String, scheme: String): AppLink? {
            val schemeEnd = url.indexOf("://")
            if (schemeEnd < 0 || !url.substring(0, schemeEnd).equals(scheme, ignoreCase = true)) return null
            val rest = url.substring(schemeEnd + 3)
            val host = rest.substringBefore('?').substringBefore('/').lowercase()
            val query = rest.substringAfter('?', "").split('&').filter { '=' in it }.associate { pair ->
                pair.substringBefore('=') to URLDecoder.decode(pair.substringAfter('='), "UTF-8")
            }
            return when (host) {
                "read" -> query["ref"]?.let(::decode)?.let { Read(it) }
                "listen" -> {
                    val raw = query["ref"] ?: return Listen(null)
                    decode(raw)?.let { Listen(it) }
                }
                "plan" -> query["id"]?.takeIf { it.isNotEmpty() }?.let { Plan(it) }
                "today" -> Today
                else -> null
            }
        }

        /** "PSA.23.1". */
        fun encode(ref: VerseRef): String = "${ref.book}.${ref.chapter}.${ref.verse}"

        fun decode(raw: String): VerseRef? {
            val pieces = raw.split('.')
            if (pieces.size != 3 || pieces[0].length != 3) return null
            val chapter = pieces[1].toIntOrNull()?.takeIf { it > 0 } ?: return null
            val verse = pieces[2].toIntOrNull()?.takeIf { it > 0 } ?: return null
            return VerseRef(pieces[0].uppercase(), chapter, verse)
        }
    }
}
