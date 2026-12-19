package local.photosearch.app

import java.io.BufferedOutputStream
import java.io.DataOutputStream
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * The search index: one vector per photo, kept in memory and in a file in the
 * app's private storage. New vectors are appended to the file; the file is
 * rewritten only when photos were removed or re-scanned. It holds no copy of
 * any photo, only the numbers.
 */
class PhotoIndex(private val file: File, private val dim: Int) {
    private var ids = LongArray(1024)
    private var stamps = LongArray(1024)
    private var vecs = FloatArray(1024 * dim)
    private var count = 0
    private val slots = HashMap<Long, Int>()
    private var out: DataOutputStream? = null
    private var stale = 0

    init { load() }

    @Synchronized fun size() = count

    @Synchronized fun stamp(id: Long): Long? = slots[id]?.let { stamps[it] }

    @Synchronized fun vector(id: Long): FloatArray? =
        slots[id]?.let { s -> vecs.copyOfRange(s * dim, s * dim + dim) }

    private fun grow() {
        if (count < ids.size) return
        val cap = ids.size * 2
        ids = ids.copyOf(cap); stamps = stamps.copyOf(cap); vecs = vecs.copyOf(cap * dim)
    }

    private fun putMemory(id: Long, stamp: Long, v: FloatArray, voff: Int) {
        val slot = slots[id] ?: run {
            grow(); val s = count++; slots[id] = s; ids[s] = id; s
        }
        stamps[slot] = stamp
        System.arraycopy(v, voff, vecs, slot * dim, dim)
    }

    private fun load() {
        if (!file.exists()) return
        val bytes = try { file.readBytes() } catch (e: Exception) { return }
        val bb = ByteBuffer.wrap(bytes).order(ByteOrder.BIG_ENDIAN)
        if (bytes.size < 8 || bb.int != MAGIC || bb.int != dim) { file.delete(); return }
        val rec = 16 + 4 * dim
        val tmp = FloatArray(dim)
        while (bb.remaining() >= rec) {
            val id = bb.long
            val stamp = bb.long
            for (i in 0 until dim) tmp[i] = bb.float
            if (slots.containsKey(id)) stale++
            putMemory(id, stamp, tmp, 0)
        }
    }

    private fun stream(): DataOutputStream {
        out?.let { return it }
        val fresh = !file.exists() || file.length() < 8
        val s = DataOutputStream(BufferedOutputStream(FileOutputStream(file, !fresh), 1 shl 16))
        if (fresh) { s.writeInt(MAGIC); s.writeInt(dim) }
        out = s
        return s
    }

    @Synchronized fun put(id: Long, stamp: Long, v: FloatArray) {
        if (slots.containsKey(id)) stale++
        putMemory(id, stamp, v, 0)
        val s = stream()
        s.writeLong(id); s.writeLong(stamp)
        for (x in v) s.writeFloat(x)
    }

    @Synchronized fun flush() { out?.flush() }

    /**
     * After the image model changed: keeps every vector (so search still works)
     * but marks each photo as needing a new one, which the scan then makes.
     */
    @Synchronized fun markAllStale() {
        for (r in 0 until count) stamps[r] = STALE
        rewrite()
    }

    /** Photos still waiting for a vector from the new image model. */
    @Synchronized fun staleCount(): Int {
        var n = 0
        for (r in 0 until count) if (stamps[r] == STALE) n++
        return n
    }

    /** Forgets photos that are no longer on the phone and compacts the file. */
    @Synchronized fun retain(present: Set<Long>) {
        var w = 0
        var removed = 0
        slots.clear()
        for (r in 0 until count) {
            val id = ids[r]
            if (!present.contains(id)) { removed++; continue }
            if (w != r) {
                ids[w] = id; stamps[w] = stamps[r]
                System.arraycopy(vecs, r * dim, vecs, w * dim, dim)
            }
            slots[id] = w
            w++
        }
        count = w
        if (removed > 0 || stale > 0) rewrite()
    }

    private fun rewrite() {
        out?.close(); out = null
        val tmp = File(file.parentFile, file.name + ".tmp")
        DataOutputStream(BufferedOutputStream(FileOutputStream(tmp), 1 shl 16)).use { s ->
            s.writeInt(MAGIC); s.writeInt(dim)
            for (r in 0 until count) {
                s.writeLong(ids[r]); s.writeLong(stamps[r])
                for (i in 0 until dim) s.writeFloat(vecs[r * dim + i])
            }
        }
        tmp.renameTo(file)
        stale = 0
    }

    /** A copy of every id and vector (row r is vecs[r*dim until (r+1)*dim]). */
    @Synchronized fun export(): Pair<LongArray, FloatArray> =
        Pair(ids.copyOf(count), vecs.copyOf(count * dim))

    class Ranked(val ids: LongArray, val scores: FloatArray)

    /** Photos closest to [q] first. Always returns the closest ones, never nothing. */
    @Synchronized fun rank(
        q: FloatArray,
        limit: Int,
        skip: Long? = null,
        allow: ((Long) -> Boolean)? = null,
    ): Ranked {
        val scores = FloatArray(count)
        for (r in 0 until count) scores[r] = Pixels.dot(q, vecs, r * dim, dim)
        val order = (0 until count)
            .filter { (skip == null || ids[it] != skip) && (allow == null || allow(ids[it])) }
            .sortedByDescending { scores[it] }.take(limit)
        return Ranked(LongArray(order.size) { ids[order[it]] }, FloatArray(order.size) { scores[order[it]] })
    }

    companion object {
        const val MAGIC = 0x50534931 // "PSI1"
        const val STALE = Long.MIN_VALUE
    }
}
