import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../components/CommonToast.dart';
import '../../../components/CustomAppBar.dart';
import '../../../constants/AppConstants.dart';
import '../../../services/DataClearConfirmDialog.dart';
import '../../../services/MobileDataWiper.dart';
import '../../../services/PcHubAutoSync.dart';
import '../../../services/PcHubAutoSyncProvider.dart';
import '../../../services/PcHubSettingsStore.dart';

/// 数据管理：本机业务数据清空、同步缓存重置、解除配对并清空。
class DataManagementPage extends ConsumerStatefulWidget {
  const DataManagementPage({super.key});

  @override
  ConsumerState<DataManagementPage> createState() => _DataManagementPageState();
}

class _DataManagementPageState extends ConsumerState<DataManagementPage> {
  bool _busy = false;
  int _pending = 0;
  String _deviceName = '我的手机';

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    try {
      final PcHubSettingsStore store = ref.read(pcHubSettingsStoreProvider);
      final PcHubDeviceIdentity identity = await store.loadIdentity();
      final int pending =
          await ref.read(pcHubManualSyncProvider).pendingUploadCount();
      if (!mounted) return;
      setState(() {
        _deviceName = identity.name;
        _pending = pending;
      });
    } catch (_) {
      if (!mounted) return;
      CommonToast.error('读取本地状态失败，请重试', context: context);
    }
  }

  Future<bool> _runBusy(Future<void> Function() action) async {
    if (_busy) return false;
    setState(() => _busy = true);
    try {
      await action();
      await _reload();
      return true;
    } catch (_) {
      if (mounted) {
        CommonToast.error('操作失败，请重试', context: context);
      }
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(String title, String message) async {
    return showDataClearConfirmDialog(
      context,
      title: title,
      message: message,
      deviceName: _deviceName,
    );
  }

  Future<void> _clearBusinessData() async {
    if (_busy) return;
    int pending;
    try {
      pending = await ref.read(pcHubManualSyncProvider).pendingUploadCount();
    } catch (_) {
      if (mounted) {
        CommonToast.error('读取待同步数量失败，请重试', context: context);
      }
      return;
    }
    if (!mounted) return;
    if (pending > 0) {
      final String? choice = await showDialog<String>(
        context: context,
        builder: (BuildContext ctx) => AlertDialog(
          title: const Text('存在未同步记录'),
          content: Text('有 $pending 条未同步记录，清空后将丢失。建议先上传到电脑，再清空本地数据。'),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop('cancel'),
              child: const Text(AppConstants.BTN_CANCEL),
            ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              onPressed: () => Navigator.of(ctx).pop('force'),
              child: const Text('强制清空'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop('upload'),
              child: const Text('先上传再清空'),
            ),
          ],
        ),
      );
      if (choice == null || choice == 'cancel' || !mounted) return;
      if (choice == 'upload') {
        try {
          await ref.read(pcHubManualSyncProvider).upload();
          final int left =
              await ref.read(pcHubManualSyncProvider).pendingUploadCount();
          if (left > 0) {
            if (mounted) {
              CommonToast.error('仍有 $left 条未同步，已取消清空', context: context);
            }
            return;
          }
        } catch (_) {
          if (mounted) {
            CommonToast.error('上传失败，已取消清空', context: context);
          }
          return;
        }
      }
    }
    final bool confirmed = await _confirm(
      '清空本地业务数据',
      '将清除联系人、通话批次、跟进记录、应用层通话记录缓存与同步游标。'
          '设备编号、本机名称、配对信息与 Token 会保留；操作不可恢复。',
    );
    if (!confirmed || !mounted) return;
    final bool cleared = await _runBusy(() async {
      final PcHubAutoSync autoSync = ref.read(pcHubAutoSyncProvider);
      await autoSync.stop();
      await ref
          .read(mobileDataWiperProvider)
          .wipe(MobileDataClearScope.businessData);
      await autoSync.start();
      // 已清空同步游标，下一次自动同步会按全量拉取；这里不立即回填，
      // 避免用户刚清空就看到数据被同步恢复。
    });
    if (cleared && mounted) {
      CommonToast.success('本地业务数据已清空', context: context);
    }
  }

  Future<void> _resetSyncCache() async {
    if (_busy) return;
    final bool confirmed = await _confirm(
      '重置同步缓存',
      '仅清除上次同步时间与待推送队列，不删除联系人、批次与通话记录。'
          '下次同步会重新拉取全量数据。',
    );
    if (!confirmed || !mounted) return;
    final bool reset = await _runBusy(() async {
      final PcHubAutoSync autoSync = ref.read(pcHubAutoSyncProvider);
      await autoSync.stop();
      await ref
          .read(mobileDataWiperProvider)
          .wipe(MobileDataClearScope.syncCache);
      await autoSync.start();
      // 游标已重置，下一次自动同步会全量拉取。
    });
    if (reset && mounted) {
      CommonToast.success('同步缓存已重置', context: context);
    }
  }

  Future<void> _unpairAndClear() async {
    if (_busy) return;
    final bool confirmed = await _confirm(
      '解除配对并清空',
      '将清除本地业务数据、同步缓存、当前配对信息与 Token，并回到未配对状态。'
          '设备编号与本机名称保留；操作不可恢复。',
    );
    if (!confirmed || !mounted) return;
    final bool cleared = await _runBusy(() async {
      final PcHubAutoSync autoSync = ref.read(pcHubAutoSyncProvider);
      await autoSync.stop();
      await ref
          .read(mobileDataWiperProvider)
          .wipe(MobileDataClearScope.unpairAndClear);
      await autoSync.reconfigure();
    });
    if (cleared && mounted) {
      CommonToast.success('已解除配对并清空本地数据', context: context);
    }
  }

  Widget _buildActionCard({
    required IconData icon,
    required String title,
    required String description,
    required String buttonText,
    required VoidCallback? onPressed,
    bool danger = false,
  }) {
    final Color color =
        danger ? Colors.red : Theme.of(context).colorScheme.primary;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(icon, color: color),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(description),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                style: danger
                    ? FilledButton.styleFrom(backgroundColor: Colors.red)
                    : null,
                onPressed: _busy ? null : onPressed,
                child: Text(buttonText),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const CustomAppBar(
        title: '数据管理',
        showDefaultActions: false,
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppConstants.PADDING),
        children: <Widget>[
          Card(
            child: ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('本机与同步状态'),
              subtitle: Text('本机名称：$_deviceName\n待同步记录：$_pending 条'),
              isThreeLine: true,
            ),
          ),
          if (_busy) const LinearProgressIndicator(),
          const SizedBox(height: 8),
          _buildActionCard(
            icon: Icons.delete_sweep_outlined,
            title: '清空本地业务数据',
            description: '清除联系人、批次、跟进记录、通话记录缓存与同步游标；'
                '保留设备编号、本机名称、配对信息与 Token。',
            buttonText: '清空业务数据',
            onPressed: _clearBusinessData,
            danger: true,
          ),
          const SizedBox(height: 12),
          _buildActionCard(
            icon: Icons.sync_problem_outlined,
            title: '重置同步缓存',
            description: '仅清除上次同步时间与待推送队列，不删除业务数据。',
            buttonText: '重置同步缓存',
            onPressed: _resetSyncCache,
          ),
          const SizedBox(height: 12),
          _buildActionCard(
            icon: Icons.link_off,
            title: '解除配对并清空',
            description: '清除业务数据、同步缓存、配对信息与 Token，回到未配对状态。',
            buttonText: '解除配对并清空',
            onPressed: _unpairAndClear,
            danger: true,
          ),
        ],
      ),
    );
  }
}
