import 'package:auto_call_pc/pc_hub/pc_hub_server.dart';
import 'package:material_ui/material_ui.dart';

/// 首次连接授权弹窗：不可点遮罩关闭，必须明确同意或拒绝。
Future<bool> showDeviceAuthorizationDialog(
  BuildContext context,
  PcHubAuthorizationRequest request,
) async {
  final bool? approved = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (BuildContext dialogContext) {
      final ThemeData theme = Theme.of(dialogContext);
      return PopScope(
        canPop: false,
        child: AlertDialog(
          title: const Text('设备请求连接'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(
                      Icons.smartphone,
                      size: 36,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        request.deviceName,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text('设备 ${request.deviceName}（${request.ip}）请求连接，是否允许？'),
                const SizedBox(height: 8),
                if (request.platform.isNotEmpty)
                  Text(
                    '平台：${request.platform}',
                    style: theme.textTheme.bodySmall,
                  ),
                if (request.systemVersion.isNotEmpty)
                  Text(
                    '系统：${request.systemVersion}',
                    style: theme.textTheme.bodySmall,
                  ),
                if (request.batteryLevel != null)
                  Text(
                    '电量：${request.batteryLevel}%',
                    style: theme.textTheme.bodySmall,
                  ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('拒绝'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('同意并信任'),
            ),
          ],
        ),
      );
    },
  );
  return approved ?? false;
}
