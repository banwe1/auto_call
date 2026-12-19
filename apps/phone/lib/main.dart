import 'dart:async';

import 'package:auto_call/viewmodels/CustomerProvider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'routes/AppRouter.dart';
import 'constants/AppConstants.dart';
import 'stores/StorageService.dart';
import 'components/CommonToast.dart';
import 'utils/NotificationService.dart';
import 'utils/ForegroundServiceManager.dart';
import 'viewmodels/ThemeProvider.dart';
import 'services/IncomingFileChannel.dart';
import 'services/IncomingFileHandler.dart';
import 'services/PcHubAutoSyncProvider.dart';
import 'security/MobileLockGate.dart';
import 'security/MobileSecurityController.dart';
import 'services/DialPagePresence.dart';

/// 应用启动入口
void main() async {
  // 确保 Flutter 绑定初始化（异步操作前置条件）
  WidgetsFlutterBinding.ensureInitialized();
  // 注册前后台观察者，供 PC 联动命令判断是否允许开始/推进拨号。
  DialPagePresence.instance.attach();

  // 功能：接收「用本 App 打开 / 分享到本 App」的纯文本文件（Android）。
  // 注册推送回调；冷启动竞态在 runApp 后用 getPendingOpenFile 兜底。
  IncomingFileChannel.setHandler(handleIncomingFile);

  // 1. 初始化本地通知服务
  final notificationService = NotificationService();
  await notificationService.init();
  await notificationService.requestPermissions();

  // 2. 初始化前台服务（Android 保活常驻通知）
  final foregroundService = ForegroundServiceManager();
  foregroundService.init();
  await foregroundService.start();

  // 3. 初始化持久化存储服务 (Isar / SharedPreferences)
  final storage = StorageService();
  try {
    await storage.init();
  } catch (e, st) {
    debugPrint('本地数据库初始化失败: $e\n$st');
  }

  runApp(
    ProviderScope(
      overrides: [
        // 注入存储服务单例
        storageServiceProvider.overrideWithValue(storage),
      ],
      child: const MyApp(),
    ),
  );

  // 冷启动兜底：原生可能在 handler 注册前已收到文件，补拉一次。
  IncomingFileChannel.getPendingOpenFile().then((IncomingFile? file) {
    if (file != null) handleIncomingFile(file);
  });
}

/// 应用根组件
class MyApp extends ConsumerWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 启动 PC Hub 自动同步（WebSocket 实时 + 定时兜底）；幂等，未配对时保持待命。
    final autoSync = ref.watch(pcHubAutoSyncProvider);
    if (!autoSync.started) unawaited(autoSync.start());

    // 监听主题状态变化，确保 UI 能够实时响应切换
    final themeMode = ref.watch(themeProvider);
    // 应用锁控制器：冷启动、后台恢复与手动锁定都通过根级锁屏门处理。
    final mobileSecurity = ref.watch(mobileSecurityControllerProvider);
    // 根据当前模式获取 ThemeData 对象
    final themeData =
        ref.read(themeProvider.notifier).getThemeDataByMode(themeMode, context);

    return MaterialApp.router(
      title: AppConstants.APP_NAME,
      debugShowCheckedModeBanner: false,
      // 注册全局 ScaffoldMessenger 状态 Key，用于无 context 弹出 Toast
      scaffoldMessengerKey: scaffoldMessengerKey,
      theme: themeData,
      // 使用 GoRouter 路由配置
      routerConfig: router,
      // 根级应用锁：覆盖所有路由与弹窗，未解锁不构建业务界面。
      builder: (BuildContext context, Widget? child) => MobileLockGate(
        controller: mobileSecurity,
        child: child ?? const SizedBox.shrink(),
      ),
      // 中文本地化：日期选择器显示"取消/确定"、周一开头
      locale: const Locale('zh', 'CN'),
      supportedLocales: const <Locale>[
        Locale('zh', 'CN'),
        Locale('en', 'US'),
      ],
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
    );
  }
}
