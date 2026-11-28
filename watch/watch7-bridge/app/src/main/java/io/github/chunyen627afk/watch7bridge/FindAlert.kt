package io.github.chunyen627afk.watch7bridge

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.Ringtone
import android.media.RingtoneManager
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import androidx.core.app.NotificationCompat

/** iPhone 在找這支手錶：響鈴加震動，30 秒後自動停止，也可以在通知上按停止。 */
class FindAlert(private val ctx: Context) {

    private val main = Handler(Looper.getMainLooper())
    private val nm = ctx.getSystemService(NotificationManager::class.java)
    private val vibrator = ctx.getSystemService(Vibrator::class.java)
    private var ringtone: Ringtone? = null
    private val autoStop = Runnable { stop() }

    init {
        nm.createNotificationChannel(
            NotificationChannel(CHANNEL, "尋找手錶", NotificationManager.IMPORTANCE_HIGH),
        )
    }

    fun start() {
        stop()
        vibrator?.vibrate(VibrationEffect.createWaveform(longArrayOf(0, 600, 300), 0))
        ringtone = runCatching {
            RingtoneManager.getRingtone(ctx, RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM))?.apply {
                audioAttributes = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
                isLooping = true
                play()
            }
        }.getOrNull()
        val stopIntent = PendingIntent.getBroadcast(
            ctx, 9001,
            Intent(ctx, ActionReceiver::class.java).putExtra(EXTRA_STOP_FIND, true),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        nm.notify(
            ID,
            NotificationCompat.Builder(ctx, CHANNEL)
                .setSmallIcon(R.drawable.ic_link)
                .setContentTitle("iPhone 正在找這支手錶")
                .setContentText("點「停止」結束響鈴")
                .setOngoing(true)
                .setCategory(NotificationCompat.CATEGORY_ALARM)
                .setPriority(NotificationCompat.PRIORITY_MAX)
                .addAction(0, "停止", stopIntent)
                .setContentIntent(stopIntent)
                .build(),
        )
        main.postDelayed(autoStop, DURATION_MS)
    }

    fun stop() {
        main.removeCallbacks(autoStop)
        vibrator?.cancel()
        runCatching { ringtone?.stop() }
        ringtone = null
        nm.cancel(ID)
    }

    companion object {
        const val EXTRA_STOP_FIND = "stop_find"
        private const val CHANNEL = "find"
        private const val ID = 4
        private const val DURATION_MS = 30_000L
    }
}
