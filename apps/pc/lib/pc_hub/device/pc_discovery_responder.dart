import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:auto_call_contract/auto_call_contract.dart';

import 'pc_network_info.dart';

/// UDP 广播发现兜底：mDNS 被防火墙/路由器挡住时，手机仍能发现 PC。
///
/// 只回应发现探针，不传输 token；首次连接仍必须走 PC 授权弹窗。
class PcDiscoveryResponder {
  PcDiscoveryResponder({
    required this.httpPort,
    required this.serverId,
    required this.serverName,
    required this.discoveryToken,
  });

  final int httpPort;
  final String serverId;
  String serverName;
  final String discoveryToken;

  /// 设置页改名后同步更新发现响应，无需重建 socket。
  void updateServerName(String value) {
    final String cleaned = value.trim();
    if (cleaned.isNotEmpty) serverName = cleaned;
  }

  RawDatagramSocket? _socket;
  StreamSubscription<RawSocketEvent>? _subscription;
  String? _error;

  bool get running => _socket != null;
  String? get error => _error;

  Future<void> start() async {
    if (_socket != null) return;
    try {
      final RawDatagramSocket socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        SyncProtocol.discoveryPort,
        reuseAddress: true,
      );
      socket.broadcastEnabled = true;
      _socket = socket;
      _subscription = socket.listen((RawSocketEvent event) {
        if (event != RawSocketEvent.read) return;
        final Datagram? datagram = socket.receive();
        if (datagram == null) return;
        String probe;
        try {
          probe = utf8.decode(datagram.data).trim();
        } catch (_) {
          return;
        }
        if (probe != SyncProtocol.discoveryProbe) return;
        unawaited(_reply(socket, datagram.address, datagram.port));
      });
      _error = null;
    } catch (error) {
      _error = '$error';
      await stop();
    }
  }

  Future<void> _reply(
    RawDatagramSocket socket,
    InternetAddress address,
    int port,
  ) async {
    try {
      final String? lanIp = await localIpv4();
      final Map<String, dynamic> body = <String, dynamic>{
        'service': SyncProtocol.serviceType,
        'serverId': serverId,
        'serverName': serverName,
        'port': httpPort,
        'lanIp': lanIp ?? '',
        'protocol': SyncProtocol.version,
        'pairHint': discoveryToken,
      };
      socket.send(utf8.encode(jsonEncode(body)), address, port);
    } catch (_) {
      // 单个响应失败不影响监听；手机仍可改用 mDNS/手动输入。
    }
  }

  Future<void> stop() async {
    final StreamSubscription<RawSocketEvent>? subscription = _subscription;
    _subscription = null;
    await subscription?.cancel();
    final RawDatagramSocket? socket = _socket;
    _socket = null;
    socket?.close();
  }
}
