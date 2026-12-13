package com.manugames.geneva.audio

import android.content.ComponentName
import android.content.Context
import android.util.Log
import androidx.media3.session.MediaBrowser
import androidx.media3.session.SessionToken
import com.google.common.util.concurrent.ListenableFuture
import java.util.concurrent.Executor

/**
 * Debug builds only (`--ez autocheck true`): browses the lists Android Auto sees through a real
 * Media3 `MediaBrowser` bound to `PlaybackService`, then plays a chapter from them, and writes
 * what it found to the log under the tag `GenevaAutoCheck`. The Android side of iOS's
 * CarPlayDebugCheck, for a Mac without the Desktop Head Unit.
 */
object AutoCheck {
    private const val TAG = "GenevaAutoCheck"

    fun run(context: Context, chapterToPlay: String = "chapter/PSA/23") {
        val main = Executor { context.mainExecutor.execute(it) }
        val token = SessionToken(context, ComponentName(context, PlaybackService::class.java))
        val future = MediaBrowser.Builder(context, token).buildAsync()
        future.then(main) { browser ->
            browser.getLibraryRoot(null).then(main) { root ->
                Log.i(TAG, "root: ${root.value?.mediaId} \"${root.value?.mediaMetadata?.title}\"")
                browser.getChildren(CarLibrary.ROOT, 0, 100, null).then(main) { tabs ->
                    Log.i(TAG, "tabs: " + tabs.value.orEmpty().joinToString { "${it.mediaId}=\"${it.mediaMetadata.title}\"" })
                    browser.getChildren(CarLibrary.OLD, 0, 100, null).then(main) { old ->
                        val rows = old.value.orEmpty()
                        Log.i(TAG, "old testament: ${rows.size} rows, first: " +
                            rows.take(3).joinToString { "\"${it.mediaMetadata.title}\" (${it.mediaMetadata.subtitle ?: ""})" })
                        browser.getChildren("${CarLibrary.BOOK}PSA", 0, 100, null).then(main) { psalms ->
                            Log.i(TAG, "psalms: " + psalms.value.orEmpty().joinToString { "\"${it.mediaMetadata.title}\"" })
                            browser.getItem(chapterToPlay).then(main) { item ->
                                val chosen = item.value ?: run {
                                    Log.w(TAG, "no item $chapterToPlay")
                                    return@then
                                }
                                browser.setMediaItem(chosen)
                                browser.prepare()
                                browser.play()
                                context.mainExecutor.execute {
                                    android.os.Handler(context.mainLooper).postDelayed({
                                        Log.i(TAG, "playing ${browser.isPlaying}: \"${browser.mediaMetadata.title}\" / \"${browser.mediaMetadata.albumTitle}\"")
                                        browser.getChildren(CarLibrary.OLD, 0, 2, null).then(main) { again ->
                                            Log.i(TAG, "resume row: " + again.value.orEmpty().firstOrNull()?.let {
                                                "\"${it.mediaMetadata.title}\" (${it.mediaMetadata.subtitle})"
                                            })
                                            browser.release()
                                        }
                                    }, 2_000)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private fun <T> ListenableFuture<T>.then(executor: Executor, action: (T) -> Unit) {
        addListener({
            try {
                action(get())
            } catch (e: Exception) {
                Log.e(TAG, "failed", e)
            }
        }, executor)
    }
}
