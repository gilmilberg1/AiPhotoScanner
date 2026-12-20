package local.photosearch.app

import android.content.ContentUris
import android.content.Context
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.media.ExifInterface
import android.net.Uri
import android.provider.MediaStore
import android.util.Size
import java.io.ByteArrayOutputStream
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** Reads the phone's photos through MediaStore. Nothing here writes to them. */
object Photos {
    val collection: Uri = MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL)

    fun uri(id: Long): Uri = if (Videos.isVideo(id)) Videos.uri(id) else ContentUris.withAppendedId(collection, id)

    /** Every photo, newest first. The stamp changes when a photo is edited. */
    fun list(ctx: Context): List<Library.Item> = Library.load(ctx)

    private fun software(bmp: Bitmap): Bitmap =
        if (bmp.config == Bitmap.Config.HARDWARE) bmp.copy(Bitmap.Config.ARGB_8888, false) else bmp

    private fun jpeg(bmp: Bitmap, quality: Int): ByteArray {
        val bos = ByteArrayOutputStream()
        bmp.compress(Bitmap.CompressFormat.JPEG, quality, bos)
        return bos.toByteArray()
    }

    /** Decodes a photo so its longest side is at most [maxSide], upright. */
    fun decode(ctx: Context, id: Long, maxSide: Int, minShort: Int = 0): Bitmap {
        val src = ImageDecoder.createSource(ctx.contentResolver, uri(id))
        return ImageDecoder.decodeBitmap(src) { dec, info, _ ->
            dec.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            val w = info.size.width
            val h = info.size.height
            var s = min(1f, maxSide.toFloat() / max(w, h))
            if (minShort > 0) s = min(1f, max(s, minShort.toFloat() / min(w, h)))
            if (s < 1f) dec.setTargetSize(max(1, (w * s).roundToInt()), max(1, (h * s).roundToInt()))
        }
    }

    /** A small picture for the grid. */
    fun thumb(ctx: Context, id: Long, px: Int): ByteArray? = try {
        val bmp = software(ctx.contentResolver.loadThumbnail(uri(id), Size(px, px), null))
        jpeg(bmp, 82)
    } catch (e: Exception) {
        try { jpeg(decode(ctx, id, px * 2), 82) } catch (e2: Exception) { null }
    }

    /** A screen-sized picture for the full-screen view. */
    fun image(ctx: Context, id: Long, maxSide: Int): ByteArray? = try {
        if (Videos.isVideo(id)) {
            val v = Videos.get(id)
            Videos.frame(ctx, id, (v?.duration ?: 0) / 3, maxSide)?.let { jpeg(it, 88) }
        } else {
            jpeg(decode(ctx, id, maxSide), 90)
        }
    } catch (e: Exception) { null }

    /** The picture at [ms] of a video, for search results. */
    fun videoFrame(ctx: Context, id: Long, ms: Long, maxSide: Int): ByteArray? =
        Videos.frame(ctx, id, ms, maxSide)?.let { jpeg(it, 88) }

    /** The picture the model looks at: the stored thumbnail is plenty for 256x256. */
    fun forModel(ctx: Context, id: Long): Bitmap? {
        try {
            val t = ctx.contentResolver.loadThumbnail(uri(id), Size(384, 384), null)
            if (min(t.width, t.height) >= 160) return t
        } catch (_: Exception) {}
        return try { decode(ctx, id, 4096, ClipModel.SIZE) } catch (e: Exception) { null }
    }

    /** A square picture of one face, with some room around it. */
    fun faceCrop(ctx: Context, id: Long, box: FloatArray, size: Int): ByteArray? = try {
        // Decode big enough that the face itself is at least [size] pixels, so it looks sharp.
        val frac = max(0.02f, max(box[2] - box[0], box[3] - box[1]))
        val bmp = decode(ctx, id, (size * 1.6f / frac).roundToInt().coerceIn(512, 3072))
        val w = bmp.width; val h = bmp.height
        val cx = (box[0] + box[2]) / 2 * w
        val cy = (box[1] + box[3]) / 2 * h
        val side = (max((box[2] - box[0]) * w, (box[3] - box[1]) * h) * 1.3f).coerceAtMost(min(w, h).toFloat())
        val left = (cx - side / 2).coerceIn(0f, w - side)
        val top = (cy - side / 2).coerceIn(0f, h - side)
        val crop = Bitmap.createBitmap(bmp, left.roundToInt(), top.roundToInt(), max(1, side.roundToInt()), max(1, side.roundToInt()))
        val out = jpeg(Bitmap.createScaledBitmap(crop, size, size, true), 88)
        bmp.recycle()
        out
    } catch (e: Exception) { null }

    /** Brightness, contrast, sharpness and dark share of [bmp] (see [Pixels.stats]). */
    fun stats(bmp: Bitmap): FloatArray {
        var b = bmp
        if (b.config != Bitmap.Config.ARGB_8888) b = b.copy(Bitmap.Config.ARGB_8888, false)
        val s = 256f / max(b.width, b.height)
        val w = max(1, (b.width * s).roundToInt())
        val h = max(1, (b.height * s).roundToInt())
        val small = if (w == b.width && h == b.height) b else Bitmap.createScaledBitmap(b, w, h, true)
        val px = IntArray(w * h)
        small.getPixels(px, 0, w, 0, 0, w, h)
        if (small !== b && small !== bmp) small.recycle()
        if (b !== bmp) b.recycle()
        return Pixels.stats(px, w, h)
    }

    /**
     * Where the photo was taken, from its own GPS tags, or null. Needs the
     * "media location" permission; without it Android hides the tags.
     */
    fun gps(ctx: Context, id: Long): FloatArray? = try {
        val original = MediaStore.setRequireOriginal(uri(id))
        ctx.contentResolver.openFileDescriptor(original, "r")?.use { fd ->
            val ll = FloatArray(2)
            val found = ExifInterface(fd.fileDescriptor).getLatLong(ll)
            if (!found || (ll[0] == 0f && ll[1] == 0f)) null else ll
        }
    } catch (e: Exception) { null }

    fun info(ctx: Context, id: Long): Map<String, Any?> {
        val cols = arrayOf(
            MediaStore.Images.Media.DISPLAY_NAME,
            MediaStore.Images.Media.DATE_TAKEN,
            MediaStore.Images.Media.DATE_ADDED,
            MediaStore.Images.Media.SIZE,
            MediaStore.Images.Media.WIDTH,
            MediaStore.Images.Media.HEIGHT,
            MediaStore.Images.Media.BUCKET_DISPLAY_NAME,
            MediaStore.Images.Media.RELATIVE_PATH,
            MediaStore.Images.Media.MIME_TYPE,
        )
        ctx.contentResolver.query(uri(id), cols, null, null, null)?.use { c ->
            if (c.moveToFirst()) {
                fun s(i: Int) = if (c.isNull(i)) null else c.getString(i)
                fun l(i: Int) = if (c.isNull(i)) null else c.getLong(i)
                val taken = l(1)?.takeIf { it > 0 } ?: l(2)?.let { it * 1000 }
                return mapOf(
                    "name" to s(0), "date" to taken, "size" to l(3),
                    "width" to l(4), "height" to l(5), "folder" to s(6),
                    "path" to s(7), "mime" to s(8),
                )
            }
        }
        return emptyMap()
    }

    fun mime(ctx: Context, id: Long): String? = ctx.contentResolver.getType(uri(id))
}
