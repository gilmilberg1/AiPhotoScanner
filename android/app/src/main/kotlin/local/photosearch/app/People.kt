package local.photosearch.app

import android.content.Context
import android.os.SystemClock
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * Groups faces into people. Faces the user named, or confirmed with "yes",
 * stay with that person (their anchors); a new face joins a named person
 * only when it is, on average, clearly like that person's anchors and
 * clearly more like them than like anyone else. The rest are grouped into
 * unnamed people. When an unnamed group is only somewhat like a named person
 * and its face is big and sharp, the app asks "is this the same person?";
 * a "no" is kept and never asked again.
 *
 * Anchors are kept by where the face is in the photo ("photo|l,t,r,b"), so
 * they survive finding the faces again with a better method.
 */
object People {
    /** Average likeness for faces to be grouped together (see tool/check_faces.py). */
    const val JOIN = 0.42f
    const val MERGE = 0.45f
    /** A face joins a named person at this average likeness to their anchors... */
    const val ASSIGN = 0.45f
    /** ...and only when this much more alike than to the next person. */
    const val MARGIN = 0.05f
    /** From here up to [ASSIGN] the app asks. */
    const val ASK_FROM = 0.30f
    /** Faces smaller than this (pixels) are not shown in a question. */
    const val ASK_PX = 100f
    /**
     * A face also joins a named person when it is this alike, on average, to
     * the three most alike of that person's own faces. This finds a person at
     * another age once one or two photos from that age were given to them,
     * which the average over all their faces misses.
     */
    const val NEAREST = 0.50f
    /** How many of a person's faces the nearest-faces check compares with. */
    private const val NEAREST_MAX = 160

    class Person(
        val id: String,
        var name: String,
        val anchors: MutableSet<String>,
        val notHim: MutableSet<String>,
        var checked: Boolean,
        /** Faces the user gave to this person by hand ("this is him"); always compared. */
        val taught: MutableSet<String> = HashSet(),
    )

    class Group(val id: String, val faces: List<FaceRec>, val sum: FloatArray, val count: Int, val person: Person?)

    private var persons = LinkedHashMap<String, Person>()
    /** Faces the user took out of an unnamed group: they join no unnamed group again. */
    private val loose = HashSet<String>()
    private var next = 1
    private var loaded = false
    private var changes = 0
    @Volatile private var last: List<Group> = emptyList()
    private var lastKey = ""
    private var lastAt = 0L

    private fun file(ctx: Context) = File(ctx.filesDir, "people.json")

    @Synchronized private fun load(ctx: Context) {
        if (loaded) return
        loaded = true
        val f = file(ctx)
        if (!f.exists()) return
        try {
            val o = JSONObject(f.readText())
            val version = o.optInt("v", 1)
            next = o.optInt("next", 1)
            // Version 1 kept faces as "photo:number" of the first face finder; turn them into places.
            val old = if (version < 2) oldPlaces(ctx) else emptyMap()
            fun set(p: JSONObject, k: String) = HashSet<String>().apply {
                val a = p.optJSONArray(k) ?: JSONArray()
                for (j in 0 until a.length()) {
                    val key = a.getString(j)
                    if (version < 2) old[key]?.let { add(it) } else add(key)
                }
            }
            o.optJSONArray("loose")?.let { a -> for (j in 0 until a.length()) loose.add(a.getString(j)) }
            val arr = o.optJSONArray("persons") ?: JSONArray()
            for (i in 0 until arr.length()) {
                val p = arr.getJSONObject(i)
                persons[p.getString("id")] = Person(
                    p.getString("id"), p.getString("name"), set(p, "anchors"), set(p, "not"),
                    version >= 2 && p.optBoolean("checked", false), set(p, "taught"),
                )
            }
            if (version < 2) {
                save(ctx)
                File(ctx.filesDir, "faces-v1.bin").delete()
            }
        } catch (e: Exception) { /* start fresh */ }
    }

