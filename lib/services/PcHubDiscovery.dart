import 'dart:async';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:bonsoir/bonsoir.dart';
import 'package:flutter/foundation.dart';

/// 局域网内通过 mDNS 发现的 PC Hub。
///
/// 只承载「怎么连」的信息；配对码仍然需要用户在电脑端界面读取后输入，
/// 发现过程不会传输任何凭据。
@immutable
class PcHubDiscoveredServer {
  const PcHubDiscoveredServer({
    required this.name,
    required this.host,
    required this.port,
    this.protocolVersion,
  });

  /// 电脑端广播的服务名（可能已被系统加后缀去重）。
  final String name;

  /// 可达主机：IPv4 字面量或 mDNS 主机名（`.local`）。
  final String host;

  final int port;

  /// 广播附带的协议版本（TXT `protocol`），旧版本可能为空。
  final String? protocolVersion;

  /// 局域网直连地址。私有地址与 `.local` 允许 http，见 [PcHubEndpoint]。
  Uri get uri => Uri(scheme: 'http', host: host, port: port);

  String get label => '$name（$host:$port）';

  /// 把 Bonsoir 解析结果转成可连接地址；信息不足时返回 null。
  static PcHubDiscoveredServer? fromService(BonsoirService service) {
    if (service.port <= 0 || service.port > 65535) return null;
    final String? host = pickHost(service.hostAddresses, service.hostname);
    if (host == null) return null;
    final String trimmed = service.name.trim();
    return PcHubDiscoveredServer(
      name: trimmed.isEmpty ? host : trimmed,
      host: host,
      port: service.port,
      protocolVersion: service.attributes['protocol'],
    );
  }

  /// 选择连接受理地址。
  ///
  /// 顺序：IPv4（同网段最常见）→ mDNS 主机名 → 非链路本地 IPv6。
  /// 带 `%` 的 IPv6 是带 scope 的链路本地地址，无法直接拼成 URL，跳过。
  static String? pickHost(List<String> addresses, String? hostname) {
    for (final String address in addresses) {
      if (isIpv4(address)) return address;
    }
    final String? name = hostname?.trim();
    if (name != null && name.isNotEmpty) return name;
    for (final String address in addresses) {
      if (address.contains(':') && !address.contains('%')) return address;
    }
    return null;
  }

  static bool isIpv4(String value) {
    final List<String> parts = value.split('.');
    if (parts.length != 4) return false;
    for (final String part in parts) {
      if (part.isEmpty || part.length > 3) return false;
      final int? parsed = int.tryParse(part);
      if (parsed == null || parsed < 0 || parsed > 255) return false;
    }
    return true;
  }

  @override
  bool operator ==(Object other) =>
      other is PcHubDiscoveredServer &&
      other.host == host &&
      other.port == port;

  @override
  int get hashCode => Object.hash(host, port);

  @override
  String toString() => 'PcHubDiscoveredServer($name @ $host:$port)';
}

/// 搜索广播 `_autocall._tcp` 的电脑。
///
/// 扫描有固定时长（默认 6 秒），到时自动停止，避免长期占用组播；
/// 单次失败只记录到 [error]，不抛出，保证配对页其它功能可用。
class PcHubDiscovery {
  PcHubDiscovery({
    BonsoirDiscovery Function(String type)? create,
    this.scanDuration = const Duration(seconds: 6),
  }) : _create = create ?? ((String type) => BonsoirDiscovery(type: type));

  final BonsoirDiscovery Function(String type) _create;

  /// 单次扫描时长。
  final Duration scanDuration;

  /// 已发现列表，按名称排序、按 `host:port` 去重。
  final ValueNotifier<List<PcHubDiscoveredServer>> servers =
      ValueNotifier<List<PcHubDiscoveredServer>>(
    const <PcHubDiscoveredServer>[],
  );

  BonsoirDiscovery? _discovery;
  StreamSubscription<BonsoirDiscoveryEvent>? _subscription;
  Timer? _timer;
  bool _discovering = false;
  String? _error;

  bool get discovering => _discovering;

  /// 最近一次错误（插件不可用 / 组播被系统拒绝等）；正常为 null。
  String? get error => _error;

