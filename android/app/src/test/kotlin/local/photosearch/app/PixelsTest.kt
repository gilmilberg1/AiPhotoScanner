package local.photosearch.app

import java.io.File
import java.nio.FloatBuffer
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PixelsTest {
    @Test fun planesAreRedGreenBlueInOrder() {
        // Two pixels: pure red-ish and a grey, with alpha that must be ignored.
        val px = intArrayOf(0xFFFF8000.toInt(), 0x80336699.toInt())
        val out = FloatBuffer.allocate(6)
        Pixels.toPlanes(px, out)
        val v = FloatArray(6) { out.get(it) }
        val e = floatArrayOf(1f, 0x33 / 255f, 0x80 / 255f, 0x66 / 255f, 0f, 0x99 / 255f)
        assertArrayEquals(e, v, 1e-6f)
    }

    @Test fun newImageModelKeepsVectorsButAsksForNewOnes() {
        val f = File.createTempFile("idx", ".bin").apply { delete() }
        val a = PhotoIndex(f, 2)
        a.put(1, 10, floatArrayOf(1f, 0f))
        a.put(2, 20, floatArrayOf(0f, 1f))
        a.markAllStale()
        assertEquals(2, a.staleCount())
        val b = PhotoIndex(f, 2)
        assertEquals(2, b.size())
        assertEquals(PhotoIndex.STALE, b.stamp(1))
        assertArrayEquals(floatArrayOf(1f, 0f), b.vector(1), 0f)
        b.put(1, 10, floatArrayOf(0.6f, 0.8f))
        assertEquals(1, b.staleCount())
        assertEquals(1L, b.rank(floatArrayOf(0.6f, 0.8f), 1).ids[0])
        f.delete()
    }

    @Test fun indexKeepsNewestVectorAndForgetsRemoved() {
        val f = File.createTempFile("index", ".bin"); f.delete()
        val a = PhotoIndex(f, 3)
        a.put(1, 10, floatArrayOf(1f, 0f, 0f))
        a.put(2, 20, floatArrayOf(0f, 1f, 0f))
        a.put(1, 11, floatArrayOf(0f, 0f, 1f))
        a.flush()
        val b = PhotoIndex(f, 3)
        assertEquals(2, b.size())
        assertEquals(11L, b.stamp(1))
        val r = b.rank(floatArrayOf(0f, 0f, 1f), 10)
        assertEquals(1L, r.ids[0])
        b.retain(setOf(1L))
        val c = PhotoIndex(f, 3)
        assertEquals(1, c.size())
        assertEquals(null, c.stamp(2))
        assertEquals(1L, c.rank(floatArrayOf(1f, 1f, 1f), 10).ids.single())
    }
}

class CleanupMathTest {
    @Test fun flatGreyIsNotSharpAndEdgesAre() {
        val w = 32; val h = 32
        val flat = IntArray(w * h) { 0xFF808080.toInt() }
        val s = Pixels.stats(flat, w, h)
        assertEquals(0.5f, s[0], 0.01f)
        assertEquals(0f, s[1], 1e-4f)
        assertEquals(0f, s[2], 1e-3f)
        assertEquals(0f, s[3], 1e-6f)
        val checker = IntArray(w * h) { if ((it % w + it / w) % 2 == 0) 0xFF000000.toInt() else 0xFFFFFFFF.toInt() }
        val c = Pixels.stats(checker, w, h)
        org.junit.Assert.assertTrue(c[2] > 10000f)
        assertEquals(0.5f, c[3], 0.01f)
    }

    @Test fun darkPictureIsDark() {
        val px = IntArray(100) { 0xFF050505.toInt() }
        val s = Pixels.stats(px, 10, 10)
        org.junit.Assert.assertTrue(s[0] < 0.05f)
        assertEquals(1f, s[3], 1e-6f)
    }

