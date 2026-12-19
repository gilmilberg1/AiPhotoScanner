package local.photosearch.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.os.Build
import android.util.Size
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.PeriodicWorkRequest
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import java.util.Calendar
import java.util.concurrent.TimeUnit

/**
 * "On this day": once a day, in the morning, a notification with a photo
 * taken on this date in an earlier year. Only when there are good photos,
 * and never twice a day. Can be switched off in the app.
 */
object Memories {
    private const val WORK = "memories"
    const val CHANNEL = "memories"
    const val EXTRA = "photosearch.open"
    private const val NOTE_ID = 9

    fun enabled(ctx: Context) =
        ctx.getSharedPreferences("prefs", Context.MODE_PRIVATE).getString("memories", "on") != "off"

    /** Schedules (or cancels) the daily reminder; safe to call on every start. */
    fun schedule(ctx: Context) {
        val wm = WorkManager.getInstance(ctx)
        if (!enabled(ctx)) { wm.cancelUniqueWork(WORK); return }
        val now = Calendar.getInstance()
        val next = (now.clone() as Calendar).apply {
            set(Calendar.HOUR_OF_DAY, 9); set(Calendar.MINUTE, 0); set(Calendar.SECOND, 0)
            if (!after(now)) add(Calendar.DAY_OF_MONTH, 1)
        }
        val req = PeriodicWorkRequest.Builder(MemoriesWorker::class.java, 24, TimeUnit.HOURS)
            .setInitialDelay(next.timeInMillis - now.timeInMillis, TimeUnit.MILLISECONDS)
            .build()
        wm.enqueueUniquePeriodicWork(WORK, ExistingPeriodicWorkPolicy.KEEP, req)
    }

    fun yearsAgoText(years: Int) = when (years) {
        1 -> "לפני שנה"
        2 -> "לפני שנתיים"
        else -> "לפני $years שנים"
    }

    /** Shows today's memory if there is one. Returns true when it showed one. */
    fun notifyToday(ctx: Context): Boolean {
        if (!enabled(ctx)) return false
        if (Build.VERSION.SDK_INT >= 33 &&
            ctx.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) return false
        val prefs = ctx.getSharedPreferences("prefs", Context.MODE_PRIVATE)
        val today = Calendar.getInstance().let { "${it.get(Calendar.YEAR)}-${it.get(Calendar.DAY_OF_YEAR)}" }
        if (prefs.getString("memoriesShown", null) == today) return false
        val ids = Cleanup.onThisDay(ctx)
        if (ids.size < 2) return false
        val first = Library.get(ctx, ids.first()) ?: return false
        val thisYear = Calendar.getInstance().get(Calendar.YEAR)
        val years = thisYear - Calendar.getInstance().apply { timeInMillis = first.date }.get(Calendar.YEAR)

        val nm = ctx.getSystemService(NotificationManager::class.java)
        if (nm.getNotificationChannel(CHANNEL) == null) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL, "ביום הזה", NotificationManager.IMPORTANCE_DEFAULT)
            )
        }
        val open = PendingIntent.getActivity(
            ctx, 3,
            Intent(ctx, MainActivity::class.java).putExtra(EXTRA, "memories")
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val picture: Bitmap? = try {
            ctx.contentResolver.loadThumbnail(Photos.uri(first.id), Size(768, 768), null)
        } catch (e: Exception) { null }
        val b = Notification.Builder(ctx, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_search)
            .setContentTitle("ביום הזה, ${yearsAgoText(years)}")
            .setContentText("${ids.size} תמונות מהתאריך הזה בשנים קודמות")
            .setContentIntent(open)
            .setAutoCancel(true)
        if (picture != null) {
            b.setLargeIcon(picture)
            b.setStyle(Notification.BigPictureStyle().bigPicture(picture))
        }
        nm.notify(NOTE_ID, b.build())
        prefs.edit().putString("memoriesShown", today).apply()
        return true
    }
}

class MemoriesWorker(ctx: Context, params: WorkerParameters) : Worker(ctx, params) {
    override fun doWork(): Result {
        try { Memories.notifyToday(applicationContext) } catch (_: Throwable) {}
        return Result.success()
    }
}
