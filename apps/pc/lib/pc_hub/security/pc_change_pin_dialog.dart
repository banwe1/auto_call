import 'dart:async';

import 'package:auto_call_pc/pc_hub/security/pc_security_controller.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 修改登录密码对话框：旧 PIN + 新 PIN + 确认新 PIN。
class PcChangePinDialog extends StatefulWidget {
  const PcChangePinDialog({super.key, required this.controller});

  final PcSecurityController controller;

  @override
  State<PcChangePinDialog> createState() => _PcChangePinDialogState();
}

class _PcChangePinDialogState extends State<PcChangePinDialog> {
  final TextEditingController _oldPin = TextEditingController();
  final TextEditingController _newPin = TextEditingController();
  final TextEditingController _confirm = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _oldPin.dispose();
    _newPin.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final String oldPin = _oldPin.text.trim();
    final String newPin = _newPin.text.trim();
    if (oldPin.isEmpty) {
      setState(() => _error = '请输入原密码');
      return;
    }
    if (!RegExp(r'^\d{4,6}$').hasMatch(newPin)) {
      setState(() => _error = '新密码需为 4–6 位数字');
      return;
    }
    if (newPin != _confirm.text.trim()) {
      setState(() => _error = '两次输入的新密码不一致');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final PcChangePinResult result = await widget.controller.changePin(
      oldPin: oldPin,
      newPin: newPin,
    );
    if (!mounted) return;
    if (result == PcChangePinResult.success) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _busy = false;
      _error = switch (result) {
        PcChangePinResult.wrongOldPin => '原密码不正确',
        PcChangePinResult.invalidFormat => '新密码需为 4–6 位数字',
        PcChangePinResult.lockedOut => '尝试次数过多，请稍后再试',
        PcChangePinResult.storageError => '保存失败，请重试',
        PcChangePinResult.success => '',
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('修改登录密码'),
      content: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextField(
              controller: _oldPin,
              autofocus: true,
              obscureText: true,
              keyboardType: TextInputType.number,
              inputFormatters: <TextInputFormatter>[
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              decoration: const InputDecoration(
                labelText: '原密码',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _newPin,
              obscureText: true,
              keyboardType: TextInputType.number,
              inputFormatters: <TextInputFormatter>[
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              decoration: const InputDecoration(
                labelText: '新密码（4–6 位数字）',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _confirm,
              obscureText: true,
              keyboardType: TextInputType.number,
              inputFormatters: <TextInputFormatter>[
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              onSubmitted: (_) => unawaited(_submit()),
              decoration: const InputDecoration(
                labelText: '确认新密码',
                border: OutlineInputBorder(),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  _error!,
                  style: const TextStyle(color: Colors.red, fontSize: 12.5),
                ),
              ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _busy ? null : () => unawaited(_submit()),
          child: Text(_busy ? '保存中…' : '保存'),
        ),
      ],
    );
  }
}
