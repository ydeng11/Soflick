package com.ihelio.soflick.tv

import android.net.Network
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.channels.Channel
import okhttp3.ConnectionSpec
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import java.io.IOException
import java.util.concurrent.TimeUnit
import javax.net.ssl.SSLContext
import javax.net.ssl.TrustManager

/** One open WebSocket. Both calls throw IOException once it is closed or failed, which the model treats as retryable. */
interface TvSocket {
    suspend fun send(text: String)
    suspend fun receive(): String
    fun close()
}

fun interface TvTransport {
    /** Returns once the socket is open. A certificate that fails the pin surfaces as an IOException, with the digest on `trust.changed`. */
    suspend fun connect(url: String, trust: TvTrust): TvSocket
}

/** [route] picks the network for a TV address; null leaves the choice to Android. */
class OkHttpTransport(private val route: (String) -> Network? = { null }) : TvTransport {
    // No timeouts: the model's own 40 s attempt timeout decides, as on iOS, and a TV in standby may answer slowly.
    private val base = OkHttpClient.Builder()
        .connectTimeout(0, TimeUnit.MILLISECONDS)
        .readTimeout(0, TimeUnit.MILLISECONDS)
        .writeTimeout(0, TimeUnit.MILLISECONDS)
        .callTimeout(0, TimeUnit.MILLISECONDS)
        .connectionSpecs(listOf(ConnectionSpec.MODERN_TLS, ConnectionSpec.COMPATIBLE_TLS))
        // OkHttp offers permessage-deflate on every upgrade; some TV firmware answers it with a broken stream.
        .addInterceptor { chain -> chain.proceed(chain.request().newBuilder().removeHeader("Sec-WebSocket-Extensions").build()) }
        .build()

    override suspend fun connect(url: String, trust: TvTrust): TvSocket {
        val tls = SSLContext.getInstance("TLS").apply { init(null, arrayOf<TrustManager>(trust), null) }
        val client = base.newBuilder()
            .sslSocketFactory(tls.socketFactory, trust)
            .hostnameVerifier { host, _ -> host == trust.host }
            .apply { route(trust.host)?.let { socketFactory(it.socketFactory) } }
            .build()
        val socket = OkHttpSocket()
        val webSocket = client.newWebSocket(Request.Builder().url(url).build(), socket.listener)
        socket.attach(webSocket)
        try {
            socket.opened.await()
        } catch (e: CancellationException) {
            webSocket.cancel()
            throw e
        }
        return socket
    }
}

private class OkHttpSocket : TvSocket {
    private lateinit var webSocket: WebSocket
    val opened = CompletableDeferred<Unit>()
    // Unlimited, so frames reach the model in the order the TV sent them and none is dropped under load.
    private val frames = Channel<String>(Channel.UNLIMITED)

    fun attach(socket: WebSocket) { webSocket = socket }

    val listener = object : WebSocketListener() {
        override fun onOpen(webSocket: WebSocket, response: Response) { opened.complete(Unit) }
        override fun onMessage(webSocket: WebSocket, text: String) { frames.trySend(text) }
        override fun onMessage(webSocket: WebSocket, bytes: okio.ByteString) { frames.trySend(bytes.utf8()) }
        override fun onClosing(webSocket: WebSocket, code: Int, reason: String) {
            webSocket.close(1000, null)
            end(IOException("The TV closed the connection."))
        }
        override fun onClosed(webSocket: WebSocket, code: Int, reason: String) { end(IOException("The TV closed the connection.")) }
        override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) { end(t as? IOException ?: IOException(t.message, t)) }
    }

    private fun end(cause: IOException) {
        opened.completeExceptionally(cause)
        frames.close(cause)
    }

    override suspend fun send(text: String) {
        if (!webSocket.send(text)) throw IOException("The TV connection is closed.")
    }

    override suspend fun receive(): String = frames.receive()

    override fun close() {
        webSocket.close(1001, null)
        end(IOException("The connection was closed."))
    }
}
