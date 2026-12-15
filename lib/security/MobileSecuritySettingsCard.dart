import 'dart:async';

import 'package:flutter/material.dart';

import 'MobileChangePinDialog.dart';
import 'MobileSecurityController.dart';

/// 设置页「应用锁」卡：密码状态、修改密码、自动锁定时间、立即锁定。
class MobileSecuritySettingsCard extends StatelessWidget {
  const MobileSecuritySettingsCard({super.key, required this.controller});

  final MobileSecurityController controller;

  static const List<int> _autoLockOptions = <int>[0, 1, 5, 10, 15, 30];

  static String _autoLockLabel(int minutes) {
    if (minutes <= 0) return '永不自动锁定';
    return '$minutes 分钟';
  }

  Future<void> _changePin(BuildContext context) async {
    final bool? changed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) =>
          MobileChangePinDialog(controller: controller),
    );
    if (changed == true && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('应用锁密码已修改')));
    }
  }

  Future<void> _lockNow() async {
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
            final int value =
                _autoLockOptions.contains(controller.autoLockMinutes)
                    ? controller.autoLockMinutes
                    : 5;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('应用锁', style: theme.textTheme.titleMedium),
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
                    Text(controller.pinConfigured ? '已设置应用锁密码' : '未设置应用锁密码'),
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
                              if (minutes != null) {
                                controller.updateAutoLockMinutes(minutes);
                              }
                            },
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '0 表示永不自动锁定；其余时间从最后一次触摸屏幕或按键开始计算。',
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
                          : () => unawaited(_lockNow()),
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
