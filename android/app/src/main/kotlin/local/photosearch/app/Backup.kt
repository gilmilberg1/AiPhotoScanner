package local.photosearch.app

import android.content.Context
import android.net.Uri
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.util.zip.ZipEntry
import java.util.zip.ZipInputStream
import java.util.zip.ZipOutputStream

/**
 * One file with what the user taught the app, to carry it to a new phone:
 * names and faces given to people, the family tree, corrections to searches,
 * favorites and albums. It goes only where the user saves it.
 *
 * The scan itself (what is in each photo) is not in it: the new phone reads
 * its own photos, and the names find their faces there again.
 */
object Backup {
    private const val KIND = "kinsight-backup"
    private const val VERSION = 1
    /** A backup file is small; anything far bigger is not one. */
    private const val MAX_BYTES = 64L * 1024 * 1024

    /** Settings the user made that speak of people or photos. */
    val PREFS = listOf("family.v1", "family.order.v1", "family.nasi.v1", "people.tools.v1", "collections.v1", "kept")

    class Failure(message: String) : Exception(message)

    private fun prefs(ctx: Context) = ctx.getSharedPreferences("prefs", Context.MODE_PRIVATE)

    /** Writes the backup to [uri] (a file the user chose). Returns what is in it. */
    fun export(ctx: Context, uri: Uri, appVersion: String): Map<String, Any?> {
        val people = People.saved(ctx)
        val p = prefs(ctx)
        val values = PREFS.associateWith { p.getString(it, null) }
        val fixes = Learning.all(ctx)
        val wanted = BackupMerge.photosIn(people, values, fixes.map { it.photo })
        val photos = JSONArray()
        for (id in wanted) {
            val item = Library.get(ctx, id) ?: continue
            photos.put(
                JSONObject().put("id", id).put("name", item.facts.name).put("size", item.size)
                    .put("w", item.width).put("h", item.height).put("date", item.date)
            )
        }
        val persons = people?.optJSONArray("persons")?.length() ?: 0
        val manifest = JSONObject()
            .put("kind", KIND).put("v", VERSION).put("created", System.currentTimeMillis())
            .put("app", appVersion).put("people", persons).put("photos", photos.length()).put("fixes", fixes.size)
        val corrections = JSONArray()
        for (f in fixes) {
            corrections.put(
                JSONObject().put("photo", f.photo).put("query", f.query).put("label", f.label).put("time", f.time)
                    .put("q", JSONArray(f.queryVec.toList()))
                    .apply { f.labelVec?.let { put("l", JSONArray(it.toList())) } }
            )
        }
        val prefsJson = JSONObject()
        for ((k, v) in values) if (v != null) prefsJson.put(k, v)
        val out = ctx.contentResolver.openOutputStream(uri, "wt") ?: throw Failure("לא הצלחתי לכתוב את הקובץ")
        ZipOutputStream(out.buffered()).use { z ->
            fun put(name: String, text: String) {
                z.putNextEntry(ZipEntry(name)); z.write(text.toByteArray(Charsets.UTF_8)); z.closeEntry()
            }
            put("manifest.json", manifest.toString())
            put("people.json", (people ?: JSONObject()).toString())
            put("prefs.json", prefsJson.toString())
            put("photos.json", photos.toString())
            put("corrections.json", corrections.toString())
        }
        return mapOf("people" to persons, "photos" to photos.length(), "fixes" to fixes.size)
    }

    /** Everything in a backup file, read and checked before anything changes. */
    class Contents(
        val people: JSONObject,
        val prefs: Map<String, String>,
        val photos: List<BackupMerge.Photo>,
        val fixes: List<Learning.Fix>,
    )

