package local.photosearch.app

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import java.io.File
import java.nio.FloatBuffer
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.TimeUnit

/** Holds the index and runs the gallery scan. Shared by the screen and the scan service. */
object Scanner {
    @Volatile private var index: PhotoIndex? = null

    fun index(ctx: Context): PhotoIndex {
        index?.let { return it }
        synchronized(this) {
            index?.let { return it }
            val f = File(ctx.applicationContext.filesDir, "index-mobileclip-s0.bin")
            return PhotoIndex(f, ClipModel.DIM).also { index = it }
        }
    }

    @Volatile var running = false; private set
    @Volatile private var stop = false
    @Volatile var total = 0; private set
    @Volatile var done = 0; private set
    @Volatile var skipped = 0; private set
    @Volatile var error: String? = null; private set
    @Volatile var finishedAt = 0L; private set
    @Volatile var perPhotoMs = 0.0; private set

    /** Called on the main thread with every progress update. */
    @Volatile var listener: ((Map<String, Any?>) -> Unit)? = null
    private val main = Handler(Looper.getMainLooper())

    fun state(ctx: Context): Map<String, Any?> = mapOf(
        "running" to running,
        "total" to total,
        "done" to done,
        "skipped" to skipped,
        "indexed" to index(ctx).size(),
        "error" to error,
        "finishedAt" to finishedAt,
        "msPerPhoto" to perPhotoMs,
    )

    private var lastSent = 0L
    private fun publish(ctx: Context, force: Boolean = false) {
        val now = SystemClock.uptimeMillis()
        if (!force && now - lastSent < 250) return
        lastSent = now
        val s = state(ctx)
        main.post { listener?.invoke(s) }
    }

    fun requestStop() { stop = true }

    private class Item(val entry: Photos.Entry, val pixels: FloatBuffer?)

    /** Scans photos that are new or changed since the last scan. Blocking. */
    fun run(ctx: Context, onProgress: (Int, Int) -> Unit) {
        synchronized(this) {
            if (running) return
            running = true; stop = false; error = null
        }
        val idx = index(ctx)
        val pm = ctx.getSystemService(Context.POWER_SERVICE) as PowerManager
        val lock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "photosearch:scan")
        lock.setReferenceCounted(false)
        lock.acquire(3 * 60 * 60 * 1000L)
        try {
            val all = Photos.list(ctx)
            idx.retain(all.mapTo(HashSet(all.size)) { it.id })
            val todo = all.filter { idx.stamp(it.id) != it.stamp }
            total = all.size
            done = total - todo.size
            skipped = 0
            publish(ctx, true)
            if (todo.isEmpty()) return
            onProgress(done, total)
            ClipModel.visionReady(ctx)

            // One thread reads and prepares the next photos while this one runs the model.
            val queue = ArrayBlockingQueue<Item>(3)
            val reader = Thread {
                for (e in todo) {
                    if (stop) break
                    val buf = try {
                        Photos.forModel(ctx, e.id)?.let { bmp ->
                            ClipModel.newTensorBuffer().also { ClipModel.fillTensor(bmp, it); bmp.recycle() }
                        }
                    } catch (t: Throwable) { null }
                    while (!stop && !queue.offer(Item(e, buf), 200, TimeUnit.MILLISECONDS)) { /* wait */ }
                }
            }.apply { name = "photosearch-reader"; start() }

            val started = SystemClock.uptimeMillis()
            var encoded = 0
            var taken = 0
            while (taken < todo.size && !stop) {
                val item = queue.poll(500, TimeUnit.MILLISECONDS) ?: if (reader.isAlive) continue else break
                taken++
                val px = item.pixels
                if (px == null) {
                    skipped++
                } else {
                    val v = ClipModel.encodeImage(ctx, px)
                    idx.put(item.entry.id, item.entry.stamp, v)
                    encoded++
                    perPhotoMs = (SystemClock.uptimeMillis() - started).toDouble() / encoded
                }
                done++
                if (done % 25 == 0) idx.flush()
                publish(ctx)
                onProgress(done, total)
            }
            stop = true
            reader.join(2000)
        } catch (t: Throwable) {
            error = t.message ?: t.javaClass.simpleName
        } finally {
            try { idx.flush() } catch (_: Throwable) {}
            running = false
            finishedAt = System.currentTimeMillis()
            if (lock.isHeld) lock.release()
            publish(ctx, true)
        }
    }
}
