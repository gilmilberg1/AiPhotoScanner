package local.photosearch.app

import org.json.JSONArray
import org.json.JSONObject

/**
 * The parts of a restore that need no Android: matching the photos of the old
 * phone to this one, and merging names, the family and the rest into what is
 * already here. Kept apart so it can be tested.
 *
 * Photo ids differ from phone to phone, so photos are matched by file name and
 * size (the same file), with width and height to tell apart two files that
 * share both. File dates change in a move, so they are not used.
 */
object BackupMerge {
    class Photo(val id: Long, val name: String, val size: Long, val width: Int, val height: Int)

    /** Old photo id to the id of the same file on this phone. Photos not found are left out. */
    fun matchPhotos(old: List<Photo>, here: List<Photo>): Map<Long, Long> {
        val byNameSize = HashMap<String, MutableList<Photo>>()
        for (p in here) byNameSize.getOrPut("${p.name.lowercase()}|${p.size}") { ArrayList() }.add(p)
        val out = HashMap<Long, Long>()
        val used = HashSet<Long>()
        for (o in old) {
            val same = byNameSize["${o.name.lowercase()}|${o.size}"] ?: continue
            val pick = when {
                same.size == 1 -> same[0]
                else -> same.filter { it.width == o.width && it.height == o.height }.singleOrNull()
            } ?: continue
            if (used.add(pick.id)) out[o.id] = pick.id
        }
        return out
    }

    /** "photo|l,t,r,b" with the photo of this phone, or null when it isn't here. */
    fun remapRef(ref: String, photos: Map<Long, Long>): String? {
        val bar = ref.indexOf('|')
        if (bar <= 0) return null
        val id = ref.substring(0, bar).toLongOrNull() ?: return null
        val now = photos[id] ?: return null
        return "$now${ref.substring(bar)}"
    }

    private fun strings(a: JSONArray?): List<String> =
        if (a == null) emptyList() else List(a.length()) { a.optString(it) }.filter { it.isNotEmpty() }

    private fun norm(name: String) = name.trim().replace(Regex("\\s+"), " ").lowercase()

    class People(val json: JSONObject, val ids: Map<String, String>, val added: Int, val joined: Int)

    /**
     * The people of the backup merged into the people here. A person with the
     * same name becomes one person, with the faces of both; the others are
     * added with new ids. A face already given to someone else here stays
     * with them.
     */
    fun mergePeople(current: JSONObject?, backup: JSONObject, photos: Map<Long, Long>): People {
        val here = current ?: JSONObject().put("v", 2).put("next", 1).put("loose", JSONArray()).put("persons", JSONArray())
        val persons = here.optJSONArray("persons") ?: JSONArray().also { here.put("persons", it) }
        var next = here.optInt("next", 1)
        // Ids already used here, so a new id never collides.
        for (i in 0 until persons.length()) {
            val id = persons.getJSONObject(i).optString("id")
            id.removePrefix("p").toIntOrNull()?.let { if (it >= next) next = it + 1 }
        }
        val byName = HashMap<String, JSONObject>()
        val faceOwner = HashMap<String, String>()
        for (i in 0 until persons.length()) {
            val p = persons.getJSONObject(i)
            byName.putIfAbsent(norm(p.optString("name")), p)
            for (r in strings(p.optJSONArray("anchors"))) faceOwner[r] = p.optString("id")
        }
        val ids = HashMap<String, String>()
        var added = 0
        var joined = 0
        val theirs = backup.optJSONArray("persons") ?: JSONArray()
        for (i in 0 until theirs.length()) {
            val b = theirs.getJSONObject(i)
            val oldId = b.optString("id")
            val name = b.optString("name").trim()
            if (oldId.isEmpty() || name.isEmpty()) continue
            fun refs(k: String) = strings(b.optJSONArray(k)).mapNotNull { remapRef(it, photos) }
            val target = byName[norm(name)]
            val p = if (target != null) {
                joined++
                target
            } else {
                added++
                JSONObject().apply {
                    put("id", "p${next++}"); put("name", name); put("checked", true)
                    put("anchors", JSONArray()); put("not", JSONArray()); put("taught", JSONArray())
                }.also { persons.put(it); byName[norm(name)] = it }
            }
            val pid = p.getString("id")
            ids[oldId] = pid
            fun union(k: String, more: List<String>, owned: Boolean) {
                val have = LinkedHashSet(strings(p.optJSONArray(k)))
                for (r in more) {
                    if (owned) {
                        val owner = faceOwner[r]
                        if (owner != null && owner != pid) continue
                        faceOwner[r] = pid
                    }
                    have.add(r)
                }
                p.put(k, JSONArray(have.toList()))
            }
            union("anchors", refs("anchors"), true)
            union("taught", refs("taught"), true)
            union("not", refs("not"), false)
        }
        val loose = LinkedHashSet(strings(here.optJSONArray("loose")))
        strings(backup.optJSONArray("loose")).mapNotNullTo(loose) { remapRef(it, photos) }
        loose.removeAll(faceOwner.keys)
        here.put("v", 2)
        here.put("next", next)
        here.put("loose", JSONArray(loose.toList()))
        return People(here, ids, added, joined)
    }

