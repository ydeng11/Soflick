package com.ihelio.soflick.core

import org.json.JSONArray

/** Favourites and MAC addresses are ordered, which a StringSet would lose. Same shape as the iOS arrays. */
object StringLists {
    fun encode(values: List<String>): String = Json.encode(values)

    fun decode(text: String?): List<String>? {
        if (text == null) return null
        val array = try { JSONArray(text) } catch (e: org.json.JSONException) { return null }
        return (0 until array.length()).map { array.opt(it) as? String ?: return null }
    }
}
