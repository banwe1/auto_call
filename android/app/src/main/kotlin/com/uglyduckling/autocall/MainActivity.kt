package com.uglyduckling.autocall

import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {

    // 安全修复（Aikido #29803807）：MainActivity 带 MAIN + LAUNCHER，Android 12+ 强制
    // exported="true"，任何第三方 App 都能显式启动它并附带 Intent。FlutterActivity 的
    // 默认实现会把 Intent 的 "route" extra（以及 deeplinking 打开时的 data URI）上报为
    // defaultRouteName，相当于把「打开哪个页面」交给外部输入。这里固定返回 null，
    // 完全忽略外部 Intent，初始路由由 GoRouter 的 initialLocation="/" 决定。
    override fun getInitialRoute(): String? = null

    // 配合上面的 getInitialRoute()：默认实现会读 manifest 的 flutter_deeplinking_enabled
    // meta-data，在 getInitialRoute() 为 null 时改用 Intent 的 data URI 当路由。
    // 本项目当前没有该 meta-data（默认 false），这里显式返回 false 作为纵深防御，
    // 避免将来有人加上 meta-data 后重新打开这条外部可控通道。
    override fun shouldHandleDeeplinking(): Boolean = false

    private var dialBridge: DialBridge? = null

    // 功能：接收「用本 App 打开 / 分享到本 App」的纯文本文件（见 OpenFileBridge.kt）
    private var openFileBridge: OpenFileBridge? = null

    // 功能：客户资料 xlsx 导出到「下载/自动拨号」（见 ExportBridge.kt）
    private var exportBridge: ExportBridge? = null

    /** 安全修复（Aikido #29803807）：外部拉起后尚未见到真实用户操作 → 暂不恢复倒计时 */
    private var pendingForegroundResume = false

    override fun onCreate(savedInstanceState: Bundle?) {
        // 功能：先复制一份外部 Intent，再清洗原 Intent —— sanitizeLaunchIntent 会清空 VIEW 的
        // data URI，若不先复制，OpenFileBridge 就拿不到「用本 App 打开」的文件。
        val incoming = intent?.let { Intent(it) }
        // 安全修复（Aikido #29803807）：冷启动同样可能由任意第三方 App 发起，
        // 先剥离可被当作「入口」的外部输入，再交给 Flutter 引擎
        sanitizeLaunchIntent(intent)
        super.onCreate(savedInstanceState)
        openFileBridge?.handleIntent(incoming)
    }

    override fun onNewIntent(intent: Intent) {
        // 功能：同样先复制再清洗（singleTop 下 App 已运行也能接新的文件/分享）
        val incoming = Intent(intent)
        // launchMode=singleTop：同一个实例被再次拉起时，同样按不可信输入清洗。
        // 注意：这里不能重置 pendingForegroundResume —— 若此刻正等真人触摸，
        // 外部再次拉起不应让「等待触摸」的要求失效（onResume 会自己再判定一次）
        sanitizeLaunchIntent(intent)
        super.onNewIntent(intent)
        openFileBridge?.handleIntent(incoming)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        dialBridge = DialBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        openFileBridge = OpenFileBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        exportBridge = ExportBridge(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        dialBridge?.onRequestPermissionsResult(requestCode, grantResults)
    }

    override fun onResume() {
        super.onResume()
        if (!AutoDialService.isWaitingForApp()) {
            // 服务没在等「App 回到前台」→ 行为与改造前完全一致
            pendingForegroundResume = false
            AutoDialService.onAppForeground()
            return
        }
        if (AutoDialService.consumeAutoReturn()) {
            // 挂断后由本进程（无障碍服务）自动切回前台，保持连拨不中断
            pendingForegroundResume = false
            AutoDialService.onAppForeground()
        } else {
            // 安全修复（Aikido #29803807）：倒计时正处于「等 App 回前台」时，
            // 除自家自动回前台外一律不恢复——否则任意第三方 App 只需显式启动本 Activity，
            // 就能在没有真人操作的情况下让批次继续拨号。改为等真实触摸/按键后恢复。
            pendingForegroundResume = true
            AutoDialService.onAppForegroundNeedsTouch()
        }
    }

    override fun onUserInteraction() {
        super.onUserInteraction()
        if (!pendingForegroundResume) return
        // 安全修复（Aikido #29803807）：真人触摸/按键 → 视为「回到 App」，从剩余秒数继续
        pendingForegroundResume = false
        AutoDialService.onAppForeground()
    }

    /**
     * 安全修复（Aikido #29803807）：剥离外部可写进 Intent 的「入口」输入。
     * 只清 data URI 与入口相关 extra；通知点击、无障碍回前台、fluwx 回调都只用自己的
     * extra，不受影响。
     */
    private fun sanitizeLaunchIntent(launchIntent: Intent?) {
        if (launchIntent == null) return
        // deeplinking 已关闭，data URI 本就不会被使用，这里清空作为纵深防御
        launchIntent.data = null
        // 外部指定的路由 / Dart 入口会让引擎按攻击者的选择初始化
        launchIntent.removeExtra(EXTRA_ROUTE)
        launchIntent.removeExtra(EXTRA_DART_ENTRYPOINT)
        launchIntent.removeExtra(EXTRA_DART_ENTRYPOINT_ARGS)
    }

    override fun onPause() {
        // App 离开前台 → 冻结倒计时
        AutoDialService.onAppBackground()
        super.onPause()
    }

    private companion object {
        /**
         * 以下三个 key 与引擎 FlutterActivityLaunchConfigs 里的包内可见常量一致：
         * EXTRA_INITIAL_ROUTE = "route"、EXTRA_DART_ENTRYPOINT = "dart_entrypoint"、
         * EXTRA_DART_ENTRYPOINT_ARGS = "dart_entrypoint_args"（引擎未公开这些常量，
         * 只能写字面量；升级引擎时需复查）
         */
        const val EXTRA_ROUTE = "route"
        const val EXTRA_DART_ENTRYPOINT = "dart_entrypoint"
        const val EXTRA_DART_ENTRYPOINT_ARGS = "dart_entrypoint_args"
    }
}

