package com.ihelio.soflick.tv

import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.tls.HandshakeCertificates
import okhttp3.tls.HeldCertificate
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Test
import java.io.IOException
import java.security.MessageDigest

/** A real TLS WebSocket on loopback; nothing here touches a TV. */
class OkHttpTransportTest {
    private lateinit var server: MockWebServer
    private lateinit var certificate: HeldCertificate
    private val digest get() = MessageDigest.getInstance("SHA-256").digest(certificate.certificate.encoded).joinToString(":") { "%02X".format(it.toInt() and 0xFF) }
    private val received = java.util.concurrent.LinkedBlockingQueue<String>()
    private val upgrade = java.util.concurrent.LinkedBlockingQueue<okhttp3.Headers>()

    @Before fun start() {
        certificate = HeldCertificate.Builder().commonName("localhost").addSubjectAlternativeName("127.0.0.1").build()
        val serverTls = HandshakeCertificates.Builder().heldCertificate(certificate).build()
        server = MockWebServer()
        server.useHttps(serverTls.sslSocketFactory(), false)
        server.enqueue(MockResponse().withWebSocketUpgrade(object : WebSocketListener() {
            override fun onOpen(webSocket: WebSocket, response: Response) {
                webSocket.send("first"); webSocket.send("second"); webSocket.send("third")
            }
            override fun onMessage(webSocket: WebSocket, text: String) { received += text }
            override fun onClosing(webSocket: WebSocket, code: Int, reason: String) { webSocket.close(1000, null) }
        }))
        server.start()
    }

    @After fun stop() { server.shutdown() }

    private fun url() = "wss://127.0.0.1:${server.port}/"

    @Test fun framesArriveInOrderAndTheExtensionsHeaderIsNeverOffered() = runBlocking {
        val socket = withTimeout(10_000) { OkHttpTransport().connect(url(), TvTrust("127.0.0.1", digest)) }
        assertEquals(listOf("first", "second", "third"), List(3) { withTimeout(5_000) { socket.receive() } })
        socket.send("hello")
        assertEquals("hello", received.poll(5, java.util.concurrent.TimeUnit.SECONDS))
        val headers = server.takeRequest().headers
        // Some TV firmware answers permessage-deflate with a stream it cannot decode.
        assertNull(headers["Sec-WebSocket-Extensions"])
        assertEquals("websocket", headers["Upgrade"])
        socket.close()
    }

    @Test fun aCertificateThatFailsThePinNeverConnectsAndRecordsItsDigest() = runBlocking {
        val trust = TvTrust("127.0.0.1", "00:11")
        try {
            withTimeout(10_000) { OkHttpTransport().connect(url(), trust) }
            fail("The pin must be enforced")
        } catch (e: IOException) {
            assertEquals("The model needs the digest the TV presented to show it", digest, trust.changed)
        }
    }

    @Test fun firstUseTrustAcceptsTheCertificateAndRemembersIt() = runBlocking {
        val trust = TvTrust("127.0.0.1", null)
        val socket = withTimeout(10_000) { OkHttpTransport().connect(url(), trust) }
        assertEquals(digest, trust.fingerprint)
        assertTrue(trust.changed == null)
        socket.close()
    }

    @Test fun aServerClosingTheSocketEndsReceiveWithAnIoExceptionSoTheModelRetries() = runBlocking {
        server.shutdown()
        server = MockWebServer()
        server.useHttps(HandshakeCertificates.Builder().heldCertificate(certificate).build().sslSocketFactory(), false)
        server.enqueue(MockResponse().withWebSocketUpgrade(object : WebSocketListener() {
            override fun onOpen(webSocket: WebSocket, response: Response) { webSocket.close(1000, "bye") }
        }))
        server.start()
        val socket = withTimeout(10_000) { OkHttpTransport().connect(url(), TvTrust("127.0.0.1", digest)) }
        try {
            withTimeout(5_000) { socket.receive() }
            fail("Expected the close to surface")
        } catch (e: IOException) {
            // retryable by design
        }
    }
}
