package local.photosearch.app

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import android.content.Context
import android.graphics.Bitmap
import java.io.File
import java.io.FileInputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import java.nio.LongBuffer
import java.nio.channels.FileChannel
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sqrt

/**
 * Apple MobileCLIP-S0 on ONNX Runtime. The image model turns a photo into a
 * 512-number vector, the text model turns a description into a vector in the
 * same space, and photos are ranked by how close their vectors are.
 *
 * Preprocessing matches the model's preprocessor_config.json: shortest edge
 * resized to 256 (bilinear), centre crop 256x256, values scaled to 0..1,
 * no mean/std normalisation. Text is padded with token 0.
 */
object ClipModel {
    const val SIZE = 256
    const val DIM = 512
    const val TOKENS = 77
    private const val VISION = "models/vision.onnx"
    private const val TEXT = "models/text.onnx"

    private val env: OrtEnvironment by lazy { OrtEnvironment.getEnvironment() }
    private var vision: OrtSession? = null
    private var text: OrtSession? = null
    private var visionSafe = false
    private var textSafe = false
    private val visionLock = Any()
    private val textLock = Any()

    private fun options(safe: Boolean) = OrtSession.SessionOptions().apply {
        setIntraOpNumThreads(min(4, Runtime.getRuntime().availableProcessors()))
        setOptimizationLevel(
            if (safe) OrtSession.SessionOptions.OptLevel.BASIC_OPT
            else OrtSession.SessionOptions.OptLevel.ALL_OPT
        )
    }

    /** Opens a model stored uncompressed in the APK without copying it; falls back to a copy. */
    private fun open(ctx: Context, asset: String, safe: Boolean): OrtSession {
        try {
            ctx.assets.openFd(asset).use { fd ->
                FileInputStream(fd.fileDescriptor).channel.use { ch ->
                    val buf = ch.map(FileChannel.MapMode.READ_ONLY, fd.startOffset, fd.declaredLength)
                    return env.createSession(buf, options(safe))
                }
            }
        } catch (e: Throwable) {
            val dir = File(ctx.noBackupFilesDir, "models").apply { mkdirs() }
            val file = File(dir, asset.substringAfterLast('/'))
            val stamp = File(dir, file.name + ".version")
            val version = ctx.packageManager.getPackageInfo(ctx.packageName, 0).longVersionCode.toString()
            if (!file.exists() || !stamp.exists() || stamp.readText() != version) {
                val tmp = File(dir, file.name + ".part")
                ctx.assets.open(asset).use { input -> tmp.outputStream().use { input.copyTo(it, 1 shl 20) } }
                tmp.renameTo(file)
                stamp.writeText(version)
            }
            return env.createSession(file.absolutePath, options(safe))
        }
    }

    /**
     * Which "space" the image model's vectors live in (models/vision-space.txt,
     * written when the app is built). Storing the same model smaller keeps the
     * space; only a model that gives different numbers changes it, and then
     * every photo gets a new vector.
     */
    fun visionId(ctx: Context): String = try {
        ctx.assets.open("models/vision-space.txt").use { it.readBytes().toString(Charsets.UTF_8).trim() }
    } catch (e: Exception) {
        FIRST_VISION_ID
    }

    /** The image model of versions up to 1.2.11. */
    const val FIRST_VISION_ID = "mobileclip-s0"

    fun visionReady(ctx: Context) = synchronized(visionLock) {
        if (vision == null) vision = open(ctx, VISION, visionSafe)
        true
    }

    private fun normalized(raw: FloatArray): FloatArray? {
        var sum = 0.0
        for (v in raw) {
            if (!v.isFinite()) return null
            sum += v * v
        }
        val n = sqrt(sum).toFloat()
        if (n < 1e-12f) return null
        return FloatArray(raw.size) { raw[it] / n }
    }

    /** First row of a [1, DIM] output; works for float32 and float16 models. */
    private fun firstRow(t: OnnxTensor): FloatArray {
        val fb = t.floatBuffer ?: throw IllegalStateException("model output is not a float tensor")
        val out = FloatArray(DIM)
        fb.rewind(); fb.get(out, 0, DIM)
        return out
    }

    private fun runVision(input: FloatBuffer): FloatArray? {
        val s = vision!!
        OnnxTensor.createTensor(env, input, longArrayOf(1, 3, SIZE.toLong(), SIZE.toLong())).use { t ->
            s.run(mapOf(s.inputNames.first() to t)).use { r ->
                return normalized(firstRow(r[0] as OnnxTensor))
            }
        }
    }

    /** Encodes a tensor made by [fillTensor]. Returns a unit-length vector. */
    fun encodeImage(ctx: Context, input: FloatBuffer): FloatArray = synchronized(visionLock) {
        if (vision == null) vision = open(ctx, VISION, visionSafe)
        runVision(input)?.let { return it }
        // A few devices produce NaN with full graph optimisation; retry once with basic.
        if (!visionSafe) {
            vision?.close(); vision = null; visionSafe = true
            vision = open(ctx, VISION, true)
            runVision(input)?.let { return it }
        }
        throw IllegalStateException("image model returned an invalid vector")
    }

