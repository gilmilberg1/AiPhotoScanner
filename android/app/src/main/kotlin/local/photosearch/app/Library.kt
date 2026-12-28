package local.photosearch.app

import android.content.Context
import android.provider.MediaStore

/**
 * What MediaStore says about every photo (date, size, folder), read in one
 * query and kept in memory. Nothing here reads or changes the photos.
 */
object Library {
    class Item(
        val id: Long,
        /** Changes when the photo is edited. */
        val stamp: Long,
        /** When it was taken, in ms: see [CaptureDates]. */
        val date: Long,
        val size: Long,
        val width: Int,
        val height: Int,
        /** Folder path such as "Pictures/Screenshots/", lower case. */
        val path: String,
        /** File name, lower case. */
        val name: String,
        /** What Android says, kept for [CaptureDates.fill]. */
        val facts: CaptureDates.Facts,
    )

    @Volatile private var items: List<Item> = emptyList()
    @Volatile private var byId: Map<Long, Item> = emptyMap()
    @Volatile private var loaded = false

    /** Reads every photo, newest first. */
    fun load(ctx: Context): List<Item> {
        val cols = arrayOf(
            MediaStore.Images.Media._ID,
            MediaStore.Images.Media.DATE_MODIFIED,
            MediaStore.Images.Media.SIZE,
            MediaStore.Images.Media.DATE_TAKEN,
            MediaStore.Images.Media.DATE_ADDED,
            MediaStore.Images.Media.WIDTH,
            MediaStore.Images.Media.HEIGHT,
            MediaStore.Images.Media.RELATIVE_PATH,
            MediaStore.Images.Media.DISPLAY_NAME,
        )
        val out = ArrayList<Item>()
        ctx.contentResolver.query(Photos.collection, cols, null, null, null)?.use { c ->
            while (c.moveToNext()) {
                val id = c.getLong(0)
                val modified = c.getLong(1)
                val size = if (c.isNull(2)) 0L else c.getLong(2)
                val taken = if (c.isNull(3)) 0L else c.getLong(3)
                val added = c.getLong(4) * 1000L
                val name = if (c.isNull(8)) "" else c.getString(8)
                val stamp = modified * 1_000_003L + size
                val facts = CaptureDates.Facts(id, stamp, taken, added, modified * 1000L, name, false)
                out.add(
                    Item(
                        id = id,
                        stamp = stamp,
                        date = CaptureDates.cached(ctx, id, stamp)
                            ?: CaptureDates.quick(taken, added, modified * 1000L, name),
                        size = size,
                        width = if (c.isNull(5)) 0 else c.getInt(5),
                        height = if (c.isNull(6)) 0 else c.getInt(6),
                        path = (if (c.isNull(7)) "" else c.getString(7)).lowercase(),
                        name = name.lowercase(),
                        facts = facts,
                    )
                )
            }
        }
        out.sortWith(compareByDescending<Item> { it.date }.thenByDescending { it.id })
        items = out
        byId = out.associateBy { it.id }
        loaded = true
        return out
    }

    fun all(ctx: Context): List<Item> = if (loaded) items else load(ctx)

    fun get(ctx: Context, id: Long): Item? {
        if (!loaded) load(ctx)
        return byId[id]
    }

    /** Which of [ids] are still on the phone. */
    fun existing(ctx: Context, ids: List<Long>): Set<Long> {
        val found = HashSet<Long>()
        // The files table holds photos and videos alike.
        val files = MediaStore.Files.getContentUri(MediaStore.VOLUME_EXTERNAL)
        for (chunk in ids.chunked(500)) {
            val sel = "${MediaStore.Files.FileColumns._ID} IN (${chunk.joinToString(",")})"
            ctx.contentResolver.query(
                files, arrayOf(MediaStore.Files.FileColumns._ID), sel, null, null
            )?.use { c -> while (c.moveToNext()) found.add(c.getLong(0)) }
        }
        return found
    }

    fun isScreenshot(i: Item): Boolean = Kinds.screenshot(i.path, i.name)
    fun isWhatsApp(i: Item): Boolean = Kinds.whatsapp(i.path)
}

/** Folder rules, kept free of Android types so they can be unit tested. */
object Kinds {
    fun screenshot(path: String, name: String): Boolean =
        path.contains("screenshot") || path.contains("צילומי מסך") ||
            name.startsWith("screenshot") || name.startsWith("scrnshot")

    fun whatsapp(path: String): Boolean = path.contains("whatsapp")

    /** Photos the user sent from WhatsApp (kept in a "Sent" folder). */
    fun whatsappSent(path: String): Boolean = whatsapp(path) && path.contains("/sent/")
}