    fun read(bytes: ByteArray): Contents {
        val files = HashMap<String, String>()
        try {
            ZipInputStream(bytes.inputStream()).use { z ->
                var total = 0L
                while (true) {
                    val e = z.nextEntry ?: break
                    val buf = ByteArrayOutputStream()
                    val chunk = ByteArray(16 * 1024)
                    while (true) {
                        val n = z.read(chunk)
                        if (n < 0) break
                        total += n
                        if (total > MAX_BYTES * 4) throw Failure("הקובץ לא נראה כמו גיבוי של Kinsight")
                        buf.write(chunk, 0, n)
                    }
                    files[e.name] = buf.toString("UTF-8")
                }
            }
        } catch (e: Failure) {
            throw e
        } catch (e: Exception) {
            throw Failure("הקובץ פגום או לא שלם")
        }
        val manifest = files["manifest.json"]?.let { try { JSONObject(it) } catch (_: Exception) { null } }
            ?: throw Failure("הקובץ לא נראה כמו גיבוי של Kinsight")
        if (manifest.optString("kind") != KIND) throw Failure("הקובץ לא נראה כמו גיבוי של Kinsight")
        if (manifest.optInt("v") > VERSION) throw Failure("הגיבוי נעשה בגרסה חדשה יותר. עדכן את Kinsight בטלפון הזה")
        try {
            val people = JSONObject(files["people.json"] ?: "{}")
            val pj = JSONObject(files["prefs.json"] ?: "{}")
            val prefs = HashMap<String, String>()
            for (k in PREFS) if (pj.has(k)) prefs[k] = pj.getString(k)
            // Each setting must be readable before it is merged.
            prefs["family.v1"]?.let { JSONObject(it) }
            prefs["people.tools.v1"]?.let { JSONObject(it) }
            prefs["collections.v1"]?.let { JSONObject(it) }
            prefs["family.order.v1"]?.let { JSONArray(it) }
            val pa = JSONArray(files["photos.json"] ?: "[]")
            val photos = List(pa.length()) {
                val o = pa.getJSONObject(it)
                BackupMerge.Photo(o.getLong("id"), o.getString("name"), o.getLong("size"), o.optInt("w"), o.optInt("h"))
            }
            val ca = JSONArray(files["corrections.json"] ?: "[]")
            val fixes = List(ca.length()) {
                val o = ca.getJSONObject(it)
                val q = o.getJSONArray("q")
                val l = o.optJSONArray("l")
                Learning.Fix(
                    o.getLong("photo"), o.getString("query"), o.optString("label"),
                    FloatArray(q.length()) { i -> q.getDouble(i).toFloat() },
                    l?.let { a -> FloatArray(a.length()) { i -> a.getDouble(i).toFloat() } },
                    o.optLong("time"),
                )
            }
            return Contents(people, prefs, photos, fixes)
        } catch (e: Exception) {
            throw Failure("הקובץ פגום או לא שלם")
        }
    }

    /**
     * Restores the backup at [uri] into what is on this phone. Nothing here is
     * lost: same names become one person, the rest is added. Returns a summary.
     */
    fun restore(ctx: Context, uri: Uri): Map<String, Any?> {
        val bytes = ctx.contentResolver.openInputStream(uri)?.use { s ->
            val out = ByteArrayOutputStream()
            val buf = ByteArray(64 * 1024)
            var total = 0L
            while (true) {
                val n = s.read(buf)
                if (n < 0) break
                total += n
                if (total > MAX_BYTES) throw Failure("הקובץ לא נראה כמו גיבוי של Kinsight")
                out.write(buf, 0, n)
            }
            out.toByteArray()
        } ?: throw Failure("לא הצלחתי לפתוח את הקובץ")
        val c = read(bytes)
        val here = Library.load(ctx).map { BackupMerge.Photo(it.id, it.facts.name, it.size, it.width, it.height) }
        val map = BackupMerge.matchPhotos(c.photos, here)
        return apply(ctx, c, map)
    }

    private fun apply(ctx: Context, c: Contents, map: Map<Long, Long>): Map<String, Any?> {
        val p = prefs(ctx)
        // Everything is worked out first; files and settings change only at the end.
        val people = BackupMerge.mergePeople(People.saved(ctx), c.people, map)
        val family = BackupMerge.mergeFamily(p.getString("family.v1", null), c.prefs["family.v1"], people.ids)
        val nasi = BackupMerge.mergeOne(p.getString("family.nasi.v1", null), c.prefs["family.nasi.v1"], people.ids)
        val order = BackupMerge.mergeOrder(p.getString("family.order.v1", null), c.prefs["family.order.v1"], people.ids)
        val tools = BackupMerge.mergeTools(p.getString("people.tools.v1", null), c.prefs["people.tools.v1"], people.ids)
        val collections = BackupMerge.mergeCollections(p.getString("collections.v1", null), c.prefs["collections.v1"], map)
        val kept = BackupMerge.mergeKept(p.getString("kept", null), c.prefs["kept"], map)
        val fixes = c.fixes.mapNotNull { f ->
            map[f.photo]?.let { Learning.Fix(it, f.query, f.label, f.queryVec, f.labelVec, f.time) }
        }
        People.replace(ctx, people.json)
        val e = p.edit()
        fun set(k: String, v: String?) { if (v != null) e.putString(k, v) }
        set("family.v1", family.json)
        set("family.nasi.v1", nasi)
        set("family.order.v1", order)
        set("people.tools.v1", tools)
        set("collections.v1", collections.json)
        set("kept", kept)
        e.commit()
        val added = Learning.addAll(ctx, fixes)
        return mapOf(
            "peopleAdded" to people.added,
            "peopleJoined" to people.joined,
            "ties" to family.ties,
            "fixes" to added,
            "favorites" to collections.favorites,
            "photos" to c.photos.size,
            "found" to map.size,
        )
    }
}
