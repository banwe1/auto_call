import 'dart:async';

import 'package:auto_call_pc/pc_hub/security/pc_change_pin_dialog.dart';
import 'package:auto_call_pc/pc_hub/security/pc_security_controller.dart';
import 'package:material_ui/material_ui.dart';

/// 设置页「安全设置」卡：密码状态、修改密码、自动锁定时间、立即锁定。
class PcSecuritySettingsCard extends StatelessWidget {
  const PcSecuritySettingsCard({
    super.key,
    required this.controller,
    required this.autoLockMinutes,
    required this.onAutoLockChanged,
  });

  final PcSecurityController controller;

  /// 当前自动锁定分钟数；0 表示永不自动锁定。
  final int autoLockMinutes;

  /// 自动锁定时间变更回调；由设置页回写界面状态并持久化。
  final ValueChanged<int> onAutoLockChanged;

  static const List<int> _autoLockOptions = <int>[0, 1, 5, 10, 15, 30];

  static String _autoLockLabel(int minutes) {
    if (minutes <= 0) return '永不自动锁定';
    return '$minutes 分钟';
  }

  Future<void> _changePin(BuildContext context) async {
    final bool? changed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => PcChangePinDialog(controller: controller),
    );
    if (changed == true && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('登录密码已修改')));
    }
  }

  Future<void> _lockNow(BuildContext context) async {
    // 先回到主页，再让根级锁屏门覆盖整个 Navigator，避免设置页压在锁屏上。
    final NavigatorState navigator = Navigator.of(context);
    navigator.popUntil((Route<dynamic> route) => route.isFirst);
    await controller.requestLock();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: AnimatedBuilder(
          animation: controller,
          builder: (BuildContext context, Widget? _) {
            final int value = _autoLockOptions.contains(autoLockMinutes)
                ? autoLockMinutes
                : 5;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('安全设置', style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                Row(
                  children: <Widget>[
                    Icon(
                      controller.pinConfigured
                          ? Icons.lock
                          : Icons.lock_open_outlined,
                      size: 18,
                      color: controller.pinConfigured
                          ? theme.colorScheme.primary
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Text(controller.pinConfigured ? '已设置登录密码' : '未设置登录密码'),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: <Widget>[
                    const SizedBox(width: 88, child: Text('自动锁定')),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          border: Border.all(color: const Color(0xFFD0D5DD)),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<int>(
                            value: value,
                            isExpanded: true,
                            items: <DropdownMenuItem<int>>[
                              for (final int minutes in _autoLockOptions)
                                DropdownMenuItem<int>(
                                  value: minutes,
                                  child: Text(_autoLockLabel(minutes)),
                                ),
                            ],
                            onChanged: (int? minutes) {
                              if (minutes != null) onAutoLockChanged(minutes);
                            },
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '0 表示永不自动锁定；其余时间从最后一次鼠标或键盘操作开始计算。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: <Widget>[
                    OutlinedButton.icon(
                      onPressed: controller.busy
                          ? null
                          : () => unawaited(_changePin(context)),
                      icon: const Icon(Icons.password),
                      label: const Text('修改密码'),
                    ),
                    FilledButton.icon(
                      onPressed: controller.busy || !controller.pinConfigured
                          ? null
                          : () => unawaited(_lockNow(context)),
                      icon: const Icon(Icons.lock_outline),
                      label: const Text('立即锁定'),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
