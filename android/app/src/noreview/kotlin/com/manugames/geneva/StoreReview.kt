package com.manugames.geneva

import android.app.Activity

/**
 * The build without Google Play's rating card (the default until Seth approves it; see
 * src/review/ and docs/ANDROID_PARITY.md). The rule and the calm moments still run, so turning it
 * on changes only this file's twin.
 */
object StoreReview {
    const val available = false

    @Suppress("UNUSED_PARAMETER")
    fun ask(activity: Activity, done: () -> Unit) = done()
}
