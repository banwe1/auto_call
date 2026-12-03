package com.uglyduckling.autocall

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

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        dialBridge = DialBridge(this, flutterEngine.dartExecutor.binaryMessenger)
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
        // App 回到前台 → 继续拨号倒计时
        AutoDialService.onAppForeground()
    }

    override fun onPause() {
        // App 离开前台 → 冻结倒计时
        AutoDialService.onAppBackground()
        super.onPause()
    }
}

