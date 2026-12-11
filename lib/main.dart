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
import 'utils/FluwxInstance.dart';
import 'viewmodels/ThemeProvider.dart';
import 'services/IncomingFileChannel.dart';
import 'services/IncomingFileHandler.dart';
import 'services/PcHubAutoSyncProvider.dart';

/// 应用启动入口
void main() async {
  // 确保 Flutter 绑定初始化（异步操作前置条件）
  WidgetsFlutterBinding.ensureInitialized();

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

  // 4. 初始化微信 SDK（未注入 AppID 时跳过，避免空值注册失败）
  if (AppConstants.WECHAT_APP_ID.isEmpty) {
    debugPrint('未注入微信 AppID（--dart-define=WECHAT_APP_ID=...），已跳过微信 SDK 注册');
  } else {
    await fluwxInstance.registerApi(
      appId: AppConstants.WECHAT_APP_ID,
      universalLink: AppConstants.WECHAT_UNIVERSAL_LINK,
    );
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
