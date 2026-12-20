package local.photosearch.app

import android.content.Context

/**
 * Narrows a search to a time and/or a place, e.g. "last summer" or "near
 * home". Dates come from MediaStore, places from the photos' own GPS tags.
 */
class SearchFilter private constructor(
    private val ranges: LongArray,
    private val place: String?,
    private val lat: Double,
    private val lon: Double,
    private val km: Double,
    private val dates: Map<Long, Long>,
    private val gps: Map<Long, FloatArray>,
    private val home: DoubleArray?,
    private val only: Set<Long>?,
) {
    private fun dateOk(id: Long): Boolean {
        if (ranges.isEmpty()) return true
        val d = dates[id] ?: return false
        var i = 0
        while (i + 1 < ranges.size) {
            if (d >= ranges[i] && d < ranges[i + 1]) return true
            i += 2
        }
        return false
    }

    private fun placeOk(id: Long): Boolean {
        if (place == null) return true
        val p = gps[id] ?: return false
        return when (place) {
            "abroad" -> !Geo.inIsrael(p[0].toDouble(), p[1].toDouble())
            "israel" -> Geo.inIsrael(p[0].toDouble(), p[1].toDouble())
            "home" -> home != null && Geo.km(p[0].toDouble(), p[1].toDouble(), home[0], home[1]) <= km
            else -> Geo.km(p[0].toDouble(), p[1].toDouble(), lat, lon) <= km
        }
    }

    fun allow(id: Long): Boolean = (only == null || id in only) && dateOk(id) && placeOk(id)

    /** Videos have no place or people here: they pass on the date alone. */
    fun allowVideo(id: Long): Boolean {
        if (only != null || place != null) return false
        if (ranges.isEmpty()) return true
        val d = Videos.get(id)?.date ?: return false
        var i = 0
        while (i + 1 < ranges.size) {
            if (d >= ranges[i] && d < ranges[i + 1]) return true
            i += 2
        }
        return false
    }

    /** Extra facts for the screen: photos of that time with no place, and whether home is known. */
    fun info(): Map<String, Any?> {
        var noPlace = 0
        if (place != null) for (id in dates.keys) if (dateOk(id) && !gps.containsKey(id)) noPlace++
        return mapOf(
            "noPlace" to noPlace,
            "homeKnown" to (home != null),
            "withPlace" to gps.size,
        )
    }

    companion object {
        fun from(ctx: Context, m: Map<String, Any?>?): SearchFilter? {
            if (m == null) return null
            val ranges = when (val r = m["ranges"]) {
                is LongArray -> r
                is IntArray -> LongArray(r.size) { r[it].toLong() }
                is List<*> -> LongArray(r.size) { (r[it] as Number).toLong() }
                else -> LongArray(0)
            }
            val place = m["place"] as String?
            val only: Set<Long>? = when (val o = m["ids"]) {
                is LongArray -> o.toHashSet()
                is IntArray -> o.map { it.toLong() }.toHashSet()
                is List<*> -> o.map { (it as Number).toLong() }.toHashSet()
                else -> null
            }
            if (ranges.isEmpty() && place == null && only == null) return null
            val dates = HashMap<Long, Long>()
            for (it in Library.all(ctx)) dates[it.id] = it.date
            val gps = HashMap<Long, FloatArray>()
            var home: DoubleArray? = null
            if (place != null) {
                val snap = Scanner.meta(ctx).snapshot()
                val pts = FloatArray(snap.size * 2) { Float.NaN }
                var i = 0
                for ((id, r) in snap) {
                    if (r.hasGps && dates.containsKey(id)) {
                        gps[id] = floatArrayOf(r.lat, r.lon)
                        pts[i] = r.lat; pts[i + 1] = r.lon
                    }
                    i += 2
                }
                if (place == "home") home = Geo.home(pts)
            }
            return SearchFilter(
                ranges, place,
                (m["lat"] as Number?)?.toDouble() ?: 0.0,
                (m["lon"] as Number?)?.toDouble() ?: 0.0,
                (m["km"] as Number?)?.toDouble() ?: 2.0,
                dates, gps, home, only,
            )
        }
    }
}
