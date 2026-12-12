import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:auto_call_contract/auto_call_contract.dart';

import 'pc_hub_storage.dart';

/// 已连接的手机端会话（运行时状态，不落库）。
class PcDeviceSession {
  PcDeviceSession({
    required this.socket,
    required this.deviceId,
    required this.deviceName,
    required this.platform,
    required this.appVersion,
  });

  final WebSocket socket;
  final String deviceId;
  final String deviceName;
  final String platform;
  final String appVersion;

  /// 最近一次回传的拨号进度。
  DialStatus? status;

  /// 最近一次回传的批次列表。
  List<BatchSummary> batches = const <BatchSummary>[];
  DateTime? lastSeenAt;
}

/// PC Hub 的最小可运行服务端。
class PcHubServer {
  PcHubServer({
    int? port,
    String? token,
    String? pairingCode,
    PcHubStorage? storage,
  }) : _port = port ?? SyncProtocol.defaultPort,
       _token = token ?? _randomHex(16),
       _pairingCode = pairingCode ?? _randomHex(4),
       _storage = storage ?? InMemoryPcHubStorage();

  final int _port;
  final String _token;
  final String _pairingCode;
  final PcHubStorage _storage;
  final Map<String, CustomerContact> _store = <String, CustomerContact>{};
  final List<WebSocket> _sockets = <WebSocket>[];
  final Map<WebSocket, PcDeviceSession> _sessions =
      <WebSocket, PcDeviceSession>{};

  /// 设备上下线 / 进度变化时通知 UI 刷新。
  void Function()? onDevicesChanged;

  Iterable<PcDeviceSession> get devices => _sessions.values;
  int get onlineDeviceCount => _sessions.length;

  HttpServer? _server;
  StreamSubscription<HttpRequest>? _subscription;
  String? _persistenceError;

  int get port => _server?.port ?? _port;
  String get token => _token;
  String get pairingCode => _pairingCode;
  bool get running => _server != null;
  int get recordCount => _store.length;

  /// 未删除、按更新时间倒序的联系人快照（供桌面 UI 展示）。
  List<CustomerContact> get records {
    final List<CustomerContact> result = _store.values
        .where((CustomerContact contact) => !contact.deleted)
        .toList();
    result.sort(
      (CustomerContact a, CustomerContact b) =>
          b.updatedAt.compareTo(a.updatedAt),
    );
    return result;
  }

  /// 回收站：只含软删除记录，按删除时间倒序。
  List<CustomerContact> get deletedRecords {
    final List<CustomerContact> result = _store.values
        .where((CustomerContact contact) => contact.deleted)
        .toList();
    result.sort(
      (CustomerContact a, CustomerContact b) =>
          (b.deletedAt ?? b.updatedAt).compareTo(a.deletedAt ?? a.updatedAt),
    );
    return result;
  }

  /// 最近一次落盘失败信息；正常时为 null。
  String? get persistenceError => _persistenceError;

  /// 按 UID 取存储里的原始记录（含墓碑）；不存在返回 null。
  ///
  /// 界面做「操作前快照 / 撤销回退」时需要拿到当前真实版本号，
  /// [records] 会过滤墓碑，不适用于此处。
  CustomerContact? recordOf(String uid) => _store[uid];

  Future<void> start() async {
    if (_server != null) return;
    await _loadPersisted();
    final HttpServer server = await HttpServer.bind(
      InternetAddress.anyIPv4,
      _port,
    );
    _server = server;
    _subscription = server.listen(_handleRequest);
  }

  Future<void> _loadPersisted() async {
    try {
      final List<CustomerContact> loaded = await _storage.load();
      for (final CustomerContact contact in loaded) {
        _store[contact.uid] = contact;
      }
      _persistenceError = null;
    } catch (error) {
      _persistenceError = error.toString();
    }
  }

  Future<void> _persist() async {
    try {
      await _storage.save(_store.values);
      _persistenceError = null;
    } catch (error) {
      _persistenceError = error.toString();
    }
  }

  Future<void> stop() async {
    for (final WebSocket socket in List<WebSocket>.of(_sockets)) {
      await socket.close(WebSocketStatus.goingAway, 'server stopping');
    }
    _sockets.clear();
    _sessions.clear();
    await _subscription?.cancel();
    _subscription = null;
    await _server?.close(force: true);
    _server = null;
  }

