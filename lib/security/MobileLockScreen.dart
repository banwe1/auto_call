import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'MobileSecurityController.dart';

/// 解锁页：输入 6 位应用锁 PIN 解除锁定。
class MobileLockScreen extends StatefulWidget {
  const MobileLockScreen({super.key, required this.controller});

  final MobileSecurityController controller;

  @override
  State<MobileLockScreen> createState() => _MobileLockScreenState();
}

class _MobileLockScreenState extends State<MobileLockScreen> {
  final TextEditingController _pin = TextEditingController();
  String? _error;
  bool _busy = false;
  Timer? _countdown;

  @override
  void initState() {
    super.initState();
    _countdown = Timer.periodic(const Duration(seconds: 1), (_) {
      if (widget.controller.remainingLockoutSeconds > 0 && mounted) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _countdown?.cancel();
    _pin.dispose();
    super.dispose();
  }

  Future<void> _unlock() async {
    if (_busy) return;
    final int wait = widget.controller.remainingLockoutSeconds;
    if (wait > 0) {
      setState(() => _error = '尝试过于频繁，请 $wait 秒后重试');
      return;
    }
    final String pin = _pin.text.trim();
    if (pin.isEmpty) {
      setState(() => _error = '请输入应用锁密码');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    FocusManager.instance.primaryFocus?.unfocus();
    final MobileUnlockResult result = await widget.controller.unlock(pin);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (result.status == MobileUnlockStatus.wrong) {
        _error = result.remainingSeconds > 0
            ? '密码错误，已连续失败 ${result.failCount} 次，请 ${result.remainingSeconds} 秒后重试'
            : '密码错误（第 ${result.failCount} 次）';
        _pin.clear();
      } else if (result.status == MobileUnlockStatus.lockedOut) {
        _error = '尝试过于频繁，请 ${result.remainingSeconds} 秒后重试';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final int wait = widget.controller.remainingLockoutSeconds;
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: const Color(0xFFF5F6F8),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Card(
              margin: const EdgeInsets.all(24),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Icon(Icons.lock_outline,
                            color: theme.colorScheme.primary),
                        const SizedBox(width: 8),
                        Text('已锁定', style: theme.textTheme.titleLarge),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      '请输入 6 位应用锁密码解锁外呼助手。',
                      style:
                          TextStyle(fontSize: 12.5, color: Color(0xFF667085)),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _pin,
                      autofocus: true,
                      obscureText: true,
                      enabled: wait == 0 && !_busy,
                      keyboardType: TextInputType.number,
                      inputFormatters: <TextInputFormatter>[
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(6),
                      ],
                      onSubmitted: (_) => unawaited(_unlock()),
                      decoration: InputDecoration(
                        labelText: '应用锁密码',
                        border: const OutlineInputBorder(),
                        errorText: _error,
                        suffixIcon: IconButton(
                          tooltip: '解锁',
                          onPressed: wait == 0 && !_busy
                              ? () => unawaited(_unlock())
                              : null,
                          icon: _busy
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.login),
                        ),
                      ),
                    ),
                    if (wait > 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(
                          '尝试过于频繁，请 $wait 秒后重试',
                          style: const TextStyle(
                            color: Colors.orange,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: wait == 0 && !_busy
                            ? () => unawaited(_unlock())
                            : null,
                        child: const Text('解锁'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
