package com.uglyduckling.autocall

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import androidx.core.app.NotificationCompat
import io.flutter.plugin.common.EventChannel
import org.json.JSONArray

/**
 * 自动连拨前台服务：队列拨号、等待通话结束、间隔倒计时、回到 App。
 * 放在原生层是为了 App 退到后台/锁屏后依然继续拨号。
 */
class AutoDialService : Service() {

    companion object {
        const val ACTION_START = "com.uglyduckling.autocall.dial.START"
        const val ACTION_STOP = "com.uglyduckling.autocall.dial.STOP"
        const val ACTION_PAUSE = "com.uglyduckling.autocall.dial.PAUSE"
        const val ACTION_RESUME = "com.uglyduckling.autocall.dial.RESUME"
        const val ACTION_SKIP_NEXT = "com.uglyduckling.autocall.dial.SKIP_NEXT"
        const val ACTION_REDIAL = "com.uglyduckling.autocall.dial.REDIAL"
        const val ACTION_REMOVE_NEXT = "com.uglyduckling.autocall.dial.REMOVE_NEXT"
        const val EXTRA_QUEUE = "queue"

        private const val CHANNEL_ID = "auto_dial_service"
        private const val NOTIFICATION_ID = 1024
        private const val CALL_TIMEOUT_MS = 90_000L

        /** 超时挂断失败后的重试间隔（安全修复 Aikido Deep Review #5） */
        private const val HANGUP_RETRY_MS = 15_000L

        /** 超时挂断的最大重试次数，超过后只提示、不再自动推进队列 */
        private const val HANGUP_RETRY_MAX = 4

        /** 通知正文手机号脱敏（安全修复 Aikido Deep Review #3） */
        private val PHONE_MASK = Regex("(\\d{3})\\d{4}(\\d{4})")

        /** 「自动回前台」标记的有效期（安全修复 Aikido #29803807） */
        private const val AUTO_RETURN_WINDOW_MS = 10_000L

        /**
         * 安全修复（Aikido #29803807）：本进程发起「把主界面切到前台」的时刻。
         * 只由进程内代码（无障碍服务）写入，外部 App 无法伪造；MainActivity 用它区分
         * 「自家自动回前台」与「外部显式启动」。
         */
        @Volatile
        private var autoReturnAt: Long = 0L

        @Volatile
        var running = false
            private set

        @Volatile
        var paused = false
            private set

        @Volatile
        var index = 0
            private set

        @Volatile
        var total = 0
            private set

        @Volatile
        var currentPhone: String? = null
            private set

        @Volatile
        var statusText: String = "空闲"
            private set

        @Volatile
        var connectedCount = 0
            private set

        /** 是否因「拨打个数提醒」而暂停（供 Flutter 弹「继续 / 停止」） */
        @Volatile
        var reminder = false
            private set

        @Volatile
        var lastResult: Map<String, Any?>? = null

        @Volatile
        var eventSink: EventChannel.EventSink? = null

        /** App 是否在前台（由 MainActivity 的 onResume/onPause 维护） */
        @Volatile
        private var appVisible: Boolean = false

        @Volatile
        private var serviceRef: AutoDialService? = null

        /**
         * 安全修复（Aikido #29803807）：界面已在前台，但需要真人触摸才恢复倒计时。
         * 只影响提示文案与冻结判定，不改动拨号流程。
         */
        @Volatile
        private var needsTouch = false

        /** App 回到前台 → 继续倒计时 */
        fun onAppForeground() {
            appVisible = true
            needsTouch = false
            // 安全修复（Aikido #29803807）：标记一旦用完立即作废，避免残留被后续外部拉起复用
            autoReturnAt = 0L
            serviceRef?.onAppVisible()
        }

        /** App 离开前台 → 冻结倒计时 */
        fun onAppBackground() {
            appVisible = false
            // 安全修复（Aikido #29803807）：离开前台后「等触摸」状态失效，
            // 文案回落到「回到 App 继续」
            if (needsTouch) {
                needsTouch = false
                serviceRef?.clearTouchHint()
            }
        }

        fun isAppVisible(): Boolean = appVisible

        /**
         * 安全修复（Aikido #29803807）：供 MainActivity 判断「此刻是否必须由真人回到前台」。
         * 判据是「倒计时阶段 + App 当前不在前台」，而不是等待标记 waitingForApp——
         * 后者在 onPause 之后最多 1 秒才置位（下一秒的 tick 才跑），用它会留下绕过窗口。
         * 其余情况返回 false，调用方走原有逻辑（行为不变）。
         */
        fun isWaitingForApp(): Boolean {
            if (appVisible || !running || paused) return false
            val ref = serviceRef ?: return false
            return ref.isCountingDownInternal()
        }

        /**
         * 安全修复（Aikido #29803807）：登记「本进程马上要把主界面切到前台」。
         * 仅由无障碍服务在 startActivity 成功后调用，外部 App 无法伪造。
         */
        fun markAutoReturn() {
            autoReturnAt = SystemClock.elapsedRealtime()
        }

        /**
         * 安全修复（Aikido #29803807）：取用一次自动回前台标记（10 秒内有效）。
         * 返回 false 表示这次回到前台不是自家流程发起，需要真人触摸后才恢复倒计时。
         */
        fun consumeAutoReturn(): Boolean {
            val at = autoReturnAt
            autoReturnAt = 0L
            return at != 0L && SystemClock.elapsedRealtime() - at <= AUTO_RETURN_WINDOW_MS
        }

        /**
         * 安全修复（Aikido #29803807）：界面已回到前台，但倒计时仍需真人触摸才恢复。
         * 仅更新提示文案，不改动拨号流程。
         */
        fun onAppForegroundNeedsTouch() {
            needsTouch = true
            appVisible = false
            serviceRef?.showTouchHint()
        }

        fun statusMap(): Map<String, Any?> {
            // 服务实例存在时，带上倒计时 / 阶段 / 下一个号码等运行时信息
            val ref = serviceRef
            if (ref != null) {
                try {
                    return ref.buildStatus()
                } catch (e: Exception) {
                    // 回落到静态状态
                }
            }
            return mapOf(
                "running" to running,
                "paused" to paused,
                "index" to index,
                "total" to total,
                "phone" to currentPhone,
                "status" to statusText,
                "connected" to connectedCount,
                "reminder" to reminder,
                "countdown" to 0,
                "phase" to "idle",
                "nextPhone" to null,
                "lastResult" to lastResult
            )
        }

        fun emit() {
            val sink = eventSink ?: return
            try {
                sink.success(statusMap())
            } catch (e: Exception) {
                // Flutter 已断开
            }
        }
    }

