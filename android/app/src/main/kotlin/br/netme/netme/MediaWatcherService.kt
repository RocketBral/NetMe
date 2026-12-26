package br.netme.netme

import android.content.ComponentName
import android.content.Context
import android.media.MediaMetadata
import android.media.session.MediaController
import android.media.session.MediaSession
import android.media.session.MediaSessionManager
import android.media.session.PlaybackState
import android.os.SystemClock
import android.service.notification.NotificationListenerService
import org.json.JSONArray
import org.json.JSONObject

/** Sessões terminadas, guardadas até o app abrir e recolher. */
object SessionLog {
    private const val MAX = 500
    private fun prefs(c: Context) = c.getSharedPreferences("media_log", Context.MODE_PRIVATE)

    fun isEnabled(c: Context) = prefs(c).getBoolean("enabled", false)
    fun setEnabled(c: Context, on: Boolean) = prefs(c).edit().putBoolean("enabled", on).apply()

    @Synchronized
    fun add(c: Context, item: JSONObject) {
        val list = JSONArray(prefs(c).getString("sessions", "[]"))
        list.put(item)
        while (list.length() > MAX) list.remove(0)
        prefs(c).edit().putString("sessions", list.toString()).apply()
    }

    @Synchronized
    fun drain(c: Context): String {
        val all = prefs(c).getString("sessions", "[]")!!
        prefs(c).edit().remove("sessions").commit()
        return all
    }
}

/**
 * O Android só deixa ler sessões de mídia com o acesso a notificações liberado.
 * As notificações em si nunca são lidas, e só os apps da lista são observados.
 */
class MediaWatcherService : NotificationListenerService() {
    private val services = mapOf(
        "com.netflix.mediaclient" to "Netflix",
        "com.disney.disneyplus" to "Disney+",
        "com.amazon.avod.thirdpartyclient" to "Prime Video",
        "com.wbd.stream" to "HBO Max",
        "com.globo.globotv" to "Globoplay",
        "com.cbs.app" to "Paramount+",
        "com.cbs.ca" to "Paramount+",
        "com.apple.atve.androidtv.appletv" to "Apple TV",
        "com.crunchyroll.crunchyroid" to "Crunchyroll",
        "com.mubi" to "MUBI",
        "com.stremio.one" to "Stremio",
        "com.plexapp.android" to "Plex",
        "org.videolan.vlc" to "Arquivo pessoal",
        "com.mxtech.videoplayer.ad" to "Arquivo pessoal",
    )

    private inner class Watcher(val controller: MediaController, val service: String) :
        MediaController.Callback() {
        private var texts = textsOf(controller.metadata)
        private var startedAt = 0L
        private var playingSince = 0L
        private var played = 0L

        init {
            onPlaybackStateChanged(controller.playbackState)
        }

        override fun onMetadataChanged(metadata: MediaMetadata?) {
            val now = textsOf(metadata)
            if (now == texts) return
            // Durante a abertura o título costuma chegar atrasado: mantém o tempo.
            if (texts.isNotEmpty()) flush()
            texts = now
        }

        override fun onPlaybackStateChanged(state: PlaybackState?) {
            val playing = state?.state == PlaybackState.STATE_PLAYING
            val now = SystemClock.elapsedRealtime()
            if (playing && playingSince == 0L) {
                playingSince = now
                if (startedAt == 0L) startedAt = System.currentTimeMillis()
            } else if (!playing && playingSince != 0L) {
                played += now - playingSince
                playingSince = 0L
            }
            if (state?.state == PlaybackState.STATE_STOPPED) flush()
        }

        override fun onSessionDestroyed() = close()

        fun flush() {
            val now = SystemClock.elapsedRealtime()
            if (playingSince != 0L) {
                played += now - playingSince
                playingSince = now
            }
            if (played >= 60_000 && SessionLog.isEnabled(this@MediaWatcherService)) {
                SessionLog.add(this@MediaWatcherService, JSONObject().apply {
                    put("service", service)
                    put("texts", JSONArray(texts))
                    put("start", startedAt)
                    put("played", played)
                })
            }
            played = 0L
            startedAt = if (playingSince != 0L) System.currentTimeMillis() else 0L
        }

        fun close() {
            flush()
            controller.unregisterCallback(this)
            watchers.remove(controller.sessionToken)
        }
    }

    private val watchers = mutableMapOf<MediaSession.Token, Watcher>()
    private var manager: MediaSessionManager? = null
    private val onChange =
        MediaSessionManager.OnActiveSessionsChangedListener { update(it.orEmpty()) }

    override fun onListenerConnected() {
        val me = ComponentName(this, MediaWatcherService::class.java)
        manager = (getSystemService(Context.MEDIA_SESSION_SERVICE) as MediaSessionManager).also {
            it.addOnActiveSessionsChangedListener(onChange, me)
            update(it.getActiveSessions(me))
        }
    }

    override fun onListenerDisconnected() {
        manager?.removeOnActiveSessionsChangedListener(onChange)
        watchers.values.toList().forEach { it.close() }
    }

    private fun update(active: List<MediaController>) {
        val tokens = active.map { it.sessionToken }.toSet()
        watchers.filterKeys { it !in tokens }.values.toList().forEach { it.close() }
        for (c in active) {
            val service = services[c.packageName] ?: continue
            if (c.sessionToken in watchers) continue
            val w = Watcher(c, service)
            watchers[c.sessionToken] = w
            c.registerCallback(w)
        }
    }

    companion object {
        private val KEYS = listOf(
            MediaMetadata.METADATA_KEY_TITLE,
            MediaMetadata.METADATA_KEY_DISPLAY_TITLE,
            MediaMetadata.METADATA_KEY_DISPLAY_SUBTITLE,
            MediaMetadata.METADATA_KEY_ARTIST,
            MediaMetadata.METADATA_KEY_ALBUM,
        )

        private fun textsOf(m: MediaMetadata?): List<String> =
            if (m == null) emptyList()
            else KEYS.mapNotNull { m.getText(it)?.toString()?.trim() }
                .filter { it.isNotEmpty() }
                .distinct()
    }
}
