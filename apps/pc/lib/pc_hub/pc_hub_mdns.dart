import 'package:bonsoir/bonsoir.dart';

/// 用 mDNS/Zeroconf 广播 PC Hub，服务类型固定为 [_autocall._tcp]。
///
/// 仅做广播（手机端负责发现）；把 bonsoir 的异常收敛到 [error] 字段，
/// 即使广播失败也不影响 HTTP/WebSocket 服务本身。
class PcHubMdnsBroadcaster {
  PcHubMdnsBroadcaster({
    required this.port,
    this.name = 'Auto Call PC Hub',
    this.attributes = const <String, String>{},
  });

  final int port;
  final String name;
  final Map<String, String> attributes;

  BonsoirBroadcast? _broadcast;
  String? _error;

  /// 最近一次广播错误；正常时为 null。
  String? get error => _error;

  bool get running => _broadcast != null;

  /// 开始广播 [serviceType]；重复调用幂等。
  Future<void> start(String serviceType) async {
    if (_broadcast != null) return;
    try {
      final BonsoirService service = BonsoirService(
        name: name,
        type: serviceType,
        port: port,
        attributes: Map<String, String>.of(attributes),
      );
      final BonsoirBroadcast broadcast = BonsoirBroadcast(service: service);
      await broadcast.initialize();
      await broadcast.start();
      _broadcast = broadcast;
      _error = null;
    } catch (error) {
      _error = error.toString();
    }
  }

  /// 停止广播；异常在此捕获，避免影响调用方清理流程。
  Future<void> stop() async {
    final BonsoirBroadcast? broadcast = _broadcast;
    _broadcast = null;
    if (broadcast == null) return;
    try {
      await broadcast.stop();
    } catch (error) {
      _error = error.toString();
    }
  }
}
