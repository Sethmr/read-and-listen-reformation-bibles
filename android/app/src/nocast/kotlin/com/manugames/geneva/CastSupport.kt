package com.manugames.geneva

import android.content.Context
import androidx.compose.runtime.Composable
import com.manugames.geneva.core.AppModel

/**
 * The build without Google Cast (the default: the published policy says the apps contain no
 * third-party SDKs; docs/CASTING.md). The TV page still offers a cable, the system's screen cast
 * and the output switcher. `-Pgeneva.cast=true` compiles src/cast/ instead: never in a release
 * until the policy says so and Seth approves.
 */
object CastSupport {
    const val available = false

    @Suppress("UNUSED_PARAMETER")
    fun start(context: Context) = Unit

    @Suppress("UNUSED_PARAMETER")
    @Composable
    fun Button(model: AppModel) = Unit
}
