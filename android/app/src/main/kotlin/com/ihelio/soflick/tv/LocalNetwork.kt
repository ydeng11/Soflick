package com.ihelio.soflick.tv

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import java.net.Inet4Address
import java.net.InetAddress

/**
 * Finds the Wi-Fi or Ethernet network the TV is on. When home Wi-Fi has no internet, Android keeps mobile
 * data as the default and sends sockets that are not bound to a network there, where no TV can answer.
 */
class LocalNetwork(context: Context) {
    private val manager = context.getSystemService(ConnectivityManager::class.java)

    /** null when the phone is not on the TV's subnet, or a VPN is in charge and may refuse sockets that bypass it. */
    fun reaching(host: String): Network? = try {
        find(host)
    } catch (e: SecurityException) {
        // Some Android 11 phones wrongly refuse getNetworkCapabilities (b/163342798); Android's own choice of network still works.
        null
    }

    @Suppress("DEPRECATION")
    private fun find(host: String): Network? {
        val tv = InetAddress.getByName(host) as? Inet4Address ?: return null
        if (manager.getNetworkCapabilities(manager.activeNetwork)?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) == true) return null
        return manager.allNetworks.firstOrNull { network ->
            val capabilities = manager.getNetworkCapabilities(network) ?: return@firstOrNull false
            val local = capabilities.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) || capabilities.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)
            local && !capabilities.hasTransport(NetworkCapabilities.TRANSPORT_VPN) &&
                manager.getLinkProperties(network)?.linkAddresses.orEmpty().any {
                    (it.address as? Inet4Address)?.let { own -> sameSubnet(own, it.prefixLength, tv) } == true
                }
        }
    }
}

internal fun sameSubnet(own: Inet4Address, prefix: Int, other: Inet4Address): Boolean =
    prefix > 0 && (bits(own) xor bits(other)) ushr (32 - prefix) == 0

private fun bits(address: Inet4Address): Int = address.address.fold(0) { acc, byte -> (acc shl 8) or (byte.toInt() and 0xFF) }
