import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:flutter/foundation.dart';

import 'CustomerSyncService.dart';

/// 手机端到 PC Hub 的 WebSocket 连接（最小接口，便于测试替换）。
abstract class PcHubLiveSocket {
  Stream<dynamic> get messages;

  void send(String data);

  Future<void> close();
}

/// 基于 `dart:io` 的实现：移动端与桌面端可用，Web 端不支持。
class IOPcHubLiveSocket implements PcHubLiveSocket {
  IOPcHubLiveSocket._(this._socket);

  final WebSocket _socket;

  static Future<PcHubLiveSocket> connect(Uri uri) async {
    final WebSocket socket = await WebSocket.connect(uri.toString());
    return IOPcHubLiveSocket._(socket);
  }

  @override
  Stream<dynamic> get messages => _socket;

  @override
  void send(String data) {
    if (_socket.readyState == WebSocket.open) {
      _socket.add(data);
    }
  }

  @override
  Future<void> close() => _socket.close();
}

/// 长连接状态。
enum PcHubLiveStatus {
  /// 未启动或已停止。
  stopped,

  /// 正在连接 / 等待重连。
  offline,

  /// 已连上并完成心跳。
  online,
}

/// PC Hub 的 WebSocket 长连接。
///
/// 职责：
/// - 接收服务端 `changes` 广播并回调 [onRecords]；
/// - 定时发送 `ping`，超过一个心跳周期未收到 `pong` 视为半开连接并重建；
/// - 断线后按指数退避重连（上限 [reconnectMax]），[stop] 后不再重连。
class PcHubLiveSync {
  PcHubLiveSync({
    required Future<Uri> Function() endpoint,
    required Future<void> Function(List<CustomerSyncRecord> records) onRecords,
    Future<PcHubLiveSocket> Function(Uri uri)? connect,
    this.heartbeat = const Duration(seconds: 25),
    this.pongTimeout = const Duration(seconds: 10),
    this.reconnectBase = const Duration(seconds: 5),
    this.reconnectMax = const Duration(seconds: 60),
    this.onCommand,
    this.onSyncRequest,
    this.onSyncMode,
    this.onWipeRequest,
    Future<String> Function()? deviceIdLoader,
    Future<String> Function()? deviceNameLoader,
    Future<Map<String, dynamic>> Function()? telemetryLoader,
    this.telemetryInterval = const Duration(minutes: 5),
  })  : _endpoint = endpoint,
        _onRecords = onRecords,
        _connect = connect ?? IOPcHubLiveSocket.connect,
        _deviceIdLoader = deviceIdLoader,
        _deviceNameLoader = deviceNameLoader,
        _telemetryLoader = telemetryLoader;

  final Future<Uri> Function() _endpoint;
  final Future<void> Function(List<CustomerSyncRecord> records) _onRecords;
  final Future<PcHubLiveSocket> Function(Uri uri) _connect;
  final Future<String> Function()? _deviceIdLoader;
  final Future<String> Function()? _deviceNameLoader;
  final Future<Map<String, dynamic>> Function()? _telemetryLoader;

  /// 设备信息（电量 / 系统版本等）上报间隔。
  final Duration telemetryInterval;

  /// ping 间隔。
  final Duration heartbeat;

  /// 发出 ping 后等待 pong 的上限；必须小于 [heartbeat]，
  /// 否则周期 ping 会不断重置超时，半开连接永远检测不到。
  final Duration pongTimeout;

  final Duration reconnectBase;
  final Duration reconnectMax;

  /// PC 下发命令回调（dial_task / dial_control / batch_query）。
  Future<void> Function(Map<String, dynamic> message)? onCommand;

  /// PC 请求手机立即执行 Push + Pull；返回 ok 与本次推/拉条数用于回执。
  Future<({bool ok, int pushed, int pulled})> Function()? onSyncRequest;

  /// PC 下发同步模式变更（auto / manual）；回调负责持久化与应用。
  Future<void> Function(String mode, int version)? onSyncMode;

  /// PC 下发远程擦除；处理器负责暂停同步、执行擦除并回执。
  Future<void> Function(Map<String, dynamic> message)? onWipeRequest;

  /// 连接状态，供设置页展示。
  final ValueNotifier<PcHubLiveStatus> status =
      ValueNotifier<PcHubLiveStatus>(PcHubLiveStatus.stopped);

  PcHubLiveSocket? _socket;
  StreamSubscription<dynamic>? _subscription;
  Timer? _heartbeatTimer;
  Timer? _pongTimer;
  Timer? _reconnectTimer;
  Timer? _telemetryTimer;
  int _failures = 0;
  bool _stopped = true;

  bool get running => !_stopped;

  /// 按服务端地址拼出 WebSocket URI（含 token 查询参数）。
  static Uri uriFor(Uri base, String token) {
    final String scheme = base.scheme == 'https' ? 'wss' : 'ws';
    final String path = '${base.path}${SyncProtocol.websocketPath}';
    return Uri(
      scheme: scheme,
      host: base.host,
      port: base.hasPort ? base.port : null,
      path: path,
      queryParameters: <String, String>{'token': token},
    );
  }

