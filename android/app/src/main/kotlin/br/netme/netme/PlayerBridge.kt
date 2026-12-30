package br.netme.netme

import android.Manifest
import android.app.Activity
import android.content.BroadcastReceiver
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaMetadataRetriever
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.provider.MediaStore
import android.provider.Settings
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.Charset
import java.nio.charset.CodingErrorAction
import java.util.concurrent.Executors

/** O que o reprodutor precisa do Android: arquivos, brilho, volume e foco de áudio. */
class PlayerBridge(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "netme/player")
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newFixedThreadPool(2)
    private val audio = activity.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private var focus: AudioFocusRequest? = null
    private var noisy: BroadcastReceiver? = null

    init {
        channel.setMethodCallHandler(::handle)
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "hasFiles" -> result.success(hasFiles())
            "askFiles" -> { askFiles(); result.success(null) }
            "roots" -> result.success(roots())
            "readText" -> background(result) { readText(File(call.arguments as String)) }
            "preview" -> background(result) {
                preview(File(call.argument<String>("from")!!), File(call.argument<String>("to")!!))
            }
            "fonts" -> background(result) { fonts(File(call.arguments as String)) }
            "savePicture" -> background(result) {
                savePicture(call.argument<ByteArray>("bytes")!!, call.argument<String>("name")!!)
            }
            "brightness" -> {
                call.argument<Double>("set")?.let { v ->
                    activity.window.attributes = activity.window.attributes.apply { screenBrightness = v.toFloat() }
                }
                result.success(brightness())
            }
            "volume" -> {
                val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                call.argument<Double>("set")?.let { v ->
                    audio.setStreamVolume(AudioManager.STREAM_MUSIC, Math.round(v * max).toInt(), 0)
                }
                result.success(audio.getStreamVolume(AudioManager.STREAM_MUSIC).toDouble() / max)
            }
            "playing" -> { playing(call.arguments == true); result.success(null) }
            "vibrate" -> { vibrate(call.arguments == true); result.success(null) }
            "close" -> {
                playing(false)
                releaseFocus()
                activity.window.attributes = activity.window.attributes.apply {
                    screenBrightness = WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun background(result: MethodChannel.Result, work: () -> Any?) {
        worker.execute {
            val r = runCatching(work)
            main.post {
                r.fold({ result.success(it) }, { result.error("player", it.message, null) })
            }
        }
    }

    fun close() {
        releaseFocus()
        channel.setMethodCallHandler(null)
        worker.shutdown()
    }

    @Suppress("DEPRECATION")
    private fun vibrate(twice: Boolean) {
        val motor = activity.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
        if (!motor.hasVibrator()) return
        when {
            Build.VERSION.SDK_INT < Build.VERSION_CODES.O ->
                if (twice) motor.vibrate(longArrayOf(0, 35, 80, 35), -1) else motor.vibrate(18)
            twice -> motor.vibrate(VibrationEffect.createWaveform(longArrayOf(0, 35, 80, 35), -1))
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q ->
                motor.vibrate(VibrationEffect.createPredefined(VibrationEffect.EFFECT_CLICK))
            else -> motor.vibrate(VibrationEffect.createOneShot(18, 90))
        }
    }

    // ---- Arquivos ----

    private fun hasFiles() =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) Environment.isExternalStorageManager()
        else activity.checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) ==
            PackageManager.PERMISSION_GRANTED

    private fun askFiles() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            activity.requestPermissions(arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE), 71)
            return
        }
        try {
            activity.startActivity(Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                Uri.parse("package:${activity.packageName}")))
        } catch (e: android.content.ActivityNotFoundException) {
            activity.startActivity(Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION))
        }
    }

    /** Memória do aparelho e cartões. */
    private fun roots() = activity.getExternalFilesDirs(null).filterNotNull()
        .map { it.path.substringBefore("/Android/data/") }

    // ---- Legendas ----

    private fun readText(file: File): String {
        require(file.length() < 20_000_000) { "Arquivo grande demais para uma legenda." }
        val b = file.readBytes()
        fun at(i: Int) = b.getOrNull(i)?.toInt()?.and(0xFF) ?: -1
        if (at(0) == 0xEF && at(1) == 0xBB && at(2) == 0xBF) return String(b, 3, b.size - 3, Charsets.UTF_8)
        if ((at(0) == 0xFF && at(1) == 0xFE) || (at(0) == 0xFE && at(1) == 0xFF)) return String(b, Charsets.UTF_16)
        strict(b, "UTF-8")?.let { return it }
        // Nos idiomas asiáticos os bytes altos vêm em pares e em sequência; nos
        // latinos, quase sempre isolados. A faixa de cada par diz o idioma.
        var pairs = 0
        var single = 0
        var runs = 0
        var end = -1
        var hangul = 0
        var kana = 0
        var i = 0
        while (i < b.size) {
            val c = at(i)
            val n = at(i + 1)
            if (c < 0x80) {
                i++
            } else if (n < 0x40 || (n < 0x80 && c !in 0x81..0x9F)) {
                single++
                i++
            } else {
                pairs++
                if (i != end) runs++
                if (c in 0xB0..0xC8 && n >= 0xA1) hangul++
                if ((c == 0x82 && n in 0x9F..0xF1) || (c == 0x83 && n in 0x40..0x96)) kana++
                i += 2
                end = i
            }
        }
        if (pairs > single * 2 && pairs > runs * 1.3) {
            val name = when {
                kana > pairs * 0.2 -> "windows-31j"
                hangul > pairs * 0.75 -> "x-windows-949"
                else -> "GB18030"
            }
            return String(b, Charset.forName(name))
        }
        return String(b, Charset.forName("windows-1252"))
    }

    private fun strict(b: ByteArray, name: String): String? {
        if (!Charset.isSupported(name)) return null
        return try {
            Charset.forName(name).newDecoder()
                .onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT)
                .decode(ByteBuffer.wrap(b)).toString()
        } catch (e: CharacterCodingException) {
            null
        }
    }

    /** Fontes do sistema para o estilo original das legendas, que não enxerga as do Android. */
    private fun fonts(dir: File): String {
        dir.mkdirs()
        for (name in listOf("Roboto-Regular.ttf", "NotoSansCJK-Regular.ttc")) {
            val from = File("/system/fonts", name)
            val to = File(dir, name)
            if (from.canRead() && to.length() != from.length()) from.copyTo(to, overwrite = true)
        }
        return dir.path
    }

    // ---- Imagens ----

    /** Grava uma miniatura e devolve a duração. Nem todo formato o Android conhece. */
    private fun preview(from: File, to: File): Long {
        val r = MediaMetadataRetriever()
        try {
            r.setDataSource(from.path)
            val ms = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0
            val at = ms * 1000 / 8
            val frame = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1)
                r.getScaledFrameAtTime(at, MediaMetadataRetriever.OPTION_CLOSEST_SYNC, 384, 384)
            else r.getFrameAtTime(at)
            if (frame != null) {
                to.parentFile?.mkdirs()
                val part = File(to.path + ".part")
                part.outputStream().use { frame.compress(Bitmap.CompressFormat.JPEG, 80, it) }
                part.renameTo(to)
            }
            return ms
        } finally {
            r.release()
        }
    }

    private fun savePicture(bytes: ByteArray, name: String): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = activity.contentResolver
            val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, ContentValues().apply {
                put(MediaStore.Images.Media.DISPLAY_NAME, name)
                put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
                put(MediaStore.Images.Media.RELATIVE_PATH, "Pictures/NetMe")
            }) ?: error("O Android recusou a imagem.")
            resolver.openOutputStream(uri)!!.use { it.write(bytes) }
            return uri.toString()
        }
        @Suppress("DEPRECATION")
        val dir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES), "NetMe")
        dir.mkdirs()
        val file = File(dir, name).apply { writeBytes(bytes) }
        MediaScannerConnection.scanFile(activity, arrayOf(file.path), null, null)
        return file.path
    }

    // ---- Tela e som ----

    private fun brightness(): Double {
        val own = activity.window.attributes.screenBrightness
        if (own >= 0) return own.toDouble()
        val system = Settings.System.getInt(activity.contentResolver, Settings.System.SCREEN_BRIGHTNESS, 128)
        return (system / 255.0).coerceIn(0.0, 1.0)
    }

    /** Tela acesa e vez no áudio: ligação, outro app ou fone desconectado pausam. */
    private fun playing(on: Boolean) {
        if (!on) {
            activity.window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            return
        }
        activity.window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        if (noisy == null) {
            noisy = object : BroadcastReceiver() {
                override fun onReceive(c: Context?, i: Intent?) = pause()
            }
            activity.registerReceiver(noisy, IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY))
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val request = focus ?: AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                .setAudioAttributes(AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MOVIE).build())
                .setOnAudioFocusChangeListener { change ->
                    if (change == AudioManager.AUDIOFOCUS_LOSS ||
                        change == AudioManager.AUDIOFOCUS_LOSS_TRANSIENT) pause()
                }
                .build().also { focus = it }
            audio.requestAudioFocus(request)
        }
    }

    private fun pause() {
        main.post { channel.invokeMethod("pause", null) }
    }

    private fun releaseFocus() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) focus?.let { audio.abandonAudioFocusRequest(it) }
        focus = null
        noisy?.let { activity.unregisterReceiver(it) }
        noisy = null
    }
}
