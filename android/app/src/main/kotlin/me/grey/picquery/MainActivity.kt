package me.grey.picquery

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Intent
import android.database.Cursor
import android.content.ContentUris
import android.os.Build
import android.provider.MediaStore
import android.Manifest.permission
import android.content.pm.PackageManager
import android.graphics.*
import android.net.Uri
import android.util.Size
import android.view.WindowManager
import android.provider.DocumentsContract as DC
import android.provider.DocumentsContract.Document as D
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.*
import com.google.mlkit.nl.translate.*
import com.google.mlkit.common.model.RemoteModelManager
import java.io.*
import java.nio.*
import java.util.concurrent.Executors
import kotlin.math.*

class MainActivity : FlutterActivity() {
    private val worker = Executors.newSingleThreadExecutor()
    // Thumbnails and searches run beside the scan so the grid stays smooth.
    private val thumbs = Executors.newFixedThreadPool(3)
    private val searcher = Executors.newSingleThreadExecutor()
    private val ui by lazy { getSharedPreferences("ui", MODE_PRIVATE) }
    // In-memory copy of the vectors, so a search does not read every row again.
    private val cacheLock = Any()
    private var cache: LinkedHashMap<String, FloatArray>? = null
    private val prefs by lazy { getSharedPreferences("local", MODE_PRIVATE) }
    private val db by lazy {
        openOrCreateDatabase("clips", MODE_PRIVATE, null).apply {
            execSQL("CREATE TABLE IF NOT EXISTS photos(uri TEXT PRIMARY KEY,stamp TEXT,vector BLOB)")
        }
    }
    private val read = Intent.FLAG_GRANT_READ_URI_PERMISSION
    private var picker: MethodChannel.Result? = null
    @Volatile private var cancelled = false
    private val model = TranslateRemoteModel.Builder(TranslateLanguage.HEBREW).build()
    private val client = lazy {
        Translation.getClient(TranslatorOptions.Builder()
            .setSourceLanguage(TranslateLanguage.HEBREW)
            .setTargetLanguage(TranslateLanguage.ENGLISH).build())
    }
    private val gallery = MediaStore.Images.Media.EXTERNAL_CONTENT_URI
    private val fullRead get() = if (Build.VERSION.SDK_INT >= 33)
        permission.READ_MEDIA_IMAGES else permission.READ_EXTERNAL_STORAGE
    private fun granted(name:String) = checkSelfPermission(name)==PackageManager.PERMISSION_GRANTED
    private fun partial() = Build.VERSION.SDK_INT >= 34 && !granted(fullRead) &&
        granted(permission.READ_MEDIA_VISUAL_USER_SELECTED)
    private var accessResult:MethodChannel.Result?=null