  Future<void> _handleRequest(HttpRequest request) async {
    _applyCors(request.response);
    try {
      if (request.method == 'OPTIONS') {
        request.response.statusCode = HttpStatus.noContent;
        await request.response.close();
        return;
      }

      final String path = request.uri.path;
      if (path == SyncProtocol.healthPath && request.method == 'GET') {
        await _json(request.response, HttpStatus.ok, <String, dynamic>{
          'status': 'ok',
          'service': SyncProtocol.serviceType,
          'protocol': SyncProtocol.version,
          'port': port,
          'records': recordCount,
          'pairingRequired': true,
        });
        return;
      }

      if (path == SyncProtocol.pairPath && request.method == 'POST') {
        await _pair(request);
        return;
      }

      if (path == SyncProtocol.websocketPath) {
        if (!_authorized(request)) {
          await _json(
            request.response,
            HttpStatus.unauthorized,
            <String, dynamic>{'error': 'unauthorized'},
          );
          return;
        }
        final WebSocket socket = await WebSocketTransformer.upgrade(request);
        _sockets.add(socket);
        socket.listen(
          (dynamic data) => _onSocketMessage(socket, data),
          onDone: () {
            _sockets.remove(socket);
            _sessions.remove(socket);
            _notifyDevices();
          },
          onError: (_) {
            _sockets.remove(socket);
            _sessions.remove(socket);
            _notifyDevices();
          },
          cancelOnError: true,
        );
        return;
      }

      if (!_authorized(request)) {
        await _json(
          request.response,
          HttpStatus.unauthorized,
          <String, dynamic>{'error': 'unauthorized'},
        );
        return;
      }

      if (path == SyncProtocol.changesPath && request.method == 'GET') {
        await _changes(request);
        return;
      }

      if (path == SyncProtocol.pushPath && request.method == 'POST') {
        await _push(request);
        return;
      }

      await _json(request.response, HttpStatus.notFound, <String, dynamic>{
        'error': 'not_found',
      });
    } catch (error) {
      try {
        await _json(
          request.response,
          HttpStatus.internalServerError,
          <String, dynamic>{
            'error': 'internal_error',
            'detail': error.runtimeType.toString(),
          },
        );
      } on StateError {
        // Response was already completed by the handler; nothing left to send.
      }
    }
  }

  Future<void> _pair(HttpRequest request) async {
    final Map<String, dynamic> body = await _readJson(request);
    final String code = '${body['pairingCode'] ?? ''}'.trim();
    if (!_constantTimeEquals(code, _pairingCode)) {
      await _json(request.response, HttpStatus.unauthorized, <String, dynamic>{
        'error': 'invalid_pairing_code',
      });
      return;
    }
    await _json(request.response, HttpStatus.ok, <String, dynamic>{
      'token': _token,
      'service': SyncProtocol.serviceType,
      'protocol': SyncProtocol.version,
      'port': port,
    });
  }

  Future<void> _push(HttpRequest request) async {
    final Map<String, dynamic> body = await _readJson(request);
    final List<CustomerContact> incoming = _contactsOf(body['records']);
    final CustomerMergeResult result = _mergeIncoming(incoming);
    await _json(request.response, HttpStatus.ok, <String, dynamic>{
      'saved': _toWireList(result.toSave),
      'toPush': _toWireList(result.toPush),
      'remoteNewer': result.remoteNewer,
      'localNewer': result.localNewer,
    });
  }

  CustomerMergeResult _mergeIncoming(List<CustomerContact> incoming) {
    final CustomerMergeResult result = CustomerSyncEngine.merge(
      local: _store.values.toList(growable: false),
      remote: incoming,
    );
    for (final CustomerContact contact in result.toSave) {
      _store[contact.uid] = _withPcExtras(contact);
    }
    if (result.toSave.isNotEmpty) {
      unawaited(_persist());
      _broadcast(<String, dynamic>{
        'type': 'changes',
        'records': _toWireList(result.toSave),
      });
    }
    return result;
  }

  /// 供桌面 UI 直接新增/更新联系人：落库、广播给已连接客户端并持久化。
  Future<CustomerContact> upsert(CustomerContact contact) async {
    await upsertMany(<CustomerContact>[contact]);
    return contact;
  }

  /// 批量写入（表格编辑防抖后调用）：只广播一次、只落盘一次。
  Future<void> upsertMany(Iterable<CustomerContact> contacts) async {
    final List<CustomerContact> list = contacts.toList(growable: false);
    if (list.isEmpty) return;
    for (final CustomerContact contact in list) {
      _store[contact.uid] = contact;
    }
    _broadcast(<String, dynamic>{
      'type': 'changes',
      'records': _toWireList(list),
    });
    await _persist();
  }

  /// 批量导入（如固定模板）：走合并引擎，返回合并结果并落盘。
  Future<CustomerMergeResult> importContacts(
    List<CustomerContact> contacts,
  ) async {
    final CustomerMergeResult result = _mergeIncoming(contacts);
    await _persist();
    return result;
  }

