package local.photosearch.app

import java.io.ByteArrayOutputStream
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

class BackupTest {
    private fun ph(id: Long, name: String, size: Long, w: Int = 4000, h: Int = 3000) = BackupMerge.Photo(id, name, size, w, h)

    // The old phone: four photos. The new one has three of them, under other ids, and others of its own.
    private val old = listOf(ph(11, "IMG_1.jpg", 1000), ph(12, "IMG_2.jpg", 2000), ph(13, "IMG_3.jpg", 3000), ph(14, "GONE.jpg", 4000))
    private val here = listOf(
        ph(901, "img_1.jpg", 1000), ph(902, "IMG_2.jpg", 2000), ph(903, "IMG_3.jpg", 3000),
        ph(904, "IMG_3.jpg", 3333), ph(905, "OTHER.jpg", 5000),
    )

    @Test fun photosMatchByNameAndSizeNotByDate() {
        val m = BackupMerge.matchPhotos(old, here)
        assertEquals(mapOf(11L to 901L, 12L to 902L, 13L to 903L), m)
    }

    @Test fun twoFilesWithTheSameNameAndSizeAreToldApartBySize() {
        val o = listOf(ph(1, "a.jpg", 10, 100, 50), ph(2, "a.jpg", 10, 50, 100))
        val h = listOf(ph(7, "a.jpg", 10, 50, 100), ph(8, "a.jpg", 10, 100, 50))
        assertEquals(mapOf(1L to 8L, 2L to 7L), BackupMerge.matchPhotos(o, h))
    }

    private fun person(id: String, name: String, anchors: List<String>, taught: List<String> = emptyList()) =
        JSONObject().put("id", id).put("name", name).put("checked", true)
            .put("anchors", JSONArray(anchors)).put("not", JSONArray()).put("taught", JSONArray(taught))

    private val backupPeople = JSONObject().put("v", 2).put("next", 4).put("loose", JSONArray(listOf("14|0.1,0.1,0.2,0.2")))
        .put("persons", JSONArray()
            .put(person("p1", "מיטל", listOf("11|0.1,0.1,0.3,0.3", "14|0.5,0.5,0.6,0.6")))
            .put(person("p2", "נועם", listOf("12|0.2,0.2,0.4,0.4")))
            .put(person("p3", "הרבי", listOf("13|0.3,0.3,0.5,0.5"), listOf("13|0.3,0.3,0.5,0.5"))))

    @Test fun peopleMergeIntoAPartlyNamedPhone() {
        val m = BackupMerge.matchPhotos(old, here)
        // On the new phone "מיטל" is already named (as p1), and "דנה" (p2) too.
        val current = JSONObject().put("v", 2).put("next", 3).put("loose", JSONArray())
            .put("persons", JSONArray()
                .put(person("p1", " מיטל ", listOf("905|0.1,0.1,0.2,0.2")))
                .put(person("p2", "דנה", listOf("902|0.2,0.2,0.4,0.4"))))
        val r = BackupMerge.mergePeople(current, backupPeople, m)
        assertEquals(2, r.added)
        assertEquals(1, r.joined)
        val persons = r.json.getJSONArray("persons")
        assertEquals(4, persons.length())
        val byName = (0 until persons.length()).associate { persons.getJSONObject(it).getString("name").trim() to persons.getJSONObject(it) }
        // Same name: one person, with the faces of both; the face of a missing photo is dropped.
        val meital = byName["מיטל"]!!
        assertEquals("p1", meital.getString("id"))
        assertEquals(setOf("905|0.1,0.1,0.2,0.2", "901|0.1,0.1,0.3,0.3"), set(meital.getJSONArray("anchors")))
        // A face that is already someone else's here stays with them.
        val noam = byName["נועם"]!!
        assertTrue(set(noam.getJSONArray("anchors")).isEmpty())
        assertEquals(setOf("902|0.2,0.2,0.4,0.4"), set(byName["דנה"]!!.getJSONArray("anchors")))
        // New people get new ids that don't collide.
        assertEquals(setOf("p3", "p4"), setOf(noam.getString("id"), byName["הרבי"]!!.getString("id")))
        assertEquals(setOf("903|0.3,0.3,0.5,0.5"), set(byName["הרבי"]!!.getJSONArray("taught")))
        assertEquals(mapOf("p1" to "p1", "p2" to noam.getString("id"), "p3" to byName["הרבי"]!!.getString("id")), r.ids)
        assertTrue(set(r.json.getJSONArray("loose")).isEmpty()) // its photo isn't on this phone
    }

    @Test fun anEmptyPhoneGetsEverything() {
        val r = BackupMerge.mergePeople(null, backupPeople, BackupMerge.matchPhotos(old, here))
        assertEquals(3, r.added)
        assertEquals(mapOf("p1" to "p1", "p2" to "p2", "p3" to "p3"), r.ids)
    }

    private fun set(a: JSONArray) = (0 until a.length()).map { a.getString(it) }.toSet()

