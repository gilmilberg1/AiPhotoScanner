package local.photosearch.app

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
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

    @Volatile private var meta: Meta? = null

    fun meta(ctx: Context): Meta {
        meta?.let { return it }
        synchronized(this) {
            meta?.let { return it }
            val f = File(ctx.applicationContext.filesDir, "meta-v1.bin")
            return Meta(f).also { meta = it }
        }
    }

    @Volatile private var faceStore: FaceStore? = null

    fun faces(ctx: Context): FaceStore {
        faceStore?.let { return it }
        synchronized(this) {
            faceStore?.let { return it }
            return FaceStore(File(ctx.applicationContext.filesDir, "faces-v2.bin")).also { faceStore = it }
        }
    }

    @Volatile var facesTotal = 0; private set
    @Volatile var facesDone = 0; private set

    /** True when Android lets the app read the GPS tags in photos. */
    fun locationAllowed(ctx: Context): Boolean =
        ctx.checkSelfPermission(Manifest.permission.ACCESS_MEDIA_LOCATION) == PackageManager.PERMISSION_GRANTED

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
        "location" to locationAllowed(ctx),
        "facesTotal" to facesTotal,
        "facesDone" to facesDone,
        "refreshing" to index(ctx).staleCount(),
        "videosTotal" to videosTotal,
        "videosDone" to videosDone,
        "videoAccess" to Videos.allowed(ctx),
        "datesVersion" to datesVersion,
    )

    /** Grows each time photo dates were corrected, so the screens reload them. */
    @Volatile var datesVersion = 0; private set

    /**
     * Reads the real date inside photos and videos whose Android date is
     * missing or doubtful (once per file; kept), then reloads the lists.
     */
    private fun fixDates(ctx: Context, photos: List<Library.Item>): List<Library.Item> {
        val videos = try { Videos.load(ctx); Videos.facts } catch (_: Throwable) { emptyList() }
        val present = HashSet<Long>(photos.size + videos.size)
        photos.forEach { present.add(it.id) }
        videos.forEach { present.add(it.id) }
        CaptureDates.retain(ctx, present)
        val changed = CaptureDates.fill(ctx, photos.map { it.facts } + videos) { stop }
        if (changed == 0) return photos
        datesVersion++
        try { Videos.load(ctx) } catch (_: Throwable) {}
        val again = Library.load(ctx)
        publish(ctx, true)
        return again
    }

    @Volatile var videosTotal = 0; private set
    @Volatile var videosDone = 0; private set

    /**
     * When the image model in the app changed, every photo needs a new vector.
     * The old vectors stay until then, so search keeps working meanwhile.
     */
    fun checkModel(ctx: Context) {
        val tag = File(ctx.applicationContext.filesDir, "index-model.txt")
        val now = ClipModel.visionId(ctx)
        val before = if (tag.exists()) tag.readText().trim() else ClipModel.FIRST_VISION_ID
        if (before == now) {
            if (!tag.exists()) tag.writeText(now)
            return
        }
        val idx = index(ctx)
        if (idx.size() > 0) idx.markAllStale()
        val vi = Videos.index(ctx)
        if (vi.size() > 0) vi.markAllStale()
        tag.writeText(now)
    }

    private var lastSent = 0L
    private fun publish(ctx: Context, force: Boolean = false) {
        val now = SystemClock.uptimeMillis()
        if (!force && now - lastSent < 250) return
        lastSent = now
        val s = state(ctx)
        main.post { listener?.invoke(s) }
    }

    fun requestStop() { stop = true }

    /** One photo to (re)read: the model picture and/or its facts. */
    private class Item(
        val entry: Library.Item,
        val needVector: Boolean,
        val pixels: FloatBuffer?,
        val stats: FloatArray?,
        val gps: FloatArray?,
        val gpsChecked: Boolean,
        val old: Meta.Rec?,
    )

    /**
     * Scans photos that are new or changed since the last scan, and fills in
     * the cleanup facts (and GPS, once allowed) for photos that lack them.
     * Blocking.
     */
    fun run(ctx: Context, onProgress: (Int, Int) -> Unit) {
        synchronized(this) {
            if (running) return
            running = true; stop = false; error = null
        }
        // Scanning gives way to the screen: lower priority (the model's own
        // threads, made from this one, inherit it) and a pause while touching.
        Priority.background()
        val idx = index(ctx)
        try { checkModel(ctx) } catch (_: Exception) {}
        val facts = meta(ctx)
        val pm = ctx.getSystemService(Context.POWER_SERVICE) as PowerManager
        val lock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "photosearch:scan")
        lock.setReferenceCounted(false)
        lock.acquire(3 * 60 * 60 * 1000L)
        try {
            var all = Library.load(ctx)
            try { all = fixDates(ctx, all) } catch (_: Throwable) {}
            val present = all.mapTo(HashSet(all.size)) { it.id }
            idx.retain(present)
            facts.retain(present)
            faces(ctx).retain(present)
            val withGps = locationAllowed(ctx)
            fun needsVector(e: Library.Item) = idx.stamp(e.id) != e.stamp
            fun needsFacts(e: Library.Item): Boolean {
                val r = facts.get(e.id) ?: return true
                return r.stamp != e.stamp || !r.hasStats || (withGps && !r.gpsChecked)
            }
            val todo = all.filter { needsVector(it) || needsFacts(it) }
            total = all.size
            done = total - todo.size
            skipped = 0
            publish(ctx, true)
            if (todo.isEmpty()) {
                scanVideos(ctx, onProgress)
                if (!stop) findFaces(ctx, all, onProgress)
                return
            }
            onProgress(done, total)
            if (todo.any { needsVector(it) }) ClipModel.visionReady(ctx)

            // One thread reads and prepares the next photos while this one runs the model.
            val queue = ArrayBlockingQueue<Item>(3)
            val reader = Thread {
                Priority.background()
                for (e in todo) {
                    if (stop) break
                    Priority.yieldToUser { stop }
                    val vec = needsVector(e)
                    val old = facts.get(e.id)?.takeIf { it.stamp == e.stamp }
                    val wantStats = old?.hasStats != true
                    var buf: FloatBuffer? = null
                    var stats: FloatArray? = old?.takeIf { it.hasStats }?.let {
                        floatArrayOf(it.bright, it.contrast, it.sharp, it.dark)
                    }
                    if (vec || wantStats) {
                        try {
                            Photos.forModel(ctx, e.id)?.let { bmp ->
                                if (wantStats) stats = Photos.stats(bmp)
                                if (vec) buf = ClipModel.newTensorBuffer().also { ClipModel.fillTensor(bmp, it) }
                                bmp.recycle()
                            }
                        } catch (t: Throwable) { /* unreadable photo */ }
                    }
                    val gps = when {
                        !withGps -> null
                        old != null && old.gpsChecked -> if (old.hasGps) floatArrayOf(old.lat, old.lon) else null
                        else -> Photos.gps(ctx, e.id)
                    }
                    val item = Item(e, vec, buf, stats, gps, withGps, old)
                    while (!stop && !queue.offer(item, 200, TimeUnit.MILLISECONDS)) { /* wait */ }
                }
            }.apply { name = "photosearch-reader"; start() }

            val started = SystemClock.uptimeMillis()
            var encoded = 0
            var taken = 0
            while (taken < todo.size && !stop) {
                Priority.yieldToUser { stop }
                val item = queue.poll(500, TimeUnit.MILLISECONDS) ?: if (reader.isAlive) continue else break
                taken++
                val e = item.entry
                val px = item.pixels
                if (item.needVector) {
                    if (px == null) {
                        skipped++
                    } else {
                        val v = ClipModel.encodeImage(ctx, px)
                        idx.put(e.id, e.stamp, v)
                        encoded++
                        perPhotoMs = (SystemClock.uptimeMillis() - started).toDouble() / encoded
                    }
                }
                val st = item.stats
                // Marked as read even when unreadable, so it is not retried on every scan.
                var flags = Meta.STATS
                if (item.gpsChecked) flags = flags or Meta.GPS
                val g = item.gps
                facts.put(
                    e.id,
                    Meta.Rec(
                        e.stamp,
                        st?.get(0) ?: Float.NaN, st?.get(1) ?: Float.NaN,
                        st?.get(2) ?: Float.NaN, st?.get(3) ?: Float.NaN,
                        g?.get(0) ?: Float.NaN, g?.get(1) ?: Float.NaN,
                        flags,
                    ),
                )
                done++
                if (done % 25 == 0) { idx.flush(); facts.flush() }
                publish(ctx)
                onProgress(done, total)
            }
            val finishedMain = !stop
            stop = true
            reader.join(2000)
            if (finishedMain) {
                scanVideos(ctx, onProgress)
                if (!stop) findFaces(ctx, all, onProgress)
            }
        } catch (t: Throwable) {
            error = t.message ?: t.javaClass.simpleName
        } finally {
            try { idx.flush() } catch (_: Throwable) {}
            try { facts.flush() } catch (_: Throwable) {}
            try { faces(ctx).flush() } catch (_: Throwable) {}
            try { Videos.index(ctx).flush() } catch (_: Throwable) {}
            running = false
            finishedAt = System.currentTimeMillis()
            if (lock.isHeld) lock.release()
            publish(ctx, true)
        }
    }

    /**
     * Videos: a picture every few seconds of each new or changed video, read
     * with the image model. Skipped without permission to read videos.
     */
    private fun scanVideos(ctx: Context, onProgress: (Int, Int) -> Unit) {
        stop = false
        val vids = Videos.load(ctx)
        val vi = Videos.index(ctx)
        val keep = HashSet<Long>()
        for (v in vids) {
            for (k in Videos.frameTimes(v.duration).indices) keep.add(Videos.key(v.id, k))
            keep.add(Videos.key(v.id, Videos.DONE))
        }
        vi.retain(keep)
        val todo = vids.filter { vi.stamp(Videos.key(it.id, Videos.DONE)) != it.stamp }
        videosTotal = vids.size
        videosDone = vids.size - todo.size
        publish(ctx, true)
        if (todo.isEmpty()) return
        ClipModel.visionReady(ctx)
        val buf = ClipModel.newTensorBuffer()
        for (v in todo) {
            if (stop) break
            val times = Videos.frameTimes(v.duration)
            for (k in times.indices) {
                if (stop) break
                Priority.yieldToUser { stop }
                val bmp = try { Videos.frame(ctx, v.id, times[k], 384) } catch (_: Throwable) { null } ?: continue
                try {
                    buf.rewind()
                    ClipModel.fillTensor(bmp, buf)
                    vi.put(Videos.key(v.id, k), v.stamp, ClipModel.encodeImage(ctx, buf))
                } catch (_: Throwable) {
                } finally {
                    bmp.recycle()
                }
            }
            if (stop) break
            vi.put(Videos.key(v.id, Videos.DONE), v.stamp, FloatArray(ClipModel.DIM))
            videosDone++
            if (videosDone % 5 == 0) vi.flush()
            publish(ctx)
            onProgress(videosDone, videosTotal)
        }
        vi.flush()
    }

    /** Second pass: finds the faces in photos not looked at yet (newest first). */
    private fun findFaces(ctx: Context, all: List<Library.Item>, onProgress: (Int, Int) -> Unit) {
        val store = faces(ctx)
        val todo = all.filter { store.stamp(it.id) != it.stamp }
        facesTotal = all.size
        facesDone = all.size - todo.size
        publish(ctx, true)
        stop = false
        for (e in todo) {
            if (stop) break
            Priority.yieldToUser { stop }
            store.put(e.id, e.stamp, Faces.find(ctx, e.id))
            facesDone++
            if (facesDone % 20 == 0) store.flush()
            publish(ctx)
            onProgress(facesDone, facesTotal)
        }
        store.flush()
    }
}
