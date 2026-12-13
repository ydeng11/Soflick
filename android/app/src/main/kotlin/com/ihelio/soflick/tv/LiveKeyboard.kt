package com.ihelio.soflick.tv

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.ihelio.soflick.core.LiveFieldOperation
import com.ihelio.soflick.core.LiveFieldSync
import com.ihelio.soflick.core.RemoteException
import com.ihelio.soflick.core.bool
import com.ihelio.soflick.core.obj
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import org.json.JSONObject
import java.util.UUID

class KeyboardSession(val id: String = UUID.randomUUID().toString())

/** What the keyboard needs from the connection that owns it. */
internal interface KeyboardLink {
    val ready: Boolean
    fun say(notice: String)
    suspend fun send(uri: String, payload: Map<String, Any?>, id: String)
    fun forget(id: String)
}

/**
 * Live typing into the TV's focused field. Owns the phone's draft, what the TV was last told, and the one
 * edit in flight, because those change together and nothing else may touch them.
 */
class LiveKeyboard internal constructor(
    private val scope: CoroutineScope,
    private val demo: Boolean,
    private val link: KeyboardLink,
) {
    var session by mutableStateOf<KeyboardSession?>(null); private set
    var draft by mutableStateOf(""); private set
    var composing by mutableStateOf(false); private set
    var enterPending by mutableStateOf(false); private set
    var error by mutableStateOf<String?>(null); private set
    var status by mutableStateOf("Open a text field on the TV for automatic typing."); private set

    private var focused = false
    private var sync = LiveFieldSync()
    private var worker: Job? = null
    private var reply: Pair<String, CompletableDeferred<Unit>>? = null
    private var replyTimeout: Job? = null

    internal fun awaitStatus() { status = "Waiting for the TV keyboard status…" }

    fun applyStatus(payload: JSONObject) {
        if (!link.ready) return
        val focus = payload.obj("currentWidget")?.bool("focus") ?: return
        val newField = focus && (!focused || payload.bool("focusChanged") == true)
        focused = focus
        if (newField) {
            begin()
        } else if (!focus) {
            if (session != null) close()
            status = "Waiting for a text field on the TV. Custom on-screen keyboards may not report a text field."
        }
    }

    internal fun focusRejected() {
        focused = false
        if (session != null) close()
        status = "The TV did not enable keyboard detection. Open Connection and choose Pair again for input access."
    }

    /** The connection or the foreground app changed: whatever focus the TV reported no longer holds. */
    internal fun reset() { close(); focused = false }

    /** True while the TV has reported a focused field the phone is not typing into, so OK reopens typing instead of selecting. */
    internal val canResume: Boolean get() = focused && session == null

    fun open() {
        if (!link.ready) return
        if (demo) focused = true
        if (focused && session == null) begin()
    }

    private fun begin() {
        close()
        session = KeyboardSession()
        status = "Typing into the focused TV field."
    }

    fun close() {
        session = null
        worker?.cancel(); worker = null
        reply?.let { finishReply(it.first, CancellationException("The keyboard closed.")) }
        draft = ""; sync = LiveFieldSync(); composing = false
        enterPending = false; error = null
        status = "Refocus a text field on the TV for automatic typing."
    }

    /** `marked` is a pre-edit buffer the TV must not see; the draft keeps the last committed text. */
    fun update(text: String, marked: Boolean) {
        if (session == null || error != null || enterPending) return
        composing = marked
        if (marked) return
        draft = text
        flush()
    }

    fun submit() {
        if (session == null || composing || enterPending || error != null) return
        enterPending = true
        flush()
    }

    private fun active(target: KeyboardSession) = link.ready && session?.id == target.id && focused

    private fun flush() {
        if (worker != null || composing || error != null) return
        val target = session ?: return
        if (demo) {
            sync = sync.confirm(draft)
            if (enterPending) { link.say("Demo: text confirmed"); close() }
            return
        }
        worker = scope.launch {
            try {
                while (active(target) && !composing) {
                    currentCoroutineContext().ensureActive()
                    val sending = draft
                    val operations = sync.operations(sending)
                    if (operations.isNotEmpty()) {
                        for (operation in operations) {
                            when (operation) {
                                is LiveFieldOperation.ReplaceAll -> send("insertText", mapOf("text" to operation.text, "replace" to true), target)
                                is LiveFieldOperation.Delete -> send("deleteCharacters", mapOf("count" to operation.count), target)
                                is LiveFieldOperation.Insert -> send("insertText", mapOf("text" to operation.text, "replace" to false), target)
                            }
                        }
                        if (!active(target)) return@launch
                        // Only now does the TV hold this text, so a lost reply never advances the baseline.
                        sync = sync.confirm(sending)
                        continue
                    }
                    if (enterPending) {
                        send("sendEnterKey", emptyMap(), target)
                        if (session?.id == target.id) close()
                    }
                    return@launch
                }
            } catch (e: CancellationException) {
                // The session ended; the new state is already in place.
            } catch (e: Exception) {
                if (session?.id != target.id) return@launch
                error = "Text sync stopped. Check the TV field, then close this window and refocus the field before typing again. ${e.message ?: ""}"
                enterPending = false
            } finally {
                if (session?.id == target.id) worker = null
            }
        }
    }

    // One edit at a time, each waiting for the TV's reply: an unacknowledged edit is never retried, because it may have landed.
    private suspend fun send(action: String, payload: Map<String, Any?>, target: KeyboardSession) {
        currentCoroutineContext().ensureActive()
        if (!active(target)) throw CancellationException("The keyboard closed.")
        val id = "typing-" + UUID.randomUUID()
        val answered = CompletableDeferred<Unit>()
        reply = id to answered
        replyTimeout = scope.launch {
            delay(8_000)
            finishReply(id, RemoteException("The TV did not acknowledge the edit. It will not be retried."))
        }
        try {
            link.send("com.webos.service.ime/$action", payload, id)
        } catch (e: Exception) {
            finishReply(id, e)
        }
        answered.await()
    }

    internal fun finishReply(id: String, error: Throwable?) {
        val current = reply ?: return
        if (current.first != id) return
        reply = null
        replyTimeout?.cancel(); replyTimeout = null
        link.forget(id)
        if (error != null) current.second.completeExceptionally(error) else current.second.complete(Unit)
    }
}
