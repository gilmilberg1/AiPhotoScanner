package local.photosearch.app

import java.io.BufferedOutputStream
import java.io.DataOutputStream
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Small facts about each photo that the cleanup and the place search need:
 * brightness, contrast, sharpness, how much of it is near-black, and where it
 * was taken (from the photo's own GPS tags). Kept in the app's private storage
 * next to the search index; holds no copy of any photo.
 */
class Meta(private val file: File) {
    class Rec(
        val stamp: Long,
        val bright: Float,
        val contrast: Float,
        val sharp: Float,
        val dark: Float,
        val lat: Float,
        val lon: Float,
        val flags: Int,
    ) {
        val hasStats get() = flags and STATS != 0
        val gpsChecked get() = flags and GPS != 0
        val hasGps get() = gpsChecked && !lat.isNaN() && !lon.isNaN()
    }

    private val recs = HashMap<Long, Rec>()
    private var out: DataOutputStream? = null
    private var stale = 0

    init { load() }

    @Synchronized fun get(id: Long): Rec? = recs[id]
    @Synchronized fun size() = recs.size
    @Synchronized fun snapshot(): Map<Long, Rec> = HashMap(recs)

    private fun load() {
        if (!file.exists()) return
        val bytes = try { file.readBytes() } catch (e: Exception) { return }
        val bb = ByteBuffer.wrap(bytes).order(ByteOrder.BIG_ENDIAN)
        if (bytes.size < 4 || bb.int != MAGIC) { file.delete(); return }
        while (bb.remaining() >= RECORD) {
            val id = bb.long
            val r = Rec(bb.long, bb.float, bb.float, bb.float, bb.float, bb.float, bb.float, bb.int)
            if (recs.put(id, r) != null) stale++
        }
    }

    private fun stream(): DataOutputStream {
        out?.let { return it }
        val fresh = !file.exists() || file.length() < 4
        val s = DataOutputStream(BufferedOutputStream(FileOutputStream(file, !fresh), 1 shl 15))
        if (fresh) s.writeInt(MAGIC)
        out = s
        return s
    }

    private fun write(s: DataOutputStream, id: Long, r: Rec) {
        s.writeLong(id); s.writeLong(r.stamp)
        s.writeFloat(r.bright); s.writeFloat(r.contrast); s.writeFloat(r.sharp); s.writeFloat(r.dark)
        s.writeFloat(r.lat); s.writeFloat(r.lon); s.writeInt(r.flags)
    }

    @Synchronized fun put(id: Long, r: Rec) {
        if (recs.put(id, r) != null) stale++
        write(stream(), id, r)
    }

    @Synchronized fun flush() { out?.flush() }

    @Synchronized fun retain(present: Set<Long>) {
        val before = recs.size
        recs.keys.retainAll(present)
        if (recs.size != before || stale > 0) {
            out?.close(); out = null
            val tmp = File(file.parentFile, file.name + ".tmp")
            DataOutputStream(BufferedOutputStream(FileOutputStream(tmp), 1 shl 15)).use { s ->
                s.writeInt(MAGIC)
                for ((id, r) in recs) write(s, id, r)
            }
            tmp.renameTo(file)
            stale = 0
        }
    }

    companion object {
        const val MAGIC = 0x50534d31 // "PSM1"
        const val RECORD = 8 + 8 + 6 * 4 + 4
        const val STATS = 1
        const val GPS = 2
    }
}