    private fun oldPlaces(ctx: Context): Map<String, String> {
        val f = File(ctx.filesDir, "faces-v1.bin")
        if (!f.exists()) return emptyMap()
        return FaceStore(f).all().associate { it.key to it.ref }
    }

    @Synchronized private fun save(ctx: Context) {
        changes++
        val o = JSONObject()
        o.put("v", 2)
        o.put("next", next)
        o.put("loose", JSONArray(loose.toList()))
        o.put("persons", JSONArray().apply {
            for (p in persons.values) put(JSONObject().apply {
                put("id", p.id); put("name", p.name); put("checked", p.checked)
                put("anchors", JSONArray(p.anchors.toList()))
                put("not", JSONArray(p.notHim.toList()))
                put("taught", JSONArray(p.taught.toList()))
            })
        })
        val tmp = File(ctx.filesDir, "people.json.tmp")
        tmp.writeText(o.toString())
        check(tmp.renameTo(file(ctx)))
    }

    /** The saved people as they are on disk (for a backup), or null. */
    @Synchronized fun saved(ctx: Context): JSONObject? {
        load(ctx)
        val f = file(ctx)
        if (!f.exists()) return null
        return try { JSONObject(f.readText()) } catch (_: Exception) { null }
    }

    /** Puts [json] in place of the saved people (a restore) and reads it again. */
    @Synchronized fun replace(ctx: Context, json: JSONObject) {
        val tmp = File(ctx.filesDir, "people.json.tmp")
        tmp.writeText(json.toString())
        check(tmp.renameTo(file(ctx)))
        persons = LinkedHashMap()
        loose.clear()
        next = 1
        loaded = false
        changes++
        lastKey = ""
        load(ctx)
    }

    /** The current face at each place (same photo, boxes overlapping). */
    private fun resolve(refs: Set<String>, store: FaceStore): List<FaceRec> {
        val out = ArrayList<FaceRec>()
        for (r in refs) {
            val (photo, box) = FaceMath.parseRef(r) ?: continue
            var best: FaceRec? = null
            var bestIou = 0.4f
            for (f in store.of(photo)) {
                val o = FaceMath.iou(box, floatArrayOf(f.left, f.top, f.right, f.bottom))
                if (o >= bestIou) { bestIou = o; best = f }
            }
            best?.let { out.add(it) }
        }
        return out.distinctBy { it.key }
    }

    /**
     * People named before this check may hold other children's faces. Keeps the
     * group around the biggest face (the one shown when the name was given).
     */
    private fun purify(p: Person, anchors: List<FaceRec>): Boolean {
        val good = anchors.filter { it.good }
        if (good.isEmpty()) return false
        val cover = good.maxByOrNull { it.px }!!
        val groups = FaceMath.cluster(good.sortedByDescending { it.q }, JOIN, MERGE)
        val keep = groups.first { g -> g.any { it.key == cover.key } }.map { it.ref }.toSet()
        p.anchors.retainAll(keep)
        p.anchors.addAll(keep)
        p.checked = true
        return true
    }

