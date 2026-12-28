package local.photosearch.app

import android.Manifest
import android.content.ContentUris
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import java.io.File
import kotlin.math.ceil
import kotlin.math.ln
import kotlin.math.sqrt
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * The phone's videos, for search: a picture every few seconds of each video
 * is read with the same image model as the photos, so a search finds the
 * video and the moment in it. Nothing here changes the videos.
 */
object Videos {
    val collection: Uri = MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL)

    fun uri(id: Long): Uri = ContentUris.withAppendedId(collection, id)

    class Item(val id: Long, val stamp: Long, val date: Long, val size: Long, val duration: Long, val path: String)

    @Volatile private var items: List<Item> = emptyList()
    @Volatile private var byId: Map<Long, Item> = emptyMap()

    fun allowed(ctx: Context): Boolean = if (Build.VERSION.SDK_INT >= 33) {
        ctx.checkSelfPermission(Manifest.permission.READ_MEDIA_VIDEO) == PackageManager.PERMISSION_GRANTED
    } else {
        ctx.checkSelfPermission(Manifest.permission.READ_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED
    }

    /** True for an id that is a video (once the list has been read). */
    fun isVideo(id: Long): Boolean = byId.containsKey(id)

    fun get(id: Long): Item? = byId[id]

    fun all(): List<Item> = items

    /** Reads every video, newest first. Empty without permission. */
    fun load(ctx: Context): List<Item> {
        if (!allowed(ctx)) {
            items = emptyList(); byId = emptyMap()
            return items
        }
        val cols = arrayOf(
            MediaStore.Video.Media._ID,
            MediaStore.Video.Media.DATE_MODIFIED,
            MediaStore.Video.Media.SIZE,
            MediaStore.Video.Media.DATE_TAKEN,
            MediaStore.Video.Media.DATE_ADDED,
            MediaStore.Video.Media.DURATION,
            MediaStore.Video.Media.RELATIVE_PATH,
            MediaStore.Video.Media.DISPLAY_NAME,
        )
        val out = ArrayList<Item>()
        val facts = ArrayList<CaptureDates.Facts>()
        try {
            ctx.contentResolver.query(collection, cols, null, null, null)?.use { c ->
                while (c.moveToNext()) {
                    val size = if (c.isNull(2)) 0L else c.getLong(2)
                    val taken = if (c.isNull(3)) 0L else c.getLong(3)
                    val id = c.getLong(0)
                    val stamp = c.getLong(1) * 1_000_003L + size
                    val added = c.getLong(4) * 1000L
                    val name = if (c.isNull(7)) "" else c.getString(7)
                    facts.add(CaptureDates.Facts(id, stamp, taken, added, c.getLong(1) * 1000L, name, true))
                    out.add(
                        Item(
                            id = id,
                            stamp = stamp,
                            date = CaptureDates.cached(ctx, id, stamp)
                                ?: CaptureDates.quick(taken, added, c.getLong(1) * 1000L, name),
                            size = size,
                            duration = if (c.isNull(5)) 0L else c.getLong(5),
                            path = (if (c.isNull(6)) "" else c.getString(6)).lowercase(),
                        )
                    )
                }
            }
        } catch (_: Exception) {}
        out.sortWith(compareByDescending<Item> { it.date }.thenByDescending { it.id })
        items = out
        byId = out.associateBy { it.id }
        this.facts = facts
        return out
    }

    /** What Android says about each video, for [CaptureDates.fill]. */
    @Volatile var facts: List<CaptureDates.Facts> = emptyList(); private set

    fun frameTimes(durationMs: Long): LongArray = VideoFrames.times(durationMs)
    fun key(id: Long, k: Int): Long = VideoFrames.key(id, k)
    fun videoOf(key: Long): Long = VideoFrames.videoOf(key)
    fun frameOf(key: Long): Int = VideoFrames.frameOf(key)
    const val DONE = VideoFrames.DONE

    /** The picture at [ms], with its longest side about [maxSide]. */
    fun frame(ctx: Context, id: Long, ms: Long, maxSide: Int): Bitmap? {
        val r = MediaMetadataRetriever()
        return try {
            r.setDataSource(ctx, uri(id))
            val w = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 0
            val h = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 0
            val rot = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
            val us = ms * 1000
            val bmp = if (w > 0 && h > 0) {
                val s = min(1f, maxSide.toFloat() / max(w, h))
                var tw = max(1, (w * s).roundToInt())
                var th = max(1, (h * s).roundToInt())
                if (rot == 90 || rot == 270) { val t = tw; tw = th; th = t }
                r.getScaledFrameAtTime(us, MediaMetadataRetriever.OPTION_CLOSEST_SYNC, tw, th)
            } else {
                r.getFrameAtTime(us, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
            }
            bmp
        } catch (_: Exception) {
            null
        } finally {
            try { r.release() } catch (_: Exception) {}
        }
    }

    @Volatile private var index: PhotoIndex? = null

    /** One vector per picture taken from a video (see [key]). */
    fun index(ctx: Context): PhotoIndex {
        index?.let { return it }
        synchronized(this) {
            index?.let { return it }
            val f = File(ctx.applicationContext.filesDir, "video-frames-mobileclip-s0.bin")
            return PhotoIndex(f, ClipModel.DIM).also { index = it }
        }
    }

    class Hits(val ids: LongArray, val scores: FloatArray, val ms: LongArray)

    /** Videos whose best picture is closest to [q], with the moment of that picture. */
    fun rank(ctx: Context, q: FloatArray, limit: Int, allow: ((Long) -> Boolean)? = null): Hits {
        val idx = index(ctx)
        if (idx.size() == 0) return Hits(LongArray(0), FloatArray(0), LongArray(0))
        val r = idx.rank(q, limit * 8)
        val best = LinkedHashMap<Long, Pair<Float, Int>>()
        for (i in r.ids.indices) {
            val key = r.ids[i]
            val k = frameOf(key)
            if (k == DONE) continue
            val v = videoOf(key)
            if (!isVideo(v)) continue
            if (allow != null && !allow(v)) continue
            if (!best.containsKey(v)) best[v] = Pair(r.scores[i], k)
            if (best.size >= limit) break
        }
        // A video is judged by its best moment out of many; a photo has one
        // chance. Each video gives back what that many tries win by luck alone,
        // so it comes before a photo only when it really is the better match.
        val fair = HashMap<Long, Float>()
        for ((v, p) in best) {
            val n = frameTimes(get(v)?.duration ?: 0).size
            fair[v] = p.first - VideoFrames.handicap(n)
        }
        val ids = best.keys.sortedByDescending { fair[it]!! }.toLongArray()
        return Hits(
            ids,
            FloatArray(ids.size) { fair[ids[it]]!! },
            LongArray(ids.size) { val v = get(ids[it]); val t = frameTimes(v?.duration ?: 0); t[min(best[ids[it]]!!.second, t.size - 1)] },
        )
    }
}

/** Joins two lists that are each sorted by score into one. Pure maths. */
object SearchMerge {
    fun merge(aIds: LongArray, aScores: FloatArray, bIds: LongArray, bScores: FloatArray, limit: Int): Pair<LongArray, FloatArray> {
        val n = min(limit, aIds.size + bIds.size)
        val ids = LongArray(n)
        val scores = FloatArray(n)
        var i = 0
        var j = 0
        for (k in 0 until n) {
            val takeA = j >= bIds.size || (i < aIds.size && aScores[i] >= bScores[j])
            if (takeA) { ids[k] = aIds[i]; scores[k] = aScores[i]; i++ } else { ids[k] = bIds[j]; scores[k] = bScores[j]; j++ }
        }
        return Pair(ids, scores)
    }
}

/** Which moments of a video are read, and how they are keyed. Pure maths. */
object VideoFrames {
    const val MAX_FRAMES = 24

    /** Marks a video as read (written after its frames). */
    const val DONE = 0xFFF

    /** How much a video's best score over [frames] moments is lowered (see [Videos.rank]). */
    const val LUCK = 0.012f

    fun handicap(frames: Int): Float = if (frames <= 1) 0f else LUCK * sqrt(2f * ln(frames.toFloat()))

    /** Where to look in a video of [durationMs]: about every 3 seconds, at most [MAX_FRAMES]. */
    fun times(durationMs: Long): LongArray {
        if (durationMs <= 0) return longArrayOf(0)
        val n = ceil(durationMs / 3000.0).toInt().coerceIn(1, MAX_FRAMES)
        return LongArray(n) { ((it + 0.5) * durationMs / n).toLong() }
    }

    /** Key of frame [k] of video [id] in the frame index. */
    fun key(id: Long, k: Int): Long = (id shl 12) or k.toLong()

    fun videoOf(key: Long): Long = key ushr 12

    fun frameOf(key: Long): Int = (key and 0xFFF).toInt()
}
