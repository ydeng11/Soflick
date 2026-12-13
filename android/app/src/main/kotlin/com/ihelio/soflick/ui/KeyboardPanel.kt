package com.ihelio.soflick.ui

import android.os.LocaleList
import android.content.Context
import android.view.inputmethod.InputMethodManager
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Cancel
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.unit.dp
import com.ihelio.soflick.core.Ime
import com.ihelio.soflick.tv.RemoteModel

@Composable
fun KeyboardPanel(model: RemoteModel, sessionId: String?, onCancel: () -> Unit) {
    val keyboard = model.keyboard
    // Closing is tied to the panel leaving the screen, so a sheet opening over it also ends the session.
    DisposableEffect(sessionId) {
        onDispose { if (sessionId != null && keyboard.session?.id == sessionId) model.closeLiveKeyboard() }
    }
    Column(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(Palette.KeyboardPanel).padding(12.dp).testTag("tvKeyboardPanel"),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text("Cancel", style = Type.Subheadline, color = Palette.Cyan, modifier = Modifier.plainButton(onClick = onCancel).padding(vertical = 4.dp))
            Box(Modifier.weight(1f))
            if (keyboard.enterPending) {
                CircularProgressIndicator(
                    Modifier.size(18.dp).semantics { contentDescription = "Finishing typing" }, color = Palette.Secondary, strokeWidth = 2.dp,
                )
            }
        }
        Composer(
            sessionId = sessionId,
            draft = keyboard.draft,
            enabled = sessionId != null && !keyboard.enterPending && keyboard.error == null,
            onChange = { text, marked -> if (sessionId != null && keyboard.session?.id == sessionId) model.updateLiveText(text, marked) },
            onSubmit = { if (sessionId != null && keyboard.session?.id == sessionId) model.submitLiveText() },
        )
        if (sessionId == null) {
            Text(keyboard.status, style = Type.Caption, color = Palette.Secondary, modifier = Modifier.testTag("liveKeyboardStatus"))
        }
        keyboard.error?.let { Text(it, style = Type.Caption, color = Palette.Red, modifier = Modifier.testTag("liveKeyboardError")) }
    }
}

/**
 * The text field the TV mirrors. On iOS an unfinished Pinyin syllable is "marked text"; here a composition
 * counts as pre-edit only for a language that has such a step (see [Ime]), because Android keyboards also
 * mark ordinary words they are still autocorrecting and those must keep streaming.
 */
@Composable
private fun Composer(sessionId: String?, draft: String, enabled: Boolean, onChange: (String, Boolean) -> Unit, onSubmit: () -> Unit) {
    val context = LocalContext.current
    val focus = remember { FocusRequester() }
    val keyboardController = LocalSoftwareKeyboardController.current
    var field by remember(sessionId) { mutableStateOf(TextFieldValue("")) }

    @Suppress("DEPRECATION")
    fun languageTag(): String? {
        val subtype = context.getSystemService(Context.INPUT_METHOD_SERVICE).let { it as InputMethodManager }.currentInputMethodSubtype ?: return null
        return subtype.languageTag.takeIf { it.isNotBlank() } ?: subtype.locale.takeIf { it.isNotBlank() }
    }

    // A fresh session starts empty; this also follows the model when it resets the draft under the field.
    LaunchedEffect(draft) {
        if (field.composition == null && field.text != draft) field = TextFieldValue(draft)
    }
    LaunchedEffect(sessionId) {
        if (sessionId != null) { focus.requestFocus(); keyboardController?.show() }
    }

    fun go() {
        // Go on a half-typed Pinyin syllable would send the Latin letters, so it is refused as on iOS.
        if (Ime.refusesSubmit(field.composition != null, languageTag())) return
        onChange(field.text, false)
        onSubmit()
    }

    Row(
        Modifier.fillMaxWidth().height(40.dp).clip(RoundedCornerShape(10.dp)).background(Color(0x3D767680)).padding(horizontal = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.weight(1f)) {
            if (field.text.isEmpty()) Text("Type to replace TV text", style = Type.Body, color = Palette.Tertiary, maxLines = 1)
            BasicTextField(
                value = field,
                onValueChange = { next ->
                    field = next
                    val marked = Ime.isPreEdit(next.composition != null, languageTag(), LocaleList.getDefault().toLanguageTags().split(','))
                    onChange(if (marked) "" else next.text, marked)
                },
                enabled = enabled,
                singleLine = true,
                textStyle = Type.Body.copy(color = Color.White),
                cursorBrush = SolidColor(Palette.Teal),
                keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.None, autoCorrectEnabled = true, imeAction = ImeAction.Go),
                keyboardActions = KeyboardActions(onGo = { go() }),
                modifier = Modifier.fillMaxWidth().focusRequester(focus).semantics { contentDescription = "Text composer" },
            )
        }
        if (field.text.isNotEmpty() && enabled) {
            Icon(
                Icons.Filled.Cancel, "Clear text", tint = Palette.Secondary,
                modifier = Modifier.size(22.dp).plainButton(onClick = { field = TextFieldValue(""); onChange("", false) }),
            )
        }
    }
}