    private val handler = Handler(Looper.getMainLooper())
    private val queue = mutableListOf<String>()
    private var callWatcher: CallStateWatcher? = null
    private var sawActive = false
    private var currentIndex = -1
    private var countdown = 0
    private var countingDown = false
    private var waitingForApp = false
    private var dialStartedAt = 0L

    /** 本轮拨号结果的自增序号：同一号码多次拨打时供 Flutter 侧去重（Deep Review #6） */
    private var resultSeq = 0

    /** 超时挂断已重试次数（Deep Review #5） */
    private var hangupRetries = 0

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        serviceRef = this
        createChannel()
    }

    /** App 回到前台时调用：若正在等待前台，则从剩余秒数继续 */
    fun onAppVisible() {
        if (!running || paused) return
        if (!countingDown || !waitingForApp) return
        waitingForApp = false
        statusText = "$countdown 秒后拨打下一个"
        updateNotification()
        emit()
        tick()
    }

    /**
     * 安全修复（Aikido #29803807）：服务是否正处在倒计时阶段（只读，供 companion 判定）。
     * 只读 countingDown，不改动任何流程。
     */
    private fun isCountingDownInternal(): Boolean = countingDown

    /**
     * 安全修复（Aikido #29803807）：提示「界面已在前台，但仍需真人触摸才恢复倒计时」。
     * 只改文案，不动拨号状态。
     */
    private fun showTouchHint() {
        if (!running || paused || !countingDown) return
        statusText = "已暂停（点一下屏幕继续）"
        updateNotification()
        emit()
    }

    /**
     * 安全修复（Aikido #29803807）：离开前台后把「等触摸」提示改回「回到 App 继续」。
     * 只改文案，不动拨号状态。
     */
    private fun clearTouchHint() {
        if (!running || paused || !countingDown || !waitingForApp) return
        statusText = "已暂停（回到 App 继续）"
        updateNotification()
        emit()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_START -> startDialing(intent.getStringExtra(EXTRA_QUEUE))
            ACTION_PAUSE -> {
                paused = true
                reminder = false
                statusText = "已暂停"
                updateNotification()
                emit()
            }
            ACTION_RESUME -> {
                if (running && paused) {
                    paused = false
                    reminder = false
                    if (countingDown) tick() else step()
                }
            }
            ACTION_STOP -> stopDialing("已停止")
            ACTION_SKIP_NEXT -> skipToNext()
            ACTION_REDIAL -> redialCurrent()
            ACTION_REMOVE_NEXT -> removeNextPhone()
        }
        return START_NOT_STICKY
    }

    private fun startDialing(queueJson: String?) {
        queue.clear()
        if (!queueJson.isNullOrEmpty()) {
            try {
                val array = JSONArray(queueJson)
                for (i in 0 until array.length()) {
                    val value = array.optString(i)
                    if (value.isNotBlank()) queue.add(value)
                }
            } catch (e: Exception) {
                // 队列解析失败
            }
        }
        total = queue.size
        if (queue.isEmpty()) {
            stopDialing("没有号码")
            return
        }
        index = 0
        connectedCount = 0
        resultSeq = 0
        hangupRetries = 0
        running = true
        paused = false
        reminder = false
        countingDown = false
        waitingForApp = false
        appVisible = true
        // 安全修复（Aikido #29803807）：新批次开始时复位「等触摸」与自动回前台凭据
        needsTouch = false
        autoReturnAt = 0L
        lastResult = null
        startForeground(NOTIFICATION_ID, buildNotification("准备拨号"))
        emit()
        step()
    }

    private fun step() {
        if (!running || paused) return
        if (index >= queue.size) {
            stopDialing("本批次拨号完成")
            return
        }

        val phone = queue[index]
        currentIndex = index
        currentPhone = phone
        statusText = "正在拨打 $phone"
        updateNotification()
        emit()

        val mode = DialPrefs.getMode(this)
        dialStartedAt = System.currentTimeMillis()
        // 安全修复（Aikido Deep Review #8，medium）：卡与前缀只解析一次，
        // 主拨失败时兜底复用同一 target，避免交替模式换卡、前缀二次轮换
        val target = SimHelper.resolveTarget(this, phone, mode)
        val result = SimHelper.placeCall(this, target)
        if (!result.first) {
            fallbackCall(target)
        }
        statusText =
            if (result.second >= 0) "正在拨打（卡${result.second + 1}）" else "正在拨打"
        updateNotification()
        emit()
        AssistRuntime.onDialStarted(this)
        waitForCallEnd()
    }

    /** placeCall 失败时用 ACTION_CALL 兜底（借无障碍服务启动，避免后台限制），复用同一拨号目标 */
    private fun fallbackCall(target: SimHelper.DialTarget) {
        try {
            val intent = SimHelper.callIntent(this, target)
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            val a11y = AutoDialAccessibilityService.instance
            if (a11y != null) a11y.startActivity(intent) else startActivity(intent)
        } catch (e: Exception) {
            statusText = "拨号失败：${e.message}"
            updateNotification()
            emit()
        }
    }

    private fun waitForCallEnd() {
        sawActive = false
        hangupRetries = 0
        callWatcher?.stop()
        // 安全修复（Aikido Deep Review #4，medium）：按当前号码匹配通话记录
        callWatcher = CallStateWatcher(this, currentPhone) { payload ->
            val state = payload["state"] as? String
            when (state) {
                "offhook", "ringing" -> {
                    sawActive = true
                    if (state == "offhook") AssistRuntime.onConnected(this)
                    statusText = "通话中 ${currentPhone ?: ""}"
                    updateNotification()
                    emit()
                }
                "idle" -> {
                    if (sawActive) {
                        val connected = payload["connected"] as? Boolean ?: false
                        val duration = (payload["durationSec"] as? Number)?.toInt() ?: 0
                        onCallEnded(connected, duration)
                    }
                }
            }
        }
        callWatcher?.start()
        handler.postDelayed(timeoutRunnable, CALL_TIMEOUT_MS)
    }

    /**
     * 安全修复（Aikido Deep Review #5，medium）：挂断失败时不再提前拨下一通。
     * 原实现请求挂断后固定 3 秒，只要曾进入通话就 onCallEnded(false, 0)，
     * 无障碍没点到「挂断」时会在通话进行中拨出下一通（双通话/话费翻倍）。
     * 现在：3 秒后仍 active 则提示用户并周期性重试挂断，真正收尾由 idle 事件驱动。
     */
    private val timeoutRunnable = Runnable {
        if (!running) return@Runnable
        AutoDialAccessibilityService.requestHangup()
        handler.postDelayed(checkHangupRunnable, 3000L)
    }

    /**
     * 挂断请求后仍未回到 idle：只重试挂断并提示，绝不推进队列
     *
     * 编译修复：该 Runnable 在自身初始化表达式里 postDelayed 自己（第 434 行），
     * Kotlin 无法递归推断属性类型，报
     * "Type checking has run into a recursive problem"（CI run 47262759921 / 47253877553）。
     * 显式声明类型即可，运行时行为不变（lambda 体在属性初始化完成后才执行）。
     */
    private val checkHangupRunnable: Runnable = Runnable {
        if (!running || !sawActive) return@Runnable
        if (hangupRetries >= HANGUP_RETRY_MAX) {
            statusText = "无法自动挂断，请手动挂断后继续"
            updateNotification()
            emit()
            return@Runnable
        }
        hangupRetries++
        AutoDialAccessibilityService.requestHangup()
        statusText = "正在等待挂断（第 $hangupRetries 次）"
        updateNotification()
        emit()
        handler.postDelayed(checkHangupRunnable, HANGUP_RETRY_MS)
    }

    /** 当前活跃批次（Flutter 侧写入 shared_preferences 的 active_batch_id / _name） */
    private fun activeBatch(): Pair<String, String> {
        return try {
            val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            val id = prefs.getString("flutter.active_batch_id", null).orEmpty()
            val name = prefs.getString("flutter.active_batch_name", null).orEmpty()
            id to name
        } catch (e: Exception) {
            "" to ""
        }
    }

    private fun onCallEnded(connected: Boolean, durationSec: Int) {
        handler.removeCallbacks(timeoutRunnable)
        handler.removeCallbacks(checkHangupRunnable)
        hangupRetries = 0
        callWatcher?.stop()
        callWatcher = null
        sawActive = false
        AssistRuntime.onIdle()

        val phone = currentPhone ?: ""
        if (connected) connectedCount++
        val dialSec = if (dialStartedAt > 0) {
            ((System.currentTimeMillis() - dialStartedAt) / 1000L).toInt()
        } else {
            0
        }
        DialStats.recordCall(this, connected, durationSec, dialSec)
        // 写入拨号记录（自动连拨来源）
        val batch = activeBatch()
        DialHistory.add(
            this,
            DialHistory.Entry(
                number = phone,
                connected = connected,
                talkSec = durationSec,
                dialSec = dialSec,
                at = System.currentTimeMillis(),
                batchId = batch.first,
                batchName = batch.second,
                source = DialHistory.SOURCE_AUTO
            )
        )
        // 安全修复（Aikido Deep Review #6，medium）：结果带自增序号，
        // Flutter 侧据此区分同一号码在批次里的多次拨打（原先按号码去重会漏计）
        resultSeq++
        lastResult = mapOf(
            "phone" to phone,
            "connected" to connected,
            "durationSec" to durationSec,
            "seq" to resultSeq
        )
        index++
        statusText = if (connected) "已接通 $durationSec 秒" else "未接通"
        updateNotification()
        emit()

        if (DialPrefs.isReturnToApp(this)) {
            AutoDialAccessibilityService.bringAppToFront()
        }

        if (!DialPrefs.isAutoNext(this)) {
            stopDialing("已停止（未开启自动下一个）")
            return
        }

        // 拨打个数提醒：每拨完 N 个自动暂停，等用户在 App 内确认继续
        val remindEvery = DialPrefs.getRemindEvery(this)
        if (remindEvery > 0 && index % remindEvery == 0 && index < queue.size) {
            paused = true
            reminder = true
            countingDown = false
            countdown = 0
            statusText = "已拨打 $index 个，等待继续"
            updateNotification()
            emit()
            return
        }

        scheduleNext()
    }

    private fun scheduleNext() {
        if (!running) return
        if (index >= queue.size) {
            stopDialing("本批次拨号完成")
            return
        }
        countdown = DialPrefs.getIntervalSec(this).coerceIn(1, 120)
        countingDown = true
        tick()
    }

    private fun tick() {
        if (!running || paused) return

        // 固定行为：App 不在前台时冻结倒计时（回到 App 后从剩余秒数继续）
        if (!appVisible) {
            if (!waitingForApp) {
                waitingForApp = true
                // 安全修复（Aikido #29803807）：界面已在前台、但仍等真人触摸时用另一句提示
                statusText = if (needsTouch) {
                    "已暂停（点一下屏幕继续）"
                } else {
                    "已暂停（回到 App 继续）"
                }
                updateNotification()
                emit()
            }
            return
        }
        waitingForApp = false

        if (countdown <= 0) {
            countingDown = false
            step()
            return
        }
        statusText = "$countdown 秒后拨打下一个"
        updateNotification()
        emit()
        countdown--
        handler.postDelayed({ tick() }, 1000L)
    }

    private fun stopDialing(message: String) {
        running = false
        paused = false
        reminder = false
        countdown = 0
        AssistRuntime.onIdle()
        countingDown = false
        handler.removeCallbacksAndMessages(null)
        callWatcher?.stop()
        callWatcher = null
        statusText = message
        emit()
        try {
            stopForeground(true)
        } catch (e: Exception) {
            // ignore
        }
        stopSelf()
    }

    /** 完整运行状态（供 Flutter 运行页使用） */
    private fun buildStatus(): Map<String, Any?> = mapOf(
        "running" to running,
        "paused" to paused,
        "index" to index,
        "total" to total,
        "phone" to currentPhone,
        "status" to statusText,
        "connected" to connectedCount,
        "reminder" to reminder,
        "countdown" to if (countingDown) countdown else 0,
        "phase" to phaseName(),
        "nextPhone" to nextPhoneValue(),
        "lastResult" to lastResult
    )

    /** 运行阶段：idle / dialing / talking / countdown / waiting_app / paused / reminder */
    private fun phaseName(): String {
        if (!running) return "idle"
        if (reminder) return "reminder"
        if (paused) return "paused"
        if (countingDown) return if (waitingForApp) "waiting_app" else "countdown"
        return if (sawActive) "talking" else "dialing"
    }

    /** 「下一个」预览号码 */
    private fun nextPhoneValue(): String? {
        val nextIndex = if (currentIndex >= 0) currentIndex + 1 else index
        return queue.getOrNull(nextIndex)
    }

    /** 取消正在进行的倒计时/通话监听 */
    private fun resetPendingCall() {
        handler.removeCallbacksAndMessages(null)
        countingDown = false
        countdown = 0
        hangupRetries = 0
        callWatcher?.stop()
        callWatcher = null
        sawActive = false
    }

    /**
     * 下一个：通话中先挂断当前；倒计时/暂停/提醒中「结束倒计时，立即拨打页面显示的『下一个』号码」。
     * 注意：目标必须是页面「下一个」卡片显示的号码（queue[currentIndex + 1]），
     * 而不是简单 index += 1——倒计时阶段 index 已指向待拨号码，再加一会多跳一个号，
     * 导致点「下一个」却拨了「下一个的下一个」。顶部大号码（currentPhone）与重拨不受影响。
     */
    private fun skipToNext() {
        if (!running) return
        val nextIndex = if (currentIndex >= 0) currentIndex + 1 else index
        val wasDialing = !countingDown && currentPhone != null
        if (wasDialing) AutoDialAccessibilityService.requestHangup()
        resetPendingCall()
        paused = false
        reminder = false
        index = nextIndex
        updateNotification()
        emit()
        step()
    }

    /** 重拨当前号码 */
    private fun redialCurrent() {
        if (!running) return
        val target = currentIndex
        if (target !in queue.indices) return
        val wasDialing = !countingDown && currentPhone != null
        if (wasDialing) AutoDialAccessibilityService.requestHangup()
        resetPendingCall()
        paused = false
        reminder = false
        index = target
        updateNotification()
        emit()
        step()
    }

    /** 删除「下一个」号码 */
    private fun removeNextPhone() {
        if (!running) return
        val nextIndex = if (currentIndex >= 0) currentIndex + 1 else index
        if (nextIndex !in queue.indices) return
        queue.removeAt(nextIndex)
        total = queue.size
        updateNotification()
        emit()
    }

    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        callWatcher?.stop()
        running = false
        serviceRef = null
        super.onDestroy()
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "自动拨号",
                NotificationManager.IMPORTANCE_LOW
            )
            channel.setShowBadge(false)
            // 安全修复（Aikido Deep Review #3，medium）：锁屏不显示通知内容
            channel.lockscreenVisibility = Notification.VISIBILITY_PRIVATE
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.createNotificationChannel(channel)
        }
    }

    private fun buildNotification(text: String): Notification {
        val contentIntent = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val stopIntent = PendingIntent.getService(
            this,
            1,
            Intent(this, AutoDialService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val toggleIntent = PendingIntent.getService(
            this,
            2,
            Intent(this, AutoDialService::class.java)
                .setAction(if (paused) ACTION_RESUME else ACTION_PAUSE),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val position = (index + 1).coerceAtMost(queue.size)
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("自动拨号 $position/${queue.size}")
            // 安全修复（Aikido Deep Review #3，medium）：正文号码脱敏 + 锁屏隐藏
            .setContentText(maskNumber(text))
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setSmallIcon(android.R.drawable.stat_sys_phone_call)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(contentIntent)
            .addAction(0, if (paused) "继续" else "暂停", toggleIntent)
            .addAction(0, "停止", stopIntent)
            .build()
    }

    private fun updateNotification() {
        if (!running) return
        try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.notify(NOTIFICATION_ID, buildNotification(statusText))
        } catch (e: Exception) {
            // ignore
        }
    }

    /**
     * 号码脱敏：13800138000 → 138****8000。
     * 只作用于系统通知正文；EventChannel 传给 Flutter 的 statusText 仍是完整号码。
     */
    private fun maskNumber(text: String): String =
        PHONE_MASK.replace(text, "${'$'}1****${'$'}2")
}
