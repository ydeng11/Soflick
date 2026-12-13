package com.ihelio.soflick.tv

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import com.ihelio.soflick.core.RemoteException
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Pairing keys and pinned certificates; accounts are "pairing:<host>" and "certificate:<host>". */
interface SecretStore {
    fun read(account: String): String?
    @Throws(RemoteException::class) fun save(value: String, account: String)
}

/** The AES key never leaves the Android Keystore; only ciphertext reaches the app's preferences file. */
class KeystoreSecretStore(context: Context) : SecretStore {
    private val prefs = context.getSharedPreferences("soflick-secrets", Context.MODE_PRIVATE)

    private fun key(): SecretKey {
        val store = KeyStore.getInstance(PROVIDER).apply { load(null) }
        (store.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, PROVIDER)
        generator.init(
            KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build(),
        )
        return generator.generateKey()
    }

    override fun read(account: String): String? = try {
        val bytes = Base64.decode(prefs.getString(account, null) ?: return null, Base64.NO_WRAP)
        val cipher = Cipher.getInstance(TRANSFORM)
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(TAG_BITS, bytes, 0, IV_BYTES))
        String(cipher.doFinal(bytes, IV_BYTES, bytes.size - IV_BYTES), Charsets.UTF_8)
    } catch (e: Exception) {
        // An unreadable secret reads as absent, so the TV simply pairs again.
        null
    }

    override fun save(value: String, account: String) {
        val saved = try {
            val cipher = Cipher.getInstance(TRANSFORM)
            cipher.init(Cipher.ENCRYPT_MODE, key())
            val sealed = cipher.iv + cipher.doFinal(value.toByteArray(Charsets.UTF_8))
            prefs.edit().putString(account, Base64.encodeToString(sealed, Base64.NO_WRAP)).commit()
        } catch (e: Exception) {
            false
        }
        if (!saved) throw RemoteException("Could not save TV credentials to this phone’s secure storage.")
    }

    private companion object {
        const val PROVIDER = "AndroidKeyStore"
        const val ALIAS = "soflick-secrets"
        const val TRANSFORM = "AES/GCM/NoPadding"
        const val IV_BYTES = 12
        const val TAG_BITS = 128
    }
}

/** Backs demo mode and the tests, which must leave nothing on the phone. */
class InMemorySecretStore : SecretStore {
    val values = HashMap<String, String>()
    override fun read(account: String) = values[account]
    override fun save(value: String, account: String) { values[account] = value }
}
