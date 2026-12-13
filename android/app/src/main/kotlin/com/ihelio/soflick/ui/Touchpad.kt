package com.ihelio.soflick.ui

import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.input.pointer.PointerInputScope
import androidx.compose.ui.input.pointer.changedToUpIgnoreConsumed
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChanged
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalViewConfiguration
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.disabled
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.IntSize
import com.ihelio.soflick.core.PointerCommand
import com.ihelio.soflick.core.RemoteButton

private const val DP_PER_WHEEL_STEP = 20f

/**
 * The cursor pad, or with [scrollsPage] the wheel strip. It consumes every movement so the page behind it
 * never scrolls under the finger, and a disabled pad takes no input at all so the page scrolls as usual.
 */
@Composable
fun Touchpad(enabled: Boolean, scrollsPage: Boolean, send: (PointerCommand) -> Unit, modifier: Modifier = Modifier) {
    val latestSend by rememberUpdatedState(send)
    val slop = LocalViewConfiguration.current.touchSlop
    var size by remember { mutableStateOf(IntSize.Zero) }
    Box(
        modifier.fillMaxSize().onSizeChanged { size = it }
            .semantics {
                contentDescription = if (scrollsPage) "TV page scroll strip" else "Cursor touchpad"
                if (!enabled) disabled()
                if (scrollsPage) {
                    customActions = listOf(
                        CustomAccessibilityAction("Scroll down") { if (enabled) latestSend(PointerCommand.Scroll(1)); enabled },
                        CustomAccessibilityAction("Scroll up") { if (enabled) latestSend(PointerCommand.Scroll(-1)); enabled },
                    )
                } else {
                    role = Role.Button
                    onClick("Click") { if (enabled) latestSend(PointerCommand.Click); enabled }
                    customActions = listOf("Up" to RemoteButton.Up, "Down" to RemoteButton.Down, "Left" to RemoteButton.Left, "Right" to RemoteButton.Right)
                        .map { (name, button) -> CustomAccessibilityAction(name) { if (enabled) latestSend(PointerCommand.Button(button)); enabled } }
                }
            }
            .then(
                if (enabled) Modifier.pointerInput(scrollsPage, slop) { trackFinger(scrollsPage, slop, { size }, { latestSend }) } else Modifier,
            ),
    )
}

private suspend fun PointerInputScope.trackFinger(
    scrollsPage: Boolean,
    slop: Float,
    size: () -> IntSize,
    send: () -> (PointerCommand) -> Unit,
) = awaitEachGesture {
    // One finger only: a second touch, such as a resting palm, is not part of the gesture.
    val down = awaitFirstDown(requireUnconsumed = false)
    var travelled = Offset.Zero
    var moving = false
    var previous = down.position
    var wheelCarry = 0f
    while (true) {
        val change = awaitPointerEvent().changes.firstOrNull { it.id == down.id } ?: break
        if (change.changedToUpIgnoreConsumed()) {
            // Within touch slop it was a tap; a finger that travelled is a drag, which never clicks.
            // Compose reports a touch the system took away as a lift that is already consumed.
            if (!moving && !scrollsPage && !change.isConsumed) {
                val box = size()
                send()(PointerCommand.tap((change.position.x / maxOf(box.width, 1)).toDouble(), (change.position.y / maxOf(box.height, 1)).toDouble()))
            }
            break
        }
        if (!change.positionChanged()) continue
        val step = change.position - previous
        previous = change.position
        travelled += step
        change.consume()
        if (!moving) {
            if (travelled.getDistance() <= slop) continue
            moving = true
            // Movement before the slop was held back, so the first report carries all of it.
            if (!scrollsPage) send()(PointerCommand.Move(travelled.x / density * 2.0, travelled.y / density * 2.0))
            else wheelCarry += travelled.y / density
        } else if (!scrollsPage) {
            send()(PointerCommand.Move(step.x / density * 2.0, step.y / density * 2.0))
        } else {
            wheelCarry += step.y / density
        }
        if (scrollsPage) {
            // Keep sub-step travel until the finger crosses the next wheel notch.
            val steps = (-wheelCarry / DP_PER_WHEEL_STEP).toInt()
            if (steps != 0) {
                wheelCarry += steps * DP_PER_WHEEL_STEP
                send()(PointerCommand.Scroll(steps))
            }
        }
    }
}
