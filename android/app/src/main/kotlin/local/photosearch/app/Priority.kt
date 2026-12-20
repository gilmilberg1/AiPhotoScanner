package local.photosearch.app

import android.os.Process
import android.os.SystemClock
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.ThreadFactory

/**
 * Keeps the screen first. Work the person is looking at (thumbnails) runs on
 * its own threads at a raised priority; long work (scanning, the cleanup
 * check) runs at background priority and waits while the person is touching
 * or scrolling the app.
 */
object Priority {
    @Volatile private var touchedAt = 0L

    /** The app says the person is touching or scrolling right now. */
    fun touched() { touchedAt = SystemClock.uptimeMillis() }

    /** True for a moment after the last touch or scroll. */
    val busy: Boolean get() = SystemClock.uptimeMillis() - touchedAt < QUIET_MS

    /** Long work calls this between items: it waits while the person is busy. */
    fun yieldToUser(stopped: () -> Boolean = { false }) {
        var waited = 0L
        while (busy && !stopped() && waited < MAX_WAIT_MS) {
            Thread.sleep(80)
            waited += 80
        }
    }

    /** Puts the calling thread at background priority. */
    fun background() = try {
        Process.setThreadPriority(Process.THREAD_PRIORITY_BACKGROUND)
    } catch (_: Throwable) {}

    fun pool(threads: Int, name: String, priority: Int): ExecutorService {
        var n = 0
        return Executors.newFixedThreadPool(threads, ThreadFactory { r ->
            Thread({
                try { Process.setThreadPriority(priority) } catch (_: Throwable) {}
                r.run()
            }, "$name-${n++}")
        })
    }

    private const val QUIET_MS = 900L
    /** Never wait more than this at once, so long work still moves on. */
    private const val MAX_WAIT_MS = 15_000L
}