  /// 软删除：写入 deletedAt、版本+1、更新时间，保留 tombstone 供同步。
  Future<void> delete(String uid) async {
    final CustomerContact? existing = _store[uid];
    if (existing == null) return;
    final DateTime now = DateTime.now();
    final CustomerContact tombstone = existing.copyWith(
      version: existing.version + 1,
      updatedAt: now,
      deletedAt: now,
    );
    _store[uid] = tombstone;
    _broadcast(<String, dynamic>{
      'type': 'changes',
      'records': _toWireList(<CustomerContact>[tombstone]),
    });
    await _persist();
  }

  /// 从回收站恢复：清掉 deletedAt，版本 +1 继续参与同步。
  ///
  /// [CustomerContact.copyWith] 无法把 deletedAt 置回 null，这里重建对象。
  Future<void> restore(String uid) async {
    final CustomerContact? existing = _store[uid];
    if (existing == null || !existing.deleted) return;
    final DateTime now = DateTime.now();
    final CustomerContact restored = CustomerContact(
      uid: existing.uid,
      name: existing.name,
      phone: existing.phone,
      phone2: existing.phone2,
      tag: existing.tag,
      rating: existing.rating,
      createdAt: existing.createdAt,
      note: existing.note,
      version: existing.version + 1,
      updatedAt: now,
    );
    _store[uid] = restored;
    _broadcast(<String, dynamic>{
      'type': 'changes',
      'records': _toWireList(<CustomerContact>[restored]),
    });
    await _persist();
  }

  void _onSocketMessage(WebSocket socket, dynamic data) {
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
      socket.add(
        jsonEncode(<String, dynamic>{'type': 'error', 'error': 'bad_json'}),
      );
      return;
    }

