package com.ihelio.soflick.core

import org.json.JSONObject

// Known input adapters and demo examples; the live app catalog comes from the TV.
enum class TvApp(val id: String, val displayName: String) {
    YouTube("youtube.leanback.v4", "YouTube AdFree"),
    BiliTV("com.biliwebos.app", "BiliTV"),
    Wren("org.sostk.wpebrowser", "Wren"),
    Nuvio("space.nuvio.webos", "Nuvio"),
    Jellyfin("org.jellyfin.webos", "Jellyfin");

    companion object {
        fun byId(id: String): TvApp? = entries.firstOrNull { it.id == id }
    }
}

enum class RemoteButton(val wireName: String) {
    Up("UP"), Down("DOWN"), Left("LEFT"), Right("RIGHT"), Ok("ENTER"),
    Back("BACK"), Home("HOME"), Settings("MENU"),
    Rewind("REWIND"), FastForward("FASTFORWARD"),
    VolumeUp("VOLUMEUP"), VolumeDown("VOLUMEDOWN"), Mute("MUTE");

    val frame: String get() = "type:button\nname:$wireName\n\n"

    /** The TV drops volume keys sent on the pointer socket; volume goes through its audio service. */
    val audioRequest: String?
        get() = when (this) { VolumeUp -> "audio/volumeUp"; VolumeDown -> "audio/volumeDown"; else -> null }
}

enum class PlaybackAction(val wireName: String) {
    Play("play"), Pause("pause");

    companion object {
        fun toggle(players: List<JSONObject>, foreground: String?): PlaybackAction? {
            val matches = if (foreground == null) players else players.filter { it.str("appId") == foreground }
            if (matches.size != 1) return null
            return when ((matches[0].str("playState"))?.lowercase()) {
                "playing" -> Pause
                "paused", "stopped" -> Play
                else -> null
            }
        }
    }
}

object Wire {
    private val permissions = listOf(
        "CONTROL_INPUT_JOYSTICK", "CONTROL_AUDIO", "CONTROL_INPUT_MEDIA_PLAYBACK", "LAUNCH", "CONTROL_MOUSE_AND_KEYBOARD",
        "READ_INSTALLED_APPS", "READ_INPUT_DEVICE_LIST", "CONTROL_INPUT_TV", "CONTROL_INPUT_TEXT", "READ_RUNNING_APPS",
        "READ_NETWORK_STATE", "CONTROL_POWER",
    )

    fun registration(key: String?): String {
        val payload = mutableMapOf<String, Any?>(
            "forcePairing" to false, "pairingType" to "PROMPT",
            "manifest" to mapOf("manifestVersion" to 1, "appVersion" to "1.0", "permissions" to permissions),
        )
        if (key != null) payload["client-key"] = key
        return Json.encode(mapOf("type" to "register", "id" to "register_0", "payload" to payload))
    }

    fun request(id: String, uri: String, payload: Map<String, Any?> = emptyMap()): String =
        Json.encode(mapOf("type" to "request", "id" to id, "uri" to "ssap://$uri", "payload" to payload))

    fun subscribe(id: String, uri: String): String =
        Json.encode(mapOf("type" to "subscribe", "id" to id, "uri" to "ssap://$uri", "payload" to emptyMap<String, Any?>()))
}

class PairingState(val key: String? = null, val phase: Phase = Phase.Connecting) {
    sealed interface Phase {
        data object Connecting : Phase
        data object AwaitingApproval : Phase
        data object Ready : Phase
        data class Failed(val reason: String) : Phase
    }

    fun receive(text: String): PairingState {
        val message = Json.parseObject(text)
        if (message.str("id") != "register_0") return this
        val payload = message.obj("payload") ?: JSONObject()
        return when (message.str("type")) {
            "registered" -> {
                val received = payload.str("client-key")?.takeIf { it.isNotEmpty() }
                val next = received ?: key
                PairingState(next, if (next == null) Phase.Failed("TV did not return a pairing key.") else Phase.Ready)
            }
            "error" -> PairingState(key, Phase.Failed(message.str("error") ?: "Pairing rejected."))
            "response" -> if (payload.str("pairingType") == "PROMPT") PairingState(key, Phase.AwaitingApproval) else this
            else -> this
        }
    }
}
