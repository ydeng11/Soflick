package com.ihelio.soflick.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.ihelio.soflick.core.TvEndpoint
import com.ihelio.soflick.core.WakePacket
import com.ihelio.soflick.tv.RemoteModel

@Composable
fun ConnectionSheet(model: RemoteModel, onDone: () -> Unit) {
    var showingMACHelp by remember { mutableStateOf(false) }
    val hostLocked = model.connecting || model.ready || model.certificate != null

    SheetScaffold(title = "Connection", onDone = onDone) {
        SectionHeader("TV on your Wi-Fi")
        CellRow(RowPosition.First, minHeight = 52.dp) {
            Field(model.host, { model.host = it }, "TV IP address", enabled = !hostLocked, keyboard = KeyboardOptions(keyboardType = KeyboardType.Decimal, autoCorrectEnabled = false), tag = "hostField")
        }
        CellRow(RowPosition.Middle, Modifier.padding(vertical = 14.dp), minHeight = 0.dp) { Text(model.status, style = Type.Footnote) }
        val actionPosition = if (model.ready) RowPosition.Middle else RowPosition.Last
        if (hostLocked) LinkRow("Disconnect", actionPosition, onClick = model::disconnect) else LinkRow("Connect to TV", actionPosition, onClick = model::connect)
        if (model.ready) LinkRow("Pair again for input access", RowPosition.Last, onClick = model::pairAgain)

        model.certificate?.let { certificate ->
            SectionHeader("TV certificate changed")
            CellRow(RowPosition.First, Modifier.padding(vertical = 14.dp), minHeight = 0.dp) {
                Text("This certificate differs from the one used for this TV connection. Verify the TV address on your trusted home Wi-Fi before approving it. Then approve pairing on the TV. The new certificate is saved only after pairing succeeds.")
            }
            CellRow(RowPosition.Middle, Modifier.padding(vertical = 14.dp), minHeight = 0.dp) { Text(model.host, style = Type.Headline) }
            CellRow(RowPosition.Middle, Modifier.padding(vertical = 14.dp), minHeight = 0.dp) {
                Text(certificate, style = Type.Caption2.copy(fontFamily = FontFamily.Monospace), modifier = Modifier.testTag("certificateDigest"))
            }
            LinkRow("Approve certificate and pair again", RowPosition.Last, onClick = model::approveCertificate)
        }

        if (!model.demo) {
            SectionHeader("Wake-on-LAN")
            val validHost = TvEndpoint.parseOrNull(model.host) != null
            CellRow(RowPosition.First, minHeight = 52.dp) {
                Text("TV MAC address", style = Type.Subheadline, modifier = Modifier.weight(1f))
                Box(Modifier.size(44.dp).plainButton(label = "About TV MAC address", onClick = { showingMACHelp = true }), contentAlignment = Alignment.Center) {
                    Icon(Icons.Outlined.Info, null, tint = Palette.Link, modifier = Modifier.size(22.dp))
                }
            }
            // Rows under the field appear only when they have something to say; the last one closes the group.
            val invalid = model.wakeMAC.isNotEmpty() && WakePacket.parse(model.wakeMAC) == null
            val below = mutableListOf<@Composable (RowPosition) -> Unit>()
            if (model.hasWakeOverride) {
                below += { LinkRow("Use automatic detection", it, onClick = model::useDiscoveredWakeAddresses) }
            } else if (model.discoveredWakeMACs.size > 1) {
                below += { position ->
                    CellRow(position, Modifier.padding(vertical = 14.dp), minHeight = 0.dp) {
                        Text("Also detected: " + model.discoveredWakeMACs.drop(1).joinToString(", "), style = Type.Footnote)
                    }
                }
            }
            if (invalid) {
                below += { position ->
                    CellRow(position, Modifier.padding(vertical = 14.dp), minHeight = 0.dp) {
                        Text("Enter the six pairs from the TV’s MAC address, such as 02:11:22:33:44:55.", style = Type.Footnote)
                    }
                }
            }
            CellRow(if (below.isEmpty()) RowPosition.Last else RowPosition.Middle, minHeight = 52.dp) {
                Field(
                    model.wakeMAC, { model.wakeMAC = it }, "Enter MAC address", enabled = validHost, label = "TV MAC address", mono = true, tag = "macField",
                    keyboard = KeyboardOptions(keyboardType = KeyboardType.Ascii, capitalization = KeyboardCapitalization.Characters, autoCorrectEnabled = false),
                )
            }
            below.forEachIndexed { index, row -> row(if (index == below.lastIndex) RowPosition.Last else RowPosition.Middle) }
        }
        if (model.notice.isNotEmpty()) NoteRow(model.notice)
        NoteRow("Pair only when other TV testing is finished. An awaiting-approval status does not prove the TV displayed a dialog. This app never renews Developer Mode or modifies installed apps.")
        Spacer(Modifier.height(32.dp))
    }

    if (showingMACHelp) MacHelp { showingMACHelp = false }
}

@Composable
private fun LinkRow(text: String, position: RowPosition, onClick: () -> Unit) {
    CellRow(position) {
        Text(text, color = Palette.Link, modifier = Modifier.fillMaxWidth().plainButton(onClick = onClick).padding(vertical = 14.dp))
    }
}

@Composable
private fun Field(
    value: String, onChange: (String) -> Unit, placeholder: String, enabled: Boolean, keyboard: KeyboardOptions,
    label: String = placeholder, mono: Boolean = false, tag: String,
) {
    Box(Modifier.fillMaxWidth()) {
        if (value.isEmpty()) Text(placeholder, color = Palette.Tertiary, style = if (mono) Type.Body.copy(fontFamily = FontFamily.Monospace) else Type.Body)
        BasicTextField(
            value = value, onValueChange = onChange, enabled = enabled, singleLine = true, keyboardOptions = keyboard,
            textStyle = Type.Body.copy(color = if (enabled) Color.White else Palette.Secondary, fontFamily = if (mono) FontFamily.Monospace else FontFamily.Default),
            cursorBrush = SolidColor(Palette.Link),
            modifier = Modifier.fillMaxWidth().testTag(tag).semantics { contentDescription = label },
        )
    }
}

/** The explanation stays out of the way until asked for, in a small card over the sheet. */
@Composable
private fun MacHelp(onClose: () -> Unit) {
    SoflickDialog(onClose) {
        Box(Modifier.matchParentSize().background(Palette.Scrim).plainButton(onClick = onClose))
        Column(
            Modifier.align(Alignment.Center).widthIn(max = 320.dp).padding(24.dp).clip(RoundedCornerShape(20.dp)).background(Palette.Cell).padding(20.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Text(
                "The MAC address identifies the TV’s network adapter so Soflick can wake it. Enable TV On With Mobile on the TV, then connect once to save the address. If the field stays empty, pair again or enter the address from the TV’s network settings. Clear it to turn off wake.",
                style = Type.Callout,
            )
            Text("Close help", color = Palette.Link, modifier = Modifier.plainButton(onClick = onClose).padding(vertical = 8.dp))
        }
    }
}