    final String type = '${body['type'] ?? ''}';
    if (type == 'ping') {
      socket.add(
        jsonEncode(<String, dynamic>{
          'type': 'pong',
          'protocol': SyncProtocol.version,
        }),
      );
      return;
    }
    if (type == 'push') {
      final CustomerMergeResult result = _mergeIncoming(
        _contactsOf(body['records']),
      );
      socket.add(
        jsonEncode(<String, dynamic>{
          'type': 'push_ack',
          'saved': result.toSave.length,
          'toPush': _toWireList(result.toPush),
        }),
      );
      return;
    }
    if (type == SyncProtocol.msgHello) {
      _sessions[socket] = PcDeviceSession(
        socket: socket,
        deviceId: '${body['deviceId'] ?? ''}',
        deviceName: '${body['deviceName'] ?? ''}',
        platform: '${body['platform'] ?? ''}',
        appVersion: '${body['appVersion'] ?? ''}',
      );
      socket.add(
        jsonEncode(<String, dynamic>{
          'type': SyncProtocol.msgHelloAck,
          'serverName': 'Auto Call PC Hub',
          'serverTime': DateTime.now().toUtc().toIso8601String(),
        }),
      );
      _notifyDevices();
      return;
    }
    if (type == SyncProtocol.msgDialAck) {
      final PcDeviceSession? session = _sessions[socket];
      if (session != null) {
        session.lastSeenAt = DateTime.now();
        _notifyDevices();
      }
      return;
    }
    if (type == SyncProtocol.msgDialStatus) {
      final PcDeviceSession? session = _sessions[socket];
      if (session != null) {
        session.status = DialStatus.fromJson(body);
        session.lastSeenAt = DateTime.now();
        _notifyDevices();
      }
      return;
    }
    if (type == SyncProtocol.msgBatchList) {
      final PcDeviceSession? session = _sessions[socket];
      if (session != null) {
        session.batches = BatchList.fromJson(body).batches;
        session.lastSeenAt = DateTime.now();
        _notifyDevices();
      }
      return;
    }
  }

  void _notifyDevices() => onDevicesChanged?.call();

  /// 下发拨号任务（广播给所有在线手机）。
  void sendDialTask(DialTask task) => _broadcast(<String, dynamic>{
    'type': SyncProtocol.msgDialTask,
    ...task.toJson(),
  });

  /// 远程控制（暂停 / 继续 / 停止）。
  void sendControl(DialControl control) => _broadcast(<String, dynamic>{
    'type': SyncProtocol.msgDialControl,
    ...control.toJson(),
  });

  /// 请求手机回传批次列表。
  void requestBatches(String requestId) => _broadcast(<String, dynamic>{
    'type': SyncProtocol.msgBatchQuery,
    'requestId': requestId,
  });

  void _broadcast(Map<String, dynamic> message) {
    final String payload = jsonEncode(message);
    for (final WebSocket socket in List<WebSocket>.of(_sockets)) {
      if (socket.readyState == WebSocket.open) socket.add(payload);
    }
  }

  bool _authorized(HttpRequest request) {
    final String? queryToken = request.uri.queryParameters['token'];
    if (queryToken != null && _constantTimeEquals(queryToken, _token)) {
      return true;
    }
    final String header =
        request.headers.value(HttpHeaders.authorizationHeader) ?? '';
    const String prefix = 'bearer ';
    if (!header.toLowerCase().startsWith(prefix)) return false;
    return _constantTimeEquals(header.substring(prefix.length).trim(), _token);
  }

  Future<Map<String, dynamic>> _readJson(HttpRequest request) async {
    final String text = await utf8.decoder.bind(request).join();
    if (text.trim().isEmpty) return <String, dynamic>{};
    final dynamic decoded = jsonDecode(text);
    if (decoded is! Map) {
      throw const FormatException('body must be an object');
    }
    return decoded.map(
      (dynamic key, dynamic value) =>
          MapEntry<String, dynamic>(key.toString(), value),
    );
  }

  /// 面向手机端的记录列表：剔除 PC 专属字段后序列化。
  List<Map<String, dynamic>> _toWireList(Iterable<CustomerContact> contacts) =>
      contacts.map(_toWire).toList(growable: false);

  /// 单条记录序列化：去掉 note 里 PC 专属的 phone3 / records3，手机端不感知。
  Map<String, dynamic> _toWire(CustomerContact contact) {
    final Map<String, dynamic> json = contact.toJson();
    final Object? rawNote = json['note'];
    if (rawNote is Map) {
      final Map<String, dynamic> note = Map<String, dynamic>.from(rawNote);
      note.remove('phone3');
      note.remove('records3');
      json['note'] = note;
    }
    return json;
  }

  /// 手机推送的 note 不含 PC 专属字段；写入前把本地已有的补回，避免被清空。
  CustomerContact _withPcExtras(CustomerContact incoming) {
    final CustomerContact? local = _store[incoming.uid];
    if (local == null) return incoming;
    final Map<String, dynamic> note = Map<String, dynamic>.from(incoming.note);
    bool changed = false;
    for (final String key in <String>['phone3', 'records3']) {
      if (note.containsKey(key)) continue;
      final Object? value = local.note[key];
      if (value == null) continue;
      note[key] = value;
      changed = true;
    }
    if (!changed) return incoming;
    return CustomerContact(
      uid: incoming.uid,
      name: incoming.name,
      phone: incoming.phone,
      phone2: incoming.phone2,
      tag: incoming.tag,
      rating: incoming.rating,
      createdAt: incoming.createdAt,
      note: note,
      version: incoming.version,
      updatedAt: incoming.updatedAt,
      deletedAt: incoming.deletedAt,
    );
  }

  List<CustomerContact> _contactsOf(dynamic raw) {
    if (raw is! List) return <CustomerContact>[];
    final List<CustomerContact> contacts = <CustomerContact>[];
    for (final dynamic item in raw) {
      if (item is! Map) continue;
      contacts.add(
        CustomerContact.fromJson(
          item.map(
            (dynamic key, dynamic value) =>
                MapEntry<String, dynamic>(key.toString(), value),
          ),
        ),
      );
    }
    return contacts;
  }

  void _applyCors(HttpResponse response) {
    response.headers.set('Access-Control-Allow-Origin', '*');
    response.headers.set(
      'Access-Control-Allow-Headers',
      'Content-Type, Authorization',
    );
    response.headers.set('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
  }

  Future<void> _json(
    HttpResponse response,
    int status,
    Map<String, dynamic> body,
  ) async {
    response.statusCode = status;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(body));
    await response.close();
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    int diff = 0;
    for (int i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  static String _randomHex(int bytes) {
    final Random random = Random.secure();
    final StringBuffer buffer = StringBuffer();
    for (int i = 0; i < bytes; i++) {
      buffer.write(random.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  Future<void> _changes(HttpRequest request) async {
    final DateTime? since = DateTime.tryParse(
      request.uri.queryParameters['since'] ?? '',
    );
    final List<CustomerContact> records = _store.values
        .where(
          (CustomerContact contact) =>
              since == null || contact.updatedAt.isAfter(since),
        )
        .toList(growable: false);
    await _json(request.response, HttpStatus.ok, <String, dynamic>{
      'protocol': SyncProtocol.version,
      'serverTime': DateTime.now().toUtc().toIso8601String(),
      'records': _toWireList(records),
    });
  }
}
