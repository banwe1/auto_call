import 'package:flutter/material.dart';

import '../constants/AppConstants.dart';

/// 全局 ScaffoldMessengerKey，用于在没有 context 的情况下显示 SnackBar
final GlobalKey<ScaffoldMessengerState> scaffoldMessengerKey =
    GlobalKey<ScaffoldMessengerState>();

/// 通用提示组件封装。
///
/// 统一样式：**无背景色、无图标、只有一行文字**（12sp），
/// 颜色随主题（浅色模式黑字 / 深色模式白字），900ms 后自动消失。
///
/// 四个公共方法共用同一个私有 [_show]，改样式只需要改一处。
class CommonToast {
  /// 浮动提示距底部距离：避开底部导航栏与页面底部操作按钮
  static const EdgeInsets _floatingMargin =
      EdgeInsets.fromLTRB(16, 0, 16, AppConstants.TOAST_BOTTOM_MARGIN);

  static const Duration _defaultDuration = Duration(milliseconds: 900);

  /// 获取 ScaffoldMessengerState
  static ScaffoldMessengerState? _getMessenger(BuildContext? context) {
    if (context != null) {
      return ScaffoldMessenger.of(context);
    }
    return scaffoldMessengerKey.currentState;
  }

  /// 取当前主题下的文字颜色（浅色≈黑 / 深色≈白）
  static Color _textColor(BuildContext? context) {
    final BuildContext? ctx = context ?? scaffoldMessengerKey.currentContext;
    if (ctx == null) return const Color(0xFF333333);
    return Theme.of(ctx).colorScheme.onSurface;
  }

  /// 显示普通提示
  static void show(String message,
      {BuildContext? context, Duration? duration}) {
    _show(message, context: context, duration: duration);
  }

  /// 显示成功提示（样式与普通提示一致，仅语义区分）
  static void success(String message, {BuildContext? context}) {
    _show(message, context: context);
  }

  /// 显示错误提示（样式与普通提示一致，仅语义区分）
  static void error(String message, {BuildContext? context}) {
    _show(message, context: context);
  }

  /// 显示警告提示（样式与普通提示一致，仅语义区分）
  static void warning(String message, {BuildContext? context}) {
    _show(message, context: context);
  }

  /// 唯一的提示构造处：无背景、无阴影、无内边距，视觉上只是一行浮动的文字
  static void _show(String message,
      {BuildContext? context, Duration? duration}) {
    _getMessenger(context)?.showSnackBar(
      SnackBar(
        content: Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: _textColor(context)),
        ),
        duration: duration ?? _defaultDuration,
        backgroundColor: Colors.transparent,
        elevation: 0,
        padding: EdgeInsets.zero,
        behavior: SnackBarBehavior.floating,
        margin: _floatingMargin,
      ),
    );
  }
}
