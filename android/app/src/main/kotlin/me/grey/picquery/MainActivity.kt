package me.grey.picquery

import android.content.Intent
import android.content.ContentUris
import android.os.Build
import android.provider.MediaStore
import android.Manifest.permission
import android.content.pm.PackageManager
import android.graphics.*
import android.net.Uri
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
                db.execSQL("UPDATE photos SET vector=? WHERE uri=?",arrayOf(c.argument<ByteArray>("data")!!,u))
                null
            }
            "rank" -> rank(c.arguments as ByteArray)
            "preview" -> {
                val bmp=decode(c.argument<String>("uri")!!,c.argument<Int>("size")!!,false)
                try { ByteArrayOutputStream().use { bmp.compress(Bitmap.CompressFormat.JPEG,88,it);it.toByteArray() } }
                finally {bmp.recycle()}
            }
            else -> error("unknown")
        }
    }
    private fun scan(root:Uri):List<Any> {
        prefs.edit().putBoolean("pending",true).commit()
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
    private fun rank(q:ByteArray):List<Any> {
        val a=ByteBuffer.wrap(q).order(ByteOrder.LITTLE_ENDIAN).asFloatBuffer()
        val scores=ArrayList<Pair<String,Float>>()
        db.rawQuery("SELECT uri,vector FROM photos WHERE vector IS NOT NULL",null).use {
            while(it.moveToNext()){
                val b=ByteBuffer.wrap(it.getBlob(1)).order(ByteOrder.LITTLE_ENDIAN).asFloatBuffer()
                var score=0f
                for(i in 0 until 512)score+=a[i]*b[i]
                scores.add(it.getString(0) to score)
            }
        }
        scores.sortByDescending { it.second }
        val threshold=max(.27f,(scores.firstOrNull()?.second ?: 0f)-.012f)
        return listOf(scores.count { it.second>=threshold },scores.map {it.first})
    }
    override fun onDestroy() {
        if(client.isInitialized()) client.value.close()
        worker.execute {db.close()}
        worker.shutdown()
        super.onDestroy()
    }
}
