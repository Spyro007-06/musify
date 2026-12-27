package app.vercel.musify_adv

import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** Answers lib/phone.dart. */
fun answerDart(engine: FlutterEngine, context: Context) =
    MethodChannel(engine.dartExecutor.binaryMessenger, "musify/phone").setMethodCallHandler { call, result ->
        when (call.method) {
            "share" -> {
                val words = Intent(Intent.ACTION_SEND)
                    .setType("text/plain")
                    .putExtra(Intent.EXTRA_TEXT, call.arguments as String)
                context.startActivity(Intent.createChooser(words, null).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                result.success(null)
            }
            "bitrate" -> result.success(bitrate(context))
            "forgetSong" -> {
                SongWidget.song(context, null, null, null)
                // When Android ends a paused app, its notification stays, and audio_service doesn't know of that one later.
                context.getSystemService(NotificationManager::class.java).cancelAll()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

/** The steps are the website's (frontend/lib/audio/audio-engine.ts). */
private fun bitrate(context: Context): Int {
    val network = context.getSystemService(ConnectivityManager::class.java)
    val saving = network.isActiveNetworkMetered &&
        network.restrictBackgroundStatus == ConnectivityManager.RESTRICT_BACKGROUND_STATUS_ENABLED
    val kbps = network.getNetworkCapabilities(network.activeNetwork)?.linkDownstreamBandwidthKbps ?: return 320
    return when {
        kbps <= 70 -> 96
        saving || kbps < 700 -> 160
        else -> 320
    }
}
