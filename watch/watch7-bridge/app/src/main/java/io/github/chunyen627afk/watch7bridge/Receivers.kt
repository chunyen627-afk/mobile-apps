package io.github.chunyen627afk.watch7bridge

import android.app.ForegroundServiceStartNotAllowedException
import android.bluetooth.BluetoothDevice
import android.util.Log
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** 開機或 App 更新後自動啟動連線服務。 */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (BridgeService.instance != null || !BridgeService.hasPermissions(context)) return
        when (intent.action) {
            BluetoothDevice.ACTION_ACL_CONNECTED -> {
                val device = intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE, BluetoothDevice::class.java) ?: return
                if (!LinkManager.isLinkedPhone(context, device)) return
            }
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED -> Unit
            else -> return
        }
        try {
            BridgeService.start(context)
            Log.i("Watch7Bridge", "bridge start requested: ${intent.action}")
        } catch (e: ForegroundServiceStartNotAllowedException) {
            Log.w("Watch7Bridge", "system deferred bridge start: ${intent.action}")
        }
    }
}

/** 通知上的按鈕與滑掉通知：把動作傳回 iPhone。 */
class ActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.getBooleanExtra(FindAlert.EXTRA_STOP_FIND, false)) {
            BridgeService.instance?.findAlert?.stop()
            return
        }
        val uid = intent.getLongExtra(BridgeService.EXTRA_UID, 0)
        val positive = intent.getBooleanExtra(BridgeService.EXTRA_POSITIVE, false)
        BridgeService.instance?.link?.performAction(uid, positive)
    }
}
