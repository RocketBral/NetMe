package br.netme.netme

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.wifi.WifiManager
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var multicast: WifiManager.MulticastLock? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "netme/media")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setTracking" -> {
                        SessionLog.setEnabled(this, call.arguments == true)
                        result.success(null)
                    }
                    "hasAccess" -> result.success(hasAccess())
                    "openAccessSettings" -> {
                        startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                        result.success(null)
                    }
                    "drain" -> result.success(SessionLog.drain(this))
                    else -> result.notImplemented()
                }
            }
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

    private fun hasAccess(): Boolean {
        val me = ComponentName(this, MediaWatcherService::class.java)
        val enabled = Settings.Secure.getString(contentResolver, "enabled_notification_listeners")
        return enabled.orEmpty().split(":").any { ComponentName.unflattenFromString(it) == me }
    }
}
