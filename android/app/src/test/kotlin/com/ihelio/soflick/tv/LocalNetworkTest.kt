package com.ihelio.soflick.tv

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.net.Inet4Address
import java.net.InetAddress

class LocalNetworkTest {
    private fun ip(text: String) = InetAddress.getByName(text) as Inet4Address

    @Test fun onlyTheSubnetTheTvIsOnCounts() {
        assertTrue(sameSubnet(ip("10.0.0.34"), 24, ip("10.0.0.9")))
        assertFalse("A phone on a neighbouring network cannot reach the TV directly", sameSubnet(ip("10.0.1.34"), 24, ip("10.0.0.9")))
        assertTrue(sameSubnet(ip("10.0.1.34"), 16, ip("10.0.0.9")))
        assertFalse("Addresses above 127 must not be compared as negative bytes", sameSubnet(ip("192.168.1.2"), 24, ip("192.168.129.2")))
        assertFalse("A default route covers every address and proves nothing", sameSubnet(ip("10.0.0.34"), 0, ip("10.0.0.9")))
    }
}
