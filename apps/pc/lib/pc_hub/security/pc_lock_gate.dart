import 'package:auto_call_pc/pc_hub/security/pc_lock_screen.dart';
import 'package:auto_call_pc/pc_hub/security/pc_security_controller.dart';
import 'package:auto_call_pc/pc_hub/security/pc_set_pin_page.dart';
import 'package:material_ui/material_ui.dart';

/// 根级安全门：未设密码→引导设置；已锁→解锁页；解锁后才构建 [child]。
///
/// 因此 PC Hub 主界面（及其网络服务）只在通过认证后才会被构建与启动。
class PcLockGate extends StatefulWidget {
  const PcLockGate({super.key, required this.child, this.controller});

  /// 解锁后要渲染的主界面。
  final Widget child;

  /// 可注入控制器（测试用）；为空时自建并负责释放。
  final PcSecurityController? controller;

  @override
  State<PcLockGate> createState() => _PcLockGateState();
}

class _PcLockGateState extends State<PcLockGate> {
  late final PcSecurityController _controller;
  late final bool _ownsController;
  bool _initializing = true;
  bool _skippedSetup = false;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? PcSecurityController();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    await _controller.initialize();
    if (mounted) setState(() => _initializing = false);
  }

  @override
  void dispose() {
    if (_ownsController) _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_initializing) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? _) {
        if (!_controller.initialized) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (_controller.pinConfigured && _controller.locked) {
          return PcLockScreen(controller: _controller);
        }
        if (!_controller.pinConfigured && !_skippedSetup) {
          return PcSetPinPage(
            onSubmit: _controller.setupPin,
            onSkip: () {
              setState(() => _skippedSetup = true);
              _controller.skipSetup();
            },
          );
        }
        return Listener(
          onPointerDown: (_) => _controller.noteActivity(),
          onPointerMove: (_) => _controller.noteActivity(),
          onPointerSignal: (_) => _controller.noteActivity(),
          child: widget.child,
        );
      },
    );
  }
}
