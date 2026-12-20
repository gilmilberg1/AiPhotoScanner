package local.photosearch.app

import android.content.Context
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.File
import java.util.Calendar
import java.util.concurrent.Executors
import java.util.concurrent.Future
import kotlin.math.exp

/**
 * Gathers what the cleanup screens need, all on the phone: for every scanned
 * photo its date, size, folder, picture facts, place, how well it matches a
 * few kinds of picture (screenshot, receipt, greeting...) and which photos
 * look almost the same. The decisions are made on the Dart side; nothing
 * here deletes anything.
 */
object Cleanup {
    /** A kind of picture, described by a few English captions for the model. */
    class Kind(val name: String, val prompts: List<IntArray>)

    private val textCache = HashMap<String, FloatArray>()

    private fun textVector(ctx: Context, tokens: IntArray): FloatArray {
        val key = tokens.joinToString(",")
        synchronized(textCache) { textCache[key]?.let { return it } }
        val v = ClipModel.encodeText(ctx, tokens)
        synchronized(textCache) { textCache[key] = v }
        return v
    }

    /** The caption vectors of each kind, saved so the daily memories reminder can use them. */
    private fun kindVectors(ctx: Context, kinds: List<Kind>): List<Pair<String, List<FloatArray>>> {
        val out = kinds.map { k -> k.name to k.prompts.map { textVector(ctx, it) } }
        try { save(File(ctx.filesDir, KINDS_FILE), out) } catch (_: Exception) {}
        return out
    }

    private fun save(f: File, kinds: List<Pair<String, List<FloatArray>>>) {
        val tmp = File(f.parentFile, f.name + ".tmp")
        DataOutputStream(tmp.outputStream().buffered()).use { s ->
            s.writeInt(kinds.size)
            for ((name, vs) in kinds) {
                s.writeUTF(name)
                s.writeInt(vs.size)
                for (v in vs) { s.writeInt(v.size); for (x in v) s.writeFloat(x) }
            }
        }
        tmp.renameTo(f)
    }

    fun savedKinds(ctx: Context): List<Pair<String, List<FloatArray>>>? = try {
        val f = File(ctx.filesDir, KINDS_FILE)
        if (!f.exists()) null else DataInputStream(f.inputStream().buffered()).use { s ->
            List(s.readInt()) {
                val name = s.readUTF()
                name to List(s.readInt()) { FloatArray(s.readInt()) { s.readFloat() } }
            }
        }
    } catch (e: Exception) { null }

    /** Chance of each kind for one photo vector (softmax over the best caption of each kind). */
    fun kindChances(v: FloatArray, vOff: Int, kinds: List<Pair<String, List<FloatArray>>>, out: FloatArray, outOff: Int) {
        var best = Float.NEGATIVE_INFINITY
        for ((k, pair) in kinds.withIndex()) {
            var m = Float.NEGATIVE_INFINITY
            for (t in pair.second) m = maxOf(m, Pixels.dot(t, v, vOff, t.size))
            out[outOff + k] = m
            best = maxOf(best, m)
        }
        var sum = 0.0
        for (k in kinds.indices) {
            val e = exp((LOGIT_SCALE * (out[outOff + k] - best)).toDouble())
            out[outOff + k] = e.toFloat()
            sum += e
        }
        for (k in kinds.indices) out[outOff + k] = (out[outOff + k] / sum).toFloat()
    }

