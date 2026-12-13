package com.ihelio.soflick

import android.net.ConnectivityManager
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.ihelio.soflick.tv.LocalNetwork
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assume.assumeNotNull
import org.junit.Test
import org.junit.runner.RunWith
import java.net.Inet4Address

@RunWith(AndroidJUnit4::class)
class LocalNetworkDeviceTest {
    private val context = InstrumentationRegistry.getInstrumentation().targetContext

    @Test fun findsThePhonesWiFiForANeighbourAndNothingForAStranger() {
        val manager = context.getSystemService(ConnectivityManager::class.java)
        val own = manager.getLinkProperties(manager.activeNetwork)?.linkAddresses?.firstOrNull { it.address is Inet4Address }?.address?.hostAddress
        assumeNotNull(own)
        val network = LocalNetwork(context)
        assertNotNull("A TV beside the phone must be reached through Wi-Fi", network.reaching(own!!))
        assertNull(network.reaching("192.168.254.237"))
    }
}
