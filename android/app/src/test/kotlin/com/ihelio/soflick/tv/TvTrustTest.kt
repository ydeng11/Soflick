package com.ihelio.soflick.tv

import okhttp3.tls.HeldCertificate
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.security.MessageDigest
import java.security.cert.CertificateException
import kotlin.concurrent.thread

class TvTrustTest {
    @Test fun firstCertificateIsHeldForTheAttemptAndSharedWithThePointerSocket() {
        val trust = TvTrust("10.0.0.8", null)
        assertNull(trust.fingerprint)
        assertTrue(trust.accepts("first", "10.0.0.8", 3001))
        assertEquals("first", trust.fingerprint)
        assertTrue(trust.accepts("first", "10.0.0.8", 3001))
        assertFalse("A pointer connection must not silently establish another first-use pin", trust.accepts("different-pointer", "10.0.0.8", 3001))
        assertEquals("first", trust.fingerprint)
    }

    @Test fun savedCertificateMustMatchBeforeAnyPairingKeyCanBeSent() {
        val trust = TvTrust("10.0.0.8", "saved")
        assertFalse(trust.accepts("changed", "10.0.0.8", 3001))
        assertNull("A rejected certificate must not become the candidate for persistence", trust.fingerprint)
        assertEquals("The model shows this digest for the user to verify", "changed", trust.changed)
        assertTrue(trust.accepts("saved", "10.0.0.8", 3001))
        assertEquals("saved", trust.fingerprint)
    }

    @Test fun firstUseTrustIsRestrictedToTheSelectedTvAndTlsPort() {
        val trust = TvTrust("10.0.0.8", null)
        assertFalse(trust.accepts("first", "10.0.0.7", 3001))
        assertFalse(trust.accepts("first", "10.0.0.8", 3000))
        assertNull(trust.fingerprint)
        assertNull("Another host is not a changed certificate, just not this TV", trust.changed)
        assertTrue(trust.accepts("first", "10.0.0.8", 3001))
    }

    @Test fun concurrentFirstConnectionsChooseOneCertificateForTheWholeAttempt() {
        val trust = TvTrust("10.0.0.8", null)
        val workers = (0 until 8).map { index -> thread { repeat(100) { trust.accepts(if ((index + it) % 2 == 0) "one" else "two", "10.0.0.8", 3001) } } }
        workers.forEach { it.join() }
        val chosen = trust.fingerprint!!
        assertTrue(trust.accepts(chosen, "10.0.0.8", 3001))
        assertFalse(trust.accepts(if (chosen == "one") "two" else "one", "10.0.0.8", 3001))
    }

    @Test fun theHandshakePinsTheLeafSha256InColonSeparatedUppercaseHex() {
        val certificate = HeldCertificate.Builder().commonName("lg-tv").build().certificate
        val expected = MessageDigest.getInstance("SHA-256").digest(certificate.encoded).joinToString(":") { "%02X".format(it.toInt() and 0xFF) }
        val first = TvTrust("10.0.0.8", null)
        first.checkServerTrusted(arrayOf(certificate), "RSA")
        assertEquals("Same format the iOS app saved, so a pin is comparable across platforms", expected, first.fingerprint)

        val pinned = TvTrust("10.0.0.8", expected)
        pinned.checkServerTrusted(arrayOf(certificate), "RSA")

        val other = HeldCertificate.Builder().commonName("impostor").build().certificate
        try {
            pinned.checkServerTrusted(arrayOf(other), "RSA")
            fail("A different certificate must not pass a pin")
        } catch (e: CertificateException) {
            assertNotNull(pinned.changed)
        }
    }
}
