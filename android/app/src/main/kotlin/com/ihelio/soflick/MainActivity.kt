package com.ihelio.soflick

import androidx.compose.runtime.DisposableEffect
import androidx.activity.SystemBarStyle
import android.graphics.Color
import android.content.Context
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import androidx.lifecycle.viewmodel.compose.viewModel
import com.ihelio.soflick.tv.InMemorySecretStore
import com.ihelio.soflick.tv.KeystoreSecretStore
import com.ihelio.soflick.tv.LocalNetwork
import com.ihelio.soflick.tv.OkHttpTransport
import com.ihelio.soflick.tv.PrefsSettings
import com.ihelio.soflick.tv.RemoteModel
import com.ihelio.soflick.tv.WakeOnLan
import com.ihelio.soflick.ui.SoflickApp
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel

/** Owns the model so a rotation or a theme change never drops the TV connection. */
class RemoteHolder(val model: RemoteModel, private val scope: CoroutineScope) : ViewModel() {
    override fun onCleared() = scope.cancel()
}

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // The app is always dark, so the system bars need light icons whatever the phone's theme.
        enableEdgeToEdge(SystemBarStyle.dark(Color.TRANSPARENT), SystemBarStyle.dark(Color.TRANSPARENT))
        // Launch extras let the instrumented tests start the offline demo, as the iOS UI tests do with launch arguments.
        val demo = intent.getBooleanExtra(EXTRA_DEMO, false)
        val soundOutput = intent.getStringExtra(EXTRA_DEMO_SOUND_OUTPUT)
        val factory = viewModelFactory {
            initializer {
                val settings = PrefsSettings(applicationContext.getSharedPreferences(if (demo) "soflick-demo" else "soflick", Context.MODE_PRIVATE))
                if (demo && soundOutput != null) settings.putString("demoSoundOutput", soundOutput)
                val lan = LocalNetwork(applicationContext)
                // Not Main.immediate: the model assigns each Job to a field that the Job clears when it ends,
                // so a coroutine must never finish before launch() returns.
                val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
                RemoteHolder(
                    RemoteModel(
                        demo = demo,
                        settings = settings,
                        secrets = if (demo) InMemorySecretStore() else KeystoreSecretStore(applicationContext),
                        transport = OkHttpTransport(lan::reaching),
                        sendWake = { endpoint, packet -> WakeOnLan.send(endpoint, packet, lan.reaching(endpoint.host)) },
                        scope = scope,
                    ),
                    scope,
                )
            }
        }
        setContent {
            val holder: RemoteHolder = viewModel(factory = factory)
            DisposableEffect(holder) {
                val observer = LifecycleEventObserver { _, event ->
                    when (event) {
                        Lifecycle.Event.ON_RESUME -> holder.model.didBecomeActive()
                        Lifecycle.Event.ON_STOP -> holder.model.didEnterBackground()
                        else -> {}
                    }
                }
                lifecycle.addObserver(observer)
                onDispose { lifecycle.removeObserver(observer) }
            }
            SoflickApp(holder.model)
        }
    }

    companion object {
        const val EXTRA_DEMO = "demo"
        const val EXTRA_DEMO_SOUND_OUTPUT = "demoSoundOutput"
    }
}