    private fun selectSource(uri:Uri,r:MethodChannel.Result) {
        worker.execute {
            try {
                val old=prefs.getString("tree",null)
                if(old!=uri.toString()){
                    db.delete("photos",null,null)
                    prefs.edit().clear().putBoolean("asked",true).putString("tree",uri.toString()).commit()
                    if(old!=null && old!=gallery.toString()) runCatching {
                        contentResolver.releasePersistableUriPermission(Uri.parse(old),read)
                    }
                }
                r.success(true)
            } catch(e:Exception){r.error("io","io",null)}
        }
    }
    private fun askGallery(first:Boolean,r:MethodChannel.Result) {
        if(first && prefs.getBoolean("asked",false))return r.success(false)
        if(granted(fullRead) || (first && partial()))return selectSource(gallery,r)
        if(accessResult!=null)return r.error("busy","busy",null)
        prefs.edit().putBoolean("asked",true).apply()
        accessResult=r
        val permissions=if(Build.VERSION.SDK_INT>=34)
            arrayOf(fullRead,permission.READ_MEDIA_VISUAL_USER_SELECTED) else arrayOf(fullRead)
        requestPermissions(permissions,912)
    }
    override fun onRequestPermissionsResult(code:Int,permissions:Array<out String>,results:IntArray) {
        if(code!=912)return super.onRequestPermissionsResult(code,permissions,results)
        val r=accessResult ?: return
        accessResult=null
        if(granted(fullRead)||partial())selectSource(gallery,r) else r.success(false)
    }
    private fun tree(): Uri {
        val uri = Uri.parse(prefs.getString("tree", "")!!)
        if(uri==gallery){
            if(!granted(fullRead) && !partial())throw SecurityException()
            return uri
        }
        if (!contentResolver.persistedUriPermissions.any { it.uri == uri && it.isReadPermission })
            throw SecurityException()
        return uri
    }
    override fun onActivityResult(requestCode:Int, resultCode:Int, data:Intent?) {
        if(requestCode!=911) return super.onActivityResult(requestCode,resultCode,data)
        val r=picker ?: return
        picker=null
        val uri=data?.data
        if(resultCode!=RESULT_OK || uri==null) return r.success(null)
        if(uri.authority!="com.android.externalstorage.documents")
            return r.error("local","local",null)
        try {
            contentResolver.takePersistableUriPermission(uri,read)
            selectSource(uri,r)
        } catch(e:Exception){r.error("permission","permission",null)}
    }
    override fun configureFlutterEngine(engine:FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger,"local").setMethodCallHandler { call,r ->
            try {
                when(call.method){
                    "gallery" -> askGallery(call.arguments==true,r)
                    "settings" -> {
                        startActivity(Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.parse("package:$packageName")))
                        r.success(null)
                    }
                    "pick" -> {
                        picker=r
                        startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
                            .putExtra(Intent.EXTRA_LOCAL_ONLY,true)
                            .addFlags(read or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION),911)
                    }
                    "cancel" -> {cancelled=true;r.success(null)}
                    "ready" -> RemoteModelManager.getInstance().isModelDownloaded(model)
                        .addOnSuccessListener {r.success(it)}.addOnFailureListener {r.error("model","model",null)}
                    "download" -> client.value.downloadModelIfNeeded()
                        .addOnSuccessListener {r.success(true)}.addOnFailureListener {r.error("model","model",null)}
                    "translate" -> client.value.translate(call.arguments as String)
                        .addOnSuccessListener {r.success(it)}.addOnFailureListener {r.error("model","model",null)}
                    "awake" -> {
                        if(call.arguments==true) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        r.success(null)
                    }
                    "pref" -> {
                        val key=call.argument<String>("key")!!
                        if(call.hasArgument("value")) ui.edit().putString(key,call.argument<String>("value")).apply()
                        r.success(ui.getString(key,null))
                    }
                    "share","open" -> {
                        val uri=Uri.parse(call.arguments as String)
                        val intent=if(call.method=="share")
                            Intent.createChooser(Intent(Intent.ACTION_SEND).setType("image/*")
                                .putExtra(Intent.EXTRA_STREAM,uri).addFlags(read),null)
                        else Intent(Intent.ACTION_VIEW).setDataAndType(uri,"image/*").addFlags(read)
                        startActivity(intent.addFlags(read))
                        r.success(true)
                    }
                    "shareMany" -> {
                        val uris=ArrayList((call.arguments as List<*>).map { Uri.parse(it as String) })
                        val send=Intent(Intent.ACTION_SEND_MULTIPLE).setType("image/*")
                            .putParcelableArrayListExtra(Intent.EXTRA_STREAM,uris).addFlags(read)
                        send.clipData=ClipData.newRawUri(null,uris[0]).apply {
                            uris.drop(1).forEach { addItem(ClipData.Item(it)) }
                        }
                        startActivity(Intent.createChooser(send,null).addFlags(read))
                        r.success(true)
                    }
                    "copy","details" -> thumbs.execute {
                        try {
                            val u=call.arguments as String
                            if(call.method=="details") r.success(details(u))
                            else {
                                val clip=copy(u)
                                runOnUiThread {
                                    try {
                                        getSystemService(ClipboardManager::class.java)
                                            .setPrimaryClip(ClipData.newUri(contentResolver,"PhotoSearch",clip))
                                        r.success(true)
                                    } catch(e:Exception){r.error("io","io",null)}
                                }
                            }
                        }
                        catch(e:SecurityException){r.error("permission","permission",null)}
                        catch(e:Exception){r.error("io","io",null)}
                        catch(e:OutOfMemoryError){r.error("memory","memory",null)}
                    }
                    "vector" -> searcher.execute {
                        try {
                            db.rawQuery("SELECT vector FROM photos WHERE uri=?",arrayOf(call.arguments as String)).use {
                                r.success(if(it.moveToFirst() && !it.isNull(0)) it.getBlob(0) else null)
                            }
                        } catch(e:Exception){r.error("io","io",null)}
                    }
                    "preview" -> thumbs.execute {
                        try { r.success(preview(call.argument<String>("uri")!!,call.argument<Int>("size")!!)) }
                        catch(e:SecurityException){r.error("permission","permission",null)}
                        catch(e:Exception){r.error("io","io",null)}
                        catch(e:OutOfMemoryError){r.error("memory","memory",null)}
                    }
                    "rank","recent" -> searcher.execute {
                        try { r.success(if(call.method=="rank") rank(call.arguments as ByteArray) else recent()) }
                        catch(e:SecurityException){r.error("permission","permission",null)}
                        catch(e:Exception){r.error("io","io",null)}
                        catch(e:OutOfMemoryError){r.error("memory","memory",null)}
                    }
                    else -> {
                        if(call.method=="scan") cancelled=false
                        worker.execute {
                            try { r.success(work(call)) }
                            catch(e:SecurityException){r.error("permission","permission",null)}
                            catch(e:Exception){r.error("io","io",null)}
                            catch(e:OutOfMemoryError){r.error("memory","memory",null)}
                        }
                    }
                }
            } catch(e:Exception){r.error("failed","failed",null)}
        }
    }
    private fun work(c:MethodCall):Any? {
        if(c.method=="info" && !prefs.contains("tree"))return null
        val root=tree()
        return when(c.method){
            "info" -> listOf(if(root==gallery) (if(partial()) "תמונות שנבחרו" else "כל התמונות") else DC.getTreeDocumentId(root).substringAfterLast('/').substringAfterLast(':'),
                prefs.getString("status",""),prefs.getBoolean("pending",true),root==gallery,root==gallery && partial())
            "models" -> listOf("text","vision").map { name ->
                val f=File(noBackupFilesDir,"$name.onnx")
                if(!f.exists()){
                    val tmp=File(noBackupFilesDir,"$name.tmp")
                    assets.open("flutter_assets/assets/models/$name.onnx").use { input ->
                        tmp.outputStream().use { input.copyTo(it) }
                    }
                    check(tmp.renameTo(f))
                }
                f.path
            }
            "scan" -> scan(root)
            "status" -> prefs.edit().putString("status",c.argument<String>("text"))
                .putBoolean("pending",c.argument<Boolean>("pending")!!).commit()
            "tensor" -> tensor(c.arguments as String)
            "save" -> {
                val u=c.argument<String>("uri")!!
                val data=c.argument<ByteArray>("data")!!
                db.execSQL("UPDATE photos SET vector=? WHERE uri=?",arrayOf(data,u))
                synchronized(cacheLock){ cache?.put(u,floats(data)) }
                null
            }
            else -> error("unknown")
        }
    }
    private fun scan(root:Uri):List<Any> {
        prefs.edit().putBoolean("pending",true).commit()
        synchronized(cacheLock){ cache=null }
        val pending=ArrayList<String>()
        val seen=HashSet<String>()
        val dirs=java.util.ArrayDeque<String>()
        if(root!=gallery)dirs.add(DC.getTreeDocumentId(root))
        var skipped=0
        db.beginTransaction()
        try {
            db.execSQL("CREATE TEMP TABLE IF NOT EXISTS seen(uri TEXT PRIMARY KEY)")
            db.execSQL("DELETE FROM seen")
            fun remember(u:String,stamp:String){
                db.execSQL("INSERT OR IGNORE INTO seen VALUES(?)",arrayOf(u))
                db.execSQL("INSERT OR IGNORE INTO photos VALUES(?,?,NULL)",arrayOf(u,stamp))
                db.execSQL("UPDATE photos SET stamp=?, vector=NULL WHERE uri=? AND stamp<>?",arrayOf(stamp,u,stamp))
            }
            if(root==gallery){
                val columns=arrayOf("_id","date_modified","_size")
                checkNotNull(contentResolver.query(gallery,columns,null,null,"date_modified DESC")).use { rows ->
                    while(rows.moveToNext()){
                        if(cancelled)return emptyList()
                        val uri=ContentUris.withAppendedId(gallery,rows.getLong(0))
                        remember(uri.toString(),"${rows.getLong(1)}:${rows.getLong(2)}")
                    }
                }
                tree()
            }
            while(dirs.isNotEmpty()){
                if(cancelled)return emptyList()
                val id=dirs.removeFirst()
                if(!seen.add(id))continue
                val children=DC.buildChildDocumentsUriUsingTree(root,id)
                try {
                    checkNotNull(contentResolver.query(children,arrayOf(D.COLUMN_DOCUMENT_ID,D.COLUMN_MIME_TYPE,
                        D.COLUMN_LAST_MODIFIED,D.COLUMN_SIZE),null,null,null)).use { rows ->
                        check(!rows.extras.getBoolean(DC.EXTRA_LOADING,false))
                        while(rows.moveToNext()){
                            if(cancelled)return emptyList()
                            val child=rows.getString(0)
                            val mime=rows.getString(1) ?: continue
                            if(mime==D.MIME_TYPE_DIR){dirs.add(child);continue}
                            if(!mime.startsWith("image/"))continue
                            val u=DC.buildDocumentUriUsingTree(root,child).toString()
                            val stamp="${rows.getLong(2)}:${rows.getLong(3)}"
                            remember(u,stamp)
                        }
                    }
                } catch(e:SecurityException){if(id==DC.getTreeDocumentId(root))throw e else skipped++}
            }
            db.execSQL("DELETE FROM photos WHERE uri NOT IN (SELECT uri FROM seen)")
            var total=0
            db.rawQuery("SELECT uri,vector IS NULL FROM photos",null).use {
                while(it.moveToNext()){total++;if(it.getInt(1)==1)pending.add(it.getString(0))}
            }
            db.setTransactionSuccessful()
            return listOf(total,pending,skipped)
        } finally {db.endTransaction()}
    }
    private fun decode(u:String,size:Int,crop:Boolean):Bitmap {
        return ImageDecoder.decodeBitmap(ImageDecoder.createSource(contentResolver,Uri.parse(u))) { d,info,_ ->
            val w=info.size.width
            val h=info.size.height
            val scale=size.toDouble()/(if(crop)min(w,h) else max(w,h))
            val x=max(1,(w*scale).roundToInt())
            val y=max(1,(h*scale).roundToInt())
            require(max(x,y)<=8192)
            d.allocator=ImageDecoder.ALLOCATOR_SOFTWARE
            d.setTargetColorSpace(ColorSpace.get(ColorSpace.Named.SRGB))
            d.setTargetSize(x,y)
            if(crop)d.crop=Rect((x-size)/2,(y-size)/2,(x-size)/2+size,(y-size)/2+size)
        }
    }
    private fun tensor(u:String):ByteArray {
        val bmp=decode(u,224,true)
        val pixels=IntArray(224*224)
        try {bmp.getPixels(pixels,0,224,0,0,224,224)} finally {bmp.recycle()}
        val out=ByteBuffer.allocate(pixels.size*12).order(ByteOrder.LITTLE_ENDIAN)
        val mean=floatArrayOf(.48145466f,.4578275f,.40821073f)
        val std=floatArrayOf(.26862954f,.26130258f,.27577711f)
        for(k in 0..2)for(p in pixels)out.putFloat((((p shr (16-8*k)) and 255)/255f-mean[k])/std[k])
        return out.array()
    }
    private fun floats(bytes:ByteArray):FloatArray {
        val out=FloatArray(bytes.size/4)
        ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN).asFloatBuffer().get(out)
        return out
    }
    private fun vectors():Map<String,FloatArray> = synchronized(cacheLock) {
        cache ?: LinkedHashMap<String,FloatArray>().also { map ->
            db.rawQuery("SELECT uri,vector FROM photos WHERE vector IS NOT NULL",null).use {
                while(it.moveToNext()) map[it.getString(0)]=floats(it.getBlob(1))
            }
            cache=map
        }.let { LinkedHashMap(it) }
    }
    // Every scanned photo, best match first, with its score.
    private fun rank(q:ByteArray):List<Any> {
        tree()
        val a=floats(q)
        val all=vectors()
        val uris=arrayOfNulls<String>(all.size)
        val scores=FloatArray(all.size)
        var n=0
        for((u,b) in all){
            var score=0f
            for(i in 0 until min(a.size,b.size))score+=a[i]*b[i]
            uris[n]=u;scores[n]=score;n++
        }
        val order=(0 until n).sortedByDescending { scores[it] }
        val out=ByteBuffer.allocate(n*4).order(ByteOrder.LITTLE_ENDIAN)
        for(i in order)out.putFloat(scores[i])
        return listOf(order.map { uris[it]!! },out.array())
    }
    // Photos in the index, newest first, for the home grid.
    private fun recent():List<String> {
        tree()
        val out=ArrayList<String>()
        db.rawQuery("SELECT uri FROM photos ORDER BY CAST(substr(stamp,1,instr(stamp,':')-1) AS INTEGER) DESC",null).use {
            while(it.moveToNext())out.add(it.getString(0))
        }
        return out
    }
    private fun preview(u:String,size:Int):ByteArray {
        val uri=Uri.parse(u)
        val bmp=if(size<=512 && Build.VERSION.SDK_INT>=29)
            runCatching { contentResolver.loadThumbnail(uri,Size(size,size),null) }.getOrNull()
                ?: decode(u,size,false)
        else decode(u,size,false)
        try { return ByteArrayOutputStream().use {
            bmp.compress(Bitmap.CompressFormat.JPEG,if(size<=512) 82 else 90,it);it.toByteArray() } }
        finally {bmp.recycle()}
    }
    // Copies the photo into cache/clip, served by ClipProvider, and returns its
    // address. Formats other apps may not paste (such as HEIC) become JPEG.
    private fun copy(u:String):Uri {
        val uri=Uri.parse(u)
        val type=contentResolver.getType(uri) ?: "image/jpeg"
        val dir=File(cacheDir,"clip")
        dir.mkdirs()
        dir.listFiles()?.forEach { it.delete() }
        val ext=when(type){"image/png"->"png";"image/webp"->"webp";"image/gif"->"gif";"image/jpeg"->"jpg";else->""}
        val f=File(dir,"photo-${System.currentTimeMillis()}.${ext.ifEmpty { "jpg" }}")
        if(ext.isNotEmpty()) {
            checkNotNull(contentResolver.openInputStream(uri)).use { input -> f.outputStream().use { input.copyTo(it) } }
        } else {
            val bmp=ImageDecoder.decodeBitmap(ImageDecoder.createSource(contentResolver,uri)) { d,info,_ ->
                d.allocator=ImageDecoder.ALLOCATOR_SOFTWARE
                val m=max(info.size.width,info.size.height)
                if(m>4096){
                    val s=4096.0/m
                    d.setTargetSize(max(1,(info.size.width*s).roundToInt()),max(1,(info.size.height*s).roundToInt()))
                }
            }
            try { f.outputStream().use { bmp.compress(Bitmap.CompressFormat.JPEG,92,it) } } finally { bmp.recycle() }
        }
        return Uri.parse("content://$packageName.clip/${f.name}")
    }
    // Name, date, size, dimensions and folder of one photo, for the info sheet.
    @Suppress("DEPRECATION")
    private fun details(u:String):Map<String,Any?> {
        val uri=Uri.parse(u)
        val out=HashMap<String,Any?>()
        fun Cursor.text(c:String)=getColumnIndex(c).let { if(it<0 || isNull(it)) null else getString(it) }
        fun Cursor.number(c:String)=getColumnIndex(c).let { if(it<0 || isNull(it)) null else getLong(it) }
        if(uri.authority==MediaStore.AUTHORITY){
            val columns=arrayListOf(MediaStore.Images.Media.DISPLAY_NAME,MediaStore.Images.Media.SIZE,
                MediaStore.Images.Media.DATE_TAKEN,MediaStore.Images.Media.DATE_MODIFIED,
                MediaStore.Images.Media.WIDTH,MediaStore.Images.Media.HEIGHT,MediaStore.Images.Media.BUCKET_DISPLAY_NAME)
            if(Build.VERSION.SDK_INT>=29) columns.add(MediaStore.Images.Media.RELATIVE_PATH)
            contentResolver.query(uri,columns.toTypedArray(),null,null,null)?.use { c ->
                if(c.moveToFirst()){
                    out["name"]=c.text(MediaStore.Images.Media.DISPLAY_NAME)
                    out["size"]=c.number(MediaStore.Images.Media.SIZE)
                    out["taken"]=c.number(MediaStore.Images.Media.DATE_TAKEN)?.takeIf { it>0 }
                    out["modified"]=c.number(MediaStore.Images.Media.DATE_MODIFIED)?.let { it*1000 }
                    out["width"]=c.number(MediaStore.Images.Media.WIDTH)?.takeIf { it>0 }
                    out["height"]=c.number(MediaStore.Images.Media.HEIGHT)?.takeIf { it>0 }
                    out["folder"]=(if(Build.VERSION.SDK_INT>=29) c.text(MediaStore.Images.Media.RELATIVE_PATH)?.trimEnd('/') else null)
                        ?: c.text(MediaStore.Images.Media.BUCKET_DISPLAY_NAME)
                }
            }
        } else {
            contentResolver.query(uri,arrayOf(D.COLUMN_DISPLAY_NAME,D.COLUMN_SIZE,D.COLUMN_LAST_MODIFIED),null,null,null)?.use { c ->
                if(c.moveToFirst()){
                    out["name"]=c.text(D.COLUMN_DISPLAY_NAME)
                    out["size"]=c.number(D.COLUMN_SIZE)
                    out["modified"]=c.number(D.COLUMN_LAST_MODIFIED)
                }
            }
            out["folder"]=runCatching { DC.getDocumentId(uri).substringAfter(':').substringBeforeLast('/',"") }.getOrNull()
        }
        if(out["width"]==null) runCatching {
            val o=BitmapFactory.Options().apply { inJustDecodeBounds=true }
            contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it,null,o) }
            if(o.outWidth>0){ out["width"]=o.outWidth.toLong(); out["height"]=o.outHeight.toLong() }
        }
        if(out["taken"]==null) runCatching {
            contentResolver.openInputStream(uri)?.use {
                val text=android.media.ExifInterface(it).getAttribute(android.media.ExifInterface.TAG_DATETIME_ORIGINAL)
                if(text!=null) out["taken"]=java.text.SimpleDateFormat("yyyy:MM:dd HH:mm:ss",java.util.Locale.US).parse(text)?.time
            }
        }
        return out
    }
    override fun onDestroy() {
        if(client.isInitialized()) client.value.close()
        thumbs.shutdown()
        searcher.shutdown()
        worker.execute {db.close()}
        worker.shutdown()
        super.onDestroy()
    }
}
