package com.manugames.geneva.ui

import android.text.format.Formatter
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.manugames.geneva.GenevaApp
import com.manugames.geneva.R
import com.manugames.geneva.core.AppModel
import com.manugames.geneva.core.Narration
import com.manugames.geneva.core.NarrationChoice
import com.manugames.geneva.core.NarrationFailure
import com.manugames.geneva.core.NarrationPhase
import com.manugames.geneva.core.NarrationSource
import kotlin.math.roundToInt
import kotlinx.coroutines.launch

// The narration as a download (docs/NARRATION_DOWNLOAD.md): the card that asks, and the Narration
// section of Reading settings. A port of Geneva/Chrome/NarrationViews.swift, with the same English.
// Shown only when the build's narration is a download; a build with the audio inside the app (a
// debug APK) never shows either.

/** "1.21 GB", "350 MB": a size as the interface states it (decimal units, as on iOS). */
@Composable
private fun sizeText(bytes: Long): String = Formatter.formatFileSize(LocalContext.current, bytes)

/**
 * Asks whether to download the narration and states its size, before anything is downloaded.
 * Shown at the first launch, and whenever a listen button finds the book missing. While the
 * download runs it shows how far it has got instead. Done (or Back) is "ask me later": the
 * answer stays undecided and the card comes again at the next launch, as a swipe down does on iOS.
 */
@Composable
fun NarrationSheet(model: AppModel, dismiss: () -> Unit) {
    val narration = model.narration
    val palette = LocalPalette.current
    Panel(str(R.string.narration), dismiss, tall = false) {
        Column(
            Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 24.dp, vertical = 20.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            Icon(Icons.Headphones, contentDescription = null, tint = palette.accent, modifier = Modifier.size(36.dp))
            Text(
                str(R.string.narration_card_title), style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.SemiBold,
                modifier = Modifier.semantics { heading() },
            )
            when (val phase = narration.phase) {
                NarrationPhase.Downloading -> {
                    Text(str(R.string.narration_card_downloading))
                    NarrationProgress(narration)
                    WideButton(str(R.string.ok), prominent = true, onClick = dismiss)
                }
                is NarrationPhase.WaitingForWifi -> {
                    WaitingForWifi(phase)
                    NarrationProgress(narration)
                    WideButton(str(R.string.ok), prominent = false, onClick = dismiss)
                }
                NarrationPhase.Complete -> Text(str(R.string.narration_card_done))
                else -> Offer(model, narration, dismiss)
            }
        }
    }
}

@Composable
private fun Offer(model: AppModel, narration: Narration, dismiss: () -> Unit) {
    val palette = LocalPalette.current
    val size = sizeText(narration.remainingBytes)
    val hours = narration.sizes?.roundedHours
    Text(
        when {
            narration.hadNarrationInApp -> str(R.string.narration_card_update, size)
            hours != null -> str(R.string.narration_card_intro_hours, hours, size)
            else -> str(R.string.narration_card_intro, size)
        },
    )
    Text(str(R.string.narration_card_note), color = palette.secondary)
    NarrationProblemText(narration.phase)
    WideButton(str(R.string.narration_download_size, size), prominent = true) {
        narration.download(model.position.book)
        if (narration.phase == NarrationPhase.Downloading) dismiss()
    }
    WideButton(str(R.string.not_now), prominent = false) {
        narration.decline()
        dismiss()
    }
}

/** Play is holding the download for Wi-Fi: say so, and offer mobile data (Play asks in its own dialog). */
@Composable
private fun WaitingForWifi(phase: NarrationPhase.WaitingForWifi) {
    val app = LocalContext.current.applicationContext as? GenevaApp
    val launcher = rememberLauncherForActivityResult(ActivityResultContracts.StartIntentSenderForResult()) {
        // Play carries on by itself after a yes; the listener sees it.
    }
    Text(str(if (phase.needsConfirmation) R.string.narration_waiting_confirmation else R.string.narration_waiting_wifi))
    val packs = app?.packs
    if (packs != null) {
        WideButton(str(if (phase.needsConfirmation) R.string.narration_confirm else R.string.narration_use_mobile_data), prominent = true) {
            packs.showConfirmation(launcher)
        }
    }
}

@Composable
private fun WideButton(title: String, prominent: Boolean, onClick: () -> Unit) {
    val palette = LocalPalette.current
    val modifier = Modifier.fillMaxWidth().defaultMinSize(minHeight = HitSize)
    if (prominent) {
        Button(onClick = onClick, modifier = modifier, colors = ButtonDefaults.buttonColors(containerColor = palette.accent)) { Text(title) }
    } else {
        OutlinedButton(onClick = onClick, modifier = modifier) { Text(title, color = palette.text) }
    }
}

