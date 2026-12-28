package local.photosearch.app

import android.content.Context
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequest
import androidx.work.PeriodicWorkRequest
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import java.io.BufferedInputStream
import java.io.BufferedOutputStream
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.util.concurrent.TimeUnit
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/**
 * Learning from the user's corrections, all on the phone.
 *
 * 1. A correction ("not this; it is a police ID") is kept with the photo and
 *    the meaning of both words. It changes the next search at once: the
 *    search for the old words leaves that photo out and moves away from it,
 *    and a search for the new words moves towards it.
 * 2. After enough corrections, a small layer (a 512 x 512 matrix that starts
 *    as "no change") is trained on them at night while charging. It is only
 *    used if the user's own recent searches still give nearly the same
 *    results and the corrections come out better; otherwise it is thrown
 *    away. It can be switched off in one tap.
 */
object Learning {
    class Fix(
        val photo: Long,
        /** The search words the photo did not belong to. */
        val query: String,
        /** What the user says it is ("" when they only said "not this"). */
        val label: String,
        val queryVec: FloatArray,
        val labelVec: FloatArray?,
        val time: Long,
    )

    private const val MAGIC = 0x50534631 // "PSF1"
    private const val DIM = ClipModel.DIM

    /** Training waits for this many corrections, with at least [MIN_PER_LABEL] for one name. */
    const val MIN_FIXES = 30
    const val MIN_PER_LABEL = 5

    private var fixes: MutableList<Fix>? = null

    private fun fixFile(ctx: Context) = File(ctx.applicationContext.filesDir, "corrections-v1.bin")
    private fun layerFile(ctx: Context) = File(ctx.applicationContext.filesDir, "search-layer-v1.bin")
    private fun searchesFile(ctx: Context) = File(ctx.applicationContext.filesDir, "recent-searches-v1.bin")
    private fun prefs(ctx: Context) = ctx.getSharedPreferences("prefs", Context.MODE_PRIVATE)

    fun norm(s: String): String = s.trim().replace(Regex("\\s+"), " ")

    @Synchronized fun all(ctx: Context): List<Fix> {
        fixes?.let { return it }
        val out = ArrayList<Fix>()
        val f = fixFile(ctx)
        if (f.exists()) {
            try {
                DataInputStream(BufferedInputStream(FileInputStream(f))).use { s ->
                    if (s.readInt() != MAGIC) return@use
                    val n = s.readInt()
                    repeat(n) {
                        val photo = s.readLong()
                        val query = s.readUTF()
                        val label = s.readUTF()
                        val time = s.readLong()
                        val q = FloatArray(DIM) { s.readFloat() }
                        val hasLabel = s.readBoolean()
                        val l = if (hasLabel) FloatArray(DIM) { s.readFloat() } else null
                        out.add(Fix(photo, query, label, q, l, time))
                    }
                }
            } catch (_: Exception) {}
        }
        fixes = out
        return out
    }

    @Synchronized private fun save(ctx: Context) {
        val list = fixes ?: return
        val tmp = File(fixFile(ctx).path + ".tmp")
        DataOutputStream(BufferedOutputStream(FileOutputStream(tmp))).use { s ->
            s.writeInt(MAGIC)
            s.writeInt(list.size)
            for (x in list) {
                s.writeLong(x.photo); s.writeUTF(x.query); s.writeUTF(x.label); s.writeLong(x.time)
                for (v in x.queryVec) s.writeFloat(v)
                s.writeBoolean(x.labelVec != null)
                x.labelVec?.let { for (v in it) s.writeFloat(v) }
            }
        }
        tmp.renameTo(fixFile(ctx))
    }

    @Synchronized fun add(ctx: Context, fix: Fix) {
        val list = all(ctx) as MutableList<Fix>
        list.removeAll { it.photo == fix.photo && it.query == fix.query }
        list.add(fix)
        save(ctx)
    }

    /** Corrections from a backup: added unless the same photo and words are here already. Returns how many. */
    @Synchronized fun addAll(ctx: Context, more: List<Fix>): Int {
        val list = all(ctx) as MutableList<Fix>
        var n = 0
        for (f in more) {
            if (f.queryVec.size != DIM || (f.labelVec != null && f.labelVec.size != DIM)) continue
            if (list.any { it.photo == f.photo && it.query == f.query }) continue
            list.add(f); n++
        }
        if (n > 0) save(ctx)
        return n
    }

    @Synchronized fun remove(ctx: Context, photo: Long, query: String) {
        (all(ctx) as MutableList<Fix>).removeAll { it.photo == photo && it.query == query }
        save(ctx)
    }

    /** Words match when one holds the other ("קלפים" and "קלפים ישנים"). */
    fun same(a: String, b: String): Boolean {
        val x = norm(a); val y = norm(b)
        if (x.isEmpty() || y.isEmpty()) return false
        return x == y || (" $y ").contains(" $x ") || (" $x ").contains(" $y ")
    }

