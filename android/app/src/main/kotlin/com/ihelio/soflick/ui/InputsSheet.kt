package com.ihelio.soflick.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.ihelio.soflick.tv.RemoteModel

@Composable
fun InputsSheet(model: RemoteModel, onDone: () -> Unit) {
    SheetScaffold(
        title = "Inputs", onDone = onDone,
        leading = {
            Text(
                "Refresh", style = Type.Headline,
                modifier = Modifier.sheetPill()
                    .plainButton(enabled = !model.inputsLoading && model.remoteControlsEnabled, onClick = { model.performRemoteAction { model.refreshInputs() } })
                    .padding(horizontal = 18.dp, vertical = 11.dp),
            )
        },
    ) {
        Box(Modifier.padding(top = 16.dp))
        if (model.wakeNotice.isNotEmpty()) NoteRow(model.wakeNotice)
        if (model.inputsLoading) {
            Row(Modifier.padding(top = 16.dp, start = 20.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                CircularProgressIndicator(Modifier.size(18.dp), color = Palette.Secondary, strokeWidth = 2.dp)
                Text("Loading inputs…", color = Palette.Secondary)
            }
        }
        model.inputsError?.let { NoteRow(it) }
        if (model.inputs.isEmpty() && !model.inputsLoading) NoteRow("No inputs available. Try Refresh.")
        Box(Modifier.padding(top = 16.dp))
        model.inputs.forEachIndexed { index, input ->
            CellRow(
                positionOf(index, model.inputs.size),
                Modifier.plainButton(
                    enabled = model.remoteControlsEnabled, tag = "input-" + input.id,
                    onClick = { model.performRemoteAction { model.switchInput(input); onDone() } },
                ),
            ) {
                Box(Modifier.size(30.dp), contentAlignment = Alignment.Center) {
                    Icon(SoflickIcons.Cable, null, tint = Palette.Link, modifier = Modifier.size(22.dp))
                }
                Text(input.title, color = Palette.Link, modifier = Modifier.weight(1f).padding(start = 10.dp))
                Text(if (input.connected) "Connected" else "Not connected", style = Type.Caption, color = Palette.Link.copy(alpha = 0.55f))
            }
        }
    }
}
