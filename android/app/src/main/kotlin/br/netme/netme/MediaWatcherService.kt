package br.netme.netme

import android.content.ComponentName
import android.content.Context
import android.media.MediaMetadata
import android.media.session.MediaController
import android.media.session.MediaSession
import android.media.session.MediaSessionManager
import android.media.session.PlaybackState
import android.os.Handler
import android.os.Looper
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

    /** Cópia do que está tocando ou pausado agora, para não se perder se o Android fechar o app. */
    fun setLive(c: Context, items: JSONArray) = prefs(c).edit().putString("live", items.toString()).apply()
    fun live(c: Context) = prefs(c).getString("live", "[]")!!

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
        private var pausedAt = 0L

        init {
            // O app foi fechado no meio: continua de onde a cópia parou.
            leftovers.firstOrNull { it.getString("service") == service && it.getJSONArray("texts") == JSONArray(texts) }
                ?.let {
                    startedAt = it.getLong("start")
                    played = it.getLong("played")
                    pausedAt = SystemClock.elapsedRealtime()
                    leftovers.remove(it)
                }
            onPlaybackStateChanged(controller.playbackState)
        }

        val playing get() = playingSince != 0L
        private val duration get() = controller.metadata?.getLong(MediaMetadata.METADATA_KEY_DURATION) ?: 0L

        /** O app só informa a posição ao tocar ou pausar: soma o que passou desde então. */
        private val position: Long
            get() {
                val s = controller.playbackState ?: return 0L
                if (s.state != PlaybackState.STATE_PLAYING) return s.position
                val since = SystemClock.elapsedRealtime() - s.lastPositionUpdateTime
                return s.position + (since * s.playbackSpeed).toLong()
            }

        private fun total() = played + if (playing) SystemClock.elapsedRealtime() - playingSince else 0L

        fun snapshot(): JSONObject? = if (startedAt == 0L) null else JSONObject().apply {
            put("service", service)
            put("texts", JSONArray(texts))
            put("start", startedAt)
            put("played", total())
            put("playing", playing)
            put("position", position)
            put("duration", duration)
        }

        /** Parou nos créditos, ou parou faz tempo. */
        fun over(): Boolean = !playing && startedAt != 0L &&
            ((duration > 0 && position >= duration * 0.9) ||
                (pausedAt != 0L && SystemClock.elapsedRealtime() - pausedAt > PAUSE_LIMIT))

        override fun onMetadataChanged(metadata: MediaMetadata?) {
            val now = textsOf(metadata)
            if (now == texts) return
            // Durante a abertura o título costuma chegar atrasado: mantém o tempo.
            if (texts.isNotEmpty()) flush()
            texts = now
            save()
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
                pausedAt = now
            }
            if (state?.state == PlaybackState.STATE_STOPPED) flush()
            save()
            if (playing) tickSoon()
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
            save()
        }
    }

    // ---- Cópia do que está em andamento ----

    private val leftovers = mutableListOf<JSONObject>()
    private val main = Handler(Looper.getMainLooper())
    private val tick = Runnable {
        save()
        if (watchers.values.any { it.playing }) tickSoon()
    }

    private fun tickSoon() {
        main.removeCallbacks(tick)
        main.postDelayed(tick, 60_000)
    }

    private fun save() {
        val on = SessionLog.isEnabled(this)
        SessionLog.setLive(this, JSONArray(if (on) watchers.values.mapNotNull { it.snapshot() } else emptyList<JSONObject>()))
    }

    /** O app abriu: entrega o que já acabou e atualiza o que continua. */
    fun review() {
        watchers.values.filter { it.over() }.forEach { it.flush() }
        save()
    }

    private val watchers = mutableMapOf<MediaSession.Token, Watcher>()
    private var manager: MediaSessionManager? = null
    private val onChange =
        MediaSessionManager.OnActiveSessionsChangedListener { update(it.orEmpty()) }

    override fun onListenerConnected() {
        current = this
        leftovers.clear()
        val saved = JSONArray(SessionLog.live(this))
        for (i in 0 until saved.length()) leftovers.add(saved.getJSONObject(i))
        val me = ComponentName(this, MediaWatcherService::class.java)
        manager = (getSystemService(Context.MEDIA_SESSION_SERVICE) as MediaSessionManager).also {
            it.addOnActiveSessionsChangedListener(onChange, me)
            update(it.getActiveSessions(me))
        }
        // O que não está mais aberto terminou enquanto o app estava fechado.
        leftovers.filter { it.getLong("played") >= 60_000 }.forEach { SessionLog.add(this, it) }
        leftovers.clear()
        save()
    }

    override fun onListenerDisconnected() {
        current = null
        main.removeCallbacks(tick)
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
            if (w.playing) tickSoon()
        }
        if (leftovers.isEmpty()) save()
    }

    companion object {
        private const val PAUSE_LIMIT = 30 * 60_000L

        /** O serviço e a tela rodam no mesmo processo. */
        var current: MediaWatcherService? = null
            private set

        private val KEYS = listOf(
            MediaMetadata.METADATA_KEY_TITLE,
            MediaMetadata.METADATA_KEY_DISPLAY_TITLE,
            MediaMetadata.METADATA_KEY_DISPLAY_SUBTITLE,
            MediaMetadata.METADATA_KEY_ARTIST,
            MediaMetadata.METADATA_KEY_ALBUM,
            MediaMetadata.METADATA_KEY_ALBUM_ARTIST,
            MediaMetadata.METADATA_KEY_DISPLAY_DESCRIPTION,
        )

        private fun textsOf(m: MediaMetadata?): List<String> =
            if (m == null) emptyList()
            else KEYS.mapNotNull { m.getText(it)?.toString()?.trim() }
                .filter { it.length in 1..150 }
                .distinct()
    }
}