    /**
     * Everything the cleanup, documents album and memories screens need.
     * [pairMin] is the lowest likeness kept in "pairs".
     */
    fun analyze(ctx: Context, kinds: List<Kind>, pairMin: Float = 0.88f): Map<String, Any?> {
        val lib = Library.load(ctx)
        val byId = lib.associateBy { it.id }
        val (allIds, allVecs) = Scanner.index(ctx).export()
        val dim = ClipModel.DIM
        // Keep only photos still on the phone, newest first like the gallery.
        val rows = allIds.indices.filter { byId.containsKey(allIds[it]) }
            .sortedByDescending { byId[allIds[it]]!!.date }
        val n = rows.size
        val vecs = FloatArray(n * dim)
        val ids = LongArray(n)
        for ((r, src) in rows.withIndex()) {
            ids[r] = allIds[src]
            System.arraycopy(allVecs, src * dim, vecs, r * dim, dim)
        }
        val kv = kindVectors(ctx, kinds)
        val k = kv.size
        val chances = FloatArray(n * k)
        for (r in 0 until n) kindChances(vecs, r * dim, kv, chances, r * k)

        val facts = Scanner.meta(ctx)
        val stats = FloatArray(n * 4) { Float.NaN }
        val places = FloatArray(n * 2) { Float.NaN }
        val dates = LongArray(n)
        val sizes = LongArray(n)
        val widths = IntArray(n)
        val heights = IntArray(n)
        val paths = ArrayList<String>(n)
        val names = ArrayList<String>(n)
        for (r in 0 until n) {
            val it = byId[ids[r]]!!
            dates[r] = it.date; sizes[r] = it.size; widths[r] = it.width; heights[r] = it.height
            paths.add(it.path); names.add(it.name)
            facts.get(it.id)?.takeIf { f -> f.stamp == it.stamp }?.let { f ->
                stats[r * 4] = f.bright; stats[r * 4 + 1] = f.contrast
                stats[r * 4 + 2] = f.sharp; stats[r * 4 + 3] = f.dark
                if (f.hasGps) { places[r * 2] = f.lat; places[r * 2 + 1] = f.lon }
            }
        }
        // Faces: how many in each photo (-1 = not looked at yet) and which named people.
        val store = Scanner.faces(ctx)
        val faceCounts = IntArray(n) { r ->
            val it = byId[ids[r]]!!
            if (store.stamp(it.id) == it.stamp) store.count(it.id) ?: 0 else -1
        }
        val named = try { People.named(ctx) } catch (e: Throwable) { emptyMap() }
        val people = ArrayList<String>(n)
        for (r in 0 until n) people.add(named[ids[r]]?.joinToString(",") ?: "")
        return mapOf(
            "faces" to faceCounts,
            "people" to people,
            "ids" to ids,
            "kinds" to kv.map { it.first },
            "chances" to chances,
            "dates" to dates,
            "sizes" to sizes,
            "widths" to widths,
            "heights" to heights,
            "paths" to paths,
            "names" to names,
            "stats" to stats,
            "places" to places,
            "pairs" to pairs(vecs, n, dim, pairMin),
            "unscanned" to (lib.size - n),
        )
    }

    /**
     * Every pair of photos at least [min] alike, as (i, j, likeness x 10000)
     * triples of row numbers. Runs on all cores; about a few seconds for
     * 5,000 photos on a modest phone.
     */
    fun pairs(vecs: FloatArray, n: Int, dim: Int, min: Float, limit: Int = 300_000): IntArray {
        // At most three cores, at background priority, so the screen stays smooth.
        val threads = Runtime.getRuntime().availableProcessors().coerceIn(1, 3)
        val pool = Priority.pool(threads, "cleanup", android.os.Process.THREAD_PRIORITY_BACKGROUND)
        try {
            val jobs = ArrayList<Future<IntArray>>()
            for (t in 0 until threads) {
                jobs.add(pool.submit<IntArray> {
                    var buf = IntArray(3 * 1024)
                    var len = 0
                    var i = t
                    while (i < n) {
                        val io = i * dim
                        for (j in i + 1 until n) {
                            var s = 0f
                            val jo = j * dim
                            for (d in 0 until dim) s += vecs[io + d] * vecs[jo + d]
                            if (s >= min && len < limit * 3) {
                                if (len + 3 > buf.size) buf = buf.copyOf(buf.size * 2)
                                buf[len++] = i; buf[len++] = j; buf[len++] = (s * 10000).toInt()
                            }
                        }
                        i += threads
                    }
                    buf.copyOf(len)
                })
            }
            val parts = jobs.map { it.get() }
            val out = IntArray(minOf(parts.sumOf { it.size }, limit * 3))
            var o = 0
            for (p in parts) {
                val take = minOf(p.size, out.size - o)
                System.arraycopy(p, 0, out, o, take)
                o += take
            }
            return out
        } finally {
            pool.shutdown()
        }
    }

