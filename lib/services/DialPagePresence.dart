import 'package:flutter/widgets.dart';

/// 记录手机端「应用是否在前台」与「当前是否处于拨号页」，供 PC 联动命令做即时校验。
///
/// 任务书 §11.6：仅当手机处于前台且位于拨号页时才允许开始/推进拨号，
/// 否则应立即拒绝并回传原因码（不排队、不缓存、不补执行）。`stop` 例外。
class DialPagePresence with WidgetsBindingObserver {
  DialPagePresence._();

  /// 进程内单例。
  static final DialPagePresence instance = DialPagePresence._();

  bool _foreground = true;
  int _dialPageDepth = 0;
  bool _attached = false;

  /// 当前是否在前台。
  bool get foreground => _foreground;

  /// 当前是否停留在拨号页（可能有多层路由叠加，用计数表达）。
  bool get onDialPage => _dialPageDepth > 0;

  /// 是否可接收「开始/推进拨号」类命令。
  bool get canAcceptDialCommand => _foreground && onDialPage;

  /// 注册生命周期观察者；重复调用幂等。
  void attach() {
    if (_attached) return;
    _attached = true;
    WidgetsBinding.instance.addObserver(this);
  }

  /// 进入拨号页（在拨号页 [initState] 调用）。
  void enterDialPage() => _dialPageDepth++;

  /// 离开拨号页（在拨号页 [dispose] 调用）。
  void leaveDialPage() {
    if (_dialPageDepth > 0) _dialPageDepth--;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
  }
}