/** The Narration part of Reading settings: what is on the device, the download, Remove. */
@Composable
fun NarrationSettings(model: AppModel) {
    val narration = model.narration
    if (narration.source != NarrationSource.Download) return
    val palette = LocalPalette.current
    val scope = rememberCoroutineScope()
    var confirmRemove by remember { mutableStateOf(false) }
    val total = narration.books.size
    val here = narration.booksOnDevice
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Text(
            str(R.string.narration), style = MaterialTheme.typography.labelLarge, color = palette.secondary,
            modifier = Modifier.padding(top = 6.dp).semantics { heading() },
        )
        when (val phase = narration.phase) {
            NarrationPhase.Complete -> {
                ValueRow(str(R.string.narration_on_this_device), sizeText(narration.totalBytes))
                RemoveButton { confirmRemove = true }
            }
            NarrationPhase.Downloading, is NarrationPhase.WaitingForWifi -> {
                if (phase is NarrationPhase.WaitingForWifi) WaitingForWifi(phase)
                NarrationProgress(narration)
                WideButton(str(R.string.narration_stop), prominent = false) { narration.decline() }
            }
            else -> {
                if (here > 0) {
                    ValueRow(str(R.string.narration_books_on_device), str(R.string.narration_books_count, here, total))
                } else {
                    ValueRow(str(R.string.narration_not_downloaded), sizeText(narration.totalBytes))
                }
                NarrationProblemText(phase)
                val remaining = sizeText(narration.remainingBytes)
                WideButton(
                    when {
                        narration.choice == NarrationChoice.Wanted -> str(R.string.try_again)
                        here > 0 -> str(R.string.narration_download_rest, remaining)
                        else -> str(R.string.narration_download_all, remaining)
                    },
                    prominent = true,
                ) { narration.download(model.position.book) }
                if (here > 0) RemoveButton { confirmRemove = true }
            }
        }
        Text(str(R.string.narration_footer), style = MaterialTheme.typography.bodySmall, color = palette.secondary)
    }
    if (confirmRemove) {
        val frees = sizeText(narration.bytesDone)
        AlertDialog(
            onDismissRequest = { confirmRemove = false },
            confirmButton = {
                TextButton(onClick = {
                    confirmRemove = false
                    scope.launch { narration.removeAll() }
                }) { Text(str(R.string.narration_remove), color = MaterialTheme.colorScheme.error) }
            },
            dismissButton = { TextButton(onClick = { confirmRemove = false }) { Text(str(R.string.cancel)) } },
            title = { Text(str(R.string.narration_remove_question)) },
            text = { Text(str(R.string.narration_remove_frees, frees)) },
            containerColor = palette.surface,
        )
    }
}

@Composable
private fun ValueRow(title: String, value: String) {
    val palette = LocalPalette.current
    Row(
        Modifier.fillMaxWidth().defaultMinSize(minHeight = HitSize).semantics(mergeDescendants = true) {},
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(title, modifier = Modifier.weight(1f))
        Text(value, color = palette.secondary)
    }
}

@Composable
private fun RemoveButton(onClick: () -> Unit) {
    TextButton(onClick = onClick, modifier = Modifier.defaultMinSize(minHeight = HitSize)) {
        Text(str(R.string.narration_remove), color = MaterialTheme.colorScheme.error)
    }
}

/** A progress bar with what has arrived out of the whole. */
@Composable
private fun NarrationProgress(narration: Narration) {
    val palette = LocalPalette.current
    val done = sizeText(narration.bytesDone)
    val total = sizeText(narration.totalBytes)
    val percent = (narration.fraction * 100).roundToInt()
    val label = str(R.string.narration_progress_label)
    val value = str(R.string.narration_progress_value, percent, done, total)
    Column(
        Modifier.fillMaxWidth().clearAndSetSemantics {
            contentDescription = label
            stateDescription = value
        },
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        LinearProgressIndicator(
            progress = { narration.fraction.toFloat() }, modifier = Modifier.fillMaxWidth(),
            color = palette.accent, trackColor = palette.control,
        )
        Text(str(R.string.narration_progress, done, total), style = MaterialTheme.typography.bodySmall, color = palette.secondary)
    }
}

/** Why the download stopped, when it did. */
@Composable
private fun NarrationProblemText(phase: NarrationPhase) {
    val message = when (phase) {
        is NarrationPhase.NeedsSpace -> str(R.string.narration_needs_space, sizeText(phase.needed))
        is NarrationPhase.Failed -> when (phase.failure) {
            NarrationFailure.Offline -> str(R.string.narration_failed_offline)
            NarrationFailure.NoPlay -> str(R.string.narration_failed_no_play)
            NarrationFailure.Other -> str(R.string.narration_failed_other)
        }
        else -> return
    }
    Text(message, color = MaterialTheme.colorScheme.error)
}
