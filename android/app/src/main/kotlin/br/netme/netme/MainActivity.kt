package br.netme.netme

import android.app.UiModeManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.wifi.WifiManager
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private var multicast: WifiManager.MulticastLock? = null
    private var player: PlayerBridge? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        player = PlayerBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "netme/media")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setTracking" -> {
                        SessionLog.setEnabled(this, call.arguments == true)
                        result.success(null)
                    }
                    "canDetect" -> result.success(canDetect())
                    "hasAccess" -> result.success(hasAccess())
                    "openAccessSettings" -> {
                        startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                        result.success(null)
                    }
                    // A abertura vem antes do app: o Android guarda o tema para ela.
                    "theme" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            getSystemService(UiModeManager::class.java).setApplicationNightMode(
                                when (call.arguments) {
                                    "light" -> UiModeManager.MODE_NIGHT_NO
                                    "dark" -> UiModeManager.MODE_NIGHT_YES
                                    else -> UiModeManager.MODE_NIGHT_AUTO
                                })
                        }
                        result.success(null)
                    }
                    "hidePreview" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            setRecentsScreenshotEnabled(call.arguments != true)
                        }
                        result.success(null)
                    }
                    "drain" -> {
                        MediaWatcherService.current?.review()
                        result.success(SessionLog.drain(this))
                    }
                    "live" -> {
                        MediaWatcherService.current?.review()
                        result.success(SessionLog.live(this))
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        player?.close()
        player = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    // Sem esta trava, vários aparelhos descartam o broadcast que descobre o PC.
    override fun onStart() {
        super.onStart()
        val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        multicast = wifi.createMulticastLock("netme").apply {
            setReferenceCounted(false)
            acquire()
        }
    }

    override fun onStop() {
        multicast?.release()
        super.onStop()
    }

    /** O APK feito para abrir no aparelho vem sem o serviço de detecção. */
    private fun canDetect() = runCatching {
        packageManager.getServiceInfo(ComponentName(this, MediaWatcherService::class.java), 0)
    }.isSuccess

    private fun hasAccess(): Boolean {
        val me = ComponentName(this, MediaWatcherService::class.java)
        val enabled = Settings.Secure.getString(contentResolver, "enabled_notification_listeners")
        return enabled.orEmpty().split(":").any { ComponentName.unflattenFromString(it) == me }
    }
}
