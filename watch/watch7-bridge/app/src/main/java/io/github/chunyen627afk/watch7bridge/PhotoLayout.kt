package io.github.chunyen627afk.watch7bridge

import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import org.json.JSONObject
import java.time.LocalDate
import java.util.Locale
import kotlin.math.roundToInt

/** Coordinates and type size are fractions of the circular face's diameter. */
internal data class PhotoText(val x: Double, val y: Double, val size: Double, val rgb: Int, val visible: Boolean) {
    companion object {
        fun read(o: JSONObject): PhotoText {
            fun number(key: String, range: ClosedFloatingPointRange<Double>): Double {
                val n = (o.get(key) as Number).toDouble()
                require(n in range)
                return n
            }
            val color = o.get("rgb") as Int
            require(color in 0..0xffffff)
            return PhotoText(number("x", 0.0..1.0), number("y", 0.0..1.0),
                number("size", 0.035..0.32), color, o.get("visible") as Boolean)
        }
    }

    fun draw(canvas: Canvas, paint: Paint, label: String) {
        if (!visible) return
        paint.color = rgb or Color.BLACK
        paint.textAlign = Paint.Align.CENTER
        paint.typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
        paint.textSize = (canvas.width * size).toFloat()
        canvas.drawText(label, (canvas.width * x).toFloat(),
            (canvas.height * y).toFloat() - (paint.ascent() + paint.descent()) / 2, paint)
    }
}

internal class PhotoLayout(val time: PhotoText, val date: PhotoText, val steps: PhotoText,
                           val hour24: Boolean, val seconds: Boolean, val edgeColors: List<Int?> = emptyList()) {
    constructor(o: JSONObject) : this(PhotoText.read(o.getJSONObject("time")),
        PhotoText.read(o.getJSONObject("date")), PhotoText.read(o.getJSONObject("steps")),
        o.get("hour24") as Boolean, o.get("seconds") as Boolean, readEdgeColors(o))

    companion object {
        private fun readEdgeColors(o: JSONObject): List<Int?> {
            if (!o.has("edgeRGB")) return emptyList()
            val colors = o.getJSONArray("edgeRGB")
            require(colors.length() == 4)
            return List(colors.length()) { i ->
                if (colors.isNull(i)) null else (colors.get(i) as Int).also { require(it in 0..0xffffff) }
            }
        }
    }

    fun drawFields(canvas: Canvas, paint: Paint, count: Int?) {
        val now = LocalDate.now()
        date.draw(canvas, paint, "${now.monthValue}/${now.dayOfMonth}")
        steps.draw(canvas, paint, count?.let { "$it 步" } ?: "步數 —")
    }

    // WFF 2 can animate opacity but cannot dynamically tint a font. Composite the
    // black, primary, secondary and white corners spanning the requested RGB color.
    // Each field has fixed width so the native clock can read it from its complication.
    fun nativeClock(): String {
        val channels = listOf(4 to (time.rgb shr 16 and 255), 2 to (time.rgb shr 8 and 255),
            1 to (time.rgb and 255)).sortedByDescending { it.second }
        val (a, b, c) = channels
        val weights = IntArray(8)
        weights[0] = 255 - a.second
        weights[a.first] = a.second - b.second
        weights[a.first or b.first] = b.second - c.second
        weights[7] = c.second
        fun digits(n: Int) = String.format(Locale.ROOT, "%03d", n)
        var covered = 0
        val alphas = weights.joinToString("") { weight ->
            covered += weight
            digits(if (weight == 0) 0 else (255.0 * weight / covered).roundToInt())
        }
        val mode = if (!time.visible) 0 else 1 + (if (hour24) 2 else 0) + (if (seconds) 1 else 0)
        return "$mode" + digits((time.x * 480).roundToInt()) + digits((time.y * 480).roundToInt()) +
            digits((time.size * 480).roundToInt()) + alphas
    }
}
