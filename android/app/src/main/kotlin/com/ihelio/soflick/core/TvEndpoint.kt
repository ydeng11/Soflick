package com.ihelio.soflick.core

import java.net.URI
import java.net.URISyntaxException

class TvEndpoint private constructor(val host: String) {
    val url: String get() = "wss://$host:$PORT/"

    /** The TV names its pointer socket in a reply; refuse any address that would send credentials elsewhere. */
    fun pointerUrl(value: String): String {
        val uri = try { URI(value) } catch (e: URISyntaxException) { null }
        if (uri == null || uri.scheme != "wss" || uri.host != host || uri.port != PORT || uri.userInfo != null || uri.fragment != null) {
            throw RemoteException("TV returned an unexpected pointer address.")
        }
        return value
    }

    override fun equals(other: Any?) = other is TvEndpoint && other.host == host
    override fun hashCode() = host.hashCode()
    override fun toString() = "TvEndpoint($host)"

    companion object {
        const val PORT = 3001

        fun parse(value: String): TvEndpoint {
            val parts = value.split('.')
            val numbers = parts.mapNotNull { it.toIntOrNull() }
            val valid = parts.size == 4 && numbers.size == 4 &&
                parts.zip(numbers).all { (text, number) -> number.toString() == text && number in 0..255 } &&
                (numbers[0] == 10 || (numbers[0] == 192 && numbers[1] == 168) || (numbers[0] == 172 && numbers[1] in 16..31))
            if (!valid) throw RemoteException("Enter the TV’s private IPv4 address, such as 10.0.0.9.")
            return TvEndpoint(value)
        }

        fun parseOrNull(value: String): TvEndpoint? = try { parse(value) } catch (e: RemoteException) { null }
    }
}
