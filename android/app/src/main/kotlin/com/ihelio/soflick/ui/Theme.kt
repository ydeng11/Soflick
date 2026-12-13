package com.ihelio.soflick.ui

import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.MutableTransitionState
import androidx.compose.animation.slideInVertically
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

// Colours are the SwiftUI values from the iOS app; the sheet greys are iOS's dark system colours.
object Palette {
    val Accent = Color(0xFFA6E0C4)
    val Background = Color(0xFF0B0E11)
    val Secondary = Color(0x99EBEBF5)
    val Tertiary = Color(0x4DEBEBF5)
    val Orange = Color(0xFFFF9F0A)
    val Cyan = Color(0xFF64D2FF)
    val Teal = Color(0xFF40C8E0)
    val Red = Color(0xFFFF453A)
    val SheetBackground = Color(0xFF1C1C1E)
    val Cell = Color(0xFF2C2C2E)
    val Separator = Color(0xFF444447)
    val Link = Color(0xFF0A84FF)
    val Pill = Color(0xFF3A3A3C)
    val ControlBackdrop = Color.White.copy(alpha = 0.08f)
    val VolumePanel = Color(0xFF1F252A)
    val KeyboardPanel = Color(0xFF262626)
    val Scrim = Color.Black.copy(alpha = 0.45f)
}

object Type {
    val LargeTitle = TextStyle(fontSize = 34.sp, fontWeight = FontWeight.Bold)
    val Title2 = TextStyle(fontSize = 22.sp)
    val Headline = TextStyle(fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
    val Body = TextStyle(fontSize = 17.sp)
    val Callout = TextStyle(fontSize = 16.sp)
    val Subheadline = TextStyle(fontSize = 15.sp)
    val Footnote = TextStyle(fontSize = 13.sp)
    val Caption = TextStyle(fontSize = 12.sp)
    val Caption2 = TextStyle(fontSize = 11.sp)
}

/** Always dark, like the iOS app. Material only supplies Text and the spinner; none of its chrome is used. */
@Composable
fun SoflickTheme(content: @Composable () -> Unit) {
    MaterialTheme(colorScheme = darkColorScheme(primary = Palette.Accent, background = Palette.Background, surface = Palette.SheetBackground)) {
        CompositionLocalProvider(LocalContentColor provides Color.White, androidx.compose.material3.LocalTextStyle provides Type.Body) {
            content()
        }
    }
}

/** A tappable surface with iOS's plain button feel: no ripple, dimmed while pressed, dimmer still when disabled. */
@Composable
fun Modifier.plainButton(
    enabled: Boolean = true,
    label: String? = null,
    value: String? = null,
    tag: String? = null,
    onClick: () -> Unit,
): Modifier {
    val source = remember { MutableInteractionSource() }
    val pressed by source.collectIsPressedAsState()
    return this
        .alpha(if (!enabled) 0.4f else if (pressed) 0.5f else 1f)
        .let { if (tag != null) it.testTag(tag) else it }
        .clickable(source, indication = null, enabled = enabled, role = Role.Button, onClick = onClick)
        .semantics {
            if (label != null) contentDescription = label
            if (value != null) stateDescription = value
        }
}

@Composable
fun Modifier.sheetPill(): Modifier = this
    .clip(CircleShape)
    .background(Palette.Pill)
    .border(BorderStroke(1.dp, Color.White.copy(alpha = 0.10f)), CircleShape)

/**
 * A sheet or dialog drawn over the screen. Not a platform dialog window: those are laid out between the
 * system bars and leave a strip of the remote showing. Touches stop here and Back closes the topmost layer.
 */
@Composable
fun Overlay(onDismiss: () -> Unit, content: @Composable BoxScope.() -> Unit) {
    BackHandler(onBack = onDismiss)
    Box(Modifier.fillMaxSize().pointerInput(Unit) { detectTapGestures {} }, content = content)
}

/** An iOS-style full-height sheet: round buttons in a header, a grouped list below. */
@Composable
fun SheetScaffold(
    title: String,
    onDone: () -> Unit,
    leading: @Composable () -> Unit = {},
    overlay: @Composable BoxScope.() -> Unit = {},
    content: @Composable ColumnScope.() -> Unit,
) {
    Overlay(onDismiss = onDone) {
        val entering = remember { MutableTransitionState(false).apply { targetState = true } }
        Box(Modifier.fillMaxSize().background(Palette.Scrim))
        AnimatedVisibility(entering, enter = slideInVertically { it }) {
            Box(
                Modifier.fillMaxSize()
                    .windowInsetsPadding(WindowInsets.statusBars)
                    .padding(top = 12.dp)
                    .clip(RoundedCornerShape(topStart = 32.dp, topEnd = 32.dp))
                    .background(Palette.SheetBackground),
            ) {
                Column(Modifier.fillMaxSize()) {
                    Box(Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 16.dp, bottom = 8.dp).heightIn(min = 44.dp)) {
                        Box(Modifier.align(Alignment.CenterStart)) { leading() }
                        Text(title, style = Type.Headline, modifier = Modifier.align(Alignment.Center))
                        Text(
                            "Done", style = Type.Headline,
                            modifier = Modifier.align(Alignment.CenterEnd).sheetPill().plainButton(onClick = onDone).padding(horizontal = 18.dp, vertical = 11.dp),
                        )
                    }
                    Column(
                        Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState())
                            .padding(horizontal = 16.dp).windowInsetsPadding(WindowInsets.navigationBars).imePadding(),
                        content = content,
                    )
                }
                overlay()
            }
        }
    }
}

