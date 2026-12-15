import 'package:auto_call_pc/pc_hub/security/pc_lock_screen.dart';
import 'package:auto_call_pc/pc_hub/security/pc_security_controller.dart';
import 'package:auto_call_pc/pc_hub/security/pc_set_pin_page.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 根级安全门：未设密码→引导设置；已锁→解锁页；解锁后才构建 [child]。
///
/// 挂在 [MaterialApp.builder] 上时位于 Navigator 之上，可覆盖设置页与所有弹窗。
/// 控制器由应用根状态持有并注入，门本身不创建、也不释放控制器。
class PcLockGate extends StatefulWidget {
  const PcLockGate({super.key, required this.controller, required this.child});

  /// 全应用唯一的安全控制器。
  final PcSecurityController controller;

  /// 解锁后要渲染的主界面（通常是 Navigator）。
  final Widget child;

  @override
  State<PcLockGate> createState() => _PcLockGateState();
}

class _PcLockGateState extends State<PcLockGate> {
  bool _initializing = true;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleKeyEvent);
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    if (!widget.controller.initialized) {
      await widget.controller.initialize();
    }
    if (mounted) setState(() => _initializing = false);
  }

  bool _handleKeyEvent(KeyEvent event) {
    widget.controller.noteActivity();
    return false;
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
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
          return _fullScreen(PcLockScreen(controller: widget.controller));
        }
        if (!widget.controller.pinConfigured) {
          return _fullScreen(PcSetPinPage(onSubmit: widget.controller.setupPin));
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