    /** Groups every face; named people first, then unnamed groups biggest first. Reused for a while. */
    @Synchronized fun group(ctx: Context): List<Group> {
        load(ctx)
        val store = Scanner.faces(ctx)
        val key = "${store.version}/$changes"
        val now = SystemClock.uptimeMillis()
        // While faces are still being found, the grouping is redone at most every 20 seconds.
        val sameNames = lastKey.substringAfter('/') == "$changes"
        if (key == lastKey || (sameNames && lastKey.isNotEmpty() && Scanner.running && now - lastAt < 20_000)) return last
        var dirty = false
        val anchorsOf = HashMap<String, List<FaceRec>>()
        for (p in persons.values) {
            var a = resolve(p.anchors, store)
            val ready = p.anchors.all { r -> FaceMath.parseRef(r)?.let { store.stamp(it.first) != null } ?: true }
            if (!p.checked && ready && purify(p, a)) {
                dirty = true; a = resolve(p.anchors, store)
            }
            anchorsOf[p.id] = a
        }
        if (dirty) save(ctx)
        val notHim = persons.values.associate { p -> p.id to resolve(p.notHim, store).map { it.key }.toHashSet() }
        val taken = anchorsOf.values.flatten().map { it.key }.toHashSet()
        val sums = HashMap<String, Pair<FloatArray, Int>>()
        for ((id, a) in anchorsOf) {
            val g = a.filter { it.good }
            if (g.isNotEmpty()) sums[id] = FaceMath.sum(g) to g.size
        }
        // A few of each person's own faces to compare with one by one: the ones
        // given by hand first, then the clearest.
        val examples = HashMap<String, List<FloatArray>>()
        for ((id, a) in anchorsOf) {
            val taughtKeys = resolve(persons[id]!!.taught, store).map { it.key }.toHashSet()
            val good = a.filter { it.good }
            val pick = (good.filter { it.key in taughtKeys } + good.filter { it.key !in taughtKeys }.sortedByDescending { it.q })
                .distinctBy { it.key }.take(NEAREST_MAX)
            if (pick.isNotEmpty()) examples[id] = pick.map { it.vec }
        }
        val assigned = HashMap<String, MutableList<FaceRec>>()
        val rest = ArrayList<FaceRec>()
        val top = FloatArray(3)
        for (f in store.all()) {
            if (!f.good || f.key in taken) continue
            var best: String? = null
            var bestSim = -1f
            var second = -1f
            for ((id, sn) in sums) {
                if (f.key in notHim[id]!!) continue
                var s = FaceMath.dot(f.vec, sn.first) / sn.second
                val ex = examples[id]
                if (ex != null) {
                    top.fill(-1f)
                    for (v in ex) {
                        val d = FaceMath.dot(f.vec, v)
                        if (d > top[2]) {
                            if (d > top[0]) { top[2] = top[1]; top[1] = top[0]; top[0] = d }
                            else if (d > top[1]) { top[2] = top[1]; top[1] = d }
                            else top[2] = d
                        }
                    }
                    val k = minOf(3, ex.size)
                    var m = 0f
                    for (j in 0 until k) m += top[j]
                    // On the same scale as the average: NEAREST counts as ASSIGN.
                    s = maxOf(s, m / k - (NEAREST - ASSIGN))
                }
                if (s > bestSim) { second = bestSim; bestSim = s; best = id } else if (s > second) second = s
            }
            if (best != null && bestSim >= ASSIGN && bestSim - second >= MARGIN) {
                assigned.getOrPut(best) { ArrayList() }.add(f)
            } else {
                rest.add(f)
            }
        }
        val groups = ArrayList<Group>()
        for (p in persons.values) {
            val l = anchorsOf[p.id].orEmpty() + assigned[p.id].orEmpty()
            if (l.isEmpty()) continue
            val sn = sums[p.id] ?: (FaceMath.sum(l.filter { it.good }) to l.count { it.good })
            groups.add(Group(p.id, l, sn.first, sn.second, p))
        }
        groups.sortByDescending { it.faces.size }
        val looseFaces = resolve(loose, store).map { it.key }.toHashSet()
        val unnamed = FaceMath.cluster(rest.filter { it.key !in looseFaces }.sortedByDescending { it.q }, JOIN, MERGE)
            .filter { it.size >= 2 }
            .map { l -> Group("c:" + l.maxByOrNull { it.q }!!.ref, l, FaceMath.sum(l), l.size, null) }
            .sortedByDescending { it.faces.size }
        groups.addAll(unnamed)
        last = groups
        lastKey = key
        lastAt = now
        return groups
    }

