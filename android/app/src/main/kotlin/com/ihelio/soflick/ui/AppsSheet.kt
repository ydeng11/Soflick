package com.ihelio.soflick.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.DragHandle
import androidx.compose.material.icons.filled.NorthEast
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.outlined.Circle
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import com.ihelio.soflick.core.InstalledApp
import com.ihelio.soflick.tv.RemoteModel
import kotlin.math.roundToInt

private val FavoriteRowHeight = 52.dp

/**
 * The Apps sheet and the favorites editor are one list on iOS (`editingFavorites`). Editing picks and
 * reorders favorites; the other mode launches an app and wakes the TV first if it is asleep.
 */
@Composable
fun AppsSheet(model: RemoteModel, editingFavorites: Boolean, onDone: () -> Unit) {
    var query by remember { mutableStateOf("") }
    val canUseAppList = if (editingFavorites) model.ready else model.remoteControlsEnabled
    val refresh = { if (editingFavorites) model.refreshApps() else model.performRemoteAction { model.refreshApps() } }
    val matches = model.appLibrary.search(query)

    SheetScaffold(
        title = "Apps", onDone = onDone,
        leading = {
            Box(
                Modifier.size(44.dp).sheetPill().plainButton(enabled = canUseAppList && !model.appsLoading, label = "Refresh apps", onClick = refresh),
                contentAlignment = Alignment.Center,
            ) { Icon(Icons.Filled.Refresh, null, modifier = Modifier.size(22.dp)) }
        },
        overlay = { SearchPill(query) { query = it } },
    ) {
        if (editingFavorites) {
            SectionHeader("Favorites")
            if (model.favoriteApps.isEmpty()) {
                CellRow { Text("Choose apps below to add shortcuts.", color = Palette.Secondary, modifier = Modifier.padding(vertical = 14.dp)) }
            } else {
                FavoritesList(model)
            }
            SectionFooter("Drag the handles to reorder. Uncheck an app below to remove it.")
        }

        if (model.wakeNotice.isNotEmpty() && !editingFavorites) NoteRow(model.wakeNotice)
        if (model.appsLoading) {
            Row(Modifier.padding(top = 16.dp, start = 20.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                CircularProgressIndicator(Modifier.size(18.dp), color = Palette.Secondary, strokeWidth = 2.dp)
                Text("Loading apps…", color = Palette.Secondary)
            }
        }
        model.appsError?.let { error ->
            Column(Modifier.padding(top = 16.dp)) {
                CellRow(RowPosition.First, verticalPadding = 14.dp) { Text(error, style = Type.Footnote) }
                CellRow(RowPosition.Last) {
                    Text("Retry", color = Palette.Link, modifier = Modifier.fillMaxWidth().plainButton(enabled = canUseAppList, onClick = refresh).padding(vertical = 14.dp))
                }
            }
        }

        SectionHeader(if (model.demo) "Demo apps" else "Installed apps")
        if (model.installedApps.isEmpty() && !model.appsLoading) {
            CellRow {
                Text(
                    if (model.ready) "No installed apps are available. Try Refresh." else "Connect to your TV to discover its apps.",
                    color = Palette.Secondary, modifier = Modifier.padding(vertical = 14.dp),
                )
            }
        }
        if (model.installedApps.isNotEmpty() && matches.isEmpty()) {
            CellRow { Text("No apps match your search.", color = Palette.Secondary, modifier = Modifier.padding(vertical = 14.dp)) }
        }
        matches.forEachIndexed { index, app ->
            AppRow(model, app, editingFavorites, canUseAppList, positionOf(index, matches.size), onDone)
        }
        if (model.demo) NoteRow("Sample apps for offline UI testing.", color = Palette.Secondary)
        // Room to scroll the last row clear of the search pill.
        Spacer(Modifier.height(112.dp))
    }
}

@Composable
private fun AppRow(model: RemoteModel, app: InstalledApp, editing: Boolean, enabled: Boolean, position: RowPosition, onDone: () -> Unit) {
    val selected = app.id in model.appLibrary.favoriteIDs
    CellRow(position, Modifier.plainButton(
        enabled = enabled && !model.appsLoading,
        label = app.title,
        value = if (editing) (if (selected) "Favorite" else "Not a favorite") else "Open app",
        tag = (if (editing) "choose-" else "launch-") + app.id,
        onClick = {
            if (editing) model.setFavorite(app.id, !selected)
            else model.performRemoteAction { model.launch(app); onDone() }
        },
    )) {
        Text(app.title, color = if (editing) Color.White else Palette.Link, modifier = Modifier.weight(1f))
        Icon(
            if (editing) (if (selected) Icons.Filled.CheckCircle else Icons.Outlined.Circle) else Icons.Filled.NorthEast,
            null, tint = Palette.Link, modifier = Modifier.size(22.dp),
        )
    }
}

/** Rows drag by their handle; the others slide aside as the dragged row passes them. */
@Composable
private fun FavoritesList(model: RemoteModel) {
    val favorites = model.favoriteApps
    val rowPx = with(LocalDensity.current) { FavoriteRowHeight.toPx() }
    var dragging by remember { mutableStateOf<String?>(null) }
    var offset by remember { mutableFloatStateOf(0f) }
    val latestModel by rememberUpdatedState(model)

    fun move(): Pair<Int, Int> {
        val ids = latestModel.favoriteApps.map { it.id }
        val start = ids.indexOf(dragging)
        return start to if (start < 0) -1 else (start + offset / rowPx).roundToInt().coerceIn(0, ids.lastIndex)
    }
    val (from, to) = move()

    // The gesture keeps the first composition's copy of this function, so it must read the positions afresh.
    fun finish(commit: Boolean) {
        val (from, to) = move()
        if (commit && from >= 0 && to != from) latestModel.moveFavorites(setOf(from), if (to > from) to + 1 else to)
        dragging = null; offset = 0f
    }

    Column {
        favorites.forEachIndexed { index, app ->
            val dragged = dragging == app.id
            val shift = when {
                from < 0 || dragged -> 0f
                from < to && index in (from + 1)..to -> -rowPx
                from > to && index in to until from -> rowPx
                else -> 0f
            }
            CellRow(
                positionOf(index, favorites.size),
                Modifier.height(FavoriteRowHeight).zIndex(if (dragged) 1f else 0f)
                    .graphicsLayer { translationY = if (dragged) offset else shift }
                    .semantics {
                        customActions = buildList {
                            if (index > 0) add(CustomAccessibilityAction("Move up") { model.moveFavorites(setOf(index), index - 1); true })
                            if (index < favorites.lastIndex) add(CustomAccessibilityAction("Move down") { model.moveFavorites(setOf(index), index + 2); true })
                        }
                    },
            ) {
                Text(app.title, modifier = Modifier.weight(1f).testTag("favorite-" + app.id))
                Icon(
                    Icons.Filled.DragHandle, null, tint = Palette.Secondary,
                    modifier = Modifier.size(width = 44.dp, height = 44.dp).padding(10.dp)
                        .semantics { contentDescription = "Reorder " + app.title }
                        .testTag("reorder-" + app.id)
                        .pointerInput(app.id) {
                            detectDragGestures(
                                onDragStart = { dragging = app.id; offset = 0f },
                                onDragEnd = { finish(true) },
                                onDragCancel = { finish(false) },
                            ) { change, drag -> change.consume(); offset += drag.y }
                        },
                )
            }
        }
    }
}

@Composable
private fun BoxScope.SearchPill(query: String, onChange: (String) -> Unit) {
    Row(
        Modifier.align(Alignment.BottomCenter).windowInsetsPadding(WindowInsets.navigationBars).imePadding()
            .padding(horizontal = 28.dp, vertical = 28.dp).fillMaxWidth().height(48.dp)
            .clip(CircleShape).background(Color(0xFF3C3C3E)).padding(horizontal = 18.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Icon(Icons.Filled.Search, null, modifier = Modifier.size(22.dp))
        Box(Modifier.weight(1f)) {
            if (query.isEmpty()) Text("Search apps", color = Palette.Secondary)
            BasicTextField(
                value = query, onValueChange = onChange, singleLine = true,
                textStyle = Type.Body.copy(color = Color.White), cursorBrush = SolidColor(Palette.Link),
                modifier = Modifier.fillMaxWidth().semantics { contentDescription = "Search apps" },
            )
        }
    }
}
