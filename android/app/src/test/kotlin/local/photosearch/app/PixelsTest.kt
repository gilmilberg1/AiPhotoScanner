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