    @Test fun familyTiesAreAddedWhenGenerationsAgree() {
        val ids = mapOf("p1" to "a", "p2" to "b", "p3" to "c", "p9" to "z")
        val backup = JSONObject().put("me", "p1").put("declined", JSONArray())
            .put("ties", JSONArray()
                .put(JSONArray(listOf("p1", "p2", "parent")))   // a is b's parent
                .put(JSONArray(listOf("p3", "p2", "parent")))   // c is b's parent
                .put(JSONArray(listOf("p1", "p3", "partner")))
                .put(JSONArray(listOf("p2", "p9", "parent")))).toString() // b is z's parent
        // Here, z is already a's parent: b being z's parent would break the generations.
        val current = JSONObject().put("me", JSONObject.NULL)
            .put("ties", JSONArray().put(JSONArray(listOf("z", "a", "parent")))).toString()
        val r = BackupMerge.mergeFamily(current, backup, ids)
        assertEquals(3, r.ties)
        val f = JSONObject(r.json!!)
        assertEquals("a", f.getString("me"))
        assertEquals(4, f.getJSONArray("ties").length())
        val ties = (0 until 4).map { f.getJSONArray("ties").getJSONArray(it) }.map { Triple(it.getString(0), it.getString(1), it.getString(2)) }
        assertTrue(BackupMerge.consistent(ties))
        assertFalse(ties.contains(Triple("b", "z", "parent")))
    }

    @Test fun meAndHeadOfGenerationStayAsSetHere() {
        val r = BackupMerge.mergeFamily(JSONObject().put("me", "x").put("ties", JSONArray()).toString(),
            JSONObject().put("me", "p1").put("ties", JSONArray()).toString(), mapOf("p1" to "a"))
        assertEquals("x", JSONObject(r.json!!).getString("me"))
        assertEquals("x", BackupMerge.mergeOne("x", "p1", mapOf("p1" to "a")))
        assertEquals("a", BackupMerge.mergeOne(null, "p1", mapOf("p1" to "a")))
    }

    @Test fun favoritesAlbumsAndKeptFollowThePhotos() {
        val m = BackupMerge.matchPhotos(old, here)
        val backup = JSONObject().put("favorites", JSONArray(listOf(11, 14)))
            .put("albums", JSONObject().put("ים", JSONArray(listOf(12, 13)))).toString()
        val current = JSONObject().put("favorites", JSONArray(listOf(905))).put("albums", JSONObject()).toString()
        val r = BackupMerge.mergeCollections(current, backup, m)
        val c = JSONObject(r.json!!)
        assertEquals(listOf(905L, 901L), (0 until c.getJSONArray("favorites").length()).map { c.getJSONArray("favorites").getLong(it) })
        assertEquals(1, r.favorites)
        assertEquals(2, c.getJSONObject("albums").getJSONArray("ים").length())
        assertEquals("905,902", BackupMerge.mergeKept("905", "12,14", m))
    }

    @Test fun peopleToolsAddPinsAndAlbums() {
        val ids = mapOf("p1" to "p1", "p2" to "p7")
        val backup = JSONObject().put("stars", JSONArray(listOf("p2"))).put("hidden", JSONArray())
            .put("albums", JSONObject().put("שנינו", JSONObject().put("ids", JSONArray(listOf("p1", "p2"))).put("mode", "all").put("filter", ""))).toString()
        val r = JSONObject(BackupMerge.mergeTools(JSONObject().put("stars", JSONArray(listOf("p1"))).toString(), backup, ids)!!)
        assertEquals(setOf("p1", "p7"), set(r.getJSONArray("stars")))
        assertEquals(setOf("p1", "p7"), set(r.getJSONObject("albums").getJSONObject("שנינו").getJSONArray("ids")))
    }

    private fun zip(files: Map<String, String>): ByteArray {
        val out = ByteArrayOutputStream()
        ZipOutputStream(out).use { z -> for ((n, t) in files) { z.putNextEntry(ZipEntry(n)); z.write(t.toByteArray()); z.closeEntry() } }
        return out.toByteArray()
    }

    private val good = mapOf(
        "manifest.json" to JSONObject().put("kind", "kinsight-backup").put("v", 1).toString(),
        "people.json" to backupPeople.toString(),
        "prefs.json" to JSONObject().put("family.v1", JSONObject().put("me", "p1").put("ties", JSONArray()).toString()).toString(),
        "photos.json" to JSONArray().put(JSONObject().put("id", 11).put("name", "IMG_1.jpg").put("size", 1000).put("w", 4000).put("h", 3000)).toString(),
        "corrections.json" to JSONArray().put(JSONObject().put("photo", 11).put("query", "ים").put("label", "בריכה")
            .put("time", 5).put("q", JSONArray(List(ClipModel.DIM) { 0.5 })).put("l", JSONArray(List(ClipModel.DIM) { 0.25 }))).toString(),
    )

    @Test fun aGoodFileIsReadWhole() {
        val c = Backup.read(zip(good))
        assertEquals(3, c.people.getJSONArray("persons").length())
        assertEquals(1, c.photos.size)
        assertEquals(1, c.fixes.size)
        assertEquals(ClipModel.DIM, c.fixes[0].queryVec.size)
        assertEquals(0.25f, c.fixes[0].labelVec!![3])
        assertTrue(c.prefs.containsKey("family.v1"))
    }

    @Test fun damagedFilesAreRefusedBeforeAnythingChanges() {
        val bytes = zip(good)
        for ((what, broken) in listOf(
            "cut in half" to bytes.copyOf(bytes.size / 2),
            "not a zip" to "hello".toByteArray(),
            "another zip" to zip(mapOf("readme.txt" to "hi")),
            "bad people" to zip(good + ("people.json" to "{not json")),
            "bad family" to zip(good + ("prefs.json" to JSONObject().put("family.v1", "[[[").toString())),
            "newer version" to zip(good + ("manifest.json" to JSONObject().put("kind", "kinsight-backup").put("v", 9).toString())),
        )) {
            try {
                Backup.read(broken)
                fail("$what was accepted")
            } catch (e: Backup.Failure) {
                assertTrue(what, e.message!!.isNotEmpty())
            }
        }
    }
}
