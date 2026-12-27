package app.vercel.musify_adv

import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapRegionDecoder
import android.graphics.Rect
import android.net.ConnectivityManager
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts.PickMultipleVisualMedia
import androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.io.ByteArrayOutputStream
import kotlin.concurrent.thread
import kotlin.math.min
import kotlin.math.roundToInt

private const val PICK_PICTURES = 7001

/** Answers lib/phone.dart. */
class Phone : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler, PluginRegistry.ActivityResultListener {
    private lateinit var context: Context
    private lateinit var channel: MethodChannel
    private var screen: ActivityPluginBinding? = null
    private val picker = PickMultipleVisualMedia()

    /** Hears which pictures you picked. */
    private var picking: MethodChannel.Result? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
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
            "pickPictures" -> {
                picking?.success(null)
                picking = null
                val intent = picker.createIntent(context, PickVisualMediaRequest(PickVisualMedia.ImageOnly))
                    // MediaStore.EXTRA_PICK_IMAGES_IN_ORDER: numbers them as you tap. The songs come in that order.
                    .putExtra("android.provider.extra.PICK_IMAGES_IN_ORDER", true)
                screen!!.activity.startActivityForResult(intent, PICK_PICTURES)
                picking = result
            }
            "slices" -> thread {
                val done = runCatching { slices(context, Uri.parse(call.arguments as String)) }
                Handler(Looper.getMainLooper()).post {
                    done.fold({ result.success(it) }, { result.error("picture", it.toString(), null) })
                }
            }
            else -> result.notImplemented()
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != PICK_PICTURES) return false
        picking?.success(picker.parseResult(resultCode, data).map { it.toString() })
        picking = null
        return true
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "musify/phone")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) = channel.setMethodCallHandler(null)

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        screen = binding
        binding.addActivityResultListener(this)
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) = onAttachedToActivity(binding)

    override fun onDetachedFromActivity() {
        screen?.removeActivityResultListener(this)
        screen = null
    }

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()
}

/**
 * A screenshot as JPEGs for the reader, cut as frontend/lib/playlist-import.ts does it: 1080 wide, 3000 high, and 200 of
 * each again on the next, so a row that is cut through is whole on one of them. Only one piece is in memory at a time.
 */
private fun slices(context: Context, picture: Uri): List<ByteArray> {
    val source = context.contentResolver.openInputStream(picture)!!.use {
        @Suppress("DEPRECATION") BitmapRegionDecoder.newInstance(it, false)
    }!!
    val scale = min(1f, 1080f / source.width)
    val options = BitmapFactory.Options().apply { inSampleSize = source.width / 1080 }
    val slices = mutableListOf<ByteArray>()
    var top = 0
    while (true) {
        val bottom = min(source.height, top + (3000 / scale).roundToInt())
        val piece = source.decodeRegion(Rect(0, top, source.width, bottom), options)
        val width = (source.width * scale).roundToInt()
        val height = ((bottom - top) * scale).roundToInt().coerceAtLeast(1)
        val jpeg = ByteArrayOutputStream()
        Bitmap.createScaledBitmap(piece, width, height, true).compress(Bitmap.CompressFormat.JPEG, 85, jpeg)
        slices += jpeg.toByteArray()
        if (bottom == source.height) break
        top = bottom - (200 / scale).roundToInt()
    }
    source.recycle()
    return slices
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
