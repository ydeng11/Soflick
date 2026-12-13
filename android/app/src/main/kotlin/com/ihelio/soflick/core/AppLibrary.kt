package com.ihelio.soflick.core

import org.json.JSONObject

data class InstalledApp(val id: String, val title: String) {
    companion object {
        fun decodeCatalog(payload: JSONObject): List<InstalledApp> {
            val rows = payload.objects("apps")
            if (payload.bool("returnValue") == false || rows == null) {
                throw RemoteException("The TV did not provide a valid installed-app list.")
            }
            val seen = HashSet<String>()
            return rows.mapNotNull { row ->
                val id = row.str("id")
                if (id == null || id.isBlank() || isInputLauncher(id) || !seen.add(id)) return@mapNotNull null
                InstalledApp(id, row.str("title")?.trim()?.takeIf { it.isNotEmpty() } ?: id)
            }.sortedWith { a, b -> TextOrder.compare(a.title, b.title) }
        }

        fun isInputLauncher(id: String): Boolean {
            val value = id.lowercase()
            return value.startsWith("com.webos.app.hdmi") || value.startsWith("com.webos.app.externalinput.") ||
                value in setOf("com.webos.app.av", "com.webos.app.component", "com.webos.app.scart")
        }
    }
}

class AppLibrary(val apps: List<InstalledApp> = emptyList(), favoriteIDs: List<String> = emptyList()) {
    val favoriteIDs: List<String> = favoriteIDs.filter { it.isNotEmpty() }.distinct()
    val favorites: List<InstalledApp> get() = favoriteIDs.mapNotNull { id -> apps.firstOrNull { it.id == id } }

    fun replaceApps(apps: List<InstalledApp>): AppLibrary {
        val installed = apps.map { it.id }.toSet()
        return AppLibrary(apps, favoriteIDs.filter { it in installed })
    }

    fun search(query: String): List<InstalledApp> {
        val term = query.trim()
        return if (term.isEmpty()) apps else apps.filter { TextOrder.contains(it.title, term) || TextOrder.contains(it.id, term) }
    }

    fun setFavorite(id: String, selected: Boolean): AppLibrary = when {
        !selected -> AppLibrary(apps, favoriteIDs.filter { it != id })
        apps.none { it.id == id } || id in favoriteIDs -> this
        else -> AppLibrary(apps, favoriteIDs + id)
    }

    /** `destination` counts positions in the list before the move, like SwiftUI's onMove. */
    fun moveFavorites(offsets: Set<Int>, destination: Int): AppLibrary {
        if (offsets.isEmpty() || !offsets.all { it in favoriteIDs.indices } || destination !in 0..favoriteIDs.size) return this
        val moved = offsets.sorted().map { favoriteIDs[it] }
        val remaining = favoriteIDs.filterIndexed { index, _ -> index !in offsets }.toMutableList()
        remaining.addAll(destination - offsets.count { it < destination }, moved)
        return AppLibrary(apps, remaining)
    }
}

data class TvInput(val id: String, val title: String, val connected: Boolean, val appID: String? = null) {
    companion object {
        fun decodeCatalog(payload: JSONObject): List<TvInput> {
            val rows = payload.objects("devices")
            if (payload.bool("returnValue") == false || rows == null) {
                throw RemoteException("The TV did not provide a valid input list.")
            }
            val seen = HashSet<String>()
            return rows.mapNotNull { row ->
                val id = row.str("id")
                if (id == null || id.isEmpty() || !seen.add(id)) return@mapNotNull null
                TvInput(
                    id, row.str("label")?.trim()?.takeIf { it.isNotEmpty() } ?: id,
                    row.bool("connected") ?: false, row.str("appId"),
                )
            }
        }
    }
}
