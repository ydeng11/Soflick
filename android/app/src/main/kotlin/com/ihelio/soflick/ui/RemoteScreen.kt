package com.ihelio.soflick.ui

import androidx.compose.ui.unit.Dp
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.VolumeOff
import androidx.compose.material.icons.automirrored.filled.VolumeUp
import androidx.compose.material.icons.filled.ArrowDownward
import androidx.compose.material.icons.filled.ArrowUpward
import androidx.compose.material.icons.filled.Circle
import androidx.compose.material.icons.filled.FastForward
import androidx.compose.material.icons.filled.FastRewind
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowLeft
import androidx.compose.material.icons.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material.icons.filled.PowerSettingsNew
import androidx.compose.material.icons.filled.SmartDisplay
import androidx.compose.material.icons.outlined.Circle
import androidx.compose.material.icons.outlined.GridView
import androidx.compose.material.icons.outlined.Keyboard
import androidx.compose.material.icons.outlined.Language
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material.icons.outlined.Tune
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Alignment
import androidx.compose.ui.BiasAlignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.testTagsAsResourceId
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ihelio.soflick.core.PointerCommand
import com.ihelio.soflick.core.PlaybackAction
import com.ihelio.soflick.core.RemoteButton
import com.ihelio.soflick.core.TvApp
import com.ihelio.soflick.tv.RemoteModel
import kotlin.math.roundToInt

private enum class Sheet { Connection, Favorites, Apps, Inputs }

@Composable
fun SoflickApp(model: RemoteModel) {
    SoflickTheme { RemoteScreen(model) }
}

