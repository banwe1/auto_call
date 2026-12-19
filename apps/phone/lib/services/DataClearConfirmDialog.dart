import 'package:flutter/material.dart';

import '../constants/AppConstants.dart';

/// 数据清空二次确认：必须输入「清空」或当前本机名称。
Future<bool> showDataClearConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String deviceName,
}) async {
  final TextEditingController controller = TextEditingController();
  String? error;
  final bool? confirmed = await showDialog<bool>(
    context: context,
    builder: (BuildContext ctx) => StatefulBuilder(
      builder: (BuildContext context, StateSetter setDialogState) =>
          AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(message),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              decoration: InputDecoration(
                labelText: '输入「清空」或本机名称以确认',
                hintText: deviceName,
                errorText: error,
              ),
              onChanged: (_) {
                if (error != null) setDialogState(() => error = null);
              },
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text(AppConstants.BTN_CANCEL),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () {
              final String input = controller.text.trim();
              if (input != '清空' && input != deviceName) {
                setDialogState(() => error = '请输入「清空」或本机名称');
                return;
              }
              Navigator.of(ctx).pop(true);
            },
            child: const Text('确认清空'),
          ),
        ],
      ),
    ),
  );
  controller.dispose();
  return confirmed == true;
}
