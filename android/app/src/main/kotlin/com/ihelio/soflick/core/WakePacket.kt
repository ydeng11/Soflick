package com.ihelio.soflick.core

class WakePacket private constructor(val data: ByteArray) {
    val address: String get() = (6 until 12).joinToString(":") { "%02X".format(data[it].toInt() and 0xFF) }

    companion object {
        fun parse(address: String): WakePacket? {
            val text = address.trim()
            val pairs = if (text.length == 12) text.chunked(2) else text.split(if (':' in text) ':' else '-')
            if (pairs.size != 6 || pairs.any { pair -> pair.length != 2 || pair.any { it !in HEX } }) return null
            val mac = pairs.map { it.toInt(16).toByte() }
            // A multicast or all-zero address is not an adapter, and waking it would send a packet nothing can answer.
            if (mac[0].toInt() and 1 != 0 || mac.all { it.toInt() == 0 }) return null
            return WakePacket(ByteArray(6) { -1 } + (0 until 16).flatMap { mac }.toByteArray())
        }

        private val HEX = "0123456789abcdefABCDEF".toSet()
    }
}
