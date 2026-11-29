package io.github.chunyen627afk.watch7bridge

import android.Manifest
import android.app.*
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.IBinder
import android.os.Looper

class WorkoutGpsService : Service(), LocationListener {
    private lateinit var gps: LocationManager
    private val routes get() = WorkoutRoutes.get(this)
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        gps = getSystemService(LocationManager::class.java)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == STOP) { finish(false); return START_NOT_STICKY }
        val kind = intent?.getStringExtra("kind")
        if (kind !in WorkoutRoutes.kinds || checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (routes.active() != null) return START_NOT_STICKY
        val notifications = getSystemService(NotificationManager::class.java)
        notifications.createNotificationChannel(NotificationChannel(CHANNEL, "運動 GPS", NotificationManager.IMPORTANCE_LOW))
        val open = PendingIntent.getActivity(this, 0, Intent(this, WorkoutGpsActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val stop = PendingIntent.getService(this, 0, Intent(this, WorkoutGpsService::class.java).setAction(STOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val note = Notification.Builder(this, CHANNEL).setSmallIcon(R.drawable.ic_link)
            .setContentTitle("$kind · 手錶 GPS").setContentText("正在記錄運動").setOngoing(true)
            .setContentIntent(open).addAction(Notification.Action.Builder(null, "結束運動", stop).build()).build()
        try {
            startForeground(8311, note, ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION)
            routes.start(requireNotNull(kind))
            gps.requestLocationUpdates(LocationManager.GPS_PROVIDER, 3000L, 5f, this, Looper.getMainLooper())
        } catch (e: RuntimeException) {
            android.widget.Toast.makeText(this, "無法啟動手錶 GPS，請檢查定位設定", android.widget.Toast.LENGTH_LONG).show()
            finish(true)
        }
        return START_NOT_STICKY
    }

    override fun onLocationChanged(location: Location) { routes.add(location) }

    private fun finish(interrupted: Boolean) {
        gps.removeUpdates(this)
        if (routes.active() != null) {
            routes.finish(interrupted)
            BridgeService.instance?.link?.requestSync()
        }
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }
    override fun onDestroy() {
        gps.removeUpdates(this)
        if (routes.active() != null) routes.finish(true)
        super.onDestroy()
    }
    companion object {
        const val STOP = "workout.stop"
        private const val CHANNEL = "workout_gps"
    }
}