    @Test fun pairsFindsNearCopiesOnly() {
        val dim = 3
        val v = floatArrayOf(1f, 0f, 0f, 0.99f, 0.141f, 0f, 0f, 1f, 0f, 0f, 0f, 1f)
        // normalise rows
        for (r in 0 until 4) {
            var n = 0f
            for (d in 0 until dim) n += v[r * dim + d] * v[r * dim + d]
            n = Math.sqrt(n.toDouble()).toFloat()
            for (d in 0 until dim) v[r * dim + d] /= n
        }
        val p = Cleanup.pairs(v, 4, dim, 0.95f)
        assertEquals(3, p.size)
        assertEquals(0, p[0]); assertEquals(1, p[1])
    }

    @Test fun kindChancesSumToOne() {
        val kinds = listOf("a" to listOf(floatArrayOf(1f, 0f)), "b" to listOf(floatArrayOf(0f, 1f), floatArrayOf(0.7f, 0.7f)))
        val out = FloatArray(2)
        Cleanup.kindChances(floatArrayOf(1f, 0f), 0, kinds, out, 0)
        assertEquals(1f, out[0] + out[1], 1e-5f)
        org.junit.Assert.assertTrue(out[0] > out[1])
    }

    @Test fun homeIsWhereMostPhotosAre() {
        val pts = ArrayList<Float>()
        repeat(20) { pts.add(32.0853f + it * 0.0001f); pts.add(34.7818f) }
        repeat(5) { pts.add(31.7683f); pts.add(35.2137f) }
        pts.add(Float.NaN); pts.add(Float.NaN)
        val h = Geo.home(pts.toFloatArray())!!
        assertEquals(32.086, h[0], 0.01)
        assertEquals(34.78, h[1], 0.01)
        org.junit.Assert.assertNull(Geo.home(floatArrayOf(1f, 2f)))
        assertEquals(54.0, Geo.km(32.0853, 34.7818, 31.7683, 35.2137), 3.0)
        org.junit.Assert.assertTrue(Geo.inIsrael(32.08, 34.78))
        org.junit.Assert.assertFalse(Geo.inIsrael(41.9, 12.5))
    }

    @Test fun folderRules() {
        org.junit.Assert.assertTrue(Kinds.screenshot("pictures/screenshots/", "screenshot_2024.jpg"))
        org.junit.Assert.assertTrue(Kinds.screenshot("dcim/screenshots/", "x.jpg"))
        org.junit.Assert.assertFalse(Kinds.screenshot("dcim/camera/", "img_1.jpg"))
        org.junit.Assert.assertTrue(Kinds.whatsapp("android/media/com.whatsapp/whatsapp/media/whatsapp images/"))
        org.junit.Assert.assertTrue(Kinds.whatsappSent("android/media/com.whatsapp/whatsapp/media/whatsapp images/sent/"))
    }

    @Test fun metaRoundTrip() {
        val f = File.createTempFile("meta", ".bin"); f.delete()
        val m = Meta(f)
        m.put(5, Meta.Rec(9, 0.5f, 0.2f, 100f, 0.01f, 32f, 34.8f, Meta.STATS or Meta.GPS))
        m.put(6, Meta.Rec(9, 0.1f, 0.2f, 5f, 0.9f, Float.NaN, Float.NaN, Meta.STATS))
        m.flush()
        val n = Meta(f)
        assertEquals(2, n.size())
        org.junit.Assert.assertTrue(n.get(5)!!.hasGps)
        org.junit.Assert.assertFalse(n.get(6)!!.hasGps)
        n.retain(setOf(5L))
        assertEquals(1, Meta(f).size())
    }
}

