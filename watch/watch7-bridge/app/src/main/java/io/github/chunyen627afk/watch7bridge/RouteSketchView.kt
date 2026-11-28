package io.github.chunyen627afk.watch7bridge

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.view.View

/**
 * 簡化路線圖：只畫 iPhone 送來的前方路線形狀，使用者在下方、行進方向朝上，下一個轉彎處標一個點。
 * 座標每單位 3 公尺，x 向右、y 向上。沒有地圖資料，所以不會畫出其他岔路。
 */
internal class RouteSketchView(context: Context) : View(context) {

    private var points = IntArray(0)
    private var turn = IntArray(0)
    private val density = resources.displayMetrics.density

    private val routePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.rgb(64, 196, 255)
        style = Paint.Style.STROKE
        strokeWidth = 7 * density
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }
    private val turnPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(255, 196, 0) }
    private val mePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE }

    fun set(points: IntArray, turn: IntArray) {
        this.points = points
        this.turn = turn
        invalidate()
    }

    override fun onDraw(canvas: Canvas) {
        if (points.size < 4) return
        val layout = SketchLayout.fit(points, width.toFloat(), height.toFloat(), 10 * density)
        val path = Path()
        for (i in 0 until points.size / 2) {
            val x = layout.x(points[i * 2])
            val y = layout.y(points[i * 2 + 1])
            if (i == 0) path.moveTo(x, y) else path.lineTo(x, y)
        }
        canvas.drawPath(path, routePaint)
        if (turn.size == 2) canvas.drawCircle(layout.x(turn[0]), layout.y(turn[1]), 7 * density, turnPaint)

        // 使用者：朝上的三角形
        val mx = layout.x(points[0])
        val my = layout.y(points[1])
        val r = 8 * density
        val me = Path().apply {
            moveTo(mx, my - r)
            lineTo(mx - r * 0.8f, my + r * 0.8f)
            lineTo(mx + r * 0.8f, my + r * 0.8f)
            close()
        }
        canvas.drawPath(me, mePaint)
    }
}

/** 把路線座標縮放到畫面內。純計算，可在電腦上測試。 */
class SketchLayout(private val scale: Float, private val offsetX: Float, private val offsetY: Float) {
    fun x(unit: Int): Float = offsetX + unit * scale
    fun y(unit: Int): Float = offsetY - unit * scale

    companion object {
        /** 等比例縮放讓整條路線落在邊界內；路線很短時不放大超過每單位 6 像素。 */
        fun fit(points: IntArray, width: Float, height: Float, margin: Float): SketchLayout {
            var minX = 0; var maxX = 0; var minY = 0; var maxY = 0
            for (i in 0 until points.size / 2) {
                minX = minOf(minX, points[i * 2]); maxX = maxOf(maxX, points[i * 2])
                minY = minOf(minY, points[i * 2 + 1]); maxY = maxOf(maxY, points[i * 2 + 1])
            }
            val spanX = maxOf(1, maxX - minX)
            val spanY = maxOf(1, maxY - minY)
            val scale = minOf((width - 2 * margin) / spanX, (height - 2 * margin) / spanY, 6f)
            val offsetX = (width - spanX * scale) / 2 - minX * scale
            val offsetY = height - (height - spanY * scale) / 2 + minY * scale
            return SketchLayout(scale, offsetX, offsetY)
        }
    }
}