    // ------------------------------------------------------------ search

    class Applied(val query: FloatArray, val hide: Set<Long>, val boost: Set<Long>)

    /**
     * What the corrections change in a search for [text] with meaning [q]:
     * the query moves towards photos named [text] and away from photos that
     * were not [text]; those photos are hidden, named ones come first.
     */
    fun apply(ctx: Context, text: String, q: FloatArray, vectorOf: (Long) -> FloatArray?): Applied {
        val list = all(ctx)
        if (text.isBlank() || list.isEmpty()) return Applied(q, emptySet(), emptySet())
        val pos = ArrayList<FloatArray>()
        val neg = ArrayList<FloatArray>()
        val hide = HashSet<Long>()
        val boost = HashSet<Long>()
        for (f in list) {
            val isLabel = f.label.isNotEmpty() && same(f.label, text)
            val isQuery = same(f.query, text)
            if (isLabel) {
                boost.add(f.photo)
                vectorOf(f.photo)?.let { pos.add(it) }
            } else if (isQuery) {
                hide.add(f.photo)
                vectorOf(f.photo)?.let { neg.add(it) }
            }
        }
        return Applied(AdapterMath.rocchio(q, pos, neg), hide, boost)
    }

    /** Puts the photos the user named this way at the top of [r]. */
    fun boostFirst(r: PhotoIndex.Ranked, boost: Set<Long>, idx: PhotoIndex, q: FloatArray): PhotoIndex.Ranked {
        if (boost.isEmpty()) return r
        val top = (r.scores.firstOrNull() ?: 0.3f) + 0.01f
        val first = boost.filter { idx.vector(it) != null }
        val rest = r.ids.indices.filter { r.ids[it] !in boost }
        val ids = LongArray(first.size + rest.size)
        val scores = FloatArray(ids.size)
        for ((k, id) in first.withIndex()) { ids[k] = id; scores[k] = max(top, AdapterMath.dot(idx.vector(id)!!, q)) }
        for ((k, i) in rest.withIndex()) { ids[first.size + k] = r.ids[i]; scores[first.size + k] = r.scores[i] }
        return PhotoIndex.Ranked(ids, scores)
    }

    // ------------------------------------------------------------ recent searches (for the check)

    class Search(val text: String, val vec: FloatArray)

    @Synchronized fun recentSearches(ctx: Context): List<Search> {
        val f = searchesFile(ctx)
        if (!f.exists()) return emptyList()
        val out = ArrayList<Search>()
        try {
            DataInputStream(BufferedInputStream(FileInputStream(f))).use { s ->
                val n = s.readInt()
                repeat(n) { out.add(Search(s.readUTF(), FloatArray(DIM) { s.readFloat() })) }
            }
        } catch (_: Exception) {}
        return out
    }

    /** Keeps the meaning of the last 40 different searches, for the check before a new layer. */
    @Synchronized fun rememberSearch(ctx: Context, text: String, q: FloatArray) {
        val t = norm(text)
        if (t.isEmpty()) return
        val list = recentSearches(ctx).filter { it.text != t }.takeLast(39) + Search(t, q)
        try {
            DataOutputStream(BufferedOutputStream(FileOutputStream(searchesFile(ctx)))).use { s ->
                s.writeInt(list.size)
                for (x in list) { s.writeUTF(x.text); for (v in x.vec) s.writeFloat(v) }
            }
        } catch (_: Exception) {}
    }

    // ------------------------------------------------------------ the trained layer

    @Volatile private var layer: FloatArray? = null
    @Volatile private var layerLoaded = false

    fun layerOn(ctx: Context) = prefs(ctx).getString("layer", "on") != "off"

    @Synchronized fun layer(ctx: Context): FloatArray? {
        if (!layerLoaded) {
            layerLoaded = true
            val f = layerFile(ctx)
            layer = if (f.exists() && f.length() == DIM.toLong() * DIM * 4) {
                try {
                    DataInputStream(BufferedInputStream(FileInputStream(f))).use { s -> FloatArray(DIM * DIM) { s.readFloat() } }
                } catch (_: Exception) { null }
            } else null
        }
        return if (layerOn(ctx)) layer else null
    }

    /** The query as the trained layer sees it (unchanged without one). */
    fun adapt(ctx: Context, q: FloatArray): FloatArray {
        val m = layer(ctx) ?: return q
        return AdapterMath.normalize(AdapterMath.mulT(m, q))
    }

    fun setLayerOn(ctx: Context, on: Boolean) {
        prefs(ctx).edit().putString("layer", if (on) "on" else "off").apply()
    }

