package local.photosearch.app

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.Settings
import android.speech.RecognizerIntent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val io = Executors.newFixedThreadPool(4)
    /** Thumbnails only, so they never wait behind slower work. */
    private val thumbPool = Priority.pool(4, "thumbs", android.os.Process.THREAD_PRIORITY_DISPLAY)
    /** Full pictures for the full-screen view and stories. */
    private val imagePool = Priority.pool(2, "images", android.os.Process.THREAD_PRIORITY_DEFAULT)
    /** Face circles: behind the screen, so they never slow a scroll or a slide. */
    private val facePool = Priority.pool(2, "faces", android.os.Process.THREAD_PRIORITY_BACKGROUND)
    private val searchPool = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var permissionResult: MethodChannel.Result? = null
    private var deleteResult: MethodChannel.Result? = null
    private var deleteIds: List<Long> = emptyList()
    private var deleteSizes: Map<Long, Long> = emptyMap()
    private var channel: MethodChannel? = null
    private var pendingAction: String? = null
    private var locationResult: MethodChannel.Result? = null
    private var videoResult: MethodChannel.Result? = null
    private var listenResult: MethodChannel.Result? = null
    /** Waiting for the user to choose where the backup goes (45) or which backup to restore (46). */
    private var backupResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        channel = MethodChannel(messenger, "photosearch").apply {
            setMethodCallHandler { call, result ->
                try { handle(call, result) } catch (e: Throwable) { result.error("error", e.message, null) }
            }
        }
        pendingAction = intent?.getStringExtra(Memories.EXTRA)
        intent?.removeExtra(Memories.EXTRA)
        EventChannel(messenger, "photosearch/scan").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                Scanner.listener = { events.success(it) }
                io.execute { val s = Scanner.state(applicationContext); main.post { events.success(s) } }
            }
            override fun onCancel(arguments: Any?) { Scanner.listener = null }
        })
        try { Memories.schedule(applicationContext) } catch (_: Throwable) {}
        try { Learning.schedule(applicationContext) } catch (_: Throwable) {}
    }

    override fun onStop() {
        Music.stop()
        super.onStop()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val action = intent.getStringExtra(Memories.EXTRA) ?: return
        intent.removeExtra(Memories.EXTRA)
        channel?.invokeMethod("action", action)
    }

    private fun <T> bg(result: MethodChannel.Result, pool: java.util.concurrent.ExecutorService = io, block: () -> T) {
        pool.execute {
            try {
                val v = block()
                main.post { result.success(v) }
            } catch (e: Throwable) {
                main.post { result.error("error", e.message ?: e.javaClass.simpleName, null) }
            }
        }
    }

    private fun id(call: MethodCall): Long = (call.argument<Any>("id") as Number).toLong()

    private fun ids(call: MethodCall): List<Long> = when (val v = call.argument<Any>("ids")) {
        is LongArray -> v.toList()
        is IntArray -> v.map { it.toLong() }
        is List<*> -> v.map { (it as Number).toLong() }
        else -> emptyList()
    }

    private fun granted(p: String) = checkSelfPermission(p) == PackageManager.PERMISSION_GRANTED

    /** "full", "partial" (Android 14 "selected photos") or "none". */
    private fun access(): String = when {
        Build.VERSION.SDK_INT >= 33 && granted(Manifest.permission.READ_MEDIA_IMAGES) -> "full"
        Build.VERSION.SDK_INT >= 34 && granted(Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED) -> "partial"
        Build.VERSION.SDK_INT < 33 && granted(Manifest.permission.READ_EXTERNAL_STORAGE) -> "full"
        else -> "none"
    }

    private fun ranked(r: PhotoIndex.Ranked) = mapOf("ids" to r.ids, "scores" to r.scores)

    /** The meaning of a search: the sum of its prompts' vectors, made unit length. */
    private fun textVec(ctx: Context, prompts: List<Any>): FloatArray {
        val sum = FloatArray(ClipModel.DIM)
        for (p in prompts) {
            val ids = when (p) {
                is IntArray -> p
                is List<*> -> IntArray(p.size) { (p[it] as Number).toInt() }
                else -> continue
            }
            val v = ClipModel.encodeText(ctx, ids)
            for (i in sum.indices) sum[i] += v[i]
        }
        return AdapterMath.normalize(sum)
    }

    /** Photos and videos in one list by score; videos carry the moment that matched. */
    private fun withVideos(photos: PhotoIndex.Ranked, vids: Videos.Hits, limit: Int): Map<String, Any?> {
        if (vids.ids.isEmpty()) return ranked(photos)
        val (ids, scores) = SearchMerge.merge(photos.ids, photos.scores, vids.ids, vids.scores, limit)
        return mapOf("ids" to ids, "scores" to scores, "videos" to vids.ids, "videoMs" to vids.ms)
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        val ctx: Context = applicationContext
        when (call.method) {
            "access" -> result.success(access())
            "requestAccess" -> {
                val perms = when {
                    Build.VERSION.SDK_INT >= 34 -> arrayOf(
                        Manifest.permission.READ_MEDIA_IMAGES,
                        Manifest.permission.READ_MEDIA_VIDEO,
                        Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED,
                        Manifest.permission.ACCESS_MEDIA_LOCATION,
                        Manifest.permission.POST_NOTIFICATIONS,
                    )
                    Build.VERSION.SDK_INT >= 33 -> arrayOf(
                        Manifest.permission.READ_MEDIA_IMAGES,
                        Manifest.permission.READ_MEDIA_VIDEO,
                        Manifest.permission.ACCESS_MEDIA_LOCATION,
                        Manifest.permission.POST_NOTIFICATIONS,
                    )
                    else -> arrayOf(
                        Manifest.permission.READ_EXTERNAL_STORAGE,
                        Manifest.permission.ACCESS_MEDIA_LOCATION,
                    )
                }
                permissionResult?.success(access())
                permissionResult = result
                requestPermissions(perms, 41)
            }
            "locationAccess" -> result.success(Scanner.locationAllowed(ctx))
            "requestLocation" -> {
                if (Scanner.locationAllowed(ctx)) { result.success(true); return }
                locationResult?.success(false)
                locationResult = result
                requestPermissions(arrayOf(Manifest.permission.ACCESS_MEDIA_LOCATION), 43)
            }
            "openSettings" -> {
                startActivity(
                    Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", packageName, null))
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                )
                result.success(true)
            }
            "photos" -> bg(result) {
                Photos.list(ctx).let { l ->
                    mapOf("ids" to LongArray(l.size) { l[it].id }, "dates" to LongArray(l.size) { l[it].date })
                }
            }
            "thumb" -> bg(result, thumbPool) { Photos.thumb(ctx, id(call), call.argument<Int>("size") ?: 256) }
            "image" -> bg(result, imagePool) { Photos.image(ctx, id(call), call.argument<Int>("max") ?: 2048) }
            "touched" -> { Priority.touched(); result.success(null) }
            "info" -> bg(result) { Photos.info(ctx, id(call)) }
            "scanState" -> bg(result) { Scanner.state(ctx) }
            "startScan" -> {
                if (access() != "none" && !Scanner.running) ScanService.start(this)
                result.success(true)
            }
            "stopScan" -> { Scanner.requestStop(); result.success(true) }
            "searchText" -> bg(result, searchPool) {
                @Suppress("UNCHECKED_CAST")
                val prompts = call.argument<List<Any>>("tokens") ?: emptyList()
                val filter = SearchFilter.from(ctx, call.argument<Map<String, Any?>>("filter"))
                if (prompts.isEmpty()) {
                    if (filter == null) return@bg ranked(PhotoIndex.Ranked(LongArray(0), FloatArray(0)))
                    val options = call.argument<Map<String, Any?>>("filter")
                    val candidates = if (options?.get("peopleAlbum") == true) options["ids"] as? LongArray else null
                    val ids = if (candidates != null) candidates.filter { filter.allow(it) }
                        else Library.all(ctx).map { it.id }.filter { filter.allow(it) }.take(5000)
                    return@bg ranked(PhotoIndex.Ranked(ids.toLongArray(), FloatArray(ids.size) { 1f })) + filter.info()
                }
                val q0 = textVec(ctx, prompts)
                val text = call.argument<String>("text") ?: ""
                Learning.rememberSearch(ctx, text, q0)
                val idx = Scanner.index(ctx)
                val fix = Learning.apply(ctx, text, Learning.adapt(ctx, q0)) { idx.vector(it) }
                val q = fix.query
                val limit = call.argument<Int>("limit") ?: 400
                val allow: (Long) -> Boolean = { id -> id !in fix.hide && (filter == null || filter.allow(id)) }
                val photos = Learning.boostFirst(idx.rank(q, limit, allow = allow), fix.boost, idx, q)
                if (Videos.all().isEmpty()) Videos.load(ctx)
                val vids = Videos.rank(ctx, q, 60, allow = filter?.let { f -> { v: Long -> f.allowVideo(v) } })
                withVideos(photos, vids, limit) + (filter?.info() ?: emptyMap())
            }
            "analyze" -> bg(result, searchPool) {
                val kinds = (call.argument<List<Any?>>("kinds") ?: emptyList()).map { k ->
                    val m = k as Map<*, *>
                    val prompts = (m["tokens"] as List<*>).map { p ->
                        when (p) {
                            is IntArray -> p
                            is List<*> -> IntArray(p.size) { (p[it] as Number).toInt() }
                            else -> IntArray(0)
                        }
                    }
                    Cleanup.Kind(m["name"] as String, prompts)
                }
                Cleanup.analyze(ctx, kinds)
            }
            "editPeople" -> bg(result, searchPool) {
                People.edit(ctx, call.argument<List<String>>("sources")!!, call.argument<String>("target"),
                    call.argument<String>("name"), ids(call), call.argument<Boolean>("reject") == true)
            }
            "undoPeople" -> bg(result, searchPool) { People.undoEdit(ctx, call.argument<Int>("revision")!!) }
            "people" -> bg(result, searchPool) { People.summary(ctx) }
            "nameGroup" -> bg(result, searchPool) {
                People.name(ctx, call.argument<String>("id")!!, call.argument<String>("name")!!); true
            }
            "answerSame" -> bg(result, searchPool) {
                People.answer(ctx, call.argument<String>("group")!!, call.argument<String>("person")!!,
                    call.argument<Boolean>("same") == true); true
            }
            "notHim" -> bg(result, searchPool) { People.notHim(ctx, call.argument<String>("person")!!, id(call)); true }
            "notInGroup" -> bg(result, searchPool) {
                People.notInGroup(ctx, call.argument<String>("group")!!, ids(call)); true
            }
            "notHimAll" -> bg(result, searchPool) {
                People.notHimAll(ctx, call.argument<String>("person")!!, ids(call)); true
            }
            "forgetPerson" -> bg(result, searchPool) { People.forget(ctx, call.argument<String>("person")!!); true }
            "assignPerson" -> bg(result, searchPool) {
                val box = when (val b = call.argument<Any>("box")) {
                    is DoubleArray -> FloatArray(b.size) { b[it].toFloat() }
                    is List<*> -> FloatArray(b.size) { (b[it] as Number).toFloat() }
                    else -> null
                }
                People.assign(ctx, call.argument<String>("person")!!, ids(call), box)
            }
            "faceCrop" -> bg(result, facePool) {
                val box = when (val b = call.argument<Any>("box")) {
                    is FloatArray -> b
                    is DoubleArray -> FloatArray(b.size) { b[it].toFloat() }
                    is List<*> -> FloatArray(b.size) { (b[it] as Number).toFloat() }
                    else -> floatArrayOf(0f, 0f, 1f, 1f)
                }
                Photos.faceCropCached(ctx, id(call), box, call.argument<Int>("size") ?: 192)
            }
            "correct" -> bg(result, searchPool) {
                @Suppress("UNCHECKED_CAST")
                val qt = call.argument<List<Any>>("queryTokens") ?: emptyList()
                @Suppress("UNCHECKED_CAST")
                val lt = call.argument<List<Any>>("labelTokens") ?: emptyList()
                if (qt.isEmpty()) return@bg false
                Learning.add(
                    ctx,
                    Learning.Fix(
                        photo = id(call),
                        query = Learning.norm(call.argument<String>("query") ?: ""),
                        label = Learning.norm(call.argument<String>("label") ?: ""),
                        queryVec = textVec(ctx, qt),
                        labelVec = if (lt.isEmpty()) null else textVec(ctx, lt),
                        time = System.currentTimeMillis(),
                    ),
                )
                true
            }
            "learning" -> bg(result) { Learning.info(ctx) }
            "removeCorrection" -> bg(result) {
                Learning.remove(ctx, id(call), call.argument<String>("query") ?: ""); true
            }
            "setLayer" -> { Learning.setLayerOn(ctx, call.argument<Boolean>("on") == true); result.success(true) }
            "trainNow" -> { Learning.trainSoon(ctx); result.success(true) }
            "videos" -> bg(result) {
                val l = Videos.load(ctx)
                mapOf(
                    "ids" to LongArray(l.size) { l[it].id },
                    "dates" to LongArray(l.size) { l[it].date },
                    "durations" to LongArray(l.size) { l[it].duration },
                    "access" to Videos.allowed(ctx),
                )
            }
            "videoFrame" -> bg(result) {
                Photos.videoFrame(ctx, id(call), (call.argument<Any>("ms") as? Number)?.toLong() ?: 0L,
                    call.argument<Int>("max") ?: 1200)
            }
            "playVideo" -> {
                startActivity(
                    Intent(this, VideoActivity::class.java)
                        .putExtra(VideoActivity.ID, id(call))
                        .putExtra(VideoActivity.MS, (call.argument<Any>("ms") as? Number)?.toLong() ?: 0L)
                )
                result.success(true)
            }
            "requestVideoAccess" -> {
                if (Videos.allowed(ctx) || Build.VERSION.SDK_INT < 33) { result.success(Videos.allowed(ctx)); return }
                videoResult?.success(false)
                videoResult = result
                requestPermissions(arrayOf(Manifest.permission.READ_MEDIA_VIDEO), 45)
            }
            "memories" -> bg(result) {
                Cleanup.onThisDay(ctx, limit = call.argument<Int>("limit") ?: 60,
                    window = call.argument<Int>("window") ?: 0).toLongArray()
            }
            "personFaces" -> bg(result, searchPool) { People.facesOf(ctx, call.argument<String>("id")!!) }
            "photoFaces" -> bg(result, searchPool) { People.inPhoto(ctx, id(call)) }
            "places" -> bg(result) {
                val ids = ids(call)
                val meta = Scanner.meta(ctx)
                val out = FloatArray(ids.size * 2) { Float.NaN }
                for (i in ids.indices) {
                    val r = meta.get(ids[i]) ?: continue
                    if (r.hasGps) { out[2 * i] = r.lat; out[2 * i + 1] = r.lon }
                }
                out
            }
            "kinds" -> bg(result) {
                val ids = ids(call)
                IntArray(ids.size) { i ->
                    val it = Library.get(ctx, ids[i])
                    if (it == null) 0 else (if (Library.isScreenshot(it)) 1 else 0) or (if (Library.isWhatsApp(it)) 2 else 0)
                }
            }
            "music" -> {
                Music.set(ctx, call.argument<String>("asset"), call.argument<Boolean>("on") == true)
                result.success(true)
            }
            "setMemories" -> {
                val on = call.argument<Boolean>("on") ?: true
                getSharedPreferences("prefs", MODE_PRIVATE).edit()
                    .putString("memories", if (on) "on" else "off").apply()
                Memories.schedule(ctx)
                result.success(true)
            }
            "listen" -> {
                val speak = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                    .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                    .putExtra(RecognizerIntent.EXTRA_LANGUAGE, "he-IL")
                    .putExtra(RecognizerIntent.EXTRA_PROMPT, "מה לחפש?")
                    .putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
                listenResult?.success("")
                try {
                    listenResult = result
                    startActivityForResult(speak, 44)
                } catch (e: ActivityNotFoundException) {
                    listenResult = null
                    result.success(null)
                }
            }
            "pendingAction" -> { result.success(pendingAction); pendingAction = null }
            "delete" -> {
                val list = ids(call).distinct().take(3000)
                if (list.isEmpty()) { result.success(mapOf("deleted" to LongArray(0), "bytes" to 0L)); return }
                if (Build.VERSION.SDK_INT < 30) {
                    result.error("old", "Android 11 or newer is needed to delete from the app", null)
                    return
                }
                deleteResult?.success(mapOf("deleted" to LongArray(0), "bytes" to 0L))
                deleteResult = result
                deleteIds = list
                io.execute {
                    // Sizes are read before the photos go, for the "space freed" counter.
                    val sizes = list.associateWith { Library.get(ctx, it)?.size ?: Videos.get(it)?.size ?: 0L }
                    main.post {
                        deleteSizes = sizes
                        try {
                            val pi = MediaStore.createDeleteRequest(contentResolver, list.map { Photos.uri(it) })
                            startIntentSenderForResult(pi.intentSender, 42, null, 0, 0, 0)
                        } catch (e: Throwable) {
                            deleteResult = null
                            result.error("error", e.message ?: e.javaClass.simpleName, null)
                        }
                    }
                }
            }
            "similar" -> bg(result, searchPool) {
                val id = id(call)
                val idx = Scanner.index(ctx)
                val v = idx.vector(id) ?: run {
                    val bmp = Photos.forModel(ctx, id) ?: throw IllegalStateException("unreadable")
                    val buf = ClipModel.newTensorBuffer()
                    ClipModel.fillTensor(bmp, buf)
                    ClipModel.encodeImage(ctx, buf)
                }
                ranked(idx.rank(v, call.argument<Int>("limit") ?: 400, skip = id))
            }
            "copy" -> bg(result) {
                val uri = clipCopy(ctx, id(call))
                main.post {
                    val cm = getSystemService(ClipboardManager::class.java)
                    cm.setPrimaryClip(ClipData.newUri(contentResolver, "photo", uri))
                }
                true
            }
            "saveAndShareImage" -> bg(result) {
                // A picture the app made (the family tree): into the gallery
                // under Pictures/Kinsight, then Android's share sheet.
                val png = call.argument<ByteArray>("png") ?: return@bg false
                val name = (call.argument<String>("name") ?: "kinsight").replace(Regex("[^A-Za-z0-9_-]"), "")
                val values = android.content.ContentValues().apply {
                    put(MediaStore.Images.Media.DISPLAY_NAME, "$name-${System.currentTimeMillis()}.png")
                    put(MediaStore.Images.Media.MIME_TYPE, "image/png")
                    put(MediaStore.Images.Media.RELATIVE_PATH, "Pictures/Kinsight")
                    put(MediaStore.Images.Media.IS_PENDING, 1)
                }
                val uri = contentResolver.insert(MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY), values)
                    ?: return@bg false
                contentResolver.openOutputStream(uri)?.use { it.write(png) } ?: return@bg false
                values.clear()
                values.put(MediaStore.Images.Media.IS_PENDING, 0)
                contentResolver.update(uri, values, null, null)
                main.post {
                    val send = Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_STREAM, uri)
                    send.type = "image/png"
                    send.clipData = ClipData.newRawUri("tree", uri)
                    send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    startActivity(Intent.createChooser(send, null))
                }
                true
            }
            "share" -> {
                val uris = ArrayList(ids(call).take(100).map { Photos.uri(it) })
                if (uris.isEmpty()) { result.success(false); return }
                val send = if (uris.size == 1) {
                    Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_STREAM, uris[0])
                } else {
                    Intent(Intent.ACTION_SEND_MULTIPLE).putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
                }
                send.type = if (ids(call).any { Videos.isVideo(it) }) "*/*" else "image/*"
                send.clipData = ClipData.newRawUri("photos", uris[0]).apply {
                    for (u in uris.drop(1)) addItem(ClipData.Item(u))
                }
                send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                startActivity(Intent.createChooser(send, null))
                result.success(true)
            }
            "open" -> {
                val view = Intent(Intent.ACTION_VIEW)
                    .setDataAndType(Photos.uri(id(call)), if (Videos.isVideo(id(call))) "video/*" else "image/*")
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                try { startActivity(view); result.success(true) }
                catch (e: ActivityNotFoundException) { result.success(false) }
            }
            "backupSave" -> {
                // The user chooses where the file goes (Drive, the phone, ...).
                backupResult?.success(mapOf("cancelled" to true))
                backupResult = result
                val day = java.text.SimpleDateFormat("yyyy-MM-dd", java.util.Locale.US).format(java.util.Date())
                val pick = Intent(Intent.ACTION_CREATE_DOCUMENT)
                    .addCategory(Intent.CATEGORY_OPENABLE)
                    .setType("application/zip")
                    .putExtra(Intent.EXTRA_TITLE, "kinsight-backup-$day.zip")
                try { startActivityForResult(pick, 45) } catch (e: ActivityNotFoundException) {
                    backupResult = null
                    result.success(mapOf("error" to "אין בטלפון אפליקציה לשמירת קבצים"))
                }
            }
            "backupRestore" -> {
                backupResult?.success(mapOf("cancelled" to true))
                backupResult = result
                val pick = Intent(Intent.ACTION_OPEN_DOCUMENT)
                    .addCategory(Intent.CATEGORY_OPENABLE)
                    .setType("*/*")
                    .putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("application/zip", "application/octet-stream", "application/x-zip-compressed"))
                try { startActivityForResult(pick, 46) } catch (e: ActivityNotFoundException) {
                    backupResult = null
                    result.success(mapOf("error" to "אין בטלפון אפליקציה לבחירת קבצים"))
                }
            }
            "getPref" -> result.success(
                getSharedPreferences("prefs", MODE_PRIVATE).getString(call.argument<String>("key"), null)
            )
            "setPref" -> {
                getSharedPreferences("prefs", MODE_PRIVATE).edit()
                    .putString(call.argument<String>("key"), call.argument<String>("value")).apply()
                result.success(true)
            }
            "version" -> result.success(
                packageManager.getPackageInfo(packageName, 0).versionName ?: ""
            )
            else -> result.notImplemented()
        }
    }

    /**
     * Copies the photo to the app's cache so the app it is pasted into can read
     * it. Formats other apps rarely accept (HEIC and the like) become JPEG.
     */
    private fun clipCopy(ctx: Context, id: Long): Uri {
        val dir = File(ctx.cacheDir, "clip").apply { mkdirs() }
        dir.listFiles()?.forEach { it.delete() }
        val mime = Photos.mime(ctx, id) ?: ""
        val ext = when (mime) {
            "image/jpeg" -> "jpg"; "image/png" -> "png"; "image/webp" -> "webp"; "image/gif" -> "gif"
            else -> null
        }
        val file: File
        if (ext != null) {
            file = File(dir, "photo-$id.$ext")
            ctx.contentResolver.openInputStream(Photos.uri(id))!!.use { input ->
                file.outputStream().use { input.copyTo(it) }
            }
        } else {
            file = File(dir, "photo-$id.jpg")
            val bmp = Photos.decode(ctx, id, 4096)
            file.outputStream().use { bmp.compress(Bitmap.CompressFormat.JPEG, 92, it) }
        }
        return Uri.parse("content://${ctx.packageName}.clip/${file.name}")
    }

    @Deprecated("Activity result API is not used by Flutter's activity")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == 44) {
            val heard = data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull()
            listenResult?.success(if (resultCode == RESULT_OK) heard ?: "" else "")
            listenResult = null
            return
        }
        if (requestCode == 45 || requestCode == 46) {
            val result = backupResult ?: return
            backupResult = null
            val uri = data?.data
            if (resultCode != RESULT_OK || uri == null) {
                result.success(mapOf("cancelled" to true))
                return
            }
            val ctx = applicationContext
            val version = try { packageManager.getPackageInfo(packageName, 0).versionName ?: "" } catch (_: Exception) { "" }
            io.execute {
                val answer: Map<String, Any?> = try {
                    if (requestCode == 45) Backup.export(ctx, uri, version) else Backup.restore(ctx, uri)
                } catch (e: Backup.Failure) {
                    mapOf("error" to e.message)
                } catch (e: Throwable) {
                    mapOf("error" to if (requestCode == 45) "השמירה נכשלה" else "השחזור נכשל, ושום דבר לא השתנה")
                }
                main.post { result.success(answer) }
            }
            return
        }
        if (requestCode != 42) return
        val result = deleteResult ?: return
        deleteResult = null
        val asked = deleteIds
        val sizes = deleteSizes
        val ctx = applicationContext
        io.execute {
            // Count only what is really gone, whatever the dialog answer was.
            val left = try { Library.existing(ctx, asked) } catch (e: Throwable) { asked.toSet() }
            val gone = asked.filter { it !in left }
            if (gone.isNotEmpty()) try { Library.load(ctx) } catch (_: Throwable) {}
            val bytes = gone.sumOf { sizes[it] ?: 0L }
            main.post {
                result.success(mapOf("deleted" to gone.toLongArray(), "bytes" to bytes, "ok" to (resultCode == RESULT_OK)))
            }
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 41) {
            permissionResult?.success(access())
            permissionResult = null
        }
        if (requestCode == 43) {
            locationResult?.success(Scanner.locationAllowed(applicationContext))
            locationResult = null
        }
        if (requestCode == 45) {
            videoResult?.success(Videos.allowed(applicationContext))
            videoResult = null
        }
    }
}
