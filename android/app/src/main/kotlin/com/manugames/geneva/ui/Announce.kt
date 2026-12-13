package com.manugames.geneva.ui

import android.view.View

/**
 * Says something through TalkBack after what it is already saying ("Copied", "Psalm 24"). Used
 * only for the result of an action the reader took and for a new chapter reached by the voice,
 * never for each word, verse or page the voice moves through (docs/ACCESSIBILITY-ANDROID.md).
 */
@Suppress("DEPRECATION")
fun announce(view: View, text: String) = view.announceForAccessibility(text)
