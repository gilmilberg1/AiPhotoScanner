package local.photosearch.app

import java.io.File
import java.nio.FloatBuffer
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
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