    /** The face shown for a group: clear, and if possible alone in its photo, so no one else shows in the circle. */
    private fun coverFace(g: Group): FaceRec {
        val store = coverStore
        val good = g.faces.filter { it.good }
        val alone = if (store == null) emptyList() else good.filter { f -> store.of(f.photo).count { it.size > f.size * 0.35f } == 1 }
        return alone.maxByOrNull { it.q } ?: good.maxByOrNull { it.q } ?: g.faces.maxByOrNull { it.size }!!
    }

    @Volatile private var coverStore: FaceStore? = null

    private fun cover(g: Group): Map<String, Any> {
        val f = coverFace(g)
        return mapOf("photo" to f.photo, "box" to floatArrayOf(f.left, f.top, f.right, f.bottom))
    }

    private fun photos(g: Group): LongArray = g.faces.map { it.photo }.distinct().toLongArray()

    /** Named people, unnamed groups and "same person?" questions, for the screens. */
    fun summary(ctx: Context): Map<String, Any> {
        coverStore = Scanner.faces(ctx)
        val groups = group(ctx)
        val named = groups.filter { it.person != null }
        val unnamed = groups.filter { it.person == null }
        val questions = ArrayList<Map<String, Any>>()
        val store = Scanner.faces(ctx)
        for (g in unnamed) {
            if (questions.size >= 20) break
            if (coverFace(g).px < ASK_PX) continue
            var best: Group? = null
            var bestSim = ASK_FROM
            for (n in named) {
                if (n.count == 0) continue
                val no = resolve(n.person!!.notHim, store).map { it.key }.toHashSet()
                if (g.faces.count { it.key in no } * 2 >= g.faces.size) continue
                val s = FaceMath.dot(g.sum, n.sum) / (g.count * n.count)
                if (s >= bestSim && s < ASSIGN + 0.15f) { bestSim = s; best = n }
            }
            if (best != null) {
                questions.add(mapOf("group" to g.id, "person" to best.id, "a" to cover(g), "b" to cover(best)))
            }
        }
        fun out(g: Group) = mapOf(
            "id" to g.id,
            "name" to (g.person?.name ?: ""),
            "count" to photos(g).size,
            "cover" to cover(g),
            "photos" to photos(g),
        )
        return mapOf(
            "people" to named.map(::out),
            "groups" to unnamed.take(80).map(::out),
            "questions" to questions,
            "facesDone" to store.done(),
        )
    }

    private fun groupById(ctx: Context, id: String): Group? =
        last.firstOrNull { it.id == id } ?: group(ctx).firstOrNull { it.id == id }

    // One in-memory undo. A subsequent write invalidates the revision, including
    // changes made from the viewer while the snackbar is still visible.
    private class Before(val people: LinkedHashMap<String, Person>, val loose: Set<String>, val revision: Int)
    private var before: Before? = null

    @Synchronized fun undoEdit(ctx: Context, revision: Int): Boolean {
        val old = before ?: return false
        if (changes != revision || old.revision != revision) return false
        val current = persons
        val currentLoose = loose.toSet()
        persons = old.people
        loose.clear(); loose.addAll(old.loose)
        try {
            save(ctx)
        } catch (e: Exception) {
            persons = current
            loose.clear(); loose.addAll(currentLoose)
            throw e
        }
        before = null
        // Never reuse a new person's id: preferences may already refer to it.
        return true
    }

    /** Empty photos means merge whole groups. Otherwise move the source
     * faces only, even when another person is in the same photo. */
    @Synchronized fun edit(ctx: Context, sources: List<String>, target: String?,
                           name: String?, photos: List<Long>, reject: Boolean): Int {
        val groups = group(ctx).associateBy { it.id }
        val from = sources.distinct().map { requireNotNull(groups[it]) }
        val selected = photos.toHashSet()
        val whole = selected.isEmpty()
        require(from.isNotEmpty() && (whole || from.size == 1))
        val faces = from.flatMap { it.faces }.filter { whole || it.photo in selected }
        require(faces.isNotEmpty() && (whole || faces.map { it.photo }.toSet() == selected))
        require(target !in sources && (target == null || target in persons))
        require(!reject || (whole && target != null && from.all { it.person == null }))
        require(!whole || target != null || name != null)
        if (name != null) require(target == null && name.isNotBlank() && persons.values.none { it.name == name })
        val old = Before(LinkedHashMap(persons.mapValues { (_, p) ->
            Person(p.id, p.name, HashSet(p.anchors), HashSet(p.notHim), p.checked, HashSet(p.taught))
        }), loose.toSet(), changes + 1)
        val refs = faces.map { it.ref }.toSet()
        val byPhoto = faces.groupBy { it.photo }
        fun matches(ref: String): Boolean {
            if (ref in refs) return true
            val (photo, box) = FaceMath.parseRef(ref) ?: return false
            return byPhoto[photo]?.any { f ->
                FaceMath.iou(box, floatArrayOf(f.left, f.top, f.right, f.bottom)) >= 0.4f
            } == true
        }
        try {
            val dest = if (name != null) {
                val id = "p${next++}"
                Person(id, name, HashSet(), HashSet(), true).also { persons[id] = it }
            } else target?.let { persons.getValue(it) }
            if (reject) {
                requireNotNull(dest).notHim.addAll(refs)
            } else {
                for (g in from) {
                    val p = g.person
                    if (whole && p != null) {
                        requireNotNull(dest).anchors.addAll(p.anchors)
                        dest.taught.addAll(p.taught)
                        persons.remove(p.id)
                    } else if (p != null) {
                        p.anchors.removeAll(::matches)
                        p.taught.removeAll(::matches)
                        p.notHim.addAll(refs)
                    } else if (dest == null) loose.addAll(refs)
                }
                if (dest != null) {
                    loose.removeAll(::matches)
                    dest.notHim.removeAll(::matches)
                    dest.anchors.addAll(refs)
                    if (!whole) dest.taught.addAll(refs)
                }
            }
            save(ctx)
            before = old
            return changes
        } catch (e: Exception) {
            persons = old.people
            loose.clear(); loose.addAll(old.loose)
            throw e
        }
    }

    /** Names a group (making it a person), renames a person, or joins a group to a person of that name. */
    @Synchronized fun name(ctx: Context, id: String, name: String) {
        load(ctx)
        val clean = name.trim()
        if (clean.isEmpty()) return
        persons[id]?.let { it.name = clean; save(ctx); return }
        val g = groupById(ctx, id) ?: return
        val refs = g.faces.map { it.ref }
        val same = persons.values.firstOrNull { it.name == clean }
        if (same != null) {
            same.anchors.addAll(refs)
        } else {
            val pid = "p${next++}"
            persons[pid] = Person(pid, clean, refs.toHashSet(), HashSet(), true)
        }
        save(ctx)
    }

    /** The answer to "is this group the same person?". A "no" is never asked again. */
    @Synchronized fun answer(ctx: Context, group: String, person: String, same: Boolean) {
        load(ctx)
        val p = persons[person] ?: return
        val g = groupById(ctx, group) ?: return
        if (same) p.anchors.addAll(g.faces.map { it.ref }) else p.notHim.addAll(g.faces.map { it.ref })
        save(ctx)
    }

    /** "This is not him": takes one photo's faces out of a person. */
    @Synchronized fun notHim(ctx: Context, person: String, photo: Long) {
        load(ctx)
        val p = persons[person] ?: return
        val refs = Scanner.faces(ctx).of(photo).map { it.ref }.toSet()
        p.anchors.removeAll { r -> FaceMath.parseRef(r)?.first == photo }
        p.notHim.addAll(refs)
        save(ctx)
    }

