package com.ihelio.soflick.ui

import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.waitForUpOrCancellation
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.VolumeOff
import androidx.compose.material.icons.automirrored.filled.VolumeUp
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Remove
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.changedToUpIgnoreConsumed
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.ihelio.soflick.core.RemoteButton
import com.ihelio.soflick.tv.RemoteModel
import kotlinx.coroutines.delay
import kotlin.math.roundToInt

object VolumePanelSize {
    val width = 84.dp

    // The slider needs room for a long bar; the receiver's two keys and mute need less.
    fun height(slider: Boolean): Dp = if (slider) 290.dp else 220.dp
}

// TV speakers take an exact level; a receiver only takes steps, so it gets holdable + and −.
@Composable
fun VolumePanel(model: RemoteModel) {
    val muted = model.muted == true
    val level = model.volume
    Column(
        Modifier.width(VolumePanelSize.width).height(VolumePanelSize.height(level != null))
            .clip(RoundedCornerShape(24.dp)).background(Palette.VolumePanel)
            .border(1.dp, Color.White.copy(alpha = 0.08f), RoundedCornerShape(24.dp))
            // A tap between the controls must not reach the scrim and close the panel.
            .pointerInput(Unit) { detectTapGestures {} },
        verticalArrangement = Arrangement.spacedBy(10.dp, Alignment.CenterVertically),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        if (level != null) {
            VolumeSlider(level = level, set = model::setVolume)
            Text(
                if (muted) "Muted" else "$level", style = Type.Footnote.copy(fontWeight = FontWeight.SemiBold, fontFeatureSettings = "tnum"),
                color = if (muted) Palette.Orange else Color.White,
            )
        } else {
            VolumeStepKey(Icons.Filled.Add, "Volume up") { model.performRemoteAction { model.press(RemoteButton.VolumeUp) } }
            Text("Receiver", style = Type.Caption2, color = Palette.Secondary)
            VolumeStepKey(Icons.Filled.Remove, "Volume down") { model.performRemoteAction { model.press(RemoteButton.VolumeDown) } }
        }
        Box(
            Modifier.size(44.dp).clip(CircleShape).background(Color.White.copy(alpha = 0.1f))
                .plainButton(label = if (muted) "Unmute" else "Mute", onClick = model::toggleMute),
            contentAlignment = Alignment.Center,
        ) {
            Icon(if (muted) Icons.AutoMirrored.Filled.VolumeOff else Icons.AutoMirrored.Filled.VolumeUp, null, tint = if (muted) Palette.Orange else Palette.Accent, modifier = Modifier.size(22.dp))
        }
    }
}

/** One step per tap; holding keeps stepping at a steady pace until release, like a remote's volume key. */
@Composable
private fun VolumeStepKey(icon: ImageVector, label: String, step: () -> Unit) {
    val latestStep by rememberUpdatedState(step)
    var pressed by remember { mutableStateOf(false) }
    // A receiver speeds up on rapid presses, so the repeat pace stays fixed and modest.
    LaunchedEffect(pressed) {
        if (!pressed) return@LaunchedEffect
        delay(400)
        while (true) { latestStep(); delay(200) }
    }
    Box(
        Modifier.size(width = 60.dp, height = 50.dp).alpha(if (pressed) 0.5f else 1f)
            .semantics { contentDescription = label; role = Role.Button; onClick { latestStep(); true } }
            .pointerInput(Unit) {
                awaitEachGesture {
                    awaitFirstDown().consume()
                    pressed = true
                    latestStep()
                    waitForUpOrCancellation()
                    pressed = false
                }
            },
        contentAlignment = Alignment.Center,
    ) { Icon(icon, null, tint = Palette.Accent, modifier = Modifier.size(22.dp)) }
}

/** A tall fill bar: drag anywhere on it to set the level, like Control Center's volume. */
@Composable
private fun VolumeSlider(level: Int, set: (Int) -> Unit) {
    var dragLevel by remember { mutableStateOf<Int?>(null) }
    var heightPx by remember { mutableStateOf(1) }
    val latestSet by rememberUpdatedState(set)
    val shown = dragLevel ?: level
    Box(
        Modifier.size(width = 52.dp, height = 180.dp).clip(RoundedCornerShape(18.dp)).background(Color.White.copy(alpha = 0.1f))
            .onSizeChanged { heightPx = maxOf(it.height, 1) }
            .testTag("volumeSlider")
            .semantics {
                contentDescription = "Volume level"
                stateDescription = "$shown"
                progressBarRangeInfo = ProgressBarRangeInfo(shown.toFloat(), 0f..100f, 99)
                setProgress { target -> latestSet(target.roundToInt().coerceIn(0, 100)); true }
            }
            .pointerInput(Unit) {
                awaitEachGesture {
                    val down = awaitFirstDown()
                    fun at(y: Float) {
                        val next = ((1 - y / heightPx) * 100).roundToInt().coerceIn(0, 100)
                        if (next != dragLevel) { dragLevel = next; latestSet(next) }
                    }
                    down.consume()
                    at(down.position.y)
                    while (true) {
                        val change = awaitPointerEvent().changes.firstOrNull { it.id == down.id } ?: break
                        change.consume()
                        if (change.changedToUpIgnoreConsumed()) break
                        at(change.position.y)
                    }
                    dragLevel = null
                }
            },
        contentAlignment = Alignment.BottomCenter,
    ) {
        Box(Modifier.fillMaxWidth().fillMaxHeight(shown / 100f).background(Palette.Accent))
    }
}
