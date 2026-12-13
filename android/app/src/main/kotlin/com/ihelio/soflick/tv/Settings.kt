package com.ihelio.soflick.tv

import android.content.SharedPreferences
import com.ihelio.soflick.core.StringLists

/** Preferences under the same keys as the iOS UserDefaults. Lists keep their order. */
interface Settings {
    fun getString(key: String): String?
    fun putString(key: String, value: String)
    fun getBool(key: String): Boolean
    fun putBool(key: String, value: Boolean)
    fun getStringList(key: String): List<String>?
    fun putStringList(key: String, value: List<String>)
    fun remove(key: String)
}

class PrefsSettings(private val prefs: SharedPreferences) : Settings {
    override fun getString(key: String): String? = prefs.getString(key, null)
    override fun putString(key: String, value: String) = prefs.edit().putString(key, value).apply()
    override fun getBool(key: String): Boolean = prefs.getBoolean(key, false)
    override fun putBool(key: String, value: Boolean) = prefs.edit().putBoolean(key, value).apply()
    override fun getStringList(key: String): List<String>? = StringLists.decode(prefs.getString(key, null))
    override fun putStringList(key: String, value: List<String>) = prefs.edit().putString(key, StringLists.encode(value)).apply()
    override fun remove(key: String) = prefs.edit().remove(key).apply()
}

/** Backs the tests, which must leave nothing on the phone. */
class InMemorySettings : Settings {
    private val values = HashMap<String, Any>()
    override fun getString(key: String) = values[key] as? String
    override fun putString(key: String, value: String) { values[key] = value }
    override fun getBool(key: String) = values[key] as? Boolean ?: false
    override fun putBool(key: String, value: Boolean) { values[key] = value }
    override fun getStringList(key: String) = StringLists.decode(values[key] as? String)
    override fun putStringList(key: String, value: List<String>) { values[key] = StringLists.encode(value) }
    override fun remove(key: String) { values.remove(key) }
}
