package local.photosearch.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.SystemClock

/**
 * Keeps the scan going when the app is in the background, with a progress
 * notification and a stop button.
 */
class ScanService : Service() {
    private var thread: Thread? = null
    private var lastNote = 0L

    override fun onBind(intent: Intent?): IBinder? = null

    private fun channel() {
        val nm = getSystemService(NotificationManager::class.java)
        if (nm.getNotificationChannel(CHANNEL) == null) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL, "סריקת הגלריה", NotificationManager.IMPORTANCE_LOW)
            )
        }
    }

    private fun note(done: Int, total: Int): Notification {
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE,
        )
        val stop = PendingIntent.getService(
            this, 1, Intent(this, ScanService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_IMMUTABLE,
        )
        return Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_search)
            .setContentTitle("סורק את הגלריה לחיפוש")
            .setContentText(if (total > 0) "$done מתוך $total" else "מתכונן…")
            .setProgress(total, done, total == 0)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(open)
            .addAction(Notification.Action.Builder(null, "עצור", stop).build())
            .build()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            Scanner.requestStop()
            return START_NOT_STICKY
        }
        channel()
        val n = note(0, 0)
        if (Build.VERSION.SDK_INT >= 29) {
            startForeground(NOTE_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } else {
            startForeground(NOTE_ID, n)
        }
        if (thread?.isAlive != true) {
            val nm = getSystemService(NotificationManager::class.java)
            thread = Thread {
                try {
                    Scanner.run(applicationContext) { done, total ->
                        val now = SystemClock.uptimeMillis()
                        if (now - lastNote > 1000) {
                            lastNote = now
                            nm.notify(NOTE_ID, note(done, total))
                        }
                    }
                } finally {
                    stopForeground(STOP_FOREGROUND_REMOVE)
                    stopSelf()
                }
            }.apply { name = "photosearch-scan"; start() }
        }
        return START_NOT_STICKY
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        Scanner.requestStop()
        stopSelf()
    }

    override fun onDestroy() {
        Scanner.requestStop()
        super.onDestroy()
    }

    companion object {
        const val CHANNEL = "scan"
        const val NOTE_ID = 7
        const val ACTION_STOP = "local.photosearch.STOP_SCAN"

        fun start(ctx: Context) {
            ctx.startForegroundService(Intent(ctx, ScanService::class.java))
        }
    }
}
