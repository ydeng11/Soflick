package com.ihelio.soflick.tv

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.ihelio.soflick.core.AppLibrary
import com.ihelio.soflick.core.InstalledApp
import com.ihelio.soflick.core.Json
import com.ihelio.soflick.core.PairingState
import com.ihelio.soflick.core.PlaybackAction
import com.ihelio.soflick.core.PointerCommand
import com.ihelio.soflick.core.PointerQueue
import com.ihelio.soflick.core.RemoteButton
import com.ihelio.soflick.core.RemoteException
import com.ihelio.soflick.core.TextOrder
import com.ihelio.soflick.core.TvApp
import com.ihelio.soflick.core.TvEndpoint
import com.ihelio.soflick.core.TvInput
import com.ihelio.soflick.core.WakePacket
import com.ihelio.soflick.core.Wire
import com.ihelio.soflick.core.bool
import com.ihelio.soflick.core.int
import com.ihelio.soflick.core.obj
import com.ihelio.soflick.core.objects
import com.ihelio.soflick.core.str
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import org.json.JSONArray
import org.json.JSONObject
import java.io.IOException
import java.util.UUID

/**
 * Everything the screen shows about the TV connection. Confined to the main thread: the transport hands
 * frames over through a channel, and every state change happens in a coroutine on [scope].
 * `attempt` changes on every close, so a coroutine that outlives its connection finds out after each suspension.
 */