class FaceMathTest {
    @Test fun similarityRecoversRotationScaleAndShift() {
        val dst = floatArrayOf(38.2946f, 51.6963f, 73.5318f, 51.5014f, 56.0252f, 71.7366f, 41.5493f, 92.3655f, 70.7299f, 92.2041f)
        // src = dst rotated 30 degrees, scaled 2.5x, shifted; the fit must map it back.
        val a = (Math.cos(Math.PI / 6) * 2.5).toFloat()
        val b = (Math.sin(Math.PI / 6) * 2.5).toFloat()
        val src = FloatArray(10)
        for (i in 0 until 5) {
            val x = dst[2 * i]; val y = dst[2 * i + 1]
            src[2 * i] = a * x - b * y + 300f
            src[2 * i + 1] = b * x + a * y - 40f
        }
        val t = FaceMath.similarity(src, dst)!!
        for (i in 0 until 5) {
            val x = src[2 * i]; val y = src[2 * i + 1]
            assertEquals(dst[2 * i], t[0] * x - t[1] * y + t[2], 1e-2f)
            assertEquals(dst[2 * i + 1], t[1] * x + t[0] * y + t[3], 1e-2f)
        }
    }

    private fun face(photo: Long, vararg v: Float): FaceRec {
        val vec = FloatArray(Faces.DIM)
        for (i in v.indices) vec[i] = v[i]
        return FaceRec(photo, 0, 0f, 0f, 0.5f, 0.5f, FaceMath.unit(vec)!!, 120f, 120f)
    }

    @Test fun groupingDoesNotChainDifferentPeople() {
        // Each face is like the next one, but the first and the last are not alike.
        val faces = (0 until 6).map { k ->
            val a = Math.toRadians(40.0 * k)
            face(k.toLong(), kotlin.math.cos(a).toFloat(), kotlin.math.sin(a).toFloat())
        }
        val groups = FaceMath.cluster(faces, 0.40f, 0.45f)
        org.junit.Assert.assertTrue(groups.size >= 2)
        for (g in groups) {
            for (x in g) for (y in g) org.junit.Assert.assertTrue(FaceMath.dot(x.vec, y.vec) > -0.2f)
        }
    }

    @Test fun facePlacesSurviveAndMatch() {
        val f = FaceRec(42, 3, 0.1f, 0.2f, 0.3f, 0.4f, FloatArray(Faces.DIM))
        val (photo, box) = FaceMath.parseRef(f.ref)!!
        assertEquals(42L, photo)
        assertEquals(1f, FaceMath.iou(box, floatArrayOf(0.1f, 0.2f, 0.3f, 0.4f)), 1e-3f)
        assertEquals(0f, FaceMath.iou(box, floatArrayOf(0.5f, 0.5f, 0.6f, 0.6f)), 1e-6f)
    }

    @Test fun blurryFaceIsLessSharp() {
        val side = 32
        val sharp = IntArray(side * side) { i -> if ((i / side + i % side) % 2 == 0) 0xFFFFFFFF.toInt() else 0xFF000000.toInt() }
        val flat = IntArray(side * side) { 0xFF808080.toInt() }
        org.junit.Assert.assertTrue(FaceMath.sharpness(sharp, side) > 1000f)
        assertEquals(0f, FaceMath.sharpness(flat, side), 1e-3f)
    }

    @Test fun clusteringSeparatesPeople() {
        val faces = listOf(
            face(1, 1f, 0.1f), face(2, 1f, 0.15f), face(3, 0.95f, 0.05f),
            face(4, 0f, 1f, 0.1f), face(5, 0.1f, 1f),
            face(6, 0f, 0f, 1f),
        )
        val groups = FaceMath.cluster(faces, 0.45f, 0.5f).map { g -> g.map { it.photo }.toSet() }
        assertEquals(3, groups.size)
        org.junit.Assert.assertTrue(groups.contains(setOf(1L, 2L, 3L)))
        org.junit.Assert.assertTrue(groups.contains(setOf(4L, 5L)))
    }

    @Test fun faceStoreRoundTrip() {
        val f = File.createTempFile("faces", ".bin"); f.delete()
        val s = FaceStore(f)
        s.put(10, 7, listOf(face(10, 1f), face(10, 0f, 1f)))
        s.put(11, 7, emptyList())
        s.flush()
        val t = FaceStore(f)
        assertEquals(2, t.count(10))
        assertEquals(0, t.count(11))
        assertEquals(7L, t.stamp(11))
        assertEquals(2, t.all().size)
        t.retain(setOf(11L))
        assertEquals(null, FaceStore(f).count(10))
    }