  /// 开始扫描；重复调用幂等。
  Future<void> start() async {
    if (_discovering) return;
    _error = null;
    _discovering = true;
    servers.value = const <PcHubDiscoveredServer>[];
    try {
      final BonsoirDiscovery discovery = _create(SyncProtocol.serviceType);
      _subscription = discovery.eventStream?.listen(
        _onEvent,
        onError: (Object error) => _error = '$error',
      );
      await discovery.initialize();
      await discovery.start();
      _discovery = discovery;
      _timer = Timer(scanDuration, () => unawaited(stop()));
    } catch (error) {
      _error = '$error';
      _discovering = false;
      await _teardown();
    }
  }

  /// 停止扫描并释放平台资源；可重复调用。
  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
    _discovering = false;
    await _teardown();
  }

  /// 停止并释放通知器。
  Future<void> dispose() async {
    await stop();
    servers.dispose();
  }

  Future<void> _teardown() async {
    final StreamSubscription<BonsoirDiscoveryEvent>? subscription =
        _subscription;
    _subscription = null;
    await subscription?.cancel();
    final BonsoirDiscovery? discovery = _discovery;
    _discovery = null;
    if (discovery == null) return;
    try {
      await discovery.stop();
    } catch (error) {
      _error = '$error';
    }
  }

  void _onEvent(BonsoirDiscoveryEvent event) {
    final BonsoirService? service = event.service;
    if (service == null) return;
    switch (event) {
      case BonsoirDiscoveryServiceFoundEvent():
        // found 事件只带名字与类型，地址/端口要等 resolve。
        unawaited(_resolve(service));
      case BonsoirDiscoveryServiceResolvedEvent():
      case BonsoirDiscoveryServiceUpdatedEvent():
        _upsert(service);
      case BonsoirDiscoveryServiceLostEvent():
        _remove(service);
      default:
        break;
    }
  }

  Future<void> _resolve(BonsoirService service) async {
    final BonsoirDiscovery? discovery = _discovery;
    if (discovery == null) return;
    try {
      await discovery.serviceResolver.resolveService(service);
    } catch (error) {
      _error = '$error';
    }
  }

  void _upsert(BonsoirService service) {
    final PcHubDiscoveredServer? server =
        PcHubDiscoveredServer.fromService(service);
    if (server == null) return;
    final List<PcHubDiscoveredServer> next = merge(servers.value, server);
    if (!identical(next, servers.value)) {
      servers.value = next;
    }
  }

  void _remove(BonsoirService service) {
    final PcHubDiscoveredServer? server =
        PcHubDiscoveredServer.fromService(service);
    if (server == null) return;
    final List<PcHubDiscoveredServer> next = remove(servers.value, server);
    if (!identical(next, servers.value)) {
      servers.value = next;
    }
  }

  /// 合并一条发现结果：`host:port` 去重、按名称排序。
  ///
  /// 内容未变化时原样返回入参，调用方可用 `identical` 跳过通知。
  static List<PcHubDiscoveredServer> merge(
    List<PcHubDiscoveredServer> current,
    PcHubDiscoveredServer server,
  ) {
    final List<PcHubDiscoveredServer> next =
        List<PcHubDiscoveredServer>.of(current);
    final int index = next.indexWhere(
      (PcHubDiscoveredServer item) => item == server,
    );
    if (index >= 0) {
      final PcHubDiscoveredServer existing = next[index];
      if (existing.name == server.name &&
          existing.protocolVersion == server.protocolVersion) {
        return current;
      }
      next[index] = server;
    } else {
      next.add(server);
    }
    next.sort((PcHubDiscoveredServer a, PcHubDiscoveredServer b) =>
        a.name.compareTo(b.name));
    return List<PcHubDiscoveredServer>.unmodifiable(next);
  }

  /// 移除一条发现结果；不存在时原样返回入参。
  static List<PcHubDiscoveredServer> remove(
    List<PcHubDiscoveredServer> current,
    PcHubDiscoveredServer server,
  ) {
    final List<PcHubDiscoveredServer> next =
        current.where((PcHubDiscoveredServer item) => item != server).toList(
              growable: false,
            );
    return next.length == current.length
        ? current
        : List<PcHubDiscoveredServer>.unmodifiable(next);
  }
}
