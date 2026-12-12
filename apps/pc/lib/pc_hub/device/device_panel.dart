import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_server.dart';
import 'package:material_ui/material_ui.dart';

/// 设备面板：展示在线手机、当前拨号进度与手机批次（只读）。
class DevicePanel extends StatelessWidget {
  const DevicePanel({
    super.key,
    required this.devices,
    required this.onRequestBatches,
  });

  final List<PcDeviceSession> devices;
  final VoidCallback onRequestBatches;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('在线设备（${devices.length}）'),
      content: SizedBox(
        width: 560,
        height: 420,
        child: devices.isEmpty
            ? const Center(
                child: Text('暂无在线手机，请让手机端在「同步」页连接本机'),
              )
            : ListView.separated(
                itemCount: devices.length,
                separatorBuilder: (BuildContext _, int _) =>
                    const Divider(height: 16),
                itemBuilder: (BuildContext context, int index) {
                  final PcDeviceSession d = devices[index];
                  final DialStatus? s = d.status;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '${d.deviceName.isEmpty ? d.deviceId : d.deviceName}'
                        ' · ${d.platform} · v${d.appVersion}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      if (s != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            '任务 ${s.taskId}：'
                            '${s.running ? (s.paused ? '已暂停' : '进行中') : '空闲'}'
                            '  ${s.index}/${s.total}  ${s.phase}',
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        ),
                      if (s?.lastResult != null)
                        Text(
                          '最后：${s!.lastResult!.phone} '
                          '${s.lastResult!.connected ? '已接通(${s.lastResult!.durationSec}s)' : '未接通'}',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      if (d.batches.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              const Text(
                                '手机批次：',
                                style: TextStyle(fontSize: 12),
                              ),
                              for (final BatchSummary b in d.batches)
                                Text(
                                  '· ${b.name}（${b.dialed}/${b.total}，接通 ${b.connected}）',
                                  style: const TextStyle(fontSize: 12),
                                ),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: onRequestBatches,
          child: const Text('刷新批次'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}