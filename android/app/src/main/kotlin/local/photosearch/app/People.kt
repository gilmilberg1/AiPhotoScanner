package local.photosearch.app

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * Groups faces into people. Faces the user named stay with that person
 * (their "anchors"); new faces join a named person when they are clearly
 * alike, and the rest are grouped into unnamed people. When an unnamed group
 * is only somewhat alike a named person, the app asks "is this the same
 * person?" and remembers the answer.
 */
object People {
    const val JOIN = 0.45f
    const val ASK_FROM = 0.30f
    const val MERGE = 0.50f

    class Person(val id: String, var name: String, val anchors: MutableSet<String>, val notHim: MutableSet<String>)

    class Group(val id: String, val faces: List<FaceRec>, val centroid: FloatArray, val person: Person?)

    private var persons = LinkedHashMap<String, Person>()
    private val rejected = HashSet<String>() // "faceKey|personId"
    private var next = 1
    private var loaded = false
    @Volatile private var last: List<Group> = emptyList()

    private fun file(ctx: Context) = File(ctx.filesDir, "people.json")

    @Synchronized private fun load(ctx: Context) {
        if (loaded) return
        loaded = true
        val f = file(ctx)
        if (!f.exists()) return
        try {
            val o = JSONObject(f.readText())
            next = o.optInt("next", 1)
            val arr = o.optJSONArray("persons") ?: JSONArray()
            for (i in 0 until arr.length()) {
                val p = arr.getJSONObject(i)
                fun set(k: String) = HashSet<String>().apply {
                    val a = p.optJSONArray(k) ?: JSONArray()
                    for (j in 0 until a.length()) add(a.getString(j))
                }
                persons[p.getString("id")] = Person(p.getString("id"), p.getString("name"), set("anchors"), set("not"))
            }
            val rj = o.optJSONArray("rejected") ?: JSONArray()
            for (i in 0 until rj.length()) rejected.add(rj.getString(i))
        } catch (e: Exception) { /* start fresh */ }
    }

    @Synchronized private fun save(ctx: Context) {
        val o = JSONObject()
        o.put("next", next)
        o.put("persons", JSONArray().apply {
            for (p in persons.values) put(JSONObject().apply {
                put("id", p.id); put("name", p.name)
                put("anchors", JSONArray(p.anchors.toList()))
                put("not", JSONArray(p.notHim.toList()))
            })
        })
        o.put("rejected", JSONArray(rejected.toList()))
        val tmp = File(ctx.filesDir, "people.json.tmp")
        tmp.writeText(o.toString())
        tmp.renameTo(file(ctx))
    }

    private fun mean(vs: List<FloatArray>): FloatArray {
        val m = FloatArray(Faces.DIM)
        for (v in vs) for (i in m.indices) m[i] += v[i]
        return FaceMath.unit(m) ?: m
    }

    /** Groups every face; named people first, then unnamed groups biggest first. */
    @Synchronized fun group(ctx: Context): List<Group> {
        load(ctx)
        val faces = Scanner.faces(ctx).all()
        val byKey = faces.associateBy { it.key }
        val assigned = HashMap<String, MutableList<FaceRec>>()
        val centroids = HashMap<String, FloatArray>()
        for (p in persons.values) {
            val anchors = p.anchors.mapNotNull { byKey[it] }
            assigned[p.id] = anchors.toMutableList()
            if (anchors.isNotEmpty()) centroids[p.id] = mean(anchors.map { it.vec })
        }
        val anchored = persons.values.flatMap { it.anchors }.toHashSet()
        val rest = ArrayList<FaceRec>()
        for (f in faces) {
            if (f.key in anchored) continue
            var best: String? = null
            var bestSim = JOIN
            for ((id, c) in centroids) {
                if (f.key in persons[id]!!.notHim) continue
                val s = FaceMath.dot(f.vec, c)
                if (s >= bestSim) { bestSim = s; best = id }
            }
            if (best != null) assigned[best]!!.add(f) else rest.add(f)
        }
        val groups = ArrayList<Group>()
        for (p in persons.values) {
            val l = assigned[p.id] ?: continue
            if (l.isEmpty()) continue
            groups.add(Group(p.id, l, centroids[p.id] ?: mean(l.map { it.vec }), p))
        }
        groups.sortByDescending { it.faces.size }
        val unnamed = FaceMath.cluster(rest.sortedByDescending { it.size }, JOIN, MERGE)
            .filter { it.size >= 2 }
            .map { l -> Group("c:" + l.maxByOrNull { it.size }!!.key, l, mean(l.map { it.vec }), null) }
            .sortedByDescending { it.faces.size }
        groups.addAll(unnamed)
        last = groups
        return groups
    }

    private fun cover(g: Group): Map<String, Any> {
        val f = g.faces.maxByOrNull { it.size }!!
        return mapOf("photo" to f.photo, "box" to floatArrayOf(f.left, f.top, f.right, f.bottom))
    }

    private fun photos(g: Group): LongArray = g.faces.map { it.photo }.distinct().toLongArray()

    /** Named people, unnamed groups and "same person?" questions, for the screens. */
    fun summary(ctx: Context): Map<String, Any> {
        val groups = group(ctx)
        val named = groups.filter { it.person != null }
        val unnamed = groups.filter { it.person == null }
        val questions = ArrayList<Map<String, Any>>()
        for (g in unnamed) {
            if (questions.size >= 20) break
            var best: Group? = null
            var bestSim = ASK_FROM
            for (n in named) {
                if (rejected.contains(g.id.removePrefix("c:") + "|" + n.id)) continue
                val s = FaceMath.dot(g.centroid, n.centroid)
                if (s >= bestSim) { bestSim = s; best = n }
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
            "facesDone" to Scanner.faces(ctx).done(),
        )
    }

    private fun groupById(ctx: Context, id: String): Group? =
        last.firstOrNull { it.id == id } ?: group(ctx).firstOrNull { it.id == id }

    /** Names a group (making it a person), renames a person, or joins a group to a person of that name. */
    @Synchronized fun name(ctx: Context, id: String, name: String) {
        load(ctx)
        val clean = name.trim()
        if (clean.isEmpty()) return
        persons[id]?.let { it.name = clean; save(ctx); return }
        val g = groupById(ctx, id) ?: return
        val keys = g.faces.sortedByDescending { it.size }.take(60).map { it.key }
        val same = persons.values.firstOrNull { it.name == clean }
        if (same != null) {
            same.anchors.addAll(keys)
        } else {
            val pid = "p${next++}"
            persons[pid] = Person(pid, clean, keys.toHashSet(), HashSet())
        }
        save(ctx)
    }

    /** The answer to "is this group the same person?". */
    @Synchronized fun answer(ctx: Context, group: String, person: String, same: Boolean) {
        load(ctx)
        val p = persons[person] ?: return
        val g = groupById(ctx, group) ?: return
        if (same) {
            p.anchors.addAll(g.faces.sortedByDescending { it.size }.take(60).map { it.key })
        } else {
            rejected.add(group.removePrefix("c:") + "|" + person)
            p.notHim.addAll(g.faces.map { it.key })
        }
        save(ctx)
    }

    /** "This is not him": takes one photo's faces out of a person. */
    @Synchronized fun notHim(ctx: Context, person: String, photo: Long) {
        load(ctx)
        val p = persons[person] ?: return
        val keys = Scanner.faces(ctx).of(photo).map { it.key }
        p.anchors.removeAll(keys.toSet())
        p.notHim.addAll(keys)
        save(ctx)
    }

    @Synchronized fun forget(ctx: Context, person: String) {
        load(ctx)
        persons.remove(person)
        rejected.removeAll { it.endsWith("|$person") }
        save(ctx)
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