    private val delta = mapOf(
        "parent" to 1, "child" to -1, "partner" to 0, "sibling" to 0, "grandparent" to 2,
        "grandchild" to -2, "aunt" to 1, "niece" to -1, "other" to 0,
    )

    /** The same check the family screen makes: a second path to a person gives the same generation. */
    fun consistent(ties: List<Triple<String, String, String>>): Boolean {
        val nb = HashMap<String, MutableList<Pair<String, Int>>>()
        for ((a, b, k) in ties) {
            if (k == "other") continue
            val d = delta[k] ?: return false
            nb.getOrPut(a) { ArrayList() }.add(b to d)
            nb.getOrPut(b) { ArrayList() }.add(a to -d)
        }
        val level = HashMap<String, Int>()
        for (start in nb.keys) {
            if (level.containsKey(start)) continue
            level[start] = 0
            val queue = ArrayList<String>().apply { add(start) }
            var i = 0
            while (i < queue.size) {
                val a = queue[i++]
                for ((b, d) in nb[a]!!) {
                    val l = level[a]!! + d
                    val had = level[b]
                    if (had != null) {
                        if (had != l) return false
                    } else {
                        level[b] = l; queue.add(b)
                    }
                }
            }
        }
        return true
    }

    class FamilyResult(val json: String?, val ties: Int)

    /**
     * The backup's family added to the family here: ties between people who
     * aren't related here yet, each kept only if the generations still agree.
     * "This is me" stays as set here, or comes from the backup.
     */
    fun mergeFamily(current: String?, backup: String?, ids: Map<String, String>): FamilyResult {
        if (backup.isNullOrBlank()) return FamilyResult(current, 0)
        val b = JSONObject(backup)
        val here = if (current.isNullOrBlank()) JSONObject() else JSONObject(current)
        val ties = ArrayList<Triple<String, String, String>>()
        val ht = here.optJSONArray("ties") ?: JSONArray()
        for (i in 0 until ht.length()) {
            val t = ht.getJSONArray(i)
            ties.add(Triple(t.getString(0), t.getString(1), t.getString(2)))
        }
        fun related(x: String, y: String) = ties.any { (a, c, _) -> (a == x && c == y) || (a == y && c == x) }
        var added = 0
        val bt = b.optJSONArray("ties") ?: JSONArray()
        for (i in 0 until bt.length()) {
            val t = bt.getJSONArray(i)
            val x = ids[t.getString(0)] ?: continue
            val y = ids[t.getString(1)] ?: continue
            val k = t.getString(2)
            if (x == y || !delta.containsKey(k) || related(x, y)) continue
            ties.add(Triple(x, y, k))
            if (consistent(ties)) added++ else ties.removeAt(ties.size - 1)
        }
        fun me(o: JSONObject) = if (o.isNull("me")) "" else o.optString("me", "")
        val me = me(here).ifEmpty { ids[me(b)] ?: "" }
        val declined = LinkedHashSet<String>()
        strings(here.optJSONArray("declined")).toCollection(declined)
        for (d in strings(b.optJSONArray("declined"))) {
            try {
                val pair = JSONArray(d)
                val x = ids[pair.getString(0)] ?: continue
                val y = ids[pair.getString(1)] ?: continue
                declined.add(JSONArray().put(x).put(y).toString())
            } catch (_: Exception) {}
        }
        val out = JSONObject()
        out.put("me", if (me.isEmpty()) JSONObject.NULL else me)
        out.put("declined", JSONArray(declined.toList()))
        out.put("ties", JSONArray().apply { for ((a, c, k) in ties) put(JSONArray().put(a).put(c).put(k)) })
        return FamilyResult(out.toString(), added)
    }

    /** One person id (head of the generation): kept here, or the backup's. */
    fun mergeOne(current: String?, backup: String?, ids: Map<String, String>): String? =
        if (!current.isNullOrEmpty()) current else backup?.let { ids[it] }

    /** The order of people in a row of the tree: kept here, or the backup's. */
    fun mergeOrder(current: String?, backup: String?, ids: Map<String, String>): String? {
        val here = try { if (current.isNullOrBlank()) JSONArray() else JSONArray(current) } catch (_: Exception) { JSONArray() }
        if (here.length() > 0 || backup.isNullOrBlank()) return current
        val b = JSONArray(backup)
        return JSONArray(List(b.length()) { b.optString(it) }.mapNotNull { ids[it] }).toString()
    }

