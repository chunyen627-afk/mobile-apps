package io.github.chunyen627afk.watch7bridge

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.IBinder
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import io.github.chunyen627afk.watch7bridge.ancs.Ams
import io.github.chunyen627afk.watch7bridge.ancs.AmsUpdate
import io.github.chunyen627afk.watch7bridge.ancs.Ancs
import io.github.chunyen627afk.watch7bridge.ancs.AncsAttributes
import io.github.chunyen627afk.watch7bridge.ancs.AncsEvent

/** 維持與 iPhone 連線的前景服務，並把 iPhone 的通知轉成手錶通知。 */
class BridgeService : Service(), LinkListener {

    lateinit var link: LinkManager
        private set
    private lateinit var nm: NotificationManager
    private lateinit var mapBanner: MapMessageBanner
    private val phoneAlerts by lazy { PhoneAlertSettings(this) }
    private lateinit var journal: ChargingJournal
    private lateinit var rules: AppRules
    private lateinit var media: MediaBridge

    internal lateinit var tripDisplay: TripDisplay
        private set
    lateinit var steps: StepCounter
        private set
    lateinit var findAlert: FindAlert
        private set
    private val navUids = HashSet<Long>()

    var stateText = "啟動中"
        private set
    var battery = -1
        private set
    var trackTitle = ""
        private set
    var trackArtist = ""
        private set
    var playing = false
        private set
    var companionAvailable = false
        private set
    var weatherText = ""
        private set
    var eventText = ""
        private set
    var lastSnapshotAt = 0L
        private set
    var contactsText = ""
    /** 目前曲目在播放佇列中的位置（從 0 起算）與佇列長度；App 沒提供時為 -1 與 0。 */
    var queueIndex = -1
        private set
    var queueCount = 0
        private set

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        nm = getSystemService(NotificationManager::class.java)
        createChannels()
        mapBanner = MapMessageBanner(this)
        tripDisplay = TripDisplay(this)
        startForeground(
            ID_LINK,
            linkNotification("啟動中"),
            ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE,
        )
        journal = ChargingJournal(this)
        journal.start()
        trimMirroredMessages()
        rules = AppRules(this)
        applyNotificationFilter()
        steps = StepCounter(this)
        steps.start()
        findAlert = FindAlert(this)
        link = LinkManager(this, this)
        link.statusProvider = { watchStatusJson() }
        link.workoutProvider = { WorkoutRoutes.get(this).page()?.toString() }
        link.extraProvider = { HealthMonitor.nextMessage(this) }
        HealthMonitor.register(this)
        media = MediaBridge(this) { link.mediaCommand(it) }
        instance = this
        link.start()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent == null) android.util.Log.i("Watch7Bridge", "system restarted sticky bridge")
        when (intent?.action) {
            ACTION_ANCS -> link.performAction(
                intent.getLongExtra(EXTRA_UID, 0),
                intent.getBooleanExtra(EXTRA_POSITIVE, false),
            )
            ACTION_KICK -> link.kick()
        }
        return START_STICKY
    }

    override fun onDestroy() {
        android.util.Log.i("Watch7Bridge", "bridge service destroyed")
        mapBanner.hide()
        tripDisplay.clear()
        journal.stop()
        steps.stop()
        findAlert.stop()
        link.stop()
        media.release()
        instance = null
        super.onDestroy()
    }

    // ---------------------------------------------------------------- LinkListener

    override fun onState(state: LinkState, detail: String) {
        val changed = stateText != detail
        stateText = detail
        if (changed) refreshLinkSurfaces(this)
        nm.notify(ID_LINK, linkNotification(detail))
        onChanged?.invoke()
    }

    override fun onSessionReset() {
        tripDisplay.clear()
        // 斷線後 iPhone 會在重連時重送仍存在的通知，舊的先清掉
        nm.activeNotifications.filter { it.tag == TAG_ANCS }.forEach { nm.cancel(TAG_ANCS, it.id) }
        notifyLineView()
        onBattery(-1)
        companionAvailable = false
        trackTitle = ""
        trackArtist = ""
        playing = false
        media.clear()
        onChanged?.invoke()
    }

    fun applyNotificationFilter() {
        if (!rules.importantOnly) return
        nm.activeNotifications.filter { entry ->
            entry.tag == TAG_NAV || (entry.tag == TAG_ANCS && !rules.accepts(
                entry.notification.group.orEmpty(), entry.notification.category in
                    setOf(Notification.CATEGORY_CALL, Notification.CATEGORY_MISSED_CALL)))
        }.forEach { nm.cancel(it.tag, it.id) }
        navUids.clear()
        notifyLineView()
    }

    private fun notifyLineView() {
        sendBroadcast(Intent(LineMessagesActivity.CHANGED).setPackage(packageName))
    }

    override fun onNotificationRemoved(uid: Long) {
        mapBanner.remove(uid)
        nm.cancel(TAG_ANCS, uid.toInt())
        notifyLineView()
        if (navUids.remove(uid) && navUids.isEmpty()) nm.cancel(TAG_NAV, ID_NAV)
    }

    override fun onNotification(event: AncsEvent, attrs: AncsAttributes) {
        if (PhoneCameraActivity.isVisible && attrs.title == "開啟手錶相機" &&
            (attrs.appId.startsWith("org.personal.lightbox.album") || attrs.appId.startsWith("org.personal.watchlink.app"))) return
        val isCall = event.category == Ancs.CATEGORY_INCOMING_CALL
        // 連線時 iPhone 會把通知中心裡的舊通知全部重送一次；那些不顯示，只顯示連線後新來的
        rules.remember(attrs.appId)
        if (event.preExisting && !isCall) return
        val missedCall = event.category == Ancs.CATEGORY_MISSED_CALL
        if (!rules.accepts(attrs.appId, isCall || missedCall)) return
        val isNav = attrs.appId in NAV_APPS
        val isLine = attrs.appId == LineMessagesActivity.LINE_APP
        val options = phoneAlerts.options(phoneAlerts.source(attrs.appId, isCall || missedCall))
        if (options != null && !options.getBoolean("enabled")) return
        val muted = rules.isQuiet(attrs.appId)
        val quiet = muted || event.silent || event.eventId == Ancs.EVENT_MODIFIED
        val usualChannel = when {
            muted -> CH_QUIET
            isCall -> CH_CALL
            isNav -> CH_NAV
            quiet -> CH_QUIET
            isLine -> lineAlertChannel()
            else -> CH_MESSAGE
        }
        val isMessage = !isCall && !missedCall && (isLine || attrs.appId == "com.apple.MobileSMS")
        val normalImportance = if (isMessage && !quiet) nm.getNotificationChannel(usualChannel)?.importance else null
        val protectMap = normalImportance != null && normalImportance >= NotificationManager.IMPORTANCE_DEFAULT &&
            nm.areNotificationsEnabled() && mapBanner.mapsVisible()
        val customQuiet = options != null && (!options.getBoolean("wake") || !options.getBoolean("vibrate"))
        val channel = when {
            protectMap -> CH_MAP_MESSAGE
            customQuiet && !muted -> CH_QUIET
            else -> usualChannel
        }
        val display = if (isCall || attrs.appId == LineMessagesActivity.LINE_APP) {
            android.util.Log.d("Watch7Bridge", "preview kind=" + (if (isCall) "call" else "line") +
                " title=" + attrs.title.isNotBlank() + " subtitle=" + attrs.subtitle.isNotBlank() +
                " body=" + attrs.message.isNotBlank())
            NotificationPreview.from(appLabel(attrs.appId), attrs.title, attrs.subtitle, attrs.message, isCall)
        } else {
            NotificationPreview(attrs.title.ifBlank { appLabel(attrs.appId) },
                listOf(attrs.subtitle, attrs.message).filter { it.isNotBlank() }.joinToString("\n"))
        }
        val privateContent = options?.optBoolean("details", true) == false
        val heading = if (privateContent) appLabel(attrs.appId) else display.heading
        val body = if (privateContent) (if (isCall) "有來電" else "有新通知") else display.body
        val b = NotificationCompat.Builder(this, channel)
            .setSmallIcon(R.drawable.ic_link)
            .setContentTitle(heading)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setSubText(appLabel(attrs.appId))
            .setGroup(attrs.appId)
            .setOnlyAlertOnce(quiet)
            .setAutoCancel(!isCall)
            .setOngoing(isCall)
            .setCategory(when {
                isCall -> Notification.CATEGORY_CALL
                missedCall -> Notification.CATEGORY_MISSED_CALL
                else -> Notification.CATEGORY_MESSAGE
            })
            .setPriority(if (isCall) NotificationCompat.PRIORITY_MAX else NotificationCompat.PRIORITY_DEFAULT)

        if (isLine && !isCall) {
            val open = PendingIntent.getActivity(this, 0, Intent(this, LineMessagesActivity::class.java),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            b.setContentIntent(open).setAutoCancel(false)
            if (channel == CH_LINE) b.setPriority(NotificationCompat.PRIORITY_HIGH)
        }
        if (muted || protectMap || customQuiet) b.setSilent(true)
        parseAncsDate(attrs.date)?.let { b.setWhen(it).setShowWhen(true) }

        if (event.hasPositive) {
            b.addAction(0, attrs.positiveLabel.ifBlank { if (isCall) "接聽" else "確定" }, actionIntent(event.uid, true))
        }
        if (event.hasNegative) {
            b.addAction(0, attrs.negativeLabel.ifBlank { if (isCall) "拒接" else "清除" }, actionIntent(event.uid, false))
            // 在手錶上滑掉通知時，同步清掉 iPhone 上的；來電不這樣做，以免誤掛
            if (!isCall) b.setDeleteIntent(actionIntent(event.uid, false))
        }
        if (isNav) {
            // 導航提示只留最新一則，並讓螢幕亮起
            b.setGroup(null).setCategory(NotificationCompat.CATEGORY_NAVIGATION)
                .setPriority(if (muted) NotificationCompat.PRIORITY_LOW else NotificationCompat.PRIORITY_MAX)
                .setOnlyAlertOnce(muted)
            nm.notify(TAG_NAV, ID_NAV, b.build())
            navUids.add(event.uid)
            return
        }
        val notification = b.build()
        if (!isCall && !trimMirroredMessages(event.uid.toInt(), notification.`when`)) return
        nm.notify(TAG_ANCS, event.uid.toInt(), notification)
        if (protectMap && nm.currentInterruptionFilter == NotificationManager.INTERRUPTION_FILTER_ALL &&
            nm.getNotificationChannel(channel).importance != NotificationManager.IMPORTANCE_NONE) {
            if (phoneAlerts.seconds > 0) mapBanner.show(event.uid, heading, body, phoneAlerts.seconds)
        }
        if (options != null && !quiet && nm.areNotificationsEnabled() &&
            nm.currentInterruptionFilter == NotificationManager.INTERRUPTION_FILTER_ALL &&
            nm.getNotificationChannel(usualChannel).importance >= NotificationManager.IMPORTANCE_DEFAULT &&
            nm.getNotificationChannel(channel).importance != NotificationManager.IMPORTANCE_NONE) {
            if ((customQuiet || protectMap) && options.getBoolean("vibrate")) {
                val vibrator = getSystemService(android.os.VibratorManager::class.java).defaultVibrator
                vibrator.vibrate(android.os.VibrationEffect.createOneShot(160, android.os.VibrationEffect.DEFAULT_AMPLITUDE),
                    android.os.VibrationAttributes.createForUsage(android.os.VibrationAttributes.USAGE_NOTIFICATION))
            }
            if (options.getBoolean("wake") && !protectMap) {
                val power = getSystemService(android.os.PowerManager::class.java)
                @Suppress("DEPRECATION")
                if (!power.isInteractive) power.newWakeLock(android.os.PowerManager.SCREEN_DIM_WAKE_LOCK or
                    android.os.PowerManager.ACQUIRE_CAUSES_WAKEUP, "watchbridge:message").acquire(2500L)
            }
        }
        if (attrs.appId == LineMessagesActivity.LINE_APP) notifyLineView()
    }

    /** Leave notification slots for new arrivals, calls, navigation and system group summaries. */
    private fun trimMirroredMessages(incomingId: Int? = null, incomingTime: Long = 0): Boolean {
        val existing = nm.activeNotifications.filter {
            it.tag == TAG_ANCS && it.notification.category != Notification.CATEGORY_CALL && it.id != incomingId
        }
        val slots = if (incomingId == null) MAX_MIRRORED_MESSAGES else MAX_MIRRORED_MESSAGES - 1
        if (existing.size <= slots) return true
        val newestFirst = existing.sortedByDescending { it.notification.`when` }
        // Reconnects can replay old messages after newer ones without the ANCS pre-existing flag.
        if (incomingId != null && incomingTime < newestFirst[slots].notification.`when`) return false
        newestFirst.drop(slots).forEach { nm.cancel(TAG_ANCS, it.id) }
        return true
    }

    override fun onBattery(percent: Int) {
        if (battery == percent) return
        battery = percent
        refreshLinkSurfaces(this)
        onChanged?.invoke()
    }

    override fun onMedia(update: AmsUpdate) {
        when (update.entity) {
            Ams.ENTITY_TRACK -> when (update.attribute) {
                Ams.TRACK_TITLE -> trackTitle = update.value
                Ams.TRACK_ARTIST -> trackArtist = update.value
            }
            Ams.ENTITY_QUEUE -> when (update.attribute) {
                Ams.QUEUE_INDEX -> queueIndex = update.value.toIntOrNull() ?: -1
                Ams.QUEUE_COUNT -> queueCount = update.value.toIntOrNull() ?: 0
            }
            Ams.ENTITY_PLAYER -> when (update.attribute) {
                Ams.PLAYER_PLAYBACK_INFO -> playing = Ams.isPlaying(update.value)
                Ams.PLAYER_VOLUME -> update.value.toFloatOrNull()?.let { media.setVolume(it) }
            }
        }
        media.setTrack(trackTitle, trackArtist)
        media.setPlaying(playing)
        onChanged?.invoke()
    }

    override fun onCompanion(available: Boolean) {
        companionAvailable = available
        onChanged?.invoke()
    }

    override fun onSnapshot(json: String) {
        runCatching {
            val o = org.json.JSONObject(json)
            if (o.optString("t") == "charge_history") {
                val request = java.util.UUID.fromString(o.getString("request")).toString()
                val after = o.getLong("after")
                val through = o.getLong("through")
                if (after >= 0 && through >= after) link.sendLarge(journal.page(after, through, request).toString())
                return
            }
            if (o.optString("t") == "alert_settings") {
                val request = java.util.UUID.fromString(o.getString("request"))
                val ok = when (o.optString("action")) {
                    "read" -> true
                    "save" -> o.optJSONObject("settings")?.let(phoneAlerts::save) == true
                    else -> false
                }
                link.sendToPhone(org.json.JSONObject().put("t", "alert_reply").put("request", request.toString())
                    .put("ok", ok).put("settings", phoneAlerts.snapshot()).toString())
                return
            }
            if (o.optString("t") == "open_watch_map") {
                receiveWatchMap(o)
                return
            }
            if (o.optString("t") == "face_thumbnail") {
                val face=o.optString("face")
                if (!face.matches(Regex("tour[0-5]"))) return
                val uri=android.net.Uri.parse("content://io.github.chunyen627afk.watchdisplay.maps")
                val jpeg=contentResolver.call(uri,"faceThumbnail",face,null)?.getByteArray("jpeg") ?: return
                val reply=org.json.JSONObject().put("t","face_thumb").put("face",face)
                    .put("jpeg",android.util.Base64.encodeToString(jpeg,android.util.Base64.NO_WRAP))
                link.sendLarge(reply.toString())
                return
            }
            if (o.optString("t") == "face_apply") {
                val ok = runCatching { GalleryFace.apply(this,o) }.getOrDefault(false)
                val ack = org.json.JSONObject().put("t","face_ack").put("request",o.optString("request"))
                    .put("face",o.optString("face")).put("ok",ok).put("edgeVersion",1)
                if (ok && o.has("photoLayout")) ack.put("photoLayoutVersion", 2)
                if (ok && o.has("tickVolume") && runCatching {
                    packageManager.getPackageInfo("tw.royaloak.viewer",0).longVersionCode >= 23
                }.getOrDefault(false)) ack.put("soundVersion",1)
                link.sendToPhone(ack.toString())
                return
            }
            if (o.optString("t") == "status_probe") {
                link.sendToPhone(watchStatusJson())
                return
            }
            if (o.optString("t") == "navigation") { tripDisplay.receive(o); return }
            if (o.optString("t") == "camera") { PhoneCameraActivity.deliver(o); return }
            if (o.optString("t") == "workout_route_ack") {
                val routes = WorkoutRoutes.get(this)
                if (routes.acknowledge(o)) routes.page()?.let { link.sendLarge(it.toString()) }
                return
            }
            if (o.optString("t") == "health_ack") {
                // iPhone 已存好：刪掉手錶上的這一批，還有就接著送
                if (HealthMonitor.acknowledge(this, o.optLong("hr", -1), o.optLong("sl", -1), o.optJSONArray("activity_ack"))) {
                    HealthMonitor.nextMessage(this)?.let { link.sendLarge(it) }
                }
                return
            }
            if (o.optString("t") == "choices") { ChoiceActivity.open(this, json); return }
            if (o.optString("t") == "heard") {
                VoiceNavActivity.deliver(o.optString("text"), o.optString("error"))
                return
            }
            if (o.optString("t") == "contacts") {
                ContactsWriter.savePending(this, json)
                val written = ContactsWriter.applyPending(this)
                contactsText = if (written >= 0) "已匯入 $written 位聯絡人" else "收到聯絡人，請按「匯入 iPhone 聯絡人」允許寫入"
                android.util.Log.i("Watch7Bridge", "contacts written=$written")
                onChanged?.invoke()
                return
            }
            if (o.optString("t") == "find") {
                if (o.optBoolean("on", true)) findAlert.start() else findAlert.stop()
                return
            }
            if (o.optString("t") != "snapshot") return
            val w = o.optJSONObject("weather")
            weatherText = if (w == null) "" else
                "%s %s %.0f°C\n高 %.0f° 低 %.0f° 降雨 %d%%".format(
                    w.optString("place"), w.optString("text"), w.optDouble("tempC"),
                    w.optDouble("highC"), w.optDouble("lowC"), w.optInt("rainPercent"),
                )
            val events = o.optJSONArray("events")
            val date = java.text.SimpleDateFormat("M/d", java.util.Locale.TAIWAN)
            val dateTime = java.text.SimpleDateFormat("M/d HH:mm", java.util.Locale.TAIWAN)
            val upcoming = (0 until minOf(events?.length() ?: 0, 5)).mapNotNull { index ->
                val event = events?.optJSONObject(index) ?: return@mapNotNull null
                val start = java.util.Date(event.optLong("startMs"))
                val whenText = if (event.optBoolean("allDay")) date.format(start) + " 整天" else dateTime.format(start)
                "$whenText ${event.optString("title")}"
            }
            eventText = upcoming.joinToString("\n")
            android.util.Log.i("Watch7Bridge", "snapshot weather=${w != null} events=${upcoming.size}")
            lastSnapshotAt = System.currentTimeMillis()
        }
        onChanged?.invoke()
    }

    /** 手錶電量、是否充電、今日步數。 */
    internal fun watchMapIntent(command: org.json.JSONObject): Intent? {
        val maps = "com.google.android.apps.maps"
        return when(command.optString("action")) {
            "open" -> packageManager.getLaunchIntentForPackage(maps)
            "navigate" -> {
                val lat = command.optDouble("lat")
                val lon = command.optDouble("lon")
                val mode = command.optString("mode")
                if (lat !in -90.0..90.0 || lon !in -180.0..180.0 || mode !in setOf("l","d","w")) {
                    throw IllegalArgumentException("Invalid destination")
                }
                Intent(Intent.ACTION_VIEW,android.net.Uri.parse("google.navigation:q=$lat,$lon&mode=$mode")).setPackage(maps)
            }
            else -> throw IllegalArgumentException("Unknown map action")
        }
    }

    private val MAP_REQUEST_NOTIFICATION = 64320
    private fun receiveWatchMap(command: org.json.JSONObject) {
        val request = command.optString("request")
        if (runCatching { java.util.UUID.fromString(request) }.isFailure) return
        val state = getSharedPreferences("watch-map-command", MODE_PRIVATE)
        fun reply(result: String) {
            val ack = org.json.JSONObject().put("t","watch_map_ack").put("request",request).put("result",result)
            link.sendToPhone(ack.toString())
        }
        if (state.getString("request",null) == request) {
            reply(state.getString("result","expired") ?: "expired")
            return
        }
        val age = System.currentTimeMillis() - command.optLong("atMs",0)
        if (age !in -10_000..60_000) { reply("expired"); return }
        val intent = try { watchMapIntent(command) } catch (_: IllegalArgumentException) { reply("invalid"); return }
        if (intent == null || intent.resolveActivity(packageManager) == null) { reply("missing"); return }
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        nm.cancel(MAP_REQUEST_NOTIFICATION)
        state.edit().putString("request",request).remove("result").apply()
        val launched = runCatching { startActivity(intent) }.isSuccess
        android.os.Handler(android.os.Looper.getMainLooper()).postDelayed({
            if (state.getString("request",null) == request) {
                val result = if (launched && mapBanner.mapsVisible()) "visible" else {
                    val tap = PendingIntent.getActivity(this, MAP_REQUEST_NOTIFICATION, intent,
                        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_CANCEL_CURRENT)
                    val channel = "phone_map_requests"
                    nm.createNotificationChannel(NotificationChannel(channel,"手機開啟地圖",NotificationManager.IMPORTANCE_DEFAULT))
                    val notification = NotificationCompat.Builder(this,channel)
                        .setSmallIcon(R.drawable.ic_link).setContentTitle("開啟 Google 地圖")
                        .setContentText("接續你剛才在手機確認的操作").setContentIntent(tap)
                        .setLocalOnly(true).setAutoCancel(true).setTimeoutAfter(60_000).build()
                    if (nm.areNotificationsEnabled() && nm.getNotificationChannel(channel).importance != NotificationManager.IMPORTANCE_NONE) {
                        nm.notify(MAP_REQUEST_NOTIFICATION,notification); "notification"
                    } else { "blocked" }
                }
                state.edit().putString("result",result).apply()
                reply(result)
            }
        },1800L)
    }

    fun watchStatusJson(): String {
        steps.start()
        val bm = getSystemService(android.os.BatteryManager::class.java)
        val level = bm?.getIntProperty(android.os.BatteryManager.BATTERY_PROPERTY_CAPACITY) ?: -1
        val now = System.currentTimeMillis()
        val status = org.json.JSONObject(StepMath.statusJson(level, bm?.isCharging == true, steps.today, now))
        if (HealthMonitor.hasPermission(this) && HealthMonitor.lastBpm > 0 && now - HealthMonitor.lastAtMs in 0..900_000) {
            status.put("bpm",HealthMonitor.lastBpm).put("bpmAtMs",HealthMonitor.lastAtMs)
        }
        val network = getSystemService(android.net.ConnectivityManager::class.java)
        val caps = network.getNetworkCapabilities(network.activeNetwork)
        status.put("network", when {
            caps == null -> "offline"
            !caps.hasCapability(android.net.NetworkCapabilities.NET_CAPABILITY_VALIDATED) -> "unverified"
            caps.hasTransport(android.net.NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
            else -> "online"
        })
        return status.toString()
    }

    // ---------------------------------------------------------------- 輔助

    private fun actionIntent(uid: Long, positive: Boolean): PendingIntent {
        val i = Intent(this, ActionReceiver::class.java)
            .putExtra(EXTRA_UID, uid)
            .putExtra(EXTRA_POSITIVE, positive)
        val code = (uid.toInt() shl 1) or (if (positive) 1 else 0)
        return PendingIntent.getBroadcast(this, code, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    private fun linkNotification(text: String): Notification {
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE,
        )
        return NotificationCompat.Builder(this, CH_LINK)
            .setSmallIcon(R.drawable.ic_link)
            .setContentTitle("iPhone 連線")
            .setContentText(text)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(open)
            .build()
    }

    private fun lineAlertChannel(): String {
        val shared = nm.getNotificationChannel(CH_MESSAGE)
        return if (shared.importance < NotificationManager.IMPORTANCE_DEFAULT ||
            shared.hasUserSetImportance() || shared.hasUserSetSound()) CH_MESSAGE else CH_LINE
    }

    private fun createChannels() {
        fun ch(id: String, name: String, importance: Int) =
            nm.createNotificationChannel(NotificationChannel(id, name, importance))
        ch(CH_LINK, "連線狀態", NotificationManager.IMPORTANCE_MIN)
        ch(CH_MESSAGE, "iPhone 通知", NotificationManager.IMPORTANCE_DEFAULT)
        nm.createNotificationChannel(NotificationChannel(CH_LINE, "LINE 訊息提醒", NotificationManager.IMPORTANCE_HIGH).apply {
            setSound(null, null)
            vibrationPattern = longArrayOf(0, 180, 100, 180)
            enableVibration(true)
        })
        ch(CH_QUIET, "iPhone 通知（靜音）", NotificationManager.IMPORTANCE_LOW)
        ch(CH_CALL, "來電", NotificationManager.IMPORTANCE_HIGH)
        ch(CH_MAP_MESSAGE, "地圖使用中的訊息", NotificationManager.IMPORTANCE_LOW)
        ch(CH_NAV, "導航提示", NotificationManager.IMPORTANCE_HIGH)
    }

    companion object {
        const val ACTION_ANCS = "ancs_action"
        const val ACTION_KICK = "kick"
        const val EXTRA_UID = "uid"
        const val EXTRA_POSITIVE = "positive"

        private const val ID_LINK = 1
        internal const val MAX_MIRRORED_MESSAGES = 24
        internal const val TAG_ANCS = "ancs"
        private const val CH_LINK = "link"
        private const val CH_MAP_MESSAGE = "maps_messages"
        private const val CH_LINE = "line_messages"
        private const val CH_MESSAGE = "message"
        private const val CH_QUIET = "quiet"
        private const val CH_CALL = "call"
        private const val CH_NAV = "nav"
        private const val TAG_NAV = "nav"
        private const val ID_NAV = 3
        private val NAV_APPS = setOf("com.google.Maps", "com.apple.Maps")

        @Volatile
        var instance: BridgeService? = null
            private set

        /** 畫面用來刷新的回呼；只在主執行緒設定與呼叫。 */
        var onChanged: (() -> Unit)? = null

        fun hasPermissions(c: Context): Boolean = REQUIRED_PERMISSIONS.all {
            ContextCompat.checkSelfPermission(c, it) == PackageManager.PERMISSION_GRANTED
        }

        fun start(c: Context) {
            if (hasPermissions(c)) c.startForegroundService(Intent(c, BridgeService::class.java))
        }

        val REQUIRED_PERMISSIONS = arrayOf(
            Manifest.permission.BLUETOOTH_CONNECT,
            Manifest.permission.BLUETOOTH_ADVERTISE,
            Manifest.permission.POST_NOTIFICATIONS,
        )

        /** 常見 App 的顯示名稱；其餘取識別碼最後一段。 */
        fun appLabel(appId: String): String = when (appId) {
            "jp.naver.line" -> "LINE"
            "com.apple.MobileSMS" -> "訊息"
            "com.apple.mobilephone" -> "電話"
            "com.apple.mobilemail" -> "郵件"
            "com.apple.mobilecal" -> "行事曆"
            "com.google.Maps" -> "Google 地圖"
            "com.apple.Maps" -> "地圖"
            "com.google.Gmail" -> "Gmail"
            "net.whatsapp.WhatsApp" -> "WhatsApp"
            "com.facebook.Messenger" -> "Messenger"
            "" -> "iPhone"
            else -> appId.substringAfterLast('.')
        }

        /** ANCS 的日期格式為 yyyyMMdd'T'HHmmss，手機當地時間。 */
        fun parseAncsDate(s: String): Long? = runCatching {
            java.text.SimpleDateFormat("yyyyMMdd'T'HHmmss", java.util.Locale.US).parse(s)?.time
        }.getOrNull()
    }
}
