package io.github.chunyen627afk.watch7bridge

import android.content.ComponentName
import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.database.Cursor
import android.graphics.*
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.BatteryManager
import android.os.Bundle
import android.util.AtomicFile
import android.util.Base64
import androidx.wear.watchface.complications.data.*
import androidx.wear.watchface.complications.datasource.*
import org.json.JSONObject
import java.io.File
import java.time.LocalDate
import java.util.UUID
import kotlin.math.*

internal object GalleryFace {
    val uri: Uri = Uri.parse("content://io.github.chunyen627afk.watch7bridge.gallery/current")
    private val fields = setOf("none","date","battery","steps","weather")
    private val edgeFields = fields + "heart"
    private val edgeAngles = listOf(225f, 315f, 135f, 45f)
    private val faces = (0..5).map { "tour$it" }.toSet() + setOf("day","sport","photo")
    private fun file(c: Context) = AtomicFile(File(c.filesDir,"face-profile.json"))
    @Synchronized fun current(c: Context): JSONObject? = try {
        JSONObject(file(c).openRead().bufferedReader().use { it.readText() })
    } catch (_: java.io.FileNotFoundException) { null }

    fun apply(c: Context, data: JSONObject): Boolean {
        val key = data.optString("face")
        if (key !in faces || data.opt("smooth") !is Boolean || data.optString("top") !in fields || data.optString("bottom") !in fields) return false
        UUID.fromString(data.getString("request"))
        if (data.has("tickEnabled") || data.has("tickVolume")) {
            val volume = data.opt("tickVolume") as? Int ?: return false
            if (data.opt("tickEnabled") !is Boolean || volume !in 0..100) return false
        }
        if (data.has("edges")) {
            val entries = data.optJSONArray("edges") ?: return false
            if (entries.length() != 4 || (0 until 4).any { entries.optString(it) !in edgeFields }) return false
            if (data.optInt("stepGoal", 8000) !in 1..100000) return false
        }
        if (data.has("photoLayout")) {
            require(key == "photo")
            PhotoLayout(data.getJSONObject("photoLayout"))
            // Older renderers silently ignore layout coordinates. Keep the previous
            // profile intact until both the selected display modes support the editor.
            require(c.packageManager.getPackageInfo("tw.royaloak.tourbillon", 0).longVersionCode >= 5)
            if (data.getBoolean("smooth")) {
                require(c.packageManager.getPackageInfo("tw.royaloak.viewer", 0).longVersionCode >= 24)
            }
        }
        if (key == "photo") {
            val encoded = data.getString("photo")
            require(encoded.length <= 128000)
            val bytes = Base64.decode(encoded,Base64.DEFAULT)
            val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(bytes,0,bytes.size,options)
            require(options.outWidth == 480 && options.outHeight == 480 && options.outMimeType == "image/jpeg")
            requireNotNull(BitmapFactory.decodeByteArray(bytes,0,bytes.size)).recycle()
        } else { data.remove("photo") }
        synchronized(this) {
            val target = file(c)
            val stream = target.startWrite()
            try { stream.write(data.toString().toByteArray()); target.finishWrite(stream) }
            catch (error: Throwable) { target.failWrite(stream); throw error }
        }
        refresh(c)
        return true
    }
    fun refresh(c: Context) {
        c.contentResolver.notifyChange(uri,null)
        ComplicationDataSourceUpdateRequester.create(c,ComponentName(c,GalleryComplication::class.java)).requestUpdateAll()
    }