class RemoteModel(
    val demo: Boolean,
    private val settings: Settings,
    private val secrets: SecretStore,
    private val transport: TvTransport,
    private val sendWake: suspend (TvEndpoint, WakePacket) -> Unit,
    private val scope: CoroutineScope,
) {
    private var hostText by mutableStateOf(DEFAULT_HOST)
    var host: String
        get() = hostText
        set(value) {
            if (value == hostText) return
            hostText = value
            manualWakeMAC = settings.getString("wakeMAC.$value")
            discoveredWakeMACs = settings.getStringList("discoveredWakeMACs.$value") ?: emptyList()
            wakeNotice = ""
        }

    private var manualWakeMAC by mutableStateOf<String?>(null)
    var discoveredWakeMACs by mutableStateOf<List<String>>(emptyList()); private set
    val hasWakeOverride: Boolean get() = manualWakeMAC != null
    var wakeMAC: String
        get() = manualWakeMAC ?: discoveredWakeMACs.firstOrNull() ?: ""
        set(value) {
            if (demo || TvEndpoint.parseOrNull(host) == null) return
            manualWakeMAC = value
            settings.putString("wakeMAC.$host", value)
            wakeNotice = ""
        }
    var wakeNotice by mutableStateOf(""); private set

    var status by mutableStateOf("Not connected"); internal set
    var notice by mutableStateOf(""); internal set
    var ready by mutableStateOf(false); internal set
    var connecting by mutableStateOf(false); internal set
    var certificate by mutableStateOf<String?>(null); internal set
    /** Why the last remote press could not reach the TV; the screen shows it until [dismissConnectionProblem]. */
    var connectionProblem by mutableStateOf<String?>(null); private set
    /** The TV refused a permission this pairing lacks; only then does Connection offer to pair again. */
    var permissionRejected by mutableStateOf(false); private set
    var appLibrary by mutableStateOf(AppLibrary()); private set
    var appsLoading by mutableStateOf(false); private set
    var appsError by mutableStateOf<String?>(null); private set
    var inputs by mutableStateOf<List<TvInput>>(emptyList()); private set
    var inputsLoading by mutableStateOf(false); private set
    var inputsError by mutableStateOf<String?>(null); private set

    /** null until the TV reports it; external speakers may never report a level. */
    var volume by mutableStateOf<Int?>(null); private set
    var muted by mutableStateOf<Boolean?>(null); private set

    /** The playback dialog follows this flag; Compose state does not fire for an equal value, so the UI also calls [dismissPlaybackChoice]. */
    var choosePlayback by mutableStateOf(false); private set
    private var playbackRequestID by mutableStateOf<String?>(null)
    val playbackBusy: Boolean get() = playbackRequestID != null

    val installedApps: List<InstalledApp> get() = appLibrary.apps
    val favoriteApps: List<InstalledApp> get() = appLibrary.favorites
    val remoteShortcuts: List<InstalledApp>
        get() {
            if (ready || !remoteControlsEnabled) return favoriteApps
            return appLibrary.favoriteIDs.map { InstalledApp(it, TvApp.byId(it)?.displayName ?: it) }
        }

    private var inForeground by mutableStateOf(false)
    private var awaitingApproval by mutableStateOf(false)
    // SharedPreferences are not observable; this makes the settings a Compose read depends on recompose it.
    private var settingsVersion by mutableStateOf(0)
    private var retryDelay = 1
    private var reconnectTask: Job? = null
    private var wakeJob: Job? = null
    private var wakeWatch: Job? = null
    // A wake that never produced a connection; waking the same address again cannot help.
    private var wakeUnanswered = false
    private var libraryHost = ""
    private var appsRequestID: String? = null
    private var appsTimeout: Job? = null
    private var inputsRequestID: String? = null
    private var inputsTimeout: Job? = null
    private var foregroundAppID: String? = null
    private var endpoint: TvEndpoint? = null
    private var control: TvSocket? = null
    private var pointer: TvSocket? = null
    private var pointerMonitor: Job? = null
    private var pointerQueue = PointerQueue()
    private var sendingPointer = false
    private var worker: Job? = null
    private var timeout: Job? = null
    private var sequence = 0
    private var attempt = 0L
    private var playbackTimeout: Job? = null
    private var demoPlaying = true
    // Demo stand-in for a receiver, which never reports a level the slider could trust.
    private var demoReceiverLevel = 38
    private val pending = HashMap<String, String>()
    // Slider drags are coalesced so the TV never gets a backlog of levels.
    private var volumeTarget: Int? = null
    // Change events may omit these, so the last reported values stand until the TV sends new ones.
    private var soundOutput: String? = null
    private var volumeAdjustable = true
    private var volumeWorker: Job? = null

    val keyboard = LiveKeyboard(scope, demo, object : KeyboardLink {
        override val ready: Boolean get() = this@RemoteModel.ready
        override fun say(notice: String) { this@RemoteModel.notice = notice }
        override suspend fun send(uri: String, payload: Map<String, Any?>, id: String) = request(uri, payload, "liveText", id)
        override fun forget(id: String) { pending.remove(id) }
    })

    private val favoritesKey: String get() = "favoriteApps.$libraryHost"

    init {
        hostText = settings.getString("tvHost") ?: DEFAULT_HOST
        manualWakeMAC = settings.getString("wakeMAC.$hostText")
        discoveredWakeMACs = settings.getStringList("discoveredWakeMACs.$hostText") ?: emptyList()
        libraryHost = if (demo) "demo" else hostText
        val selected = settings.getStringList(favoritesKey) ?: if (demo) TvApp.entries.map { it.id } else emptyList()
        appLibrary = AppLibrary(if (demo) demoCatalog else emptyList(), selected)
        if (demo) {
            ready = true; status = DEMO_STATUS; muted = false
            volume = if (settings.getString("demoSoundOutput") == "external_arc") null else 12
            inputs = listOf(TvInput("HDMI_1", "HDMI 1", true), TvInput("HDMI_2", "HDMI 2", false))
        }
    }

    @Suppress("UNUSED_EXPRESSION")
    private val canReconnect: Boolean
        get() {
            settingsVersion
            return !demo && inForeground && !settings.getBool("tvReconnectPaused") && settings.getString("tvHost") == host && certificate == null
        }

    /** A saved address means setup is done, whether or not the TV is on right now. */
    @Suppress("UNUSED_EXPRESSION")
    val hasSavedTV: Boolean
        get() {
            settingsVersion
            return demo || settings.getString("tvHost") != null
        }

    // Offline controls stay pressable so a press can explain the problem; only a pending TV approval disables them.
    val remoteControlsEnabled: Boolean
        get() = ready || !awaitingApproval

    private fun setPaused(paused: Boolean) { settings.putBool("tvReconnectPaused", paused); settingsVersion++ }

    // Called only from a TV control's activation. Never queue that action across a wake.
    fun performRemoteAction(action: () -> Unit) {
        if (ready) { action(); return }
        if (awaitingApproval || wakeJob?.isActive == true) return
        val tv = TvEndpoint.parseOrNull(host)
        val packets = (manualWakeMAC?.let { listOf(it) } ?: discoveredWakeMACs).mapNotNull { WakePacket.parse(it) }
        connectionProblem = when {
            certificate != null -> "The TV certificate changed. Review it in Connection Settings before reconnecting."
            !canReconnect || tv == null -> "Soflick isn't connected to the TV. Open Connection Settings to connect."
            wakeUnanswered -> "Soflick woke the TV but couldn't connect. If the TV's IP address changed, update it in Connection Settings."
            packets.isEmpty() -> "Soflick can't reach the TV. Turn the TV on, or add its MAC address in Connection Settings so Soflick can wake it."
            else -> null
        }
        if (connectionProblem != null || tv == null) return
        wakeJob = scope.launch {
            var sent = false
            for (packet in packets) {
                try {
                    sendWake(tv, packet); sent = true
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    wakeNotice = e.message ?: ""
                }
            }
            // The wake ran off the main thread, so what justified connecting may have changed meanwhile.
            if (sent && !ready && canReconnect && !awaitingApproval && host == tv.host) {
                if (reconnectTask != null || !connecting) connect()
                wakeNotice = "Wake requested. Use the remote once the TV connects."
                wakeWatch?.cancel()
                wakeWatch = scope.launch {
                    delay(CONNECT_TIMEOUT_MS)
                    if (!ready) wakeUnanswered = true
                }
            }
        }
    }

    fun dismissConnectionProblem() { connectionProblem = null }

    private fun forgetWake() { wakeWatch?.cancel(); wakeWatch = null; wakeUnanswered = false }

    fun didBecomeActive() {
        inForeground = true
        if (!canReconnect || ready || connecting) return
        connect(null)
    }

    fun didEnterBackground() {
        inForeground = false
        wakeNotice = ""
        retryDelay = 1
        wakeJob?.cancel()
        forgetWake()
        // A certificate awaiting a decision has already closed its sockets.
        if (certificate == null) closeConnection()
    }

    fun disconnect() {
        wakeNotice = ""
        if (!demo) setPaused(true)
        closeConnection()
        notice = ""
    }

    private fun closeConnection() {
        reconnectTask?.cancel(); reconnectTask = null
        awaitingApproval = false
        attempt++
        pointerQueue = PointerQueue()
        sendingPointer = false
        keyboard.reset()
        foregroundAppID = null
        volumeWorker?.cancel(); volumeWorker = null; volumeTarget = null; soundOutput = null; volumeAdjustable = true
        if (!demo) { volume = null; muted = null }
        inputsTimeout?.cancel(); inputsRequestID = null; inputsLoading = false; inputsError = null
        if (!demo) inputs = emptyList()
        appsTimeout?.cancel(); appsRequestID = null; appsLoading = false; appsError = null
        if (!demo) appLibrary = AppLibrary(favoriteIDs = appLibrary.favoriteIDs)
        certificate = null
        worker?.cancel(); timeout?.cancel(); pointerMonitor?.cancel(); pointerMonitor = null
        control?.close(); pointer?.close()
        control = null; pointer = null; endpoint = null
        resetPlaybackRequest()
        ready = demo; connecting = false; pending.clear()
        status = if (demo) DEMO_STATUS else "Not connected"
    }

    fun connect() {
        if (demo) return
        retryDelay = 1
        connect(null)
    }

    fun pairAgain() = connect(null, reusePairingKey = false)

    fun approveCertificate() {
        val pinned = certificate ?: return
        val tv = endpoint ?: return
        if (tv.host != host) return
        connect(pinned)
    }

    private fun connect(approvedCertificate: String?, reusePairingKey: Boolean = true) {
        if (demo) return
        closeConnection(); notice = ""; permissionRejected = false
        val tv = try { TvEndpoint.parse(host) } catch (e: RemoteException) { notice = e.message ?: ""; return }
        // An interrupted explicit re-pair must not silently fall back to the old credentials.
        setPaused(approvedCertificate != null || !reusePairingKey)
        endpoint = tv
        settings.putString("tvHost", host)
        settingsVersion++
        libraryHost = tv.host
        appLibrary = AppLibrary(favoriteIDs = settings.getStringList(favoritesKey) ?: emptyList())
        val current = attempt
        val savedPin = secrets.read("certificate:" + tv.host)
        // Never disclose a saved key to an endpoint whose certificate is not already pinned.
        val key = if (savedPin != null && approvedCertificate == null && reusePairingKey) secrets.read("pairing:" + tv.host) else null
        val trust = TvTrust(tv.host, approvedCertificate ?: savedPin)
        connecting = true; status = "Connecting…"
        worker = scope.launch {
            try {
                run(tv, trust, key, current)
            } catch (e: CancellationException) {
                throw e
            } catch (e: RemoteException) {
                if (attempt == current) fail(e.message ?: "")
            } catch (e: Exception) {
                if (attempt != current) return@launch
                val changed = trust.changed
                if (changed != null) {
                    // The pin failed during the handshake; the digest was recorded before the socket error arrived here.
                    certificate = changed
                    fail("The TV certificate changed. Verify the TV address before approving it again.")
                } else {
                    fail("TV connection ended. Check the TV and Wi-Fi.", retry = e is IOException)
                }
            }
        }
        timeout = scope.launch {
            delay(CONNECT_TIMEOUT_MS)
            if (attempt != current || ready) return@launch
            fail(if (awaitingApproval) "TV approval timed out. Connect again when the TV is ready." else "The TV connection timed out.", retry = !awaitingApproval)
        }
    }

    private suspend fun run(tv: TvEndpoint, trust: TvTrust, key: String?, current: Long) {
        val socket = transport.connect(tv.url, trust)
        control = socket
        if (attempt != current) { socket.close(); return }
        var pairing = PairingState(key)
        socket.send(Wire.registration(pairing.key))
        while (true) {
            val text = socket.receive()
            if (attempt != current) return
            pairing = pairing.receive(text)
            when (val phase = pairing.phase) {
                PairingState.Phase.AwaitingApproval -> {
                    awaitingApproval = true
                    status = "Awaiting TV approval • check TV screen"
                }
                is PairingState.Phase.Failed -> throw RemoteException(phase.reason)
                PairingState.Phase.Ready -> {
                    val fingerprint = trust.fingerprint
                    val pairingKey = pairing.key
                    if (fingerprint == null || pairingKey == null) throw RemoteException("TV registration did not provide a certificate and pairing key.")
                    secrets.save(pairingKey, "pairing:" + tv.host)
                    secrets.save(fingerprint, "certificate:" + tv.host)
                    awaitingApproval = false
                    settings.remove("tvReconnectPaused"); settingsVersion++
                    socket.send(Wire.request("pointer", "com.webos.service.networkinput/getPointerInputSocket"))
                    establishPointer(socket, tv, trust, current)
                    return
                }
                PairingState.Phase.Connecting -> {}
            }
        }
    }

    private suspend fun establishPointer(socket: TvSocket, tv: TvEndpoint, trust: TvTrust, current: Long) {
        while (true) {
            val text = socket.receive()
            if (attempt != current) return
            val message = Json.parseObject(text)
            if (message.str("id") != "pointer") continue
            val path = message.obj("payload")?.str("socketPath")
            if (message.str("type") == "error" || path == null) throw RemoteException("TV denied pointer controls.")
            val pointerSocket = transport.connect(tv.pointerUrl(path), trust)
            pointer = pointerSocket
            if (attempt != current) { pointerSocket.close(); return }
            // The TV can close the pointer socket independently while the remote is idle.
            pointerMonitor = scope.launch {
                try {
                    while (true) pointerSocket.receive()
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    if (attempt == current) fail("Pointer connection ended.", retry = true)
                }
            }
            retryDelay = 1
            wakeNotice = ""
            forgetWake()
            ready = true; connecting = false; status = "Connected to LG TV"; timeout?.cancel()
            refreshApps()
            refreshInputs()
            socket.send(Wire.request("wake-adapters", "com.webos.service.connectionmanager/getinfo"))
            socket.send(Wire.subscribe("foreground", "com.webos.applicationManager/getForegroundAppInfo"))
            socket.send(Wire.subscribe("keyboard-focus", "com.webos.service.ime/registerRemoteKeyboard"))
            socket.send(Wire.subscribe("volume", "audio/getVolume"))
            keyboard.awaitStatus()
            listen(socket, tv, current)
            return
        }
    }

    private suspend fun listen(socket: TvSocket, tv: TvEndpoint, current: Long) {
        while (true) {
            val response = socket.receive()
            if (attempt != current) return
            val json = Json.parseObject(response)
            val id = json.str("id") ?: ""
            val payload = json.obj("payload") ?: JSONObject()
            val isError = json.str("type") == "error"
            val rejected = isError || payload.bool("returnValue") == false
            when (id) {
                "wake-adapters" -> {
                    if (!rejected && json.str("type") == "response") saveDiscoveredWakeAddresses(payload, tv)
                    continue
                }
                "keyboard-focus" -> {
                    if (rejected) { permissionRejected = true; keyboard.focusRejected() } else keyboard.applyStatus(payload)
                    continue
                }
                "volume" -> { if (!rejected) applyVolumeStatus(payload); continue }
                // Native IME focus is sufficient; foreground access is optional.
                "foreground" -> { if (!rejected) applyForegroundApp(payload); continue }
            }
            val purpose = pending.remove(id) ?: continue
            if (id == playbackRequestID) {
                resetPlaybackRequest()
                if (purpose == "playbackState") {
                    val players = payload.objects("foregroundAppInfo") ?: emptyList()
                    val action = if (rejected) null else PlaybackAction.toggle(players, foregroundAppID)
                    if (action != null) setPlayback(action) else choosePlayback = true
                } else if (rejected) {
                    notice = "The TV app rejected the playback command."
                }
                continue
            }
            when (purpose) {
                "power" -> {
                    if (rejected) permissionRejected = true
                    notice = if (rejected) "The TV did not allow power off. Open Connection, choose Pair again, and approve on the TV." else "TV turning off"
                }
                "setMute", "volumeStep", "setVolume" -> if (rejected) notice = if (purpose == "setMute") "The TV rejected mute." else "The TV rejected the volume change."
                "liveText" -> keyboard.finishReply(id, if (rejected) RemoteException("The TV rejected text input. Check the TV field before typing again.") else null)
                "inputs" -> if (id == inputsRequestID) {
                    if (rejected) finishInputDiscovery("The TV could not provide inputs. Reconnect and approve input-list access, or try Refresh.") else applyDiscoveredInputs(payload)
                }
                "installedApps" -> if (id == appsRequestID) {
                    if (rejected) finishAppDiscovery("The TV could not provide its apps. Reconnect and approve app-list access, or try Refresh. ${json.str("error") ?: ""}") else applyDiscoveredApps(payload)
                }
                else -> if (rejected) notice = "TV rejected $purpose."
            }
        }
    }

    private fun fail(message: String, retry: Boolean = false) {
        val pinned = certificate
        val tv = endpoint
        val retryTransport = retry && !awaitingApproval && pinned == null
        if (!retryTransport) { wakeNotice = ""; setPaused(true) }
        closeConnection(); certificate = pinned
        if (pinned != null) endpoint = tv
        status = if (pinned == null) "Not connected" else "TV certificate changed"
        notice = message
        if (!retryTransport || !canReconnect) return
        val seconds = retryDelay
        retryDelay = minOf(seconds * 2, 30)
        connecting = true
        status = "Reconnecting in ${seconds}s…"
        reconnectTask = scope.launch {
            delay(seconds * 1_000L)
            if (canReconnect) connect(null)
        }
    }

    private suspend fun request(uri: String, payload: Map<String, Any?> = emptyMap(), purpose: String? = null, id: String? = null) {
        val socket = control
        if (socket == null || !ready) throw RemoteException("Connect to the TV first.")
        sequence += 1
        val requestId = id ?: "r$sequence"
        // Retain only recent response labels; no user text or credentials are logged.
        if (pending.size > 64) pending.clear()
        pending[requestId] = purpose ?: uri
        socket.send(Wire.request(requestId, uri, payload))
    }

    // Callers report their own failure wording; a cancelled coroutine is not a failure.
    private suspend fun requestSent(uri: String, payload: Map<String, Any?> = emptyMap(), purpose: String? = null, id: String? = null): Boolean =
        try { request(uri, payload, purpose, id); true } catch (e: CancellationException) { throw e } catch (e: Exception) { false }

    fun press(button: RemoteButton) {
        if (!ready) return
        // A dismissed phone editor needs no new TV focus event or form submission.
        if (button == RemoteButton.Ok && keyboard.canResume) { keyboard.open(); return }
        val uri = button.audioRequest
        if (uri != null) {
            if (demo) {
                val delta = if (button == RemoteButton.VolumeUp) 1 else -1
                val level = volume
                if (level != null) { volume = (level + delta).coerceIn(0, 100); notice = "Demo: ${button.wireName}" }
                else { demoReceiverLevel += delta; notice = "Demo: ${button.wireName} • receiver $demoReceiverLevel" }
                return
            }
            scope.launch { if (!requestSent(uri, purpose = "volumeStep")) notice = "Volume could not be sent." }
            return
        }
        sendPointer(PointerCommand.Button(button))
    }

    fun sendPointer(command: PointerCommand) {
        if (!ready) return
        if (demo) {
            val message = when (command) {
                is PointerCommand.Move -> "Demo: Cursor moved"
                is PointerCommand.Scroll -> if (command.steps > 0) "Demo: Scroll down" else "Demo: Scroll up"
                PointerCommand.Click -> "Demo: Cursor click"
                is PointerCommand.Button -> "Demo: ${command.button.wireName}"
            }
            if (notice != message) notice = message
            return
        }
        val socket = pointer ?: return
        pointerQueue.append(command)
        if (sendingPointer) return
        sendingPointer = true
        val current = attempt
        scope.launch {
            try {
                while (current == attempt) {
                    val frame = pointerQueue.nextFrame() ?: break
                    socket.send(frame)
                }
                if (current == attempt) sendingPointer = false
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                if (current == attempt) fail("Pointer connection ended.", retry = true)
            }
        }
    }

    fun applyVolumeStatus(payload: JSONObject) {
        // Older firmware reports flat fields; webOS 5+ nests them in volumeStatus.
        val status = payload.obj("volumeStatus") ?: payload
        (status.opt("muteStatus") ?: status.opt("muted") ?: status.opt("mute")).let { if (it is Boolean) muted = it }
        // With a receiver or soundbar the TV's own level is not what the user hears.
        status.str("soundOutput")?.let { soundOutput = it }
        status.bool("adjustVolume")?.let { volumeAdjustable = it }
        if (!volumeAdjustable || soundOutput?.let { it !in TV_SPEAKERS } == true) {
            volume = null
            return
        }
        if (volumeWorker != null) return
        status.int("volume")?.let { volume = if (it >= 0) it else null }
    }

    /** Sets an exact level; only TV speakers honor it, so callers offer it only when the TV reports a level. */
    fun setVolume(level: Int) {
        if (!ready) return
        val clamped = level.coerceIn(0, 100)
        volume = clamped
        if (demo) { notice = "Demo: Volume $clamped"; return }
        volumeTarget = clamped
        if (volumeWorker != null) return
        val current = attempt
        // At most one request every 120 ms, always ending on the latest level.
        volumeWorker = scope.launch {
            var lastSent: Int? = null
            while (current == attempt) {
                val target = volumeTarget ?: break
                if (target == lastSent) break
                if (!requestSent("audio/setVolume", mapOf("volume" to target), "setVolume")) { notice = "Volume could not be sent."; break }
                lastSent = target
                delay(120)
            }
            if (current == attempt) volumeWorker = null
        }
    }

    fun toggleMute() {
        if (!ready) return
        val current = muted
        if (current == null) { press(RemoteButton.Mute); return }
        muted = !current
        if (demo) { notice = if (current) "Demo: Unmuted" else "Demo: Muted"; return }
        scope.launch {
            if (!requestSent("audio/setMute", mapOf("mute" to !current), "setMute")) { muted = current; notice = "Mute could not be sent." }
        }
    }

    fun turnOff() {
        if (!ready) return
        if (demo) { notice = "Demo: TV off"; return }
        scope.launch { if (!requestSent("system/turnOff", purpose = "power")) notice = "Power off could not be sent." }
    }

    fun togglePlayback() {
        if (!ready || playbackBusy) return
        if (demo) { setPlayback(if (demoPlaying) PlaybackAction.Pause else PlaybackAction.Play); return }
        sendPlaybackRequest(null)
    }

    fun setPlayback(action: PlaybackAction) {
        if (!ready || playbackBusy) return
        if (demo) {
            demoPlaying = action == PlaybackAction.Play
            notice = if (demoPlaying) "Demo: Play" else "Demo: Pause"
            return
        }
        sendPlaybackRequest(action)
    }

    fun dismissPlaybackChoice() { choosePlayback = false }

    private fun sendPlaybackRequest(action: PlaybackAction?) {
        val id = UUID.randomUUID().toString()
        playbackRequestID = id
        playbackTimeout = scope.launch {
            delay(4_000)
            if (playbackRequestID != id) return@launch
            resetPlaybackRequest()
            if (action == null) choosePlayback = true else notice = "Playback was not confirmed. Check the TV before trying again."
        }
        scope.launch {
            if (playbackRequestID != id) return@launch
            val uri = action?.let { "media.controls/" + it.wireName } ?: "com.webos.media/getForegroundAppInfo"
            if (!requestSent(uri, purpose = if (action == null) "playbackState" else "playbackCommand", id = id)) {
                if (playbackRequestID != id) return@launch
                resetPlaybackRequest()
                notice = "Playback request could not be sent."
            }
        }
    }

    private fun resetPlaybackRequest() {
        playbackRequestID?.let { pending.remove(it) }
        playbackTimeout?.cancel(); playbackTimeout = null
        playbackRequestID = null
        choosePlayback = false
    }

    fun launch(app: InstalledApp) {
        if (installedApps.none { it.id == app.id }) { notice = "Refresh apps before launching this app."; return }
        if (demo) { notice = "Demo: ${app.title}"; return }
        scope.launch { if (!requestSent("system.launcher/launch", mapOf("id" to app.id))) notice = "App launch could not be sent." }
    }

    fun refreshApps() {
        if (demo) {
            applyDiscoveredApps(JSONObject().put("apps", JSONArray(demoCatalog.map { JSONObject().put("id", it.id).put("title", it.title) })))
            return
        }
        if (!ready || appsLoading) return
        appsLoading = true; appsError = null
        val current = attempt
        val id = "apps-" + UUID.randomUUID()
        appsRequestID = id
        appsTimeout = scope.launch {
            delay(DISCOVERY_TIMEOUT_MS)
            if (attempt != current || appsRequestID != id) return@launch
            finishAppDiscovery("The app list timed out. Try Refresh.")
        }
        scope.launch {
            if (attempt != current || appsRequestID != id) return@launch
            if (!requestSent("com.webos.applicationManager/listApps", purpose = "installedApps", id = id)) {
                if (attempt != current || appsRequestID != id) return@launch
                finishAppDiscovery("The app list could not be requested. Try Refresh.")
            }
        }
    }

    fun applyDiscoveredApps(payload: JSONObject) {
        try {
            val inputApps = inputs.mapNotNull { it.appID }.toSet()
            val apps = InstalledApp.decodeCatalog(payload).filter { it.id !in inputApps }
            appLibrary = appLibrary.replaceApps(apps)
            settings.putStringList(favoritesKey, appLibrary.favoriteIDs)
            finishAppDiscovery(null)
        } catch (e: RemoteException) {
            finishAppDiscovery(e.message)
        }
    }

    private fun finishAppDiscovery(error: String?) {
        appsTimeout?.cancel()
        appsRequestID?.let { pending.remove(it) }
        appsRequestID = null; appsLoading = false; appsError = error
    }

    fun refreshInputs() {
        if (demo || !ready || inputsLoading) return
        inputsLoading = true; inputsError = null
        val current = attempt
        val id = "inputs-" + UUID.randomUUID()
        inputsRequestID = id
        inputsTimeout = scope.launch {
            delay(DISCOVERY_TIMEOUT_MS)
            if (attempt != current || inputsRequestID != id) return@launch
            finishInputDiscovery("The input list timed out. Try Refresh.")
        }
        scope.launch {
            if (attempt != current) return@launch
            if (!requestSent("tv/getExternalInputList", purpose = "inputs", id = id)) {
                if (attempt != current || inputsRequestID != id) return@launch
                finishInputDiscovery("The input list could not be requested. Try Refresh.")
            }
        }
    }

    fun applyDiscoveredInputs(payload: JSONObject) {
        try {
            inputs = TvInput.decodeCatalog(payload)
            if (installedApps.isNotEmpty()) {
                val inputApps = inputs.mapNotNull { it.appID }.toSet()
                appLibrary = appLibrary.replaceApps(installedApps.filter { it.id !in inputApps })
                settings.putStringList(favoritesKey, appLibrary.favoriteIDs)
            }
            finishInputDiscovery(null)
        } catch (e: RemoteException) {
            finishInputDiscovery(e.message)
        }
    }

    private fun finishInputDiscovery(error: String?) {
        inputsTimeout?.cancel()
        inputsRequestID?.let { pending.remove(it) }
        inputsRequestID = null; inputsLoading = false; inputsError = error
    }

    fun switchInput(input: TvInput) {
        if (inputs.none { it.id == input.id }) { notice = "Refresh inputs before switching."; return }
        keyboard.close()
        if (demo) { notice = "Demo: " + input.title; return }
        scope.launch { if (!requestSent("tv/switchInput", mapOf("inputId" to input.id))) notice = "Input switch could not be sent." }
    }

    fun setFavorite(id: String, selected: Boolean) {
        if (appsLoading) return
        appLibrary = appLibrary.setFavorite(id, selected)
        settings.putStringList(favoritesKey, appLibrary.favoriteIDs)
    }

    fun moveFavorites(offsets: Set<Int>, destination: Int) {
        if (appsLoading) return
        appLibrary = appLibrary.moveFavorites(offsets, destination)
        settings.putStringList(favoritesKey, appLibrary.favoriteIDs)
    }

    fun saveDiscoveredWakeAddresses(payload: JSONObject, tv: TvEndpoint) {
        if (demo || tv.host != host || payload.bool("returnValue") == false) return
        val connected = ArrayList<String>()
        val unspecified = ArrayList<String>()
        for (key in listOf("wiredInfo", "wifiInfo")) {
            val info = payload.obj(key) ?: continue
            val packet = WakePacket.parse(info.str("macAddress") ?: continue) ?: continue
            when (info.str("state")?.lowercase()) {
                "connected" -> connected += packet.address
                null -> unspecified += packet.address
                else -> {}
            }
        }
        // Some TVs report both MACs without identifying which adapter is in use.
        val candidates = connected.ifEmpty { unspecified }
        val first = candidates.firstOrNull() ?: return
        discoveredWakeMACs = listOf(first) + candidates.drop(1).filter { it != first }
        settings.putStringList("discoveredWakeMACs.$host", discoveredWakeMACs)
    }

    fun useDiscoveredWakeAddresses() {
        manualWakeMAC = null
        settings.remove("wakeMAC.$host")
        wakeNotice = ""
    }

    fun applyForegroundApp(payload: JSONObject) {
        val id = payload.str("appId")?.takeIf { it.isNotEmpty() } ?: return
        val previous = foregroundAppID
        if (previous != null && previous != id) {
            resetPlaybackRequest()
            keyboard.reset()
        }
        foregroundAppID = id
    }

    fun openTVKeyboard() = keyboard.open()

    fun updateLiveText(text: String, marked: Boolean) = keyboard.update(text, marked)

    fun submitLiveText() = keyboard.submit()

    fun closeLiveKeyboard() = keyboard.close()

    private companion object {
        const val DEFAULT_HOST = "10.0.0.9"
        const val DEMO_STATUS = "Demo • no TV connection"
        const val CONNECT_TIMEOUT_MS = 40_000L
        const val DISCOVERY_TIMEOUT_MS = 8_000L
        val TV_SPEAKERS = setOf("tv_speaker", "tv_speaker_headphone", "headphone")
        val demoCatalog = (TvApp.entries.map { InstalledApp(it.id, it.displayName) } + InstalledApp("netflix", "Netflix"))
            .sortedWith { a, b -> TextOrder.compare(a.title, b.title) }
    }
}
