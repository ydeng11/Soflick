package com.ihelio.soflick.tv

import android.net.Network
import com.ihelio.soflick.core.RemoteException
import com.ihelio.soflick.core.TvEndpoint
import com.ihelio.soflick.core.WakePacket
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.IOException
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.Inet4Address
import java.net.InetAddress
import java.net.NetworkInterface

object WakeOnLan {
    private const val PORT = 9

    /** Network calls stay off the main thread; Android refuses a socket there. */
    suspend fun send(tv: TvEndpoint, packet: WakePacket, route: Network?) = withContext(Dispatchers.IO) { sendBlocking(tv, packet, route) }

    private fun sendBlocking(tv: TvEndpoint, packet: WakePacket, route: Network?) {
        val target = InetAddress.getByName(tv.host) as Inet4Address
        val interfaces = try { NetworkInterface.getNetworkInterfaces()?.toList().orEmpty() } catch (e: IOException) { emptyList() }
        for (network in interfaces) {
            if (!(runCatching { network.isUp && !network.isLoopback }.getOrDefault(false))) continue
            for (entry in network.interfaceAddresses) {
                val local = entry.address as? Inet4Address ?: continue
                // A tunnel has no broadcast address, and no adapter to wake on its far side.
                val broadcast = entry.broadcast ?: continue
                if (!sameSubnet(local, entry.networkPrefixLength.toInt(), target)) continue

                DatagramSocket(0, local).use { socket ->
                    try { route?.bindSocket(socket) } catch (e: IOException) { throw RemoteException("Wake request failed. Check Wi-Fi.") }
                    // Unicast reaches a TV that still answers ARP; broadcast also reaches adapters that stop answering it in standby.
                    val unicastSent = sendPacket(socket, packet.data, target)
                    socket.broadcast = true
                    if (sendPacket(socket, packet.data, broadcast)) return
                    if (unicastSent) return
                }
                throw RemoteException("Wake request failed. Check Wi-Fi.")
            }
        }
        throw RemoteException("Join the same local network as the TV to wake it.")
    }

    fun sendPacket(socket: DatagramSocket, data: ByteArray, address: InetAddress, port: Int = PORT): Boolean =
        try { socket.send(DatagramPacket(data, data.size, address, port)); true } catch (e: IOException) { false }
}
