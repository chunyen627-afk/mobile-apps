package io.github.chunyen627afk.watch7bridge

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.location.LocationManager
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.View
import android.widget.*
import java.util.Locale

class WorkoutGpsActivity : Activity() {
    private lateinit var status: TextView
    private lateinit var controls: LinearLayout
    private lateinit var end: Button
    private var pending: String? = null
    private val handler = Handler(Looper.getMainLooper())
    private val refresh = object : Runnable {
        override fun run() { render(); handler.postDelayed(this, 1500) }
    }

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        pending = state?.getString("kind")
        val pad = (resources.displayMetrics.density * 26).toInt()
        val body = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(pad,pad,pad,pad)
        }
        status = TextView(this).apply { textSize = 15f; gravity = Gravity.CENTER }
        body.addView(status)
        controls = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        body.addView(controls)
        for (kind in WorkoutRoutes.kinds) controls.addView(Button(this).apply {
            text = "開始$kind"
            setOnClickListener { begin(kind) }
        })
        end = Button(this).apply {
            text = "結束運動"
            setOnClickListener { startService(Intent(this@WorkoutGpsActivity, WorkoutGpsService::class.java).setAction(WorkoutGpsService.STOP)) }
        }
        body.addView(end)
        setContentView(ScrollView(this).apply { addView(body) })
    }
    private fun begin(kind: String) {
        if (checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED) {
            pending = kind
            requestPermissions(arrayOf(Manifest.permission.ACCESS_COARSE_LOCATION, Manifest.permission.ACCESS_FINE_LOCATION), 1)
            return
        }
        if (!getSystemService(LocationManager::class.java).isProviderEnabled(LocationManager.GPS_PROVIDER)) {
            Toast.makeText(this, "請先開啟手錶定位，再開始運動", Toast.LENGTH_LONG).show()
            return
        }
        startForegroundService(Intent(this, WorkoutGpsService::class.java).putExtra("kind",kind))
    }
    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, grants: IntArray) {
        super.onRequestPermissionsResult(code,permissions,grants)
        val kind = pending
        pending = null
        if (code == 1 && kind != null) {
            if (checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED) begin(kind)
            else Toast.makeText(this,"記錄路線需要手錶的精確位置權限", Toast.LENGTH_LONG).show()
        }
    }
    override fun onSaveInstanceState(outState: Bundle) { super.onSaveInstanceState(outState); outState.putString("kind", pending) }
    override fun onResume() { super.onResume(); refresh.run() }
    override fun onPause() { handler.removeCallbacks(refresh); super.onPause() }

    private fun render() {
        val current = WorkoutRoutes.get(this).active()
        controls.visibility = if (current == null) View.VISIBLE else View.GONE
        end.visibility = if (current == null) View.GONE else View.VISIBLE
        status.text = if (current == null) "運動 GPS\n選擇活動開始記錄" else {
            val minutes = ((System.currentTimeMillis()-current.start)/60_000).coerceAtLeast(0)
            val distance = String.format(Locale.TAIWAN,"%.2f",current.meters/1000)
            val signal = if (current.count == 0) "等待手錶定位" else "已記 " + current.count + " 個定位點"
            current.kind + "　$minutes 分鐘\n$distance 公里\n$signal"
        }
    }
}