    /** For the screen: corrections and the layer's state. */
    fun info(ctx: Context): Map<String, Any?> {
        val list = all(ctx)
        val p = prefs(ctx)
        return mapOf(
            "fixes" to list.sortedByDescending { it.time }.map {
                mapOf("photo" to it.photo, "query" to it.query, "label" to it.label, "time" to it.time)
            },
            "needed" to MIN_FIXES,
            "perLabel" to MIN_PER_LABEL,
            "hasLayer" to layerFile(ctx).exists(),
            "layerOn" to layerOn(ctx),
            "trainedAt" to p.getLong("layerAt", 0L),
            "trainedOn" to p.getInt("layerFixes", 0),
            "lastTry" to p.getLong("layerTry", 0L),
            "lastResult" to (p.getString("layerResult", "") ?: ""),
        )
    }

    fun ready(list: List<Fix>): Boolean {
        if (list.size < MIN_FIXES) return false
        val per = list.filter { it.label.isNotEmpty() }.groupingBy { norm(it.label) }.eachCount()
        return (per.values.maxOrNull() ?: 0) >= MIN_PER_LABEL
    }

    /**
     * Trains a new layer if there are enough corrections and new ones since
     * the last try, checks it, and keeps it only if it passes. Returns a
     * short Hebrew line on what happened.
     */
    @Synchronized fun train(ctx: Context, force: Boolean = false): String {
        val list = all(ctx)
        val p = prefs(ctx)
        if (!ready(list)) return "צריך עוד תיקונים"
        if (!force && p.getInt("layerTriedOn", 0) == list.size) return "אין תיקונים חדשים"
        val idx = Scanner.index(ctx)
        val examples = list.mapNotNull { f ->
            val x = idx.vector(f.photo) ?: return@mapNotNull null
            AdapterMath.Example(x, f.queryVec, f.labelVec)
        }
        val searches = recentSearches(ctx).filter { s -> list.none { same(it.query, s.text) || same(it.label, s.text) } }
        val result: String
        if (examples.size < MIN_FIXES || searches.size < 5) {
            result = "צריך עוד חיפושים כדי לבדוק"
        } else {
            val m = AdapterMath.train(examples)
            val (ids, vecs) = idx.export()
            val check = AdapterMath.check(m, examples, searches.map { it.vec }, vecs, ids.size)
            if (check.passed) {
                val tmp = File(layerFile(ctx).path + ".tmp")
                DataOutputStream(BufferedOutputStream(FileOutputStream(tmp))).use { s -> for (v in m) s.writeFloat(v) }
                tmp.renameTo(layerFile(ctx))
                layer = m; layerLoaded = true
                p.edit().putLong("layerAt", System.currentTimeMillis()).putInt("layerFixes", list.size)
                    .putString("layer", "on").apply()
                result = "אומן על ${list.size} תיקונים"
            } else {
                result = "האימון לא שיפר, נשאר המצב הקודם"
            }
        }
        p.edit().putLong("layerTry", System.currentTimeMillis()).putInt("layerTriedOn", list.size)
            .putString("layerResult", result).apply()
        return result
    }

    private const val WORK = "learning"

    /** Once a day, while charging and not in use. */
    fun schedule(ctx: Context) {
        val c = Constraints.Builder().setRequiresCharging(true).setRequiresDeviceIdle(true).build()
        val req = PeriodicWorkRequest.Builder(LearningWorker::class.java, 24, TimeUnit.HOURS).setConstraints(c).build()
        WorkManager.getInstance(ctx).enqueueUniquePeriodicWork(WORK, ExistingPeriodicWorkPolicy.KEEP, req)
    }

    /** Right now, in the background (the "train now" button). */
    fun trainSoon(ctx: Context) {
        val req = OneTimeWorkRequest.Builder(LearningWorker::class.java)
            .setInputData(androidx.work.Data.Builder().putBoolean("force", true).build()).build()
        WorkManager.getInstance(ctx).enqueueUniqueWork("$WORK-now", ExistingWorkPolicy.REPLACE, req)
    }
}

class LearningWorker(ctx: Context, params: WorkerParameters) : Worker(ctx, params) {
    override fun doWork(): Result {
        try { Learning.train(applicationContext, inputData.getBoolean("force", false)) } catch (_: Throwable) {}
        return Result.success()
    }
}

/** The maths of the layer, free of Android so it can be unit tested. */
object AdapterMath {
    const val DIM = 512

    class Example(val photo: FloatArray, val notText: FloatArray, val isText: FloatArray?)

    fun normalize(v: FloatArray): FloatArray {
        var n = 0.0
        for (x in v) n += x * x
        val s = if (n > 0) (1 / sqrt(n)).toFloat() else 0f
        return FloatArray(v.size) { v[it] * s }
    }

    fun dot(a: FloatArray, b: FloatArray): Float {
        var s = 0f
        for (i in a.indices) s += a[i] * b[i]
        return s
    }