    /** Pinned and hidden people, and saved people searches: both together. */
    fun mergeTools(current: String?, backup: String?, ids: Map<String, String>): String? {
        if (backup.isNullOrBlank()) return current
        val b = JSONObject(backup)
        val here = if (current.isNullOrBlank()) JSONObject() else JSONObject(current)
        for (k in listOf("stars", "hidden")) {
            val have = LinkedHashSet(strings(here.optJSONArray(k)))
            strings(b.optJSONArray(k)).mapNotNullTo(have) { ids[it] }
            here.put(k, JSONArray(have.toList()))
        }
        if (!here.has("dense") && b.has("dense")) here.put("dense", b.get("dense"))
        if (!here.has("sort") && b.has("sort")) here.put("sort", b.get("sort"))
        val albums = here.optJSONObject("albums") ?: JSONObject()
        val theirs = b.optJSONObject("albums") ?: JSONObject()
        for (name in theirs.keys()) {
            if (albums.has(name)) continue
            val q = theirs.getJSONObject(name)
            val people = strings(q.optJSONArray("ids")).mapNotNull { ids[it] }
            if (people.isEmpty()) continue
            albums.put(name, JSONObject(q.toString()).put("ids", JSONArray(people)))
        }
        here.put("albums", albums)
        return here.toString()
    }

    class Collections(val json: String?, val favorites: Int)

    /** Favorites and albums of photos: both together, with this phone's photos. */
    fun mergeCollections(current: String?, backup: String?, photos: Map<Long, Long>): Collections {
        if (backup.isNullOrBlank()) return Collections(current, 0)
        val b = JSONObject(backup)
        val here = if (current.isNullOrBlank()) JSONObject() else JSONObject(current)
        fun ids(a: JSONArray?): List<Long> = if (a == null) emptyList() else List(a.length()) { a.optLong(it) }
        val fav = LinkedHashSet(ids(here.optJSONArray("favorites")))
        val before = fav.size
        ids(b.optJSONArray("favorites")).mapNotNullTo(fav) { photos[it] }
        here.put("favorites", JSONArray(fav.toList()))
        val albums = here.optJSONObject("albums") ?: JSONObject()
        val theirs = b.optJSONObject("albums") ?: JSONObject()
        for (name in theirs.keys()) {
            val set = LinkedHashSet(ids(albums.optJSONArray(name)))
            ids(theirs.optJSONArray(name)).mapNotNullTo(set) { photos[it] }
            if (set.isNotEmpty()) albums.put(name, JSONArray(set.toList()))
        }
        here.put("albums", albums)
        return Collections(here.toString(), fav.size - before)
    }

    /** Photos kept in the cleanup ("1,2,3"): both together, with this phone's photos. */
    fun mergeKept(current: String?, backup: String?, photos: Map<Long, Long>): String? {
        if (backup.isNullOrBlank()) return current
        val set = LinkedHashSet<Long>()
        current?.split(',')?.mapNotNullTo(set) { it.trim().toLongOrNull() }
        backup.split(',').mapNotNull { it.trim().toLongOrNull() }.mapNotNullTo(set) { photos[it] }
        return set.joinToString(",")
    }

    /** Every photo the backup speaks of, so only those are listed in it. */
    fun photosIn(people: JSONObject?, prefs: Map<String, String?>, fixes: List<Long>): Set<Long> {
        val out = HashSet<Long>()
        fun ref(r: String) { r.substringBefore('|', "").toLongOrNull()?.let { out.add(it) } }
        people?.optJSONArray("persons")?.let { a ->
            for (i in 0 until a.length()) {
                val p = a.getJSONObject(i)
                for (k in listOf("anchors", "not", "taught")) strings(p.optJSONArray(k)).forEach(::ref)
            }
        }
        strings(people?.optJSONArray("loose")).forEach(::ref)
        prefs["collections.v1"]?.let {
            try {
                val c = JSONObject(it)
                c.optJSONArray("favorites")?.let { f -> for (i in 0 until f.length()) out.add(f.optLong(i)) }
                c.optJSONObject("albums")?.let { al ->
                    for (n in al.keys()) al.optJSONArray(n)?.let { f -> for (i in 0 until f.length()) out.add(f.optLong(i)) }
                }
            } catch (_: Exception) {}
        }
        prefs["kept"]?.split(',')?.mapNotNullTo(out) { it.trim().toLongOrNull() }
        out.addAll(fixes)
        return out
    }
}
