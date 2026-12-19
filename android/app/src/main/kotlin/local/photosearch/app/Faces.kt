package local.photosearch.app

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.face.FaceDetection
import com.google.mlkit.vision.face.FaceDetector
import com.google.mlkit.vision.face.FaceDetectorOptions
import com.google.mlkit.vision.face.FaceLandmark
import java.io.BufferedOutputStream
import java.io.DataOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.channels.FileChannel
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.sqrt

/** One face in one photo: where it is (0..1 of the photo) and its identity vector. */
class FaceRec(
    val photo: Long,
    val index: Int,
    val left: Float,
    val top: Float,
    val right: Float,
    val bottom: Float,
    val vec: FloatArray,
) {
    val key get() = "$photo:$index"
    val size get() = max(right - left, bottom - top)
}

/**
 * Finds faces in photos and turns each into a 512-number vector, all on the
 * phone: Google ML Kit finds the faces and their eyes, nose and mouth, the
 * face is straightened to the standard 112x112 crop, and a MobileFaceNet
 * model (InsightFace w600k_mbf) describes it. Faces of the same person get
 * close vectors.
 */
object Faces {
    const val DIM = 512
    private const val MODEL = "models/face.onnx"
    private const val SIDE = 112

    // Where the eyes, nose tip and mouth corners sit in the standard crop.
    private val TEMPLATE = floatArrayOf(
        38.2946f, 51.6963f, 73.5318f, 51.5014f, 56.0252f, 71.7366f, 41.5493f, 92.3655f, 70.7299f, 92.2041f,
    )

    private val env: OrtEnvironment by lazy { OrtEnvironment.getEnvironment() }
    private var session: OrtSession? = null
    private var detector: FaceDetector? = null
    private val lock = Any()

    private fun session(ctx: Context): OrtSession {
        session?.let { return it }
        val opts = OrtSession.SessionOptions().apply { setIntraOpNumThreads(2) }
        val s = try {
            ctx.assets.openFd(MODEL).use { fd ->
                FileInputStream(fd.fileDescriptor).channel.use { ch ->
                    env.createSession(ch.map(FileChannel.MapMode.READ_ONLY, fd.startOffset, fd.declaredLength), opts)
                }
            }
        } catch (e: Throwable) {
            val f = File(ctx.noBackupFilesDir, "face.onnx")
            if (!f.exists()) ctx.assets.open(MODEL).use { i -> f.outputStream().use { i.copyTo(it) } }
            env.createSession(f.absolutePath, opts)
        }
        session = s
        return s
    }

    private fun detector(): FaceDetector = detector ?: FaceDetection.getClient(
        FaceDetectorOptions.Builder()
            .setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_ACCURATE)
            .setLandmarkMode(FaceDetectorOptions.LANDMARK_MODE_ALL)
            .setMinFaceSize(0.06f)
            .build()
    ).also { detector = it }

    /** Faces in one photo (empty when none or unreadable). Blocking; call off the main thread. */
    fun find(ctx: Context, photo: Long): List<FaceRec> = synchronized(lock) {
        val bmp = try { Photos.decode(ctx, photo, 1280) } catch (e: Throwable) { return emptyList() }
        try {
            val faces = Tasks.await(detector().process(InputImage.fromBitmap(bmp, 0)))
            val out = ArrayList<FaceRec>()
            val w = bmp.width.toFloat()
            val h = bmp.height.toFloat()
            for (f in faces) {
                val box = f.boundingBox
                if (max(box.width(), box.height()) < 40) continue
                if (abs(f.headEulerAngleY) > 45f) continue
                val pts = landmarks(f) ?: continue
                val crop = align(bmp, pts) ?: continue
                val vec = embed(ctx, crop)
                crop.recycle()
                if (vec != null) {
                    out.add(
                        FaceRec(
                            photo, out.size,
                            (box.left / w).coerceIn(0f, 1f), (box.top / h).coerceIn(0f, 1f),
                            (box.right / w).coerceIn(0f, 1f), (box.bottom / h).coerceIn(0f, 1f),
                            vec,
                        )
                    )
                }
            }
            out
        } catch (e: Throwable) {
            emptyList()
        } finally {
            bmp.recycle()
        }
    }

    /** Eyes, nose and mouth corners in template order (left to right as seen in the photo). */
    private fun landmarks(f: com.google.mlkit.vision.face.Face): FloatArray? {
        fun p(type: Int) = f.getLandmark(type)?.position
        val e1 = p(FaceLandmark.LEFT_EYE) ?: return null
        val e2 = p(FaceLandmark.RIGHT_EYE) ?: return null
        val n = p(FaceLandmark.NOSE_BASE) ?: return null
        val m1 = p(FaceLandmark.MOUTH_LEFT) ?: return null
        val m2 = p(FaceLandmark.MOUTH_RIGHT) ?: return null
        val (el, er) = if (e1.x <= e2.x) e1 to e2 else e2 to e1
        val (ml, mr) = if (m1.x <= m2.x) m1 to m2 else m2 to m1
        return floatArrayOf(el.x, el.y, er.x, er.y, n.x, n.y, ml.x, ml.y, mr.x, mr.y)
    }

    private fun align(src: Bitmap, pts: FloatArray): Bitmap? {
        val t = FaceMath.similarity(pts, TEMPLATE) ?: return null
        val m = Matrix()
        m.setValues(floatArrayOf(t[0], -t[1], t[2], t[1], t[0], t[3], 0f, 0f, 1f))
        val out = Bitmap.createBitmap(SIDE, SIDE, Bitmap.Config.ARGB_8888)
        Canvas(out).drawBitmap(src, m, Paint(Paint.FILTER_BITMAP_FLAG))
        return out
    }

    private fun embed(ctx: Context, crop: Bitmap): FloatArray? {
        val px = IntArray(SIDE * SIDE)
        crop.getPixels(px, 0, SIDE, 0, 0, SIDE, SIDE)
        val buf = ByteBuffer.allocateDirect(3 * SIDE * SIDE * 4).order(ByteOrder.nativeOrder()).asFloatBuffer()
        FaceMath.toInput(px, buf)
        val s = session(ctx)
        OnnxTensor.createTensor(env, buf, longArrayOf(1, 3, SIDE.toLong(), SIDE.toLong())).use { t ->
            s.run(mapOf(s.inputNames.first() to t)).use { r ->
                @Suppress("UNCHECKED_CAST")
                val v = (r[0].value as Array<FloatArray>)[0]
                return FaceMath.unit(v)
            }
        }
    }
}

