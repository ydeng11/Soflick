package com.ihelio.soflick.tv

import com.ihelio.soflick.core.WakePacket
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress

class WakeOnLanTest {
    @Test fun senderDeliversTheMagicPacketAsOneUdpDatagram() {
        DatagramSocket(0, InetAddress.getByName("127.0.0.1")).use { listener ->
            listener.soTimeout = 2_000
            DatagramSocket().use { sender ->
                val packet = WakePacket.parse("02:11:22:33:44:55")!!
                assertTrue(WakeOnLan.sendPacket(sender, packet.data, listener.localAddress, listener.localPort))
                val buffer = ByteArray(1500)
                val received = DatagramPacket(buffer, buffer.size)
                listener.receive(received)
                // 6 bytes of FF then the adapter's address sixteen times; anything else is not a wake packet.
                assertEquals(102, received.length)
                assertEquals(packet.data.toList(), buffer.copyOf(received.length).toList())
            }
        }
    }
}