    fun image(c: Context, data: JSONObject): Bitmap {
        val side = 320
        val bitmap = Bitmap.createBitmap(side,side,Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        val key = data.getString("face")
        if (!key.startsWith("tour")) {
            if (key == "photo") {
                val bytes = Base64.decode(data.getString("photo"),Base64.DEFAULT)
                val bg = BitmapFactory.decodeByteArray(bytes,0,bytes.size)
                canvas.drawBitmap(bg,null,Rect(0,0,side,side),paint)
                bg.recycle()
                canvas.drawColor(0x40000000)
            } else {
                val start = if (key == "sport") 0xff4c622c.toInt() else 0xff225b60.toInt()
                paint.shader = LinearGradient(0f,0f,0f,320f,start,0xff10171a.toInt(),Shader.TileMode.CLAMP)
                canvas.drawRect(0f,0f,320f,320f,paint)
                paint.shader = null
            }
            paint.color=Color.LTGRAY; paint.strokeWidth=3f
            repeat(12) { n ->
                val a=n*Math.PI/6
                canvas.drawLine(160f+sin(a).toFloat()*137,160f-cos(a).toFloat()*137,
                    160f+sin(a).toFloat()*149,160f-cos(a).toFloat()*149,paint)
            }
        }
        val bridge=BridgeService.instance
        val layout = data.optJSONObject("photoLayout")?.let(::PhotoLayout)
        fun value(field:String): String? = when(field) {
            "date" -> LocalDate.now().let { "${it.monthValue}/${it.dayOfMonth}" }
            "battery" -> {
                val level=c.getSystemService(BatteryManager::class.java).getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)
                if (level in 0..100) "$level%" else "電量 —"
            }
            "steps" -> bridge?.steps?.today?.takeIf { it >= 0 }?.let { "$it 步" } ?: "步數 —"
            "weather" -> bridge?.weatherText?.takeIf { it.isNotBlank() }?.lineSequence()?.firstOrNull()?.substringAfter(" ")?.take(14) ?: "天氣 —"
            else -> null
        }
        paint.typeface=Typeface.create("sans-serif-medium",Typeface.NORMAL)
        paint.textSize=19f; paint.textAlign=Paint.Align.CENTER
        if (layout == null) {
            for ((name,y) in listOf("top" to 86f,"bottom" to 259f)) {
                val text=value(data.getString(name)) ?: continue
                val half=paint.measureText(text)/2+8
                paint.color=0xb3000000.toInt()
                canvas.drawRoundRect(160-half,y-13,160+half,y+13,10f,10f,paint)
                paint.color=Color.WHITE
                canvas.drawText(text,160f,y-(paint.ascent()+paint.descent())/2,paint)
            }
        }
        val edges = data.optJSONArray("edges")
        if (edges != null) {
            for ((index, angle) in edgeAngles.withIndex()) {
                val field = edges.optString(index)
                if (field == "none") continue
                val freshHeart = HealthMonitor.hasPermission(c) && HealthMonitor.lastBpm > 0 &&
                    System.currentTimeMillis() - HealthMonitor.lastAtMs in 0..900_000
                val label = when (field) {
                    "heart" -> if (freshHeart) "♥ ${HealthMonitor.lastBpm}" else "♥ —"
                    "weather" -> Regex("""-?\d+°""").find(value(field).orEmpty())?.value ?: "天氣 —"
                    else -> value(field) ?: continue
                }
                val fraction = when (field) {
                    "battery" -> (label.removeSuffix("%").toFloatOrNull() ?: 0f) / 100f
                    "steps" -> (bridge?.steps?.today ?: 0).toFloat() / data.optInt("stepGoal",8000)
                    else -> 1f
                }.coerceIn(0f,1f)
                val custom = layout?.edgeColors?.getOrNull(index)?.let { it or Color.BLACK }
                val color = custom ?: when(field) {
                    "battery" -> 0xff50d983.toInt()
                    "steps" -> 0xff56cee2.toInt()
                    "heart" -> 0xffff7a95.toInt()
                    "weather" -> 0xffffcd67.toInt()
                    else -> Color.WHITE
                }
                paint.style = Paint.Style.STROKE
                paint.strokeCap = Paint.Cap.ROUND
                paint.strokeWidth = 13.5f
                paint.color = 0xd9000000.toInt()
                canvas.drawArc(13f,13f,307f,307f,angle-27f,54f,false,paint)
                paint.color = color
                paint.strokeWidth = 3.8f
                if (fraction > 0) canvas.drawArc(13f,13f,307f,307f,angle-27f,54f*fraction,false,paint)
                val radians = Math.toRadians(angle.toDouble())
                val x = 160f + 128f * cos(radians).toFloat()
                val y = 160f + 128f * sin(radians).toFloat()
                paint.style = Paint.Style.FILL
                paint.textSize = 14f
                val halfWidth = paint.measureText(label)/2f + 4f
                paint.color = 0xca000000.toInt()
                canvas.drawRoundRect(x-halfWidth,y-10f,x+halfWidth,y+10f,8f,8f,paint)
                paint.color = custom ?: Color.WHITE
                canvas.drawText(label,x,y-(paint.ascent()+paint.descent())/2f,paint)
            }
        }
        layout?.drawFields(canvas, paint, bridge?.steps?.today?.takeIf { it >= 0 })
        return bitmap
    }
}

