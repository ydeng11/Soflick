package com.ihelio.soflick

import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.ihelio.soflick.tv.KeystoreSecretStore
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class BrandingTest {
    private val context = ApplicationProvider.getApplicationContext<android.content.Context>()

    @Test fun theAppIsSoflickNotAPlaceholder() {
        assertEquals("com.ihelio.soflick", context.packageName)
        assertEquals("Soflick", context.packageManager.getApplicationLabel(context.applicationInfo).toString())
    }

    @Test fun secretsSurviveARoundTripThroughTheKeystoreAndStayPerAccount() {
        val store = KeystoreSecretStore(context)
        val account = "test-" + System.nanoTime()
        assertNull(store.read(account))
        store.save("client-key-123", account)
        assertEquals("client-key-123", store.read(account))
        store.save("other", account + "-b")
        assertEquals("client-key-123", store.read(account))
    }
}
