package app.vercel.musify_adv

import android.app.AppComponentFactory
import android.app.Service
import android.content.Context
import android.content.Intent
import android.support.v4.media.MediaMetadataCompat
import android.support.v4.media.session.MediaControllerCompat
import android.support.v4.media.session.MediaSessionCompat
import android.support.v4.media.session.PlaybackStateCompat
import android.util.Log
import android.view.KeyEvent
import com.ryanheise.audioservice.AudioService
import com.ryanheise.audioservice.AudioServicePlugin
import com.ryanheise.audioservice.MediaButtonReceiver

// audio_service treats a headset's Play and Pause keys as one play/pause toggle, so taking out an earbud
// starts paused music (https://github.com/ryanheise/audio_service/issues/1181). These classes keep them apart.

private fun Intent.key(): KeyEvent? =
    @Suppress("DEPRECATION") getParcelableExtra(Intent.EXTRA_KEY_EVENT)

class MusifyAudioService : AudioService() {
    override fun onCreate() {
        super.onCreate()
        answerDart(AudioServicePlugin.getFlutterEngine(this), applicationContext)
        try {
            val field = AudioService::class.java.getDeclaredField("mediaSession").apply { isAccessible = true }
            val session = field.get(this) as MediaSessionCompat
            session.setCallback(Keys())
            session.controller.registerCallback(Changes())
        } catch (e: Exception) {
            Log.e("Musify", "Headset Play and Pause keys act as a toggle, and the widget stands still", e)
        }
    }

    /** Tells the widget. */
    private inner class Changes : MediaControllerCompat.Callback() {
        /** What the widget hasn't heard yet. */
        private var news: MediaMetadataCompat? = null

        override fun onMetadataChanged(song: MediaMetadataCompat?) {
            news = song
            tell()
        }

        override fun onPlaybackStateChanged(state: PlaybackStateCompat?) = tell()

        private fun tell() {
            // Idle, the app only says what it would go on with, and a cover can still arrive after logging out.
            val song = if (playbackState == PlaybackStateCompat.STATE_NONE) null else news
            if (song != null) {
                news = null
                SongWidget.song(
                    this@MusifyAudioService,
                    song.getString(MediaMetadataCompat.METADATA_KEY_TITLE),
                    song.getString(MediaMetadataCompat.METADATA_KEY_ARTIST),
                    // Where audio_service keeps the picture. Comes a moment after the song.
                    song.getString("artCacheFile"),
                )
            }
            SongWidget.playing(this@MusifyAudioService, isPlaying)
        }
    }

    private inner class Keys : MediaSessionCallback() {
        override fun onMediaButtonEvent(intent: Intent): Boolean {
            val key = intent.key()
            when (key?.keyCode) {
                KeyEvent.KEYCODE_MEDIA_PLAY -> if (key.action == KeyEvent.ACTION_DOWN) onPlay()
                KeyEvent.KEYCODE_MEDIA_PAUSE -> if (key.action == KeyEvent.ACTION_DOWN) onPause()
                else -> return super.onMediaButtonEvent(intent)
            }
            return true
        }
    }
}

/** Headset keys while the app isn't running. Only Play may start it: Android stops an app that starts and doesn't play. */
class HeadsetReceiver : MediaButtonReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.key()?.keyCode) {
            KeyEvent.KEYCODE_MEDIA_PLAY, KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE, KeyEvent.KEYCODE_HEADSETHOOK ->
                super.onReceive(context, intent)
        }
    }
}

/** The package starts AudioService by its own name; this makes Android create ours in its place (Android 9 and later). */
class Components : AppComponentFactory() {
    override fun instantiateService(cl: ClassLoader, className: String, intent: Intent?): Service =
        if (className == AudioService::class.java.name) MusifyAudioService()
        else super.instantiateService(cl, className, intent)
}
