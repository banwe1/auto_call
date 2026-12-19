import 'package:flutter/material.dart';

import 'MobileLockScreen.dart';
import 'MobileSecurityController.dart';
import 'MobileSetPinPage.dart';

/// 根级应用锁门：未设 PIN→引导设置；已锁→解锁页；解锁后才构建 [child]。
///
/// 挂在 [MaterialApp.builder] 上时位于 Navigator 之上，可覆盖所有路由与弹窗。
class MobileLockGate extends StatefulWidget {
  const MobileLockGate({
    super.key,
    required this.controller,
    required this.child,
  });

  final MobileSecurityController controller;
  final Widget child;

  @override
  State<MobileLockGate> createState() => _MobileLockGateState();
}

class _MobileLockGateState extends State<MobileLockGate>
    with WidgetsBindingObserver {
  bool _initializing = true;
  DateTime? _pausedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    if (!widget.controller.initialized) {
      await widget.controller.initialize();
    }
    if (mounted) setState(() => _initializing = false);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _pausedAt = DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final DateTime? pausedAt = _pausedAt;
      _pausedAt = null;
      widget.controller.lockIfIdleSince(pausedAt);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_initializing) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (BuildContext context, Widget? _) {
        if (!widget.controller.initialized) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (widget.controller.pinConfigured && widget.controller.locked) {
          return _fullScreen(MobileLockScreen(controller: widget.controller));
        }
        if (!widget.controller.pinConfigured) {
          return _fullScreen(
            MobileSetPinPage(onSubmit: widget.controller.setupPin),
          );
        }
        return Listener(
          onPointerDown: (_) => widget.controller.noteActivity(),
          onPointerMove: (_) => widget.controller.noteActivity(),
          onPointerSignal: (_) => widget.controller.noteActivity(),
          child: widget.child,
        );
      },
    );
  }

  /// 锁屏/设 PIN 页位于 Navigator 之外时需要自己的 Overlay（输入框依赖它）。
  Widget _fullScreen(Widget page) {
    return Navigator(
      onGenerateRoute: (RouteSettings settings) =>
          MaterialPageRoute<void>(builder: (_) => page),
    );
  }
}