    /** Moves [q] towards [pos] and away from [neg] (the classic Rocchio step). */
    fun rocchio(q: FloatArray, pos: List<FloatArray>, neg: List<FloatArray>, a: Float = 0.6f, b: Float = 0.3f): FloatArray {
        if (pos.isEmpty() && neg.isEmpty()) return q
        val out = q.copyOf()
        if (pos.isNotEmpty()) for (p in pos) for (i in out.indices) out[i] += a * p[i] / pos.size
        if (neg.isNotEmpty()) for (p in neg) for (i in out.indices) out[i] -= b * p[i] / neg.size
        return normalize(out)
    }

    /** Mᵀ q for a d x d matrix [m] stored by rows. A photo's score is x · Mᵀq = (M x) · q. */
    fun mulT(m: FloatArray, q: FloatArray): FloatArray {
        val d = q.size
        val out = FloatArray(d)
        for (r in 0 until d) {
            val qr = q[r]
            if (qr == 0f) continue
            val off = r * d
            for (c in 0 until d) out[c] += m[off + c] * qr
        }
        return out
    }

    fun identity(d: Int) = FloatArray(d * d).also { for (i in 0 until d) it[i * d + i] = 1f }

    /** Score of [x] for text [t] through [m]: x · normalize(Mᵀ t). */
    fun score(m: FloatArray, x: FloatArray, t: FloatArray) = dot(x, normalize(mulT(m, t)))

    /**
     * Learns M (starting at "no change") so that each photo scores higher for
     * what the user said it is than for the words it was wrongly found by,
     * while staying close to "no change".
     */
    fun train(ex: List<Example>, epochs: Int = 40, lr: Float = 0.6f, reg: Float = 0.02f, margin: Float = 0.04f): FloatArray {
        val d = ex.first().photo.size
        val m = identity(d)
        repeat(epochs) {
            for (e in ex) {
                // The margin is checked on the real score; the step itself leaves the
                // normalisation out, which keeps it simple and stable.
                val x = e.photo
                val sNot = score(m, x, e.notText)
                val target = e.isText
                if (target != null) {
                    val sIs = score(m, x, target)
                    if (sIs - sNot < margin) {
                        // d(x·Mᵀt)/dM = t xᵀ: raise "is", lower "not".
                        for (r in 0 until d) {
                            val g = target[r] - e.notText[r]
                            if (g == 0f) continue
                            val off = r * d
                            for (c in 0 until d) m[off + c] += lr * g * x[c]
                        }
                    }
                } else if (sNot > dot(x, e.notText) - margin) {
                    for (r in 0 until d) {
                        val g = e.notText[r]
                        val off = r * d
                        for (c in 0 until d) m[off + c] -= lr * 0.5f * g * x[c]
                    }
                }
            }
            // Pull back towards "no change".
            for (r in 0 until d) for (c in 0 until d) {
                val i = r * d + c
                val id = if (r == c) 1f else 0f
                m[i] -= reg * (m[i] - id)
            }
        }
        return m
    }

    class Check(val passed: Boolean, val overlap: Float, val worst: Float, val before: Int, val after: Int)

    /** Top [k] photo rows for [q] among [n] vectors. */
    fun top(q: FloatArray, vecs: FloatArray, n: Int, k: Int): IntArray {
        val d = q.size
        val scores = FloatArray(n) { r -> var s = 0f; val off = r * d; for (i in 0 until d) s += q[i] * vecs[off + i]; s }
        return (0 until n).sortedByDescending { scores[it] }.take(k).toIntArray()
    }

    /**
     * Keeps a new layer only if (1) the user's recent searches find nearly the
     * same photos as before, on average and each one, and (2) more corrections
     * come out the right way round than before.
     */
    fun check(m: FloatArray, ex: List<Example>, searches: List<FloatArray>, vecs: FloatArray, n: Int, k: Int = 20): Check {
        var sum = 0f
        var worst = 1f
        val kk = min(k, n)
        for (q in searches) {
            val a = top(q, vecs, n, kk).toHashSet()
            val b = top(normalize(mulT(m, q)), vecs, n, kk)
            val o = if (kk == 0) 1f else b.count { it in a }.toFloat() / kk
            sum += o
            worst = min(worst, o)
        }
        val overlap = if (searches.isEmpty()) 1f else sum / searches.size
        val id = identity(ex.first().photo.size)
        fun right(mm: FloatArray) = ex.count { e ->
            val not = score(mm, e.photo, e.notText)
            val t = e.isText
            if (t != null) score(mm, e.photo, t) > not else not < dot(e.photo, e.notText) - 0.005f
        }
        val before = right(id)
        val after = right(m)
        val passed = overlap >= 0.75f && worst >= 0.4f && after > before
        return Check(passed, overlap, max(0f, worst), before, after)
    }
}