@Composable
private fun RemoteScreen(model: RemoteModel) {
    // First use opens the connection guide; once a TV is saved the remote never asks for setup again.
    var sheet by remember { mutableStateOf(if (model.hasSavedTV) null else Sheet.Connection) }
    var keyboardPresented by remember { mutableStateOf(false) }
    var powerOffPresented by remember { mutableStateOf(false) }
    var volumePanelPresented by remember { mutableStateOf(false) }
    // Where the panel opened; a notice appearing mid-drag must not slide it out from under the finger.
    var volumePanelSpot by remember { mutableStateOf<Offset?>(null) }
    var volumeBounds by remember { mutableStateOf<Rect?>(null) }
    var rootSize by remember { mutableStateOf(IntSize.Zero) }

    fun presentAutomaticKeyboard() { if (sheet == null && model.keyboard.session != null) keyboardPresented = true }
    fun closeSheet() { sheet = null; presentAutomaticKeyboard() }

    val sessionId = model.keyboard.session?.id
    LaunchedEffect(sessionId) {
        if (sessionId == null) keyboardPresented = false else presentAutomaticKeyboard()
    }

    // Back unwinds the topmost layer before leaving the app; sheets and dialogs register their own handler.
    BackHandler(enabled = keyboardPresented && sheet == null) { model.closeLiveKeyboard(); keyboardPresented = false }
    BackHandler(enabled = volumePanelPresented && model.ready) { volumePanelPresented = false }

    val remoteNotice = model.wakeNotice.ifEmpty { model.notice }
    val controlsEnabled = model.remoteControlsEnabled

    val covered = keyboardPresented || sheet != null || powerOffPresented || model.choosePlayback

    Box(Modifier.fillMaxSize().background(Palette.Background).onSizeChanged { rootSize = it }.semantics { testTagsAsResourceId = true }) {
        Column(
            Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing)
                .then(if (covered) Modifier.clearAndSetSemantics {} else Modifier)
                .verticalScroll(rememberScrollState()).padding(24.dp),
            verticalArrangement = Arrangement.spacedBy(20.dp),
        ) {
            Header(model, controlsEnabled, onPower = { powerOffPresented = true }, onSettings = { sheet = Sheet.Connection })
            if (remoteNotice.isNotEmpty()) {
                Text(remoteNotice, style = Type.Footnote, color = Palette.Accent, modifier = Modifier.fillMaxWidth().testTag("notice"))
            }
            Touchpads(model, controlsEnabled)
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
                Control("Back", Icons.Filled.KeyboardArrowLeft, controlsEnabled) { model.performRemoteAction { model.press(RemoteButton.Back) } }
                Box(
                    Modifier.weight(1f).heightIn(min = 54.dp).plainButton(controlsEnabled) { model.performRemoteAction { model.press(RemoteButton.Ok) } },
                    contentAlignment = Alignment.Center,
                ) { Text("OK", style = Type.Headline, color = Palette.Accent) }
                Control("Home", Icons.Filled.Home, controlsEnabled, 28.dp) { model.performRemoteAction { model.press(RemoteButton.Home) } }
                Control("TV settings", Icons.Outlined.Settings, controlsEnabled, 26.dp) { model.performRemoteAction { model.press(RemoteButton.Settings) } }
                Control("Keyboard", Icons.Outlined.Keyboard, controlsEnabled, 30.dp) {
                    model.performRemoteAction { model.openTVKeyboard(); keyboardPresented = true }
                }
            }
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                LabelButton("Apps", Icons.Outlined.GridView, controlsEnabled) { model.performRemoteAction { sheet = Sheet.Apps } }
                Box(Modifier.weight(1f))
                LabelButton("Inputs", SoflickIcons.Cable, controlsEnabled) { model.performRemoteAction { sheet = Sheet.Inputs } }
            }
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                Control("Rewind", Icons.Filled.FastRewind, controlsEnabled) { model.performRemoteAction { model.press(RemoteButton.Rewind) } }
                Control("Play/Pause", SoflickIcons.PlayPause, controlsEnabled && !model.playbackBusy, 30.dp) { model.performRemoteAction { model.togglePlayback() } }
                Control("Fast forward", Icons.Filled.FastForward, controlsEnabled) { model.performRemoteAction { model.press(RemoteButton.FastForward) } }
                VolumeButton(model, controlsEnabled, Modifier.weight(1f).onGloballyPositioned { volumeBounds = it.boundsInRoot() }) {
                    model.performRemoteAction { volumePanelPresented = true }
                }
            }
            Favorites(model, controlsEnabled, onEdit = { sheet = Sheet.Favorites })
            if (!model.hasSavedTV) {
                Text(
                    "Set up TV connection", style = Type.Body, color = Color.Black, textAlign = TextAlign.Center,
                    modifier = Modifier.align(Alignment.CenterHorizontally).clip(CircleShape).background(Palette.Accent)
                        .plainButton { sheet = Sheet.Connection }.padding(horizontal = 20.dp, vertical = 12.dp),
                )
            }
            Text(
                "LG webOS • Direct on your Wi-Fi", style = Type.Caption2, color = Palette.Tertiary, textAlign = TextAlign.Center,
                modifier = Modifier.fillMaxWidth(),
            )
        }

        if (keyboardPresented && sheet == null) {
            Box(
                Modifier.fillMaxSize().background(Palette.Scrim).pointerInput(Unit) { detectTapGestures { } }
                    .windowInsetsPadding(WindowInsets.safeDrawing),
            ) {
                // Keyed on the session so each TV field starts a fresh editor, as the iOS view's .id does.
                androidx.compose.runtime.key(sessionId) {
                    Box(Modifier.align(Alignment.TopCenter).padding(start = 24.dp, end = 24.dp, top = 160.dp)) {
                        KeyboardPanel(model, sessionId, onCancel = { model.closeLiveKeyboard(); keyboardPresented = false })
                    }
                }
            }
        }

        val bounds = volumeBounds
        if (volumePanelPresented && model.ready && bounds != null) {
            val density = LocalDensity.current
            val panelHeightPx = with(density) { VolumePanelSize.height(model.volume != null).toPx() }
            val spot = volumePanelSpot ?: Offset(
                minOf(bounds.center.x, rootSize.width - with(density) { 50.dp.toPx() }),
                bounds.top - with(density) { 12.dp.toPx() } - panelHeightPx / 2,
            )
            LaunchedEffect(Unit) { volumePanelSpot = spot }
            Box(
                Modifier.fillMaxSize().background(Palette.Scrim).pointerInput(Unit) { detectTapGestures { volumePanelPresented = false } }
                    .semantics { contentDescription = "Close volume"; role = Role.Button; onClick { volumePanelPresented = false; true } },
            )
            Box(Modifier.offset { IntOffset((spot.x - with(density) { VolumePanelSize.width.toPx() } / 2).roundToInt(), (spot.y - panelHeightPx / 2).roundToInt()) }) {
                VolumePanel(model)
            }
        } else if (volumePanelSpot != null) {
            LaunchedEffect(Unit) { volumePanelSpot = null }
        }

        when (sheet) {
            Sheet.Connection -> ConnectionSheet(model, onDone = ::closeSheet)
            Sheet.Favorites -> AppsSheet(model, editingFavorites = true, onDone = ::closeSheet)
            Sheet.Apps -> AppsSheet(model, editingFavorites = false, onDone = ::closeSheet)
            Sheet.Inputs -> InputsSheet(model, onDone = ::closeSheet)
            null -> {}
        }
        if (powerOffPresented) {
            ActionSheet("Turn off the TV?", listOf(SheetAction("Turn Off", destructive = true) { model.turnOff() }), onDismiss = { powerOffPresented = false })
        }
        if (model.choosePlayback) {
            ActionSheet(
                "The TV app did not report its playback state.",
                listOf(SheetAction("Play") { model.setPlayback(PlaybackAction.Play) }, SheetAction("Pause") { model.setPlayback(PlaybackAction.Pause) }),
                onDismiss = model::dismissPlaybackChoice,
            )
        }
        model.connectionProblem?.let { problem ->
            AlertDialog(
                onDismissRequest = model::dismissConnectionProblem,
                title = { Text("TV not connected") },
                text = { Text(problem) },
                confirmButton = { TextButton({ model.dismissConnectionProblem(); sheet = Sheet.Connection }) { Text("Connection Settings") } },
                dismissButton = { TextButton(model::dismissConnectionProblem) { Text("Cancel") } },
            )
        }
    }
}