/** Face maths without Android types, so it can be unit tested. */
object FaceMath {
    /**
     * The similarity transform (rotation, uniform scale, shift) that best maps
     * the 5 points [src] onto [dst], as (a, b, tx, ty) with
     * x' = a*x - b*y + tx and y' = b*x + a*y + ty. Least squares.
     */
    fun similarity(src: FloatArray, dst: FloatArray): FloatArray? {
        val n = src.size / 2
        var sx = 0.0; var sy = 0.0; var dx = 0.0; var dy = 0.0
        for (i in 0 until n) { sx += src[2 * i]; sy += src[2 * i + 1]; dx += dst[2 * i]; dy += dst[2 * i + 1] }
        sx /= n; sy /= n; dx /= n; dy /= n
        var num1 = 0.0; var num2 = 0.0; var den = 0.0
        for (i in 0 until n) {
            val x = src[2 * i] - sx; val y = src[2 * i + 1] - sy
            val u = dst[2 * i] - dx; val v = dst[2 * i + 1] - dy
            num1 += x * u + y * v
            num2 += x * v - y * u
            den += x * x + y * y
        }
        if (den < 1e-9) return null
        val a = num1 / den
        val b = num2 / den
        val tx = dx - (a * sx - b * sy)
        val ty = dy - (b * sx + a * sy)
        return floatArrayOf(a.toFloat(), b.toFloat(), tx.toFloat(), ty.toFloat())
    }

    /** RGB planes scaled to -1..1, as the face model expects. */
    fun toInput(px: IntArray, out: java.nio.FloatBuffer) {
        val n = px.size
        for (i in 0 until n) {
            val c = px[i]
            out.put(i, (((c shr 16) and 0xFF) - 127.5f) / 127.5f)
            out.put(n + i, (((c shr 8) and 0xFF) - 127.5f) / 127.5f)
            out.put(2 * n + i, ((c and 0xFF) - 127.5f) / 127.5f)
        }
    }

    fun unit(v: FloatArray): FloatArray? {
        var s = 0.0
        for (x in v) { if (!x.isFinite()) return null; s += x * x }
        val n = sqrt(s).toFloat()
        if (n < 1e-6f) return null
        return FloatArray(v.size) { v[it] / n }
    }