    /**
     * "This is him": gives each photo's face to [person] by hand. With [box],
     * the face at that place; otherwise the only face, or the one most like
     * the person. The face leaves anyone else it was given to. Returns how
     * many photos had a face to give.
     */
    @Synchronized fun assign(ctx: Context, person: String, photos: Collection<Long>, box: FloatArray?): Int {
        load(ctx)
        val p = persons[person] ?: return 0
        val store = Scanner.faces(ctx)
        val sum = group(ctx).firstOrNull { it.id == person }
        var done = 0
        for (photo in photos) {
            val faces = store.of(photo)
            if (faces.isEmpty()) continue
            val f = when {
                box != null -> faces.maxByOrNull { FaceMath.iou(box, floatArrayOf(it.left, it.top, it.right, it.bottom)) }!!
                faces.size == 1 -> faces[0]
                sum != null && sum.count > 0 -> faces.maxByOrNull { FaceMath.dot(it.vec, sum.sum) }!!
                else -> faces.maxByOrNull { it.size }!!
            }
            val ref = f.ref
            fun same(r: String) = FaceMath.parseRef(r)?.let { (ph, b) ->
                ph == photo && FaceMath.iou(b, floatArrayOf(f.left, f.top, f.right, f.bottom)) >= 0.4f
            } == true
            for (o in persons.values) if (o.id != p.id) { o.anchors.removeAll(::same); o.taught.removeAll(::same) }
            p.notHim.removeAll(::same)
            loose.removeAll(::same)
            p.anchors.add(ref)
            p.taught.add(ref)
            done++
        }
        if (done > 0) save(ctx)
        return done
    }

    /** "Not the same person": takes these photos' faces out of an unnamed group for good. */
    @Synchronized fun notInGroup(ctx: Context, group: String, photos: Collection<Long>) {
        load(ctx)
        val g = groupById(ctx, group) ?: return
        val set = photos.toHashSet()
        for (f in g.faces) if (f.photo in set) loose.add(f.ref)
        save(ctx)
    }

    /** "This is not him" for several photos at once. */
    @Synchronized fun notHimAll(ctx: Context, person: String, photos: Collection<Long>) {
        for (p in photos) notHim(ctx, person, p)
    }

    @Synchronized fun forget(ctx: Context, person: String) {
        load(ctx)
        persons.remove(person)
        save(ctx)
    }

    /** One face per photo of a person or group, best first within each photo. */
    fun facesOf(ctx: Context, id: String): List<Map<String, Any>> {
        val g = groupById(ctx, id) ?: return emptyList()
        return g.faces.groupBy { it.photo }.map { (photo, fs) ->
            val f = fs.maxByOrNull { it.q * 1000 + it.px }!!
            mapOf("photo" to photo, "box" to floatArrayOf(f.left, f.top, f.right, f.bottom), "q" to f.q, "px" to f.px)
        }
    }

    /** The faces found in one photo and who each one is, if known. */
    fun inPhoto(ctx: Context, photo: Long): List<Map<String, Any>> {
        val store = Scanner.faces(ctx)
        val faces = store.of(photo)
        if (faces.isEmpty()) return emptyList()
        val who = HashMap<String, Group>()
        for (g in group(ctx)) for (f in g.faces) if (f.photo == photo) who[f.key] = g
        return faces.map { f ->
            val g = who[f.key]
            mapOf(
                "box" to floatArrayOf(f.left, f.top, f.right, f.bottom),
                "id" to (g?.id ?: ""),
                "name" to (g?.person?.name ?: ""),
                "good" to f.good,
            )
        }
    }

    /** For each photo, the ids of the named people in it. */
    fun named(ctx: Context): Map<Long, List<String>> {
        val out = HashMap<Long, MutableList<String>>()
        for (g in group(ctx)) {
            val p = g.person ?: continue
            for (f in g.faces) {
                val l = out.getOrPut(f.photo) { ArrayList() }
                if (p.id !in l) l.add(p.id)
            }
        }
        return out
    }
}
