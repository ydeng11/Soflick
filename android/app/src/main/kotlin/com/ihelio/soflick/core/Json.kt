package com.ihelio.soflick.core

import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject
import org.json.JSONTokener

// The TV's JSON is strict: "true" is not a Boolean and null is not a value. org.json's optX
// helpers coerce, so every typed read goes through opt() and a Kotlin cast instead.
object Json {
    /** A top-level array reads as an empty object, like the iOS `as? [String: Any] ?? [:]`; anything but a container throws. */
    fun parseObject(text: String): JSONObject = when (val value = JSONTokener(text).nextValue()) {
        is JSONObject -> value
        is JSONArray -> JSONObject()
        else -> throw JSONException("Not a JSON object")
    }

    // Sorted keys and unescaped slashes, so the same request is the same bytes on every JSON library.
    fun encode(value: Any?): String = StringBuilder().also { write(it, value) }.toString()

    private fun write(out: StringBuilder, value: Any?) {
        when (value) {
            null -> out.append("null")
            is String -> quote(out, value)
            is Boolean, is Int, is Long -> out.append(value)
            is Map<*, *> -> {
                out.append('{')
                value.entries.sortedBy { it.key as String }.forEachIndexed { index, entry ->
                    if (index > 0) out.append(',')
                    quote(out, entry.key as String); out.append(':'); write(out, entry.value)
                }
                out.append('}')
            }
            is List<*> -> {
                out.append('[')
                value.forEachIndexed { index, item -> if (index > 0) out.append(','); write(out, item) }
                out.append(']')
            }
            else -> throw IllegalArgumentException("Cannot encode ${value::class}")
        }
    }

    private fun quote(out: StringBuilder, text: String) {
        out.append('"')
        for (c in text) when {
            c == '"' -> out.append("\\\"")
            c == '\\' -> out.append("\\\\")
            c == '\n' -> out.append("\\n")
            c == '\r' -> out.append("\\r")
            c == '\t' -> out.append("\\t")
            c < ' ' -> out.append("\\u%04x".format(c.code))
            else -> out.append(c)
        }
        out.append('"')
    }
}

fun JSONObject.str(key: String): String? = opt(key) as? String
fun JSONObject.bool(key: String): Boolean? = opt(key) as? Boolean
fun JSONObject.int(key: String): Int? = opt(key).asInt()
fun JSONObject.obj(key: String): JSONObject? = opt(key) as? JSONObject
fun JSONObject.objects(key: String): List<JSONObject>? = (opt(key) as? JSONArray)?.objects()

/** All elements must be objects, or none are returned: a half-valid catalog is an invalid one. */
fun JSONArray.objects(): List<JSONObject>? = (0 until length()).map { opt(it) as? JSONObject ?: return null }

// Booleans are not numbers here, and 7.5 is not a level.
fun Any?.asInt(): Int? {
    if (this !is Number) return null
    val value = toDouble()
    return if (value.isFinite() && value == Math.rint(value) && value in Int.MIN_VALUE.toDouble()..Int.MAX_VALUE.toDouble()) value.toInt() else null
}
