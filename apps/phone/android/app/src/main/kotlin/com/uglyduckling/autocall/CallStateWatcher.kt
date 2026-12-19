package com.uglyduckling.autocall

import android.Manifest
import android.content.Context
import android.os.Build
import android.provider.CallLog
import android.telephony.PhoneStateListener
import android.telephony.TelephonyCallback
import android.telephony.TelephonyManager

/**
 * 通话状态监听：上报 idle / ringing / offhook，
 * 并在挂断（idle）时查询 CallLog 判断是否接通、通话时长。
 */
class CallStateWatcher(
    private val context: Context,
    /**
     * 期望匹配的被叫号码。自动连拨 / 手动拨号传入后，只在系统通话记录里
     * 查找与该号码匹配的条目，避免把别的通话结果记到当前号码上。
     */
    private val expectedNumber: String? = null,
    private val onEvent: (Map<String, Any?>) -> Unit
) {

    private val telephonyManager: TelephonyManager? =
        context.getSystemService(Context.TELEPHONY_SERVICE) as? TelephonyManager

    private var telephonyCallback: TelephonyCallback? = null
    private var phoneStateListener: PhoneStateListener? = null
    private var started = false

    /** 最近一次回调的原始通话状态，用于判断当前是否仍在通话中 */
    private var lastState = TelephonyManager.CALL_STATE_IDLE

    /** 当前是否处于通话中（非 idle）：手动拨号的长通话需要据此顺延兜底监听 */
    fun isCallActive(): Boolean =
        started && lastState != TelephonyManager.CALL_STATE_IDLE

    fun start() {
        val tm = telephonyManager ?: return
        if (started) return
        started = true

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val callback = object : TelephonyCallback(), TelephonyCallback.CallStateListener {
                override fun onCallStateChanged(state: Int) {
                    handleState(state)
                }
            }
            telephonyCallback = callback
            tm.registerTelephonyCallback(context.mainExecutor, callback)
        } else {
            @Suppress("DEPRECATION")
            val listener = object : PhoneStateListener() {
                override fun onCallStateChanged(state: Int, phoneNumber: String?) {
                    handleState(state)
                }
            }
            phoneStateListener = listener
            @Suppress("DEPRECATION")
            tm.listen(listener, PhoneStateListener.LISTEN_CALL_STATE)
        }
    }

    @Suppress("DEPRECATION")
    fun stop() {
        val tm = telephonyManager ?: return
        if (!started) return
        started = false
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                telephonyCallback?.let { tm.unregisterTelephonyCallback(it) }
            } else {
                phoneStateListener?.let { tm.listen(it, PhoneStateListener.LISTEN_NONE) }
            }
        } catch (e: Exception) {
            // ignore
        }
        telephonyCallback = null
        phoneStateListener = null
    }

    private fun handleState(state: Int) {
        lastState = state
        val name = when (state) {
            TelephonyManager.CALL_STATE_RINGING -> "ringing"
            TelephonyManager.CALL_STATE_OFFHOOK -> "offhook"
            else -> "idle"
        }
        val payload = mutableMapOf<String, Any?>("state" to name)
        if (name == "idle") {
            lastOutgoingCall()?.let { payload.putAll(it) }
        }
        onEvent(payload)
    }

    /** 查最近 5 分钟内、与期望号码匹配的一通外呼记录 */
    private fun lastOutgoingCall(): Map<String, Any?>? {
        if (!SimHelper.hasPermission(context, Manifest.permission.READ_CALL_LOG)) return null
        // 安全修复（Aikido Deep Review #4，medium）：结果必须按号码匹配。
        // 原实现取「最近 5 分钟最新一条」，若期间有别的号码外呼/来电，
        // 接通状态与时长会被错记到当前号码上。这里用号码后 8 位归一化比对。
        val expected = expectedNumber?.filter { it.isDigit() }?.takeLast(8)
        return try {
            val cursor = context.contentResolver.query(
                CallLog.Calls.CONTENT_URI,
                arrayOf(
                    CallLog.Calls.NUMBER,
                    CallLog.Calls.DURATION,
                    CallLog.Calls.TYPE,
                    CallLog.Calls.DATE
                ),
                null,
                null,
                CallLog.Calls.DATE + " DESC"
            )
            cursor?.use { c ->
                while (c.moveToNext()) {
                    val number = c.getString(0) ?: ""
                    if (expected != null) {
                        val digits = number.filter { it.isDigit() }.takeLast(8)
                        if (digits != expected) continue
                    }
                    val duration = c.getLong(1)
                    val type = c.getInt(2)
                    val date = c.getLong(3)
                    val recent = System.currentTimeMillis() - date <= 5 * 60 * 1000L
                    if (recent) {
                        return mapOf(
                            "number" to number,
                            "durationSec" to duration,
                            "callType" to type,
                            "connected" to (type == CallLog.Calls.OUTGOING_TYPE && duration > 0)
                        )
                    }
                    // 记录按时间倒序，越往后越旧：无期望号码时只看最新一条
                    break
                }
            }
            null
        } catch (e: Exception) {
            null
        }
    }
}
