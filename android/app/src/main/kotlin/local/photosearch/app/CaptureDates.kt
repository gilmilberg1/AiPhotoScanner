package local.photosearch.app

import android.content.Context
import android.media.ExifInterface
import android.media.MediaMetadataRetriever
import android.provider.MediaStore
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.File
import java.util.Calendar
import java.util.TimeZone

/**
 * When a photo or video was really taken.
 *
 * Android's own date (DATE_TAKEN) is often missing for photos copied from
 * another phone: its scanner trusts the photo's inner date only when it has a
 * time zone, or when the file's own time is within a day of it, and a copy
 * makes the file's time the day of the copy. The fallback then was the day the
 * photo was added, so a whole old gallery looked as if taken today.
 *
 * One rule for every screen: Android's date when it can be trusted, else the
 * date inside the file (EXIF for photos, the container's date for videos),
 * else a date in the file name, else the older of the file's own times.
 * Reading inside files is slow, so it happens once, in the background, and is
 * kept in a small file.
 */
object CaptureDates {
    /** 1 Jan 1990: anything earlier is a camera with no clock set. */
    private const val EARLIEST = 631_152_000_000L
    private const val DAY = 86_400_000L
    private const val NEAR = 2 * 60_000L

    /** Not before 1990, not after tomorrow. */
    fun plausible(ms: Long, now: Long = System.currentTimeMillis()): Boolean = ms in EARLIEST..(now + DAY)

    private val nameDate = Regex(
        """(?<![0-9])((?:19|20)\d{2})[-_.]?(\d{2})[-_.]?(\d{2})(?:[-_ T.]?(\d{2})[-_.:]?(\d{2})[-_.:]?(\d{2}))?"""
    )

    /**
     * A date written in the file name, such as IMG_20231015_123456,
     * IMG-20231015-WA0001 (WhatsApp, day only), Screenshot_2023-10-15-12-34-56,
     * PXL_20231015_123456789 or 20231015_123456. Local time; noon when only
     * the day is known.
     */
    fun fromName(name: String, tz: TimeZone = TimeZone.getDefault(), now: Long = System.currentTimeMillis()): Long? {
        for (m in nameDate.findAll(name)) {
            val g = m.groupValues
            val y = g[1].toInt()
            val mo = g[2].toInt()
            val d = g[3].toInt()
            if (mo !in 1..12 || d !in 1..31) continue
            val hasTime = g[4].isNotEmpty()
            val h = if (hasTime) g[4].toInt() else 12
            val mi = if (hasTime) g[5].toInt() else 0
            val s = if (hasTime) g[6].toInt() else 0
            if (h > 23 || mi > 59 || s > 59) continue
            val ms = local(y, mo, d, h, mi, s, tz) ?: continue
            if (plausible(ms, now)) return ms
        }
        return null
    }

    /**
     * The EXIF time "2023:10:15 12:34:56", with its offset "+03:00" when the
     * camera wrote one, else as local time on this phone (as the gallery
     * shows it).
     */
    fun fromExif(time: String?, offset: String?, tz: TimeZone = TimeZone.getDefault(), now: Long = System.currentTimeMillis()): Long? {
        val t = time?.trim() ?: return null
        val m = Regex("""^(\d{4})[:\-](\d{2})[:\-](\d{2})[ T](\d{2}):(\d{2}):(\d{2})""").find(t) ?: return null
        val g = m.groupValues.drop(1).map { it.toInt() }
        val zone = offset?.trim()?.let { o ->
            Regex("""^([+-])(\d{2}):?(\d{2})$""").find(o)?.groupValues?.let { p ->
                TimeZone.getTimeZone("GMT${p[1]}${p[2]}:${p[3]}")
            }
        } ?: tz
        val ms = local(g[0], g[1], g[2], g[3], g[4], g[5], zone) ?: return null
        return if (plausible(ms, now)) ms else null
    }

    /** A video's own date, "20231015T123456.000Z" as Android reads it from the file. */
    fun fromVideo(date: String?, now: Long = System.currentTimeMillis()): Long? {
        val t = date?.trim() ?: return null
        val m = Regex("""^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})""").find(t) ?: return null
        val g = m.groupValues.drop(1).map { it.toInt() }
        // 1904 or 1970 is a video with no date at all.
        val ms = local(g[0], g[1], g[2], g[3], g[4], g[5], TimeZone.getTimeZone("UTC")) ?: return null
        return if (plausible(ms, now)) ms else null
    }

    private fun local(y: Int, mo: Int, d: Int, h: Int, mi: Int, s: Int, tz: TimeZone): Long? {
        if (mo !in 1..12 || d !in 1..31) return null
        val c = Calendar.getInstance(tz)
        c.isLenient = false
        c.clear()
        return try {
            c.set(y, mo - 1, d, h, mi, s)
            c.timeInMillis
        } catch (_: Exception) {
            null
        }
    }

    /**
     * Android's date can't be trusted when it is missing, or when it is just
     * the moment the file arrived on this phone while the file name says the
     * photo is older.
     */
    fun doubtful(taken: Long, added: Long, modified: Long): Boolean =
        taken <= 0 || kotlin.math.abs(taken - added) < NEAR || kotlin.math.abs(taken - modified) < NEAR

