package local.photosearch.app

import android.content.ContentUris
import android.content.Context
import android.graphics.Bitmap
import android.graphics.ImageDecoder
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

    fun uri(id: Long): Uri = ContentUris.withAppendedId(collection, id)

    class Entry(val id: Long, val stamp: Long, val order: Long)

    /** Every photo, newest first. The stamp changes when a photo is edited. */
    fun list(ctx: Context): List<Entry> {
        val cols = arrayOf(
            MediaStore.Images.Media._ID,
            MediaStore.Images.Media.DATE_MODIFIED,
            MediaStore.Images.Media.SIZE,
            MediaStore.Images.Media.DATE_TAKEN,
            MediaStore.Images.Media.DATE_ADDED,
        )
        val out = ArrayList<Entry>()
        ctx.contentResolver.query(collection, cols, null, null, null)?.use { c ->
            while (c.moveToNext()) {
                val id = c.getLong(0)
                val modified = c.getLong(1)
                val size = c.getLong(2)
                val taken = if (c.isNull(3)) 0L else c.getLong(3)
                val added = c.getLong(4) * 1000L
                out.add(Entry(id, modified * 1_000_003L + size, if (taken > 0) taken else added))
            }
        }
        out.sortWith(compareByDescending<Entry> { it.order }.thenByDescending { it.id })
        return out
    }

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
        jpeg(decode(ctx, id, maxSide), 90)
    } catch (e: Exception) { null }

    /** The picture the model looks at: the stored thumbnail is plenty for 256x256. */
    fun forModel(ctx: Context, id: Long): Bitmap? {
        try {
            val t = ctx.contentResolver.loadThumbnail(uri(id), Size(384, 384), null)
            if (min(t.width, t.height) >= 160) return t
        } catch (_: Exception) {}
        return try { decode(ctx, id, 4096, ClipModel.SIZE) } catch (e: Exception) { null }
    }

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