    private fun runText(ids: IntArray): FloatArray? {
        val s = text!!
        val buf = LongBuffer.allocate(TOKENS)
        for (i in 0 until TOKENS) buf.put(i, if (i < ids.size) ids[i].toLong() else 0L)
        OnnxTensor.createTensor(env, buf, longArrayOf(1, TOKENS.toLong())).use { t ->
            s.run(mapOf(s.inputNames.first() to t)).use { r ->
                return normalized(firstRow(r[0] as OnnxTensor))
            }
        }
    }

    /** Encodes CLIP token ids (start, words, end; padded with 0). */
    fun encodeText(ctx: Context, ids: IntArray): FloatArray = synchronized(textLock) {
        if (text == null) text = open(ctx, TEXT, textSafe)
        runText(ids)?.let { return it }
        if (!textSafe) {
            text?.close(); text = null; textSafe = true
            text = open(ctx, TEXT, true)
            runText(ids)?.let { return it }
        }
        throw IllegalStateException("text model returned an invalid vector")
    }

    fun newTensorBuffer(): FloatBuffer =
        ByteBuffer.allocateDirect(3 * SIZE * SIZE * 4).order(ByteOrder.nativeOrder()).asFloatBuffer()

    /** Resizes the shortest edge to 256, crops the centre and writes RGB planes (0..1). */
    fun fillTensor(source: Bitmap, out: FloatBuffer) {
        var bmp = source
        if (bmp.config != Bitmap.Config.ARGB_8888) bmp = bmp.copy(Bitmap.Config.ARGB_8888, false)
        val w = bmp.width
        val h = bmp.height
        val scale = SIZE.toFloat() / min(w, h)
        val sw = max(SIZE, (w * scale).roundToInt())
        val sh = max(SIZE, (h * scale).roundToInt())
        val scaled = if (sw == w && sh == h) bmp else Bitmap.createScaledBitmap(bmp, sw, sh, true)
        val px = IntArray(SIZE * SIZE)
        scaled.getPixels(px, 0, SIZE, (sw - SIZE) / 2, (sh - SIZE) / 2, SIZE, SIZE)
        if (scaled !== source && scaled !== bmp) scaled.recycle()
        if (bmp !== source) bmp.recycle()
        Pixels.toPlanes(px, out)
    }
}

/** Pure pixel maths, kept free of Android types so it can be unit tested. */
object Pixels {
    fun toPlanes(px: IntArray, out: FloatBuffer) {
        val n = px.size
        for (i in 0 until n) {
            val c = px[i]
            out.put(i, ((c shr 16) and 0xFF) / 255f)
            out.put(n + i, ((c shr 8) and 0xFF) / 255f)
            out.put(2 * n + i, (c and 0xFF) / 255f)
        }
    }

    /**
     * Brightness (0..1), contrast (standard deviation, 0..1), sharpness
     * (variance of the Laplacian on grey 0..255) and the share of near-black
     * pixels, for a picture about 256 pixels on its long side.
     */
    fun stats(px: IntArray, w: Int, h: Int): FloatArray {
        val n = w * h
        if (n == 0) return floatArrayOf(0f, 0f, 0f, 1f)
        val g = FloatArray(n)
        var sum = 0.0
        var sq = 0.0
        var dark = 0
        for (i in 0 until n) {
            val c = px[i]
            val v = 0.299f * ((c shr 16) and 0xFF) + 0.587f * ((c shr 8) and 0xFF) + 0.114f * (c and 0xFF)
            g[i] = v
            sum += v
            sq += v * v
            if (v < 24f) dark++
        }
        val mean = sum / n
        val variance = Math.max(0.0, sq / n - mean * mean)
        var ls = 0.0
        var lsq = 0.0
        var m = 0
        for (y in 1 until h - 1) {
            for (x in 1 until w - 1) {
                val i = y * w + x
                val l = (g[i - 1] + g[i + 1] + g[i - w] + g[i + w] - 4f * g[i]).toDouble()
                ls += l
                lsq += l * l
                m++
            }
        }
        val lap = if (m == 0) 0.0 else lsq / m - (ls / m) * (ls / m)
        return floatArrayOf(
            (mean / 255).toFloat(),
            (Math.sqrt(variance) / 255).toFloat(),
            lap.toFloat(),
            dark.toFloat() / n,
        )
    }

    fun dot(a: FloatArray, b: FloatArray, bOffset: Int, dim: Int): Float {
        var s = 0f
        for (i in 0 until dim) s += a[i] * b[bOffset + i]
        return s
    }
}