    /**
     * Greedy grouping: each face joins the closest group whose average is at
     * least [join] alike, or starts a new one; then groups whose averages are
     * at least [merge] alike are joined.
     */
    fun cluster(faces: List<FaceRec>, join: Float, merge: Float): List<List<FaceRec>> {
        val members = ArrayList<MutableList<FaceRec>>()
        val sums = ArrayList<FloatArray>()
        val cents = ArrayList<FloatArray>()
        for (f in faces) {
            var best = -1
            var bestSim = join
            for (g in cents.indices) {
                val s = dot(f.vec, cents[g])
                if (s >= bestSim) { bestSim = s; best = g }
            }
            if (best < 0) {
                members.add(mutableListOf(f)); sums.add(f.vec.copyOf()); cents.add(f.vec.copyOf())
            } else {
                members[best].add(f)
                val sum = sums[best]
                for (i in sum.indices) sum[i] += f.vec[i]
                cents[best] = unit(sum) ?: cents[best]
            }
        }
        // Join groups that turned out to be the same person.
        val alive = BooleanArray(members.size) { true }
        var changed = true
        while (changed) {
            changed = false
            for (a in members.indices) {
                if (!alive[a]) continue
                for (b in a + 1 until members.size) {
                    if (!alive[b]) continue
                    if (dot(cents[a], cents[b]) >= merge) {
                        members[a].addAll(members[b]); alive[b] = false
                        for (i in sums[a].indices) sums[a][i] += sums[b][i]
                        cents[a] = unit(sums[a]) ?: cents[a]
                        changed = true
                    }
                }
            }
        }
        return members.indices.filter { alive[it] }.map { members[it] }
    }

    fun dot(a: FloatArray, b: FloatArray): Float {
        var s = 0f
        for (i in a.indices) s += a[i] * b[i]
        return s
    }
}

/**
 * Faces found so far, one record per photo (also for photos with no face),
 * kept in the app's private storage. Holds no pictures, only boxes and vectors.
 */
class FaceStore(private val file: File) {
    private val stamps = HashMap<Long, Long>()
    private val faces = HashMap<Long, List<FaceRec>>()
    private var out: DataOutputStream? = null
    private var stale = 0

    init { load() }

    @Synchronized fun stamp(photo: Long): Long? = stamps[photo]
    @Synchronized fun count(photo: Long): Int? = faces[photo]?.size
    @Synchronized fun all(): List<FaceRec> = faces.values.flatten()
    @Synchronized fun of(photo: Long): List<FaceRec> = faces[photo] ?: emptyList()
    @Synchronized fun done() = stamps.size

    private fun load() {
        if (!file.exists()) return
        val bytes = try { file.readBytes() } catch (e: Exception) { return }
        val bb = ByteBuffer.wrap(bytes).order(ByteOrder.BIG_ENDIAN)
        if (bytes.size < 4 || bb.int != MAGIC) { file.delete(); return }
        try {
            while (bb.remaining() >= 20) {
                val photo = bb.long
                val stamp = bb.long
                val n = bb.int
                if (bb.remaining() < n * (16 + Faces.DIM * 4)) break
                val list = ArrayList<FaceRec>(n)
                for (i in 0 until n) {
                    val l = bb.float; val t = bb.float; val r = bb.float; val b = bb.float
                    val v = FloatArray(Faces.DIM) { bb.float }
                    list.add(FaceRec(photo, i, l, t, r, b, v))
                }
                if (stamps.put(photo, stamp) != null) stale++
                faces[photo] = list
            }
        } catch (e: Exception) { /* keep what was read */ }
    }

    private fun stream(): DataOutputStream {
        out?.let { return it }
        val fresh = !file.exists() || file.length() < 4
        val s = DataOutputStream(BufferedOutputStream(FileOutputStream(file, !fresh), 1 shl 16))
        if (fresh) s.writeInt(MAGIC)
        out = s
        return s
    }

    private fun write(s: DataOutputStream, photo: Long, stamp: Long, list: List<FaceRec>) {
        s.writeLong(photo); s.writeLong(stamp); s.writeInt(list.size)
        for (f in list) {
            s.writeFloat(f.left); s.writeFloat(f.top); s.writeFloat(f.right); s.writeFloat(f.bottom)
            for (x in f.vec) s.writeFloat(x)
        }
    }

    @Synchronized fun put(photo: Long, stamp: Long, list: List<FaceRec>) {
        if (stamps.put(photo, stamp) != null) stale++
        faces[photo] = list
        write(stream(), photo, stamp, list)
    }

    @Synchronized fun flush() { out?.flush() }

    @Synchronized fun retain(present: Set<Long>) {
        val before = stamps.size
        stamps.keys.retainAll(present)
        faces.keys.retainAll(present)
        if (stamps.size != before || stale > 0) {
            out?.close(); out = null
            val tmp = File(file.parentFile, file.name + ".tmp")
            DataOutputStream(BufferedOutputStream(FileOutputStream(tmp), 1 shl 16)).use { s ->
                s.writeInt(MAGIC)
                for ((photo, stamp) in stamps) write(s, photo, stamp, faces[photo] ?: emptyList())
            }
            tmp.renameTo(file)
            stale = 0
        }
    }

    companion object { const val MAGIC = 0x50534631 } // "PSF1"
}
