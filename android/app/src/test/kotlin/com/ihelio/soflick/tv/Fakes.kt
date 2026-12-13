package com.ihelio.soflick.tv

import com.ihelio.soflick.core.TvEndpoint
import com.ihelio.soflick.core.WakePacket
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.channels.ClosedReceiveChannelException
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runCurrent
import org.json.JSONObject
import java.io.IOException

class FakeSocket(val url: String) : TvSocket {
    val sent = mutableListOf<String>()
    var closed = false
    var onSend: (String) -> Unit = {}
    private val incoming = Channel<String>(Channel.UNLIMITED)

    fun push(json: String) { incoming.trySend(json) }
    fun frames() = sent.map { JSONObject(it) }
    fun requests(uriSuffix: String) = frames().filter { it.optString("uri").endsWith(uriSuffix) }

    override suspend fun send(text: String) {
        if (closed) throw IOException("closed")
        sent += text
        onSend(text)
    }
    override suspend fun receive(): String = try { incoming.receive() } catch (e: ClosedReceiveChannelException) { throw IOException("closed") }
    override fun close() { closed = true; incoming.close() }
}

/** Plays the TV: pins a certificate like the real handshake, answers registration, and hands out a pointer socket. */
class FakeTransport : TvTransport {
    val sockets = mutableListOf<FakeSocket>()
    val urls get() = sockets.map { it.url }
    var connectAttempts = 0
    var digest = "AA:BB:CC"
    var failure: IOException? = null
    var pairsAutomatically = true

    val control get() = sockets.first { !it.url.contains("/resources/") }
    val pointer get() = sockets.first { it.url.contains("/resources/") }

    override suspend fun connect(url: String, trust: TvTrust): TvSocket {
        connectAttempts++
        failure?.let { throw it }
        if (!trust.accepts(digest, trust.host, 3001)) throw IOException("certificate does not match the pin")
        val socket = FakeSocket(url)
        sockets += socket
        if (pairsAutomatically && !url.contains("/resources/")) {
            socket.onSend = { text ->
                val message = JSONObject(text)
                when {
                    message.optString("type") == "register" -> socket.push("""{"id":"register_0","type":"registered","payload":{"client-key":"new-key"}}""")
                    message.optString("id") == "pointer" ->
                        socket.push("""{"id":"pointer","type":"response","payload":{"socketPath":"wss://${trust.host}:3001/resources/pointer"}}""")
                }
            }
        }
        return socket
    }
}

class Rig(
    scope: CoroutineScope,
    demo: Boolean = false,
    prepare: (InMemorySettings) -> Unit = {},
    val settings: InMemorySettings = InMemorySettings().also(prepare),
    val secrets: InMemorySecretStore = InMemorySecretStore(),
    val transport: FakeTransport = FakeTransport(),
    wake: suspend (TvEndpoint, WakePacket) -> Unit = { _, _ -> },
    val wakes: MutableList<Pair<String, List<Byte>>> = mutableListOf(),
) {
    val model = RemoteModel(demo, settings, secrets, transport, { tv, packet -> wakes += tv.host to packet.data.toList(); wake(tv, packet) }, scope)

    /** Same preferences and secrets, as after the app is relaunched. */
    fun relaunch(scope: CoroutineScope, wake: suspend (TvEndpoint, WakePacket) -> Unit = { _, _ -> }) =
        Rig(scope, model.demo, settings = settings, secrets = secrets, transport = transport, wake = wake, wakes = wakes)
}

const val HOST = "192.168.1.17"

/** A paired, ready connection with the TV's own replies still to come. */
fun TestScope.connected(): Rig {
    val rig = Rig(backgroundScope, prepare = { it.putString("tvHost", HOST) })
    rig.model.didBecomeActive()
    runCurrent()
    check(rig.model.ready) { "expected a ready connection, got ${rig.model.status}" }
    return rig
}

fun FakeSocket.reply(id: String, payload: String = """{"returnValue":true}""") = push("""{"id":"$id","type":"response","payload":$payload}""")
fun FakeSocket.lastId(uriSuffix: String) = requests(uriSuffix).last().getString("id")