@Composable
private fun Header(model: RemoteModel, controlsEnabled: Boolean, onPower: () -> Unit, onSettings: () -> Unit) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(5.dp)) {
            Text("Soflick", style = Type.LargeTitle)
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                val tint = if (model.ready) Palette.Accent else Palette.Secondary
                Icon(if (model.ready) Icons.Filled.Circle else Icons.Outlined.Circle, null, tint = tint, modifier = Modifier.size(14.dp))
                Text(model.status, style = Type.Caption, color = tint)
            }
        }
        HeaderButton(
            size = 47.dp, label = if (model.ready) "Turn off TV" else "Turn on TV", icon = Icons.Filled.PowerSettingsNew, enabled = controlsEnabled,
        ) { if (model.ready) onPower() else model.performRemoteAction {} }
        HeaderButton(44.dp, "Connection settings", Icons.Outlined.Tune, true, onSettings)
    }
}

@Composable
private fun HeaderButton(size: Dp, label: String, icon: ImageVector, enabled: Boolean, onClick: () -> Unit) {
    Box(
        Modifier.size(size).clip(CircleShape).background(Palette.ControlBackdrop).plainButton(enabled, label, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) { Icon(icon, null, modifier = Modifier.size(26.dp)) }
}

@Composable
private fun Touchpads(model: RemoteModel, controlsEnabled: Boolean) {
    val shape = RoundedCornerShape(36.dp)
    Row(
        Modifier.fillMaxWidth().height(270.dp).clip(shape)
            .background(Brush.linearGradient(listOf(Color.White.copy(alpha = 0.12f), Color.White.copy(alpha = 0.04f))))
            .border(1.dp, Color.White.copy(alpha = 0.08f), shape),
    ) {
        Box(Modifier.weight(1f).fillMaxSize()) {
            Column(Modifier.align(Alignment.Center), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Icon(SoflickIcons.Cursor, null, tint = Palette.Accent, modifier = Modifier.size(26.dp))
                Text("Slide to move · Tap to click", style = Type.Subheadline, color = Palette.Secondary)
            }
            EdgeArrows()
            Touchpad(controlsEnabled, scrollsPage = false, send = { command ->
                // Moves never wake the TV; clicks and edge arrows do.
                if (command is PointerCommand.Move) model.sendPointer(command) else model.performRemoteAction { model.sendPointer(command) }
            })
        }
        Box(Modifier.width(60.dp).fillMaxSize().background(Palette.Accent.copy(alpha = 0.12f))) {
            Box(Modifier.width(1.dp).fillMaxSize().background(Color.White.copy(alpha = 0.1f)))
            Column(Modifier.align(Alignment.Center), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Icon(Icons.Filled.ArrowUpward, null, tint = Palette.Accent, modifier = Modifier.size(22.dp))
                Text("Scroll", style = Type.Caption, color = Palette.Accent)
                Icon(Icons.Filled.ArrowDownward, null, tint = Palette.Accent, modifier = Modifier.size(22.dp))
            }
            Touchpad(controlsEnabled && model.ready, scrollsPage = true, send = model::sendPointer)
        }
    }
}

// Marks the tap bands from PointerCommand.tap where the pad sends arrow keys.
@Composable
private fun EdgeArrows() {
    val tint = Palette.Accent.copy(alpha = 0.6f)
    Box(Modifier.fillMaxSize()) {
        Icon(Icons.Filled.KeyboardArrowUp, null, tint = tint, modifier = Modifier.align(BiasAlignment(0f, -1f + 2 * PointerCommand.EDGE_VERTICAL.toFloat() / 2)).size(22.dp))
        Icon(Icons.Filled.KeyboardArrowDown, null, tint = tint, modifier = Modifier.align(BiasAlignment(0f, 1f - 2 * PointerCommand.EDGE_VERTICAL.toFloat() / 2)).size(22.dp))
        Icon(Icons.Filled.KeyboardArrowLeft, null, tint = tint, modifier = Modifier.align(BiasAlignment(-1f + 2 * PointerCommand.EDGE_HORIZONTAL.toFloat() / 2, 0f)).size(22.dp))
        Icon(Icons.Filled.KeyboardArrowRight, null, tint = tint, modifier = Modifier.align(BiasAlignment(1f - 2 * PointerCommand.EDGE_HORIZONTAL.toFloat() / 2, 0f)).size(22.dp))
    }
}

@Composable
private fun androidx.compose.foundation.layout.RowScope.Control(label: String, icon: ImageVector, enabled: Boolean, iconSize: Dp = 34.dp, onClick: () -> Unit) {
    Box(
        Modifier.weight(1f).sizeIn(minWidth = 44.dp, minHeight = 54.dp).plainButton(enabled, label, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) { Icon(icon, null, modifier = Modifier.size(iconSize)) }
}

@Composable
private fun LabelButton(text: String, icon: ImageVector, enabled: Boolean, onClick: () -> Unit) {
    Row(
        Modifier.plainButton(enabled, text, onClick = onClick),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Icon(icon, null, modifier = Modifier.size(22.dp))
        Text(text)
    }
}

@Composable
private fun VolumeButton(model: RemoteModel, enabled: Boolean, modifier: Modifier, onClick: () -> Unit) {
    val muted = model.muted == true
    val level = model.volume
    val tint = if (muted) Palette.Orange else Palette.Accent
    Row(
        modifier.sizeIn(minWidth = 44.dp, minHeight = 54.dp)
            .plainButton(enabled, "Volume", if (muted) "Muted" else level?.toString() ?: "Receiver", onClick = onClick),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp, Alignment.CenterHorizontally),
    ) {
        Icon(if (muted) Icons.AutoMirrored.Filled.VolumeOff else Icons.AutoMirrored.Filled.VolumeUp, null, tint = tint, modifier = Modifier.size(29.dp))
        if (level != null && !muted) Text("$level", style = Type.Caption.copy(fontWeight = FontWeight.SemiBold, fontFeatureSettings = "tnum"), color = tint)
    }
}

@Composable
private fun Favorites(model: RemoteModel, controlsEnabled: Boolean, onEdit: () -> Unit) {
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text("FAVORITES", style = Type.Caption.copy(fontWeight = FontWeight.SemiBold, letterSpacing = 2.sp), color = Palette.Secondary, modifier = Modifier.weight(1f))
            Text("Edit", style = Type.Subheadline, color = Palette.Accent, modifier = Modifier.plainButton(label = "Edit favorites", onClick = onEdit).padding(vertical = 4.dp))
        }
        if (model.appsLoading) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                CircularProgressIndicator(Modifier.size(16.dp), color = Palette.Secondary, strokeWidth = 2.dp)
                Text("Loading apps…", style = Type.Footnote, color = Palette.Secondary)
            }
        }
        val shortcuts = model.remoteShortcuts
        if (shortcuts.isEmpty() && !model.appsLoading) {
            Text(
                if (model.appsError == null) "Choose favorites" else "Apps unavailable • Retry",
                style = Type.Subheadline, color = Palette.Accent, modifier = Modifier.plainButton(onClick = onEdit).padding(vertical = 4.dp),
            )
        }
        Row(Modifier.horizontalScroll(rememberScrollState()).padding(vertical = 2.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            for (app in shortcuts) {
                Column(
                    Modifier.widthIn(min = 72.dp).plainButton(controlsEnabled, app.title, tag = "shortcut-" + app.id) { model.performRemoteAction { model.launch(app) } },
                    horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    Box(Modifier.size(width = 54.dp, height = 50.dp).clip(RoundedCornerShape(16.dp)).background(Color.White.copy(alpha = 0.07f)), contentAlignment = Alignment.Center) {
                        Icon(appIcon(app.id), null, tint = Palette.Accent, modifier = Modifier.size(29.dp))
                    }
                    Text(app.title, style = Type.Caption, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
        }
    }
}

private fun appIcon(id: String): ImageVector = when (TvApp.byId(id)) {
    TvApp.YouTube -> Icons.Filled.SmartDisplay
    TvApp.BiliTV -> SoflickIcons.Tv
    TvApp.Wren -> Icons.Outlined.Language
    TvApp.Nuvio -> SoflickIcons.FilmStack
    TvApp.Jellyfin -> SoflickIcons.PlayDisplay
    null -> SoflickIcons.App
}