    /**
     * The date to show, before anything inside the file is read: Android's
     * date unless the name says older, else the name, else the older of the
     * file's times.
     */
    fun quick(
        taken: Long,
        added: Long,
        modified: Long,
        name: String,
        now: Long = System.currentTimeMillis(),
        tz: TimeZone = TimeZone.getDefault(),
    ): Long {
        val named = fromName(name, tz, now)
        if (taken > 0) {
            // Only a date that is days older and the moment of the copy disagree.
            return if (named != null && doubtful(taken, added, modified) && named < taken - DAY) named else taken
        }
        if (named != null) return named
        val times = listOf(added, modified).filter { it > 0 && plausible(it, now) }
        return times.minOrNull() ?: added
    }

    /**
     * With the file's inner date in hand: it wins over a missing or doubtful
     * Android date, and over the name, when it is plausible.
     */
    fun best(
        taken: Long,
        added: Long,
        modified: Long,
        name: String,
        inner: Long?,
        now: Long = System.currentTimeMillis(),
        tz: TimeZone = TimeZone.getDefault(),
    ): Long {
        val fallback = quick(taken, added, modified, name, now, tz)
        if (inner == null || !plausible(inner, now)) return fallback
        if (taken > 0 && !doubtful(taken, added, modified)) return taken
        if (taken > 0 && inner > taken - DAY) return taken
        return inner
    }

    // ------------------------------------------------------------ the cache

    private class Entry(val stamp: Long, val date: Long)

    @Volatile private var cache: HashMap<Long, Entry>? = null

    private fun file(ctx: Context) = File(ctx.applicationContext.filesDir, "capture-dates-v1.bin")

    private fun cache(ctx: Context): HashMap<Long, Entry> {
        cache?.let { return it }
        synchronized(this) {
            cache?.let { return it }
            val m = HashMap<Long, Entry>()
            try {
                val f = file(ctx)
                if (f.exists()) DataInputStream(f.inputStream().buffered()).use { inp ->
                    val n = inp.readInt()
                    repeat(n) { m[inp.readLong()] = Entry(inp.readLong(), inp.readLong()) }
                }
            } catch (_: Exception) {
                m.clear()
            }
            cache = m
            return m
        }
    }

    /** The date read before from inside this file, if it hasn't changed since. */
    fun cached(ctx: Context, id: Long, stamp: Long): Long? {
        val e = cache(ctx)[id] ?: return null
        return if (e.stamp == stamp) e.date else null
    }

    fun has(ctx: Context, id: Long, stamp: Long): Boolean = cache(ctx)[id]?.stamp == stamp

    private fun save(ctx: Context) {
        val m = cache(ctx)
        val f = file(ctx)
        val tmp = File(f.parentFile, f.name + ".tmp")
        synchronized(this) {
            DataOutputStream(tmp.outputStream().buffered()).use { out ->
                out.writeInt(m.size)
                for ((id, e) in m) { out.writeLong(id); out.writeLong(e.stamp); out.writeLong(e.date) }
            }
            tmp.renameTo(f)
        }
    }

    fun retain(ctx: Context, present: Set<Long>) {
        val m = cache(ctx)
        if (m.keys.retainAll(present)) try { save(ctx) } catch (_: Exception) {}
    }

    /** What Android says about one file, enough to choose its date. */
    class Facts(val id: Long, val stamp: Long, val taken: Long, val added: Long, val modified: Long, val name: String, val video: Boolean)

    /**
     * Reads the inner date of every file whose Android date is missing or
     * doubtful and that wasn't read before. Returns how many dates changed.
     */
    fun fill(ctx: Context, files: List<Facts>, stop: () -> Boolean): Int {
        val m = cache(ctx)
        var changed = 0
        var since = 0
        for (f in files) {
            if (stop()) break
            if (!doubtful(f.taken, f.added, f.modified)) continue
            if (m[f.id]?.stamp == f.stamp) continue
            val inner = try { if (f.video) videoDate(ctx, f.id) else photoDate(ctx, f.id) } catch (_: Throwable) { null }
            val before = quick(f.taken, f.added, f.modified, f.name)
            val date = best(f.taken, f.added, f.modified, f.name, inner)
            synchronized(this) { m[f.id] = Entry(f.stamp, date) }
            if (date != before) changed++
            if (++since >= 200) { since = 0; try { save(ctx) } catch (_: Exception) {} }
        }
        try { save(ctx) } catch (_: Exception) {}
        return changed
    }

    private fun photoDate(ctx: Context, id: Long): Long? {
        val uri = try { MediaStore.setRequireOriginal(Photos.uri(id)) } catch (_: Exception) { Photos.uri(id) }
        val exif = (try { ctx.contentResolver.openFileDescriptor(uri, "r") } catch (_: SecurityException) {
            ctx.contentResolver.openFileDescriptor(Photos.uri(id), "r")
        })?.use { fd -> ExifInterface(fd.fileDescriptor) } ?: return null
        return fromExif(exif.getAttribute(ExifInterface.TAG_DATETIME_ORIGINAL), exif.getAttribute(ExifInterface.TAG_OFFSET_TIME_ORIGINAL))
            ?: fromExif(exif.getAttribute(ExifInterface.TAG_DATETIME_DIGITIZED), exif.getAttribute(ExifInterface.TAG_OFFSET_TIME_DIGITIZED))
    }

    private fun videoDate(ctx: Context, id: Long): Long? {
        val r = MediaMetadataRetriever()
        return try {
            r.setDataSource(ctx, Videos.uri(id))
            fromVideo(r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DATE))
        } finally {
            try { r.release() } catch (_: Exception) {}
        }
    }
}
