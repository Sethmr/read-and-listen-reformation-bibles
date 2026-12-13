package com.manugames.geneva

import android.app.Activity
import com.google.android.play.core.review.ReviewManagerFactory

/**
 * Google Play's own rating card (the In-App Review API), the Android side of iOS's
 * `requestReview`. Play decides whether the card shows and does not tell the app; the app sends
 * nothing anywhere. Compiled only with `-Pgeneva.inAppReview=true` (build.gradle.kts), which waits
 * on the legal gate and Seth (docs/ANDROID_PARITY.md).
 */
object StoreReview {
    const val available = true

    fun ask(activity: Activity, done: () -> Unit) {
        val manager = ReviewManagerFactory.create(activity)
        manager.requestReviewFlow().addOnCompleteListener { request ->
            if (!request.isSuccessful) return@addOnCompleteListener done()
            manager.launchReviewFlow(activity, request.result).addOnCompleteListener { done() }
        }
    }
}
