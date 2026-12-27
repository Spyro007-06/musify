package app.vercel.musify_adv

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.os.Bundle
import android.view.KeyEvent
import android.view.View
import android.widget.RemoteViews
import com.ryanheise.audioservice.MediaButtonReceiver
import com.ryanheise.audioservice.R as Icons

/** The song on the home screen, with play and skip. MusifyAudioService tells it what plays. */
class SongWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        if (ids.isEmpty()) return
        val song = saved(context)
        val title = song.getString("title", null)
        val app = context.packageManager.getLaunchIntentForPackage(context.packageName)!!
        for (id in ids) {
            val size = manager.getAppWidgetOptions(id)
            // shortcut: measured on an upright screen, give each way round its own picture if tablets matter.
            val height = size.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT)
            val high = height >= 140
            // Some launchers only say it after the first picture.
            val width = size.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH).takeIf { it > 0 } ?: 400
            val cover = song.getString("cover", null)?.let {
                if (high) cut(context, it, width, height, 24) else cut(context, it, 48, 48, 8)
            }
            val views = RemoteViews(context.packageName, if (high) R.layout.widget_high else R.layout.widget_row)
            fun show(view: Int, visible: Boolean) =
                views.setViewVisibility(view, if (visible) View.VISIBLE else View.GONE)

            views.setTextViewText(R.id.title, title ?: "Musify")
            views.setInt(R.id.title, "setMaxLines", if (!high && height >= 64) 2 else 1)
            views.setTextViewText(
                R.id.artist,
                if (title == null) "Nothing played yet" else song.getString("artist", ""),
            )
            if (cover == null) views.setImageViewResource(R.id.cover, R.drawable.mark)
            else views.setImageViewBitmap(R.id.cover, cover)
            views.setImageViewResource(
                R.id.play,
                if (playing) Icons.drawable.audio_service_pause else Icons.drawable.audio_service_play_arrow,
            )
            views.setContentDescription(R.id.play, if (playing) "Pause" else "Play")
            // In a row, the title keeps room for a word or two.
            show(R.id.previous, title != null && width >= if (high) 150 else 306)
            show(R.id.play, title != null)
            show(R.id.next, title != null && (high || width >= 250))
            show(R.id.cover, if (high) cover != null else width >= 180)

            views.setOnClickPendingIntent(
                android.R.id.background,
                PendingIntent.getActivity(context, 0, app, PendingIntent.FLAG_IMMUTABLE),
            )
            views.setOnClickPendingIntent(R.id.previous, press(context, KeyEvent.KEYCODE_MEDIA_PREVIOUS))
            // One key for both: if Android ended the app, the button still says Pause, and has to play.
            views.setOnClickPendingIntent(R.id.play, press(context, KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE))
            views.setOnClickPendingIntent(R.id.next, press(context, KeyEvent.KEYCODE_MEDIA_NEXT))
            manager.updateAppWidget(id, views)
        }
    }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, size: Bundle) =
        onUpdate(context, manager, intArrayOf(id))

    /** The same as the button in the notification, which also starts the app when it isn't running. */
    private fun press(context: Context, key: Int): PendingIntent = PendingIntent.getBroadcast(
        context,
        key,
        Intent(Intent.ACTION_MEDIA_BUTTON, null, context, MediaButtonReceiver::class.java)
            .addFlags(Intent.FLAG_RECEIVER_FOREGROUND)
            .putExtra(Intent.EXTRA_KEY_EVENT, KeyEvent(KeyEvent.ACTION_DOWN, key)),
        PendingIntent.FLAG_IMMUTABLE,
    )

    /** The picture in this size, in dp, with round corners: a widget can't clip it before Android 12. */
    private fun cut(context: Context, path: String, width: Int, height: Int, corner: Int): Bitmap? {
        val art = BitmapFactory.decodeFile(path) ?: return null
        val dp = context.resources.displayMetrics.density
        val area = RectF(0f, 0f, width * dp, height * dp)
        val scale = maxOf(area.width() / art.width, area.height() / art.height)
        val middle = Matrix().apply {
            setScale(scale, scale)
            postTranslate((area.width() - art.width * scale) / 2, (area.height() - art.height * scale) / 2)
        }
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        paint.shader = BitmapShader(art, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP).apply { setLocalMatrix(middle) }
        return Bitmap.createBitmap(area.width().toInt(), area.height().toInt(), Bitmap.Config.ARGB_8888).also {
            Canvas(it).drawRoundRect(area, corner * dp, corner * dp, paint)
        }
    }

    companion object {
        private var playing = false

        /** The last song stays on the widget while the app isn't running. */
        private fun saved(context: Context) = context.getSharedPreferences("widget", Context.MODE_PRIVATE)

        /** Another song, or null for none. */
        fun song(context: Context, title: String?, artist: String?, cover: String?) {
            saved(context).edit()
                .putString("title", title).putString("artist", artist).putString("cover", cover)
                .apply()
            redraw(context)
        }

        fun playing(context: Context, on: Boolean) {
            if (on == playing) return
            playing = on
            redraw(context)
        }

        private fun redraw(context: Context) {
            val manager = AppWidgetManager.getInstance(context) ?: return
            val ids = manager.getAppWidgetIds(ComponentName(context, SongWidget::class.java))
            SongWidget().onUpdate(context, manager, ids)
        }
    }
}
