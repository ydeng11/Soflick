package com.ihelio.soflick.tv

import com.ihelio.soflick.core.TvEndpoint
import java.security.MessageDigest
import java.security.cert.CertificateException
import java.security.cert.X509Certificate
import javax.net.ssl.X509TrustManager

/**
 * LG TVs present self-signed certificates, so trust is a SHA-256 pin of the leaf, bound to one host and
 * port 3001. First-use trust lasts for one pairing attempt; only registration persists its pin.
 */
class TvTrust(val host: String, val pin: String?) : X509TrustManager {
    private val lock = Any()
    private var observed: String? = null

    /** The digest of a certificate that failed the pin. The model reads it in its failure path, so no callback races the socket error. */
    @Volatile var changed: String? = null
        private set

    val fingerprint: String? get() = synchronized(lock) { observed }

    fun accepts(digest: String, host: String, port: Int): Boolean {
        if (host != this.host || port != TvEndpoint.PORT) return false
        return synchronized(lock) {
            val expected = pin ?: observed
            if (expected != null && expected != digest) {
                changed = digest
                false
            } else {
                observed = digest
                true
            }
        }
    }

    override fun checkServerTrusted(chain: Array<out X509Certificate>?, authType: String?) {
        val leaf = chain?.firstOrNull() ?: throw CertificateException("The TV sent no certificate.")
        val digest = MessageDigest.getInstance("SHA-256").digest(leaf.encoded).joinToString(":") { "%02X".format(it.toInt() and 0xFF) }
        if (!accepts(digest, host, TvEndpoint.PORT)) throw CertificateException("The TV certificate does not match the one pinned for $host.")
    }

    override fun checkClientTrusted(chain: Array<out X509Certificate>?, authType: String?) = throw CertificateException("Client certificates are not used.")

    override fun getAcceptedIssuers(): Array<X509Certificate> = emptyArray()
}