    @Test fun memoriesNearTheSameDay() {
        val c = java.util.Calendar.getInstance()
        c.clear(); c.set(2023, 11, 18, 9, 0)
        assertTrue(Cleanup.nearDay(c.timeInMillis, 2023, 11, 20, 3))
        assertFalse(Cleanup.nearDay(c.timeInMillis, 2023, 11, 20, 1))
        c.clear(); c.set(2023, 11, 31, 20, 0)
        assertFalse(Cleanup.nearDay(c.timeInMillis, 2024, 0, 5, 3))
        assertTrue(Cleanup.nearDay(c.timeInMillis, 2023, 11, 30, 1))
    }

    @Test fun videoFramesEveryFewSeconds() {
        assertArrayEquals(longArrayOf(0), VideoFrames.times(0))
        assertEquals(10, VideoFrames.times(30_000).size)
        assertEquals(VideoFrames.MAX_FRAMES, VideoFrames.times(600_000).size)
        val t = VideoFrames.times(9_000)
        assertEquals(1500L, t[0])
        assertEquals(7500L, t[2])
        val k = VideoFrames.key(1_000_000_123L, 7)
        assertEquals(1_000_000_123L, VideoFrames.videoOf(k))
        assertEquals(7, VideoFrames.frameOf(k))
    }

    @Test fun photosAndVideosMergeByScore() {
        val (ids, scores) = SearchMerge.merge(
            longArrayOf(1, 2, 3), floatArrayOf(0.3f, 0.2f, 0.1f),
            longArrayOf(9), floatArrayOf(0.25f), 3,
        )
        assertArrayEquals(longArrayOf(1, 9, 2), ids)
        assertEquals(0.25f, scores[1], 0f)
    }

    private fun unit(vararg v: Float) = AdapterMath.normalize(v)

    @Test fun correctionsTrainTheLayerTheRightWay() {
        // 8 dimensions: 0 = cards, 1 = police ID, 2 = sea. The photos look like cards but are police IDs.
        val cards = unit(1f, 0f, 0f, 0f, 0f, 0f, 0f, 0f)
        val police = unit(0.2f, 1f, 0f, 0f, 0f, 0f, 0f, 0f)
        val photos = (0 until 6).map { unit(1f, 0.55f, 0f, 0f, 0.05f * it, 0f, 0f, 0.02f) }
        val ex = photos.map { AdapterMath.Example(it, cards, police) }
        val id = AdapterMath.identity(8)
        assertTrue(ex.all { AdapterMath.score(id, it.photo, cards) > AdapterMath.score(id, it.photo, police) })
        val m = AdapterMath.train(ex)
        assertTrue(ex.all { AdapterMath.score(m, it.photo, police) > AdapterMath.score(m, it.photo, cards) })
        // Unrelated searches still find the same photos.
        val sea = unit(0f, 0f, 1f, 0f, 0f, 0f, 0.1f, 0f)
        val others = listOf(unit(0f, 0f, 1f, 0f, 0f, 0f, 0f, 0f), unit(0f, 0f, 0.9f, 0.2f, 0f, 0f, 0f, 0f))
        val all = photos + others
        val vecs = FloatArray(all.size * 8).also { a -> all.forEachIndexed { i, v -> v.copyInto(a, i * 8) } }
        val check = AdapterMath.check(m, ex, listOf(sea), vecs, all.size, k = 2)
        assertTrue(check.after > check.before)
        assertTrue(check.overlap >= 0.75f)
    }

    @Test fun rocchioMovesTowardsNamedPhotos() {
        val q = unit(1f, 0f, 0f)
        val moved = AdapterMath.rocchio(q, listOf(unit(0f, 1f, 0f)), listOf(unit(0f, 0f, 1f)))
        assertTrue(moved[1] > 0.3f)
        assertTrue(moved[2] < 0f)
        assertArrayEquals(q, AdapterMath.rocchio(q, emptyList(), emptyList()), 0f)
    }
}