    /**
     * Good photos taken on today's date in earlier years, newest year first.
     * Leaves out screenshots, WhatsApp pictures, dark or blurry photos and,
     * once the cleanup has run, documents, greetings and the like.
     */
    fun onThisDay(ctx: Context, now: Long = System.currentTimeMillis(), limit: Int = 60, window: Int = 0): List<Long> {
        val lib = Library.all(ctx)
        val cal = Calendar.getInstance().apply { timeInMillis = now }
        val month = cal.get(Calendar.MONTH)
        val day = cal.get(Calendar.DAY_OF_MONTH)
        val year = cal.get(Calendar.YEAR)
        val idx = Scanner.index(ctx)
        val facts = Scanner.meta(ctx)
        val kinds = savedKinds(ctx)
        val photoKind = kinds?.indexOfFirst { it.first == "photo" } ?: -1
        val tmp = FloatArray(kinds?.size ?: 0)
        val c = Calendar.getInstance()
        val out = ArrayList<Library.Item>()
        for (it in lib) {
            c.timeInMillis = it.date
            val y = c.get(Calendar.YEAR)
            if (y >= year) continue
            if (window <= 0) {
                if (c.get(Calendar.MONTH) != month || c.get(Calendar.DAY_OF_MONTH) != day) continue
            } else if (!nearDay(it.date, y, month, day, window)) continue
            if (Library.isScreenshot(it) || Library.isWhatsApp(it)) continue
            val f = facts.get(it.id)
            if (f != null && f.hasStats && !f.bright.isNaN()) {
                if (f.bright < 0.12f || f.sharp < 12f) continue
            }
            if (kinds != null && photoKind >= 0) {
                val v = idx.vector(it.id) ?: continue
                kindChances(v, 0, kinds, tmp, 0)
                var top = 0
                for (k in tmp.indices) if (tmp[k] > tmp[top]) top = k
                if (top != photoKind && tmp[top] > 0.5f) continue
            }
            out.add(it)
        }
        // Newest year first, and within a year in the order they were taken.
        out.sortWith(compareByDescending<Library.Item> { c.timeInMillis = it.date; c.get(Calendar.YEAR) }
            .thenBy { it.date })
        return out.take(limit).map { it.id }
    }

    /** True when [date] is within [window] days of [month]/[day] in year [y]. */
    fun nearDay(date: Long, y: Int, month: Int, day: Int, window: Int): Boolean {
        val t = Calendar.getInstance()
        t.clear(); t.set(y, month, day, 12, 0)
        return Math.abs(date - t.timeInMillis) <= (window * 24L + 12) * 3600_000L
    }

    const val LOGIT_SCALE = 100f
    private const val KINDS_FILE = "kinds-v2.bin"
}

/** Distances and the user's home area, from photo GPS tags. Pure maths. */
object Geo {
    fun km(lat1: Double, lon1: Double, lat2: Double, lon2: Double): Double {
        val r = 6371.0
        val dLat = Math.toRadians(lat2 - lat1)
        val dLon = Math.toRadians(lon2 - lon1)
        val a = Math.sin(dLat / 2).let { it * it } +
            Math.cos(Math.toRadians(lat1)) * Math.cos(Math.toRadians(lat2)) *
            Math.sin(dLon / 2).let { it * it }
        return 2 * r * Math.asin(Math.sqrt(a.coerceIn(0.0, 1.0)))
    }

    fun inIsrael(lat: Double, lon: Double) = lat in 29.45..33.35 && lon in 34.2..35.95

    /**
     * Where most photos were taken (about a kilometre square), as lat/lon, or
     * null when there are too few photos with a place. [points] is lat, lon pairs.
     */
    fun home(points: FloatArray, minPhotos: Int = 15): DoubleArray? {
        val cells = HashMap<Long, Int>()
        fun cell(lat: Float, lon: Float): Long =
            (Math.floor(lat * 100.0).toLong() shl 32) or (Math.floor(lon * 100.0).toLong() and 0xffffffffL)
        var i = 0
        while (i + 1 < points.size) {
            val lat = points[i]; val lon = points[i + 1]
            if (!lat.isNaN() && !lon.isNaN()) cells.merge(cell(lat, lon), 1, Int::plus)
            i += 2
        }
        val best = cells.maxByOrNull { it.value } ?: return null
        if (best.value < minPhotos) return null
        var sLat = 0.0; var sLon = 0.0; var m = 0
        i = 0
        while (i + 1 < points.size) {
            if (cell(points[i], points[i + 1]) == best.key) { sLat += points[i]; sLon += points[i + 1]; m++ }
            i += 2
        }
        return doubleArrayOf(sLat / m, sLon / m)
    }
}
