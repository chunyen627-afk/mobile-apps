package io.github.chunyen627afk.watch7bridge

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import android.util.Base64
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.io.ByteArrayOutputStream

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], manifest = Config.NONE)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class PhotoEdgeRenderingTest {
    private val context: Context get() = RuntimeEnvironment.getApplication()
    private val corners = listOf(56 to 56, 264 to 56, 56 to 264, 264 to 264)

    private fun profile(): JSONObject {
        val photo = Bitmap.createBitmap(480, 480, Bitmap.Config.ARGB_8888)
        photo.eraseColor(Color.DKGRAY)
        val buffer = ByteArrayOutputStream()
        photo.compress(Bitmap.CompressFormat.JPEG, 85, buffer)
        photo.recycle()
        val text = JSONObject().put("x", 0.5).put("y", 0.5).put("size", 0.1)
            .put("rgb", 0xffffff).put("visible", false)
        val layout = JSONObject().put("time", text).put("date", text).put("steps", text)
            .put("hour24", true).put("seconds", false)
        return JSONObject().put("face", "photo").put("top", "none").put("bottom", "none")
            .put("photo", Base64.encodeToString(buffer.toByteArray(), Base64.NO_WRAP))
            .put("photoLayout", layout).put("edges", JSONArray(List(4) { "date" }))
    }

    @Test fun allFourOuterArcsUseTheirOwnColorOnThePhotoLayer() {
        val data = profile()
        val colors = listOf(0xfc9b28, 0x481edc, 0x8dd322, 0xe3257c)
        data.getJSONObject("photoLayout").put("edgeRGB", JSONArray(colors))
        val bitmap = GalleryFace.image(context, data)
        corners.forEachIndexed { index, (x, y) ->
            assertEquals("corner $index", colors[index] or Color.BLACK, bitmap.getPixel(x, y))
        }
    }

    @Test fun legacyPhotoLayoutUsesDefaultColorsAndHidesOnlyTheSelectedCorner() {
        val data = profile()
        val original = GalleryFace.image(context, data)
        data.getJSONArray("edges").put(0, "none")
        val edited = GalleryFace.image(context, data)
        assertFalse(original.getPixel(56, 56) == edited.getPixel(56, 56))
        corners.drop(1).forEach { (x, y) -> assertEquals(Color.WHITE, edited.getPixel(x, y)) }
    }
}
