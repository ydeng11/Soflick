package com.ihelio.soflick.tv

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
    suspend fun send(tv: TvEndpoint, packet: WakePacket) = withContext(Dispatchers.IO) { sendBlocking(tv, packet) }

    private fun sendBlocking(tv: TvEndpoint, packet: WakePacket) {
        val target = InetAddress.getByName(tv.host) as Inet4Address
        val interfaces = try { NetworkInterface.getNetworkInterfaces()?.toList().orEmpty() } catch (e: IOException) { emptyList() }
        for (network in interfaces) {
            if (!(runCatching { network.isUp && !network.isLoopback }.getOrDefault(false))) continue
            for (entry in network.interfaceAddresses) {
                val local = entry.address as? Inet4Address ?: continue
                val prefix = entry.networkPrefixLength.toInt()
                if (prefix == 0) continue
                val mask = -1 shl (32 - prefix)
                if (bits(local) and mask != bits(target) and mask) continue

                // Bound to the adapter on the TV's subnet, so the datagram cannot leave by a mobile network.
                DatagramSocket(0, local).use { socket ->
                    // Unicast reaches a TV that still answers ARP; broadcast also reaches adapters that stop answering it in standby.
                    val unicastSent = sendPacket(socket, packet.data, target)
                    socket.broadcast = true
                    val broadcast = InetAddress.getByAddress(toBytes(bits(local) or mask.inv()))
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

    private fun bits(address: Inet4Address): Int = address.address.fold(0) { acc, byte -> (acc shl 8) or (byte.toInt() and 0xFF) }
    private fun toBytes(value: Int) = ByteArray(4) { (value ushr (24 - 8 * it)).toByte() }
}