/** Only the companion renderer may request a private photo or the chosen layout. */
class GalleryProvider: ContentProvider() {
    override fun onCreate() = true
    override fun call(method:String,arg:String?,extras:Bundle?):Bundle {
        if (callingPackage != "tw.royaloak.viewer") throw SecurityException("Unknown renderer")
        require(method=="appearance")
        val ctx=requireNotNull(context)
        val profile=GalleryFace.current(ctx) ?: return Bundle.EMPTY
        return Bundle().apply {
            putString("face",profile.getString("face"))
            putBoolean("smooth",profile.getBoolean("smooth"))
            if (profile.has("tickEnabled") && profile.has("tickVolume")) {
                putString("soundRequest",profile.getString("request"))
                putBoolean("tickEnabled",profile.getBoolean("tickEnabled"))
                putInt("tickVolume",profile.getInt("tickVolume"))
            }
            profile.optJSONObject("photoLayout")?.let { putString("photoLayout", it.toString()) }
            putParcelable("layer",GalleryFace.image(ctx,profile))
        }
    }
    override fun getType(uri:Uri):String?=null
    override fun query(uri:Uri,projection:Array<out String>?,selection:String?,selectionArgs:Array<out String>?,sortOrder:String?):Cursor?=null
    override fun insert(uri:Uri,values:ContentValues?):Uri?=throw UnsupportedOperationException()
    override fun delete(uri:Uri,selection:String?,selectionArgs:Array<out String>?):Int=throw UnsupportedOperationException()
    override fun update(uri:Uri,values:ContentValues?,selection:String?,selectionArgs:Array<out String>?):Int=throw UnsupportedOperationException()
}

class GalleryComplication: ComplicationDataSourceService() {
    override fun getPreviewData(type:ComplicationType):ComplicationData =
        LongTextComplicationData.Builder(PlainComplicationText.Builder("day").build(),PlainComplicationText.Builder("錶盤圖庫").build()).build()
    override fun onComplicationRequest(request:ComplicationRequest,listener:ComplicationRequestListener) {
        val profile=GalleryFace.current(this)
        if (profile==null) { listener.onComplicationData(NoDataComplicationData());return }
        val layout = profile.optJSONObject("photoLayout")?.let(::PhotoLayout)
        val id = PlainComplicationText.Builder(layout?.nativeClock() ?: profile.getString("face")).build()
        val layer=SmallImage.Builder(Icon.createWithBitmap(GalleryFace.image(this,profile)),SmallImageType.PHOTO).build()
        listener.onComplicationData(LongTextComplicationData.Builder(id,PlainComplicationText.Builder("工具箱錶盤").build())
            .setSmallImage(layer).apply {
                layout?.let { setTitle(PlainComplicationText.Builder("layout1").build()) }
            }.build())
    }
}