  /// 启动长连接；重复调用幂等。
  Future<void> start() async {
    if (!_stopped) return;
    _stopped = false;
    _failures = 0;
    await _open();
  }

  /// 停止并释放资源；之后不会再重连。
  Future<void> stop() async {
    _stopped = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _pongTimer?.cancel();
    _pongTimer = null;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _telemetryTimer?.cancel();
    _telemetryTimer = null;
    await _subscription?.cancel();
    _subscription = null;
    final PcHubLiveSocket? socket = _socket;
    _socket = null;
    status.value = PcHubLiveStatus.stopped;
    if (socket == null) return;
    try {
      await socket.close();
    } catch (_) {
      // 关闭失败无补救手段，忽略；连接对象已丢弃。
    }
  }

  /// 停止并释放通知器。
  Future<void> dispose() async {
    await stop();
    status.dispose();
  }

  Future<void> _open() async {
    if (_stopped) return;
    status.value = PcHubLiveStatus.offline;
    try {
      final Uri uri = await _endpoint();
      final PcHubLiveSocket socket = await _connect(uri);
      if (_stopped) {
        await socket.close();
        return;
      }
      final String deviceId = await _deviceIdLoader?.call() ??
          'mobile_${DateTime.now().millisecondsSinceEpoch}';
      final String deviceName = await _deviceNameLoader?.call() ?? '手机端';
      final Map<String, dynamic> telemetry =
          await _telemetryLoader?.call() ?? const <String, dynamic>{};
      _socket = socket;
      _subscription = socket.messages.listen(
        _onMessage,
        onDone: _handleClosed,
        onError: (Object _) => _handleClosed(),
        cancelOnError: true,
      );
      _failures = 0;
      status.value = PcHubLiveStatus.online;
      socket.send(
        jsonEncode(<String, dynamic>{
          'type': SyncProtocol.msgHello,
          'deviceId': deviceId,
          'deviceName': deviceName,
          'platform': Platform.operatingSystem,
          'appVersion': '',
          'deviceModel': '${telemetry['deviceModel'] ?? ''}',
          'systemVersion': '${telemetry['systemVersion'] ?? ''}',
          if (telemetry['batteryLevel'] is num)
            'batteryLevel': (telemetry['batteryLevel'] as num).toInt(),
        }),
      );
      _heartbeatTimer?.cancel();
      _heartbeatTimer = Timer.periodic(heartbeat, (_) => _sendPing());
      _telemetryTimer?.cancel();
      unawaited(_sendTelemetry());
      if (_telemetryLoader != null) {
        _telemetryTimer = Timer.periodic(
          telemetryInterval,
          (_) => unawaited(_sendTelemetry()),
        );
      }
      _sendPing();
    } catch (_) {
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    if (_stopped) return;
    status.value = PcHubLiveStatus.offline;
    _failures++;
    final int shift = (_failures - 1).clamp(0, 6);
    final Duration delay = reconnectBase * (1 << shift);
    final Duration capped = delay > reconnectMax ? reconnectMax : delay;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(capped, () => unawaited(_open()));
  }

  void _handleClosed() {
    if (_stopped) return;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _pongTimer?.cancel();
    _pongTimer = null;
    _telemetryTimer?.cancel();
    _telemetryTimer = null;
    _subscription = null;
    final PcHubLiveSocket? socket = _socket;
    _socket = null;
    if (socket != null) unawaited(socket.close());
    _scheduleReconnect();
  }

  /// 向服务端发送一条消息（命令处理器回传 ack / status / batch_list 用）。
  void sendMessage(Map<String, dynamic> message) {
    final PcHubLiveSocket? socket = _socket;
    if (socket == null) return;
    socket.send(jsonEncode(message));
  }

  /// 上报一次设备遥测（电量 / 型号 / 系统版本）。
  Future<void> _sendTelemetry() async {
    final PcHubLiveSocket? socket = _socket;
    final Future<Map<String, dynamic>> Function()? loader = _telemetryLoader;
    if (socket == null || loader == null) return;
    try {
      final Map<String, dynamic> telemetry = await loader();
      if (_socket != socket) return;
      socket.send(
        jsonEncode(<String, dynamic>{
          'type': SyncProtocol.msgDeviceTelemetry,
          ...telemetry,
        }),
      );
    } catch (_) {
      // 遥测失败不影响同步与心跳。
    }
  }

  void _sendPing() {
    final PcHubLiveSocket? socket = _socket;
    if (socket == null) return;
    _pongTimer?.cancel();
    // 一个 pongTimeout 内没有 pong 就视为链路已失效，主动重建。
    _pongTimer = Timer(pongTimeout, _handleClosed);
    socket.send(jsonEncode(<String, String>{'type': 'ping'}));
  }

  void _onMessage(dynamic data) {
    if (data is! String) return;
    Map<String, dynamic> body;
    try {
      final dynamic decoded = jsonDecode(data);
      if (decoded is! Map) return;
      body = decoded.map(
        (dynamic key, dynamic value) =>
            MapEntry<String, dynamic>(key.toString(), value),
      );
    } catch (_) {
      // 服务端保证 JSON；解析失败只丢弃该条，不断链。
      return;
    }
    final String type = '${body['type'] ?? ''}';
    if (type == 'pong') {
      _pongTimer?.cancel();
      _pongTimer = null;
      return;
    }
    if (type == SyncProtocol.msgLatencyPing) {
      sendMessage(<String, dynamic>{
        'type': SyncProtocol.msgLatencyPong,
        if (body['ts'] != null) 'ts': body['ts'],
      });
      return;
    }
    if (type == SyncProtocol.msgHelloAck) {
      // 握手回执可携带 PC 记录的同步模式，手机重连即对齐。
      final String mode = '${body['syncMode'] ?? ''}'.trim();
      final int version = (body['syncModeVersion'] as num?)?.toInt() ?? 0;
      if (mode == SyncProtocol.syncModeAuto ||
          mode == SyncProtocol.syncModeManual) {
        final Future<void> Function(String, int)? handler = onSyncMode;
        if (handler != null) {
          unawaited(
            handler(mode, version).catchError((Object error, StackTrace stack) {
              debugPrint('PcHub sync mode apply (hello) failed: $error');
            }),
          );
        }
      }
      return;
    }
    if (type == SyncProtocol.msgWipeRequest) {
      final Future<void> Function(Map<String, dynamic>)? wipe = onWipeRequest;
      if (wipe != null) {
        unawaited(
          wipe(body).catchError((Object error, StackTrace stack) {
            debugPrint('PcHub wipe request failed: $error');
          }),
        );
      }
      return;
    }
    if (type == SyncProtocol.msgSyncRequest) {
      unawaited(_handleSyncRequest(body));
      return;
    }
    if (type == SyncProtocol.msgSyncMode) {
      _handleSyncMode(body);
      return;
    }
    if (type == SyncProtocol.msgDialTask ||
        type == SyncProtocol.msgDialControl ||
        type == SyncProtocol.msgBatchQuery) {
      final Future<void> Function(Map<String, dynamic>)? command = onCommand;
      if (command != null) {
        unawaited(
          command(body).catchError((Object error, StackTrace stack) {
            debugPrint('PcHub command failed: $error');
          }),
        );
      }
      return;
    }
    if (type != 'changes') return;
    final List<CustomerSyncRecord> records = recordsOf(body['records']);
    if (records.isEmpty) return;
    unawaited(_onRecords(records));
  }

  /// 处理 PC 的强制同步请求：执行一次同步并回执计数。
  Future<void> _handleSyncRequest(Map<String, dynamic> message) async {
    final Future<({bool ok, int pushed, int pulled})> Function()? handler =
        onSyncRequest;
    final Object? requestId = message['requestId'];
    bool ok = false;
    int pushed = 0;
    int pulled = 0;
    if (handler != null) {
      try {
        final ({bool ok, int pushed, int pulled}) result = await handler();
        ok = result.ok;
        pushed = result.pushed;
        pulled = result.pulled;
      } catch (_) {
        ok = false;
      }
    }
    sendMessage(<String, dynamic>{
      'type': SyncProtocol.msgSyncRequestAck,
      if (requestId != null) 'requestId': requestId,
      'ok': ok,
      'pushed': pushed,
      'pulled': pulled,
    });
  }

  /// 处理 PC 下发的同步模式变更：应用并回执。
  void _handleSyncMode(Map<String, dynamic> message) {
    final String mode = '${message['mode'] ?? ''}'.trim();
    final int version = (message['version'] as num?)?.toInt() ?? 0;
    if (mode == SyncProtocol.syncModeAuto ||
        mode == SyncProtocol.syncModeManual) {
      final Future<void> Function(String, int)? handler = onSyncMode;
      if (handler != null) {
        unawaited(
          handler(mode, version).catchError((Object error, StackTrace stack) {
            debugPrint('PcHub sync mode apply failed: $error');
          }),
        );
      }
    }
    sendMessage(<String, dynamic>{
      'type': SyncProtocol.msgSyncModeAck,
      'mode': mode,
      'version': version,
      if (message['requestId'] != null) 'requestId': message['requestId'],
    });
  }

  /// 手机用户切换模式后上报 PC（双向同步，按版本取最新生效）。
  void reportLocalMode(String mode, int version) {
    sendMessage(<String, dynamic>{
      'type': SyncProtocol.msgSyncModeSet,
      'mode': mode,
      'version': version,
    });
  }

  /// 解析 `changes` 广播里的记录列表。
  static List<CustomerSyncRecord> recordsOf(dynamic raw) {
    if (raw is! List) return const <CustomerSyncRecord>[];
    final List<CustomerSyncRecord> result = <CustomerSyncRecord>[];
    for (final dynamic item in raw) {
      if (item is! Map) continue;
      result.add(
        CustomerSyncRecord.fromJson(
          item.map(
            (dynamic key, dynamic value) =>
                MapEntry<String, dynamic>(key.toString(), value),
          ),
        ),
      );
    }
    return result;
  }
}
