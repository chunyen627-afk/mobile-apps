package io.github.chunyen627afk.watch7bridge

import android.app.Instrumentation
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import android.net.Uri
import android.os.SystemClock
import android.util.AtomicFile
import android.util.Base64
import androidx.wear.watchface.complications.datasource.ComplicationDataSourceUpdateRequester
import io.github.chunyen627afk.watch7bridge.ancs.Framing
import io.github.chunyen627afk.watch7bridge.ancs.Reassembler
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.UUID

fun Instrumentation.checkGallery() {
    val ctx=targetContext
    val prior=GalleryFace.current(ctx)
    ctx.startForegroundService(Intent(ctx,BridgeService::class.java))
    repeat(50) { if (BridgeService.instance==null) SystemClock.sleep(100) }
    val bridge=checkNotNull(BridgeService.instance)
    val sample=Bitmap.createBitmap(480,480,Bitmap.Config.ARGB_8888).apply { eraseColor(Color.rgb(120,48,151)) }
    val png=ByteArrayOutputStream().also { sample.compress(Bitmap.CompressFormat.JPEG,80,it) }.toByteArray()
    sample.recycle()
    fun apply(key:String,smooth:Boolean) {
        val profile=JSONObject().put("t","face_apply").put("face",key).put("request",UUID.randomUUID().toString())
            .put("top","date").put("bottom","battery").put("smooth",smooth)
        if(key=="photo")profile.put("photo",Base64.encodeToString(png,Base64.NO_WRAP))
        if(key!="tour0") {
            profile.put("tickEnabled",smooth || key=="day")
            profile.put("tickVolume",if(key=="day") 0 else if(smooth) 72 else 35)
        }
        profile.put("edges",org.json.JSONArray(listOf("battery","steps","weather","heart")))
        profile.put("stepGoal",8000)
        val decoder=Reassembler()
        var assembled:ByteArray?=null
        for (chunk in Framing.split(profile.toString().toByteArray(),20)) decoder.feed(chunk)?.let { assembled=it }
        runOnMainSync { bridge.onSnapshot(String(checkNotNull(assembled),Charsets.UTF_8)) }
        val saved=checkNotNull(GalleryFace.current(ctx))
        check(saved.getString("request")==profile.getString("request") && saved.getBoolean("smooth")==smooth)
        check(saved.opt("tickEnabled")==profile.opt("tickEnabled") && saved.opt("tickVolume")==profile.opt("tickVolume"))
        for (invalid in listOf(-1,101,"50")) {
            val invalidProfile=JSONObject(profile.toString()).put("request",UUID.randomUUID().toString())
                .put("tickEnabled",true).put("tickVolume",invalid)
            check(!GalleryFace.apply(ctx,invalidProfile))
            check(GalleryFace.current(ctx)?.getString("request")==profile.getString("request"))
        }
        val layer=GalleryFace.image(ctx,saved)
        if(key=="photo")check(Color.red(layer.getPixel(20,150)) in 85..95)
        if(key.startsWith("tour")) {
            check(Color.alpha(layer.getPixel(20,150))==0)
            val reply=ctx.contentResolver.call(Uri.parse("content://io.github.chunyen627afk.watchdisplay.maps"),"faceThumbnail",key,null)
            check((reply?.getByteArray("jpeg")?.size ?: 0)>3000)
        }
        check(Color.alpha(layer.getPixel(56,56)) > 0) { "Top left arc not rendered" }
        layer.recycle()
        android.util.Log.i("GallerySmoke","applied $key smooth=$smooth")
    }
    try {
        for (n in 0..5) apply("tour$n",false)
        apply("sport",false)
        apply("day",false)
        SystemClock.sleep(7000)
        apply("photo",false)
        SystemClock.sleep(7000)
        apply("photo",true)
        SystemClock.sleep(8000)
        apply("tour1",true)
        SystemClock.sleep(6000)
    } finally {
        if (prior==null) {
            AtomicFile(File(ctx.filesDir,"face-profile.json")).delete()
            GalleryFace.refresh(ctx)
        } else GalleryFace.apply(ctx,prior)
    }
}