enum class RowPosition { Only, First, Middle, Last }

fun positionOf(index: Int, count: Int) = when {
    count == 1 -> RowPosition.Only
    index == 0 -> RowPosition.First
    index == count - 1 -> RowPosition.Last
    else -> RowPosition.Middle
}

private const val GROUP_RADIUS = 20

private fun shapeOf(position: RowPosition): Shape {
    val top = if (position == RowPosition.Only || position == RowPosition.First) GROUP_RADIUS.dp else 0.dp
    val bottom = if (position == RowPosition.Only || position == RowPosition.Last) GROUP_RADIUS.dp else 0.dp
    return RoundedCornerShape(topStart = top, topEnd = top, bottomStart = bottom, bottomEnd = bottom)
}

/** One cell of an inset-grouped list, with the hairline separator iOS draws under every row but the last. */
@Composable
fun CellRow(
    position: RowPosition = RowPosition.Only,
    modifier: Modifier = Modifier,
    minHeight: Dp = 52.dp,
    verticalPadding: Dp = 0.dp,
    content: @Composable androidx.compose.foundation.layout.RowScope.() -> Unit,
) {
    val last = position == RowPosition.Only || position == RowPosition.Last
    Row(
        modifier.fillMaxWidth()
            .clip(shapeOf(position))
            .background(Palette.Cell)
            .heightIn(min = minHeight)
            .drawBehind {
                val y = size.height - 0.5.dp.toPx()
                if (!last) drawLine(Palette.Separator, Offset(20.dp.toPx(), y), Offset(size.width - 20.dp.toPx(), y), 1.dp.toPx())
            }
            .padding(horizontal = 20.dp, vertical = verticalPadding),
        verticalAlignment = Alignment.CenterVertically,
        content = content,
    )
}

@Composable
fun SectionHeader(text: String) {
    Text(text, style = Type.Subheadline.copy(fontWeight = FontWeight.SemiBold), color = Palette.Secondary, modifier = Modifier.padding(start = 20.dp, top = 24.dp, bottom = 8.dp))
}

@Composable
fun SectionFooter(text: String) {
    Text(text, style = Type.Footnote, color = Palette.Secondary, modifier = Modifier.padding(start = 20.dp, end = 20.dp, top = 8.dp))
}

/** A standalone note, which iOS draws as its own one-row group. */
@Composable
fun NoteRow(text: String, color: Color = Color.White, modifier: Modifier = Modifier) {
    Column(Modifier.padding(top = 16.dp)) {
        CellRow(modifier = modifier, verticalPadding = 14.dp) { Text(text, style = Type.Footnote, color = color) }
    }
}

/** A bottom action sheet in iOS's style: a titled group of actions and a separate Cancel. */
@Composable
fun ActionSheet(title: String, actions: List<SheetAction>, onDismiss: () -> Unit) {
    Overlay(onDismiss) {
        Box(Modifier.fillMaxSize().background(Palette.Scrim).clickable(remember { MutableInteractionSource() }, null, onClick = onDismiss))
        Column(
            Modifier.align(Alignment.BottomCenter).fillMaxWidth().windowInsetsPadding(WindowInsets.navigationBars).padding(horizontal = 8.dp, vertical = 8.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(Palette.Cell).clickable(remember { MutableInteractionSource() }, null) {}) {
                Text(
                    title, style = Type.Footnote.copy(fontWeight = FontWeight.SemiBold), color = Palette.Secondary, textAlign = TextAlign.Center,
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 14.dp),
                )
                for (action in actions) {
                    Box(Modifier.fillMaxWidth().height(0.5.dp).background(Palette.Separator))
                    Text(
                        action.label, style = Type.Title2.copy(fontSize = 20.sp), color = if (action.destructive) Palette.Red else Palette.Link,
                        textAlign = TextAlign.Center, maxLines = 1, overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.fillMaxWidth().plainButton(onClick = { onDismiss(); action.run() }).padding(vertical = 16.dp),
                    )
                }
            }
            Text(
                "Cancel", style = Type.Title2.copy(fontSize = 20.sp, fontWeight = FontWeight.SemiBold), color = Palette.Link, textAlign = TextAlign.Center,
                modifier = Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(Palette.Cell).plainButton(onClick = onDismiss).padding(vertical = 16.dp),
            )
        }
    }
}

class SheetAction(val label: String, val destructive: Boolean = false, val run: () -> Unit)
