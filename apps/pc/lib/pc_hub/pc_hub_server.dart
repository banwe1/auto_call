import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:auto_call_contract/auto_call_contract.dart';

import 'device/pc_device_registry.dart';
import 'device/pc_device_registry_storage.dart';
import 'device/pc_device_token_store.dart';
import 'audit/pc_operation_log.dart';
import 'wps/wps_dial_planner.dart';
import 'console/console_controller.dart';
import 'pc_hub_credentials.dart';
import 'pc_hub_storage.dart';
import 'storage/pc_hub_sqlite_storage.dart';

/// 已通过 Bearer token 解析出的设备身份。
class PcHubAuthContext {
  const PcHubAuthContext({required this.deviceId, required this.record});

  final String deviceId;
  final PcDeviceRecord record;
}

/// PC 弹出的首次连接授权请求。
class PcHubAuthorizationRequest {
  const PcHubAuthorizationRequest({
    required this.requestId,
    required this.deviceId,
    required this.deviceName,
    required this.ip,
    required this.platform,
    required this.systemVersion,
    required this.batteryLevel,
  });

  final String requestId;
  final String deviceId;
  final String deviceName;
  final String ip;
  final String platform;
  final String systemVersion;
  final int? batteryLevel;
}

enum PcHubAuthorizationResult { approved, rejected, timeout }

/// 远程擦除请求的下发结果。
class PcRemoteWipeDispatchResult {
  const PcRemoteWipeDispatchResult({
    required this.found,
    required this.sent,
    required this.pending,
    this.wipeId = '',
  });

  final bool found;
  final bool sent;
  final bool pending;
  final String wipeId;
}

typedef PcHubAuthorizationHandler = Future<bool> Function(
  PcHubAuthorizationRequest request,
);

/// 已连接的手机端会话（运行时状态，不落库）。
class PcDeviceSession {
  PcDeviceSession({
    required this.socket,
    required this.deviceId,
    required this.deviceName,
    required this.platform,
    required this.appVersion,
    this.deviceModel = '',
    this.systemVersion = '',
    this.batteryLevel,
    this.lastIp = '',
  }) : connectedAt = DateTime.now();

  WebSocket socket;
  String deviceId;
  String deviceName;
  String platform;
  String appVersion;
  String deviceModel;
  String systemVersion;
  int? batteryLevel;
  String lastIp;
  DateTime connectedAt;

  /// 最近一次回传的拨号进度。
  DialStatus? status;

  /// 最近一次回传的批次列表。
  List<BatchSummary> batches = const <BatchSummary>[];

  /// 最近一次拨号任务回执（供设备面板展示）。
  String lastDialTaskId = '';
  bool? lastDialAccepted;
  String lastDialReason = '';
  DateTime? lastDialAckAt;

  DateTime? lastSeenAt;
  int? latencyMs;
  DateTime? latencySentAt;
}

/// 手机推送被 PC 成功处理后的事件，供桌面 UI 显示接收提示。
class PcRecordsReceived {
  const PcRecordsReceived({
    required this.deviceId,
    required this.deviceAlias,
    required this.inserted,
    required this.updated,
    required this.receivedAt,
  });

  final String deviceId;
  final String deviceAlias;
  final int inserted;
  final int updated;
  final DateTime receivedAt;

  int get totalChanged => inserted + updated;

  String get deviceLabel =>
      deviceAlias.trim().isEmpty ? deviceId : deviceAlias.trim();
}

class _PcMergeOutcome {
  const _PcMergeOutcome({
    required this.result,
    required this.inserted,
    required this.updated,
    required this.unchanged,
    required this.ackedIds,
    required this.persisted,
    this.rejected = const <SyncRejection>[],
  });

  final CustomerMergeResult result;
  final int inserted;
  final int updated;
  final int unchanged;
  final List<String> ackedIds;

  /// 收到但未能入库的条目及原因，端点原样回传给手机，避免其无限重推。
  final List<SyncRejection> rejected;

  /// 本次变更是否已成功落盘；false 时端点返回 `storage_error`、不 ACK。
  final bool persisted;
}

class _BatchMergeOutcome {
  const _BatchMergeOutcome({
    required this.inserted,
    required this.updated,
    required this.unchanged,
    required this.ackedIds,
    required this.toAdopt,
    required this.persisted,
    this.rejected = const <SyncRejection>[],
  });

  final int inserted;
  final int updated;
  final int unchanged;
  final List<String> ackedIds;

  /// 收到但未能入库的条目及原因。
  final List<SyncRejection> rejected;

  /// PC 端版本更新、需要手机写回本地的批次。
  final List<CallBatch> toAdopt;

  /// 本次变更是否已成功落盘；false 时端点返回 `storage_error`、不 ACK。
  final bool persisted;
}

/// 通话记录事件合并结果。
///
/// 事件型数据没有"输赢"：`merged` 表示被跨来源指纹识别为同一通电话而并入
/// 已有记录（不新增、不覆盖事实），它与 `unchanged`（同 recordId 幂等重复）
/// 都不会增加总条数。
class _CallMergeOutcome {
  const _CallMergeOutcome({
    required this.inserted,
    required this.unchanged,
    required this.merged,
    required this.ackedIds,
    required this.persisted,
    this.rejected = const <SyncRejection>[],
  });

  final int inserted;
  final int unchanged;
  final int merged;
  final List<String> ackedIds;

  /// 收到但未能入库的条目及原因。
  final List<SyncRejection> rejected;

  /// 本次变更是否已成功落盘；false 时端点返回 `storage_error`、不 ACK。
  final bool persisted;
}

/// 解析请求体列表的结果：可用条目 + 被拒条目。
class _ParsedItems<T> {
  const _ParsedItems({
    required this.items,
    this.rejected = const <SyncRejection>[],
  });

  final List<T> items;
  final List<SyncRejection> rejected;
}

/// PC Hub 的最小可运行服务端。
class PcHubServer {
  PcHubServer({
    int? port,
    String? pairingCode,
    PcHubStorage? storage,
    PcHubDeviceRegistry? deviceRegistry,
    PcHubDeviceTokenStore? tokenStore,
    this.credentialStore,
    this.operationLog,
    this.autoApprovePairing = false,
    this.authorizationTimeout = const Duration(seconds: 30),
    this.latencyInterval = const Duration(seconds: 60),
  }) : _port = port ?? SyncProtocol.defaultPort,
       _pairingCode = pairingCode ?? PcHubCredentials.generatePairingCode(),
       _storage = storage ?? InMemoryPcHubStorage(),
       deviceRegistry =
           deviceRegistry ??
           PcHubDeviceRegistry(
             storage: InMemoryPcHubDeviceRegistryStorage(),
             identityMirror: InMemoryPcHubIdentityMirror(),
           ),
       tokenStore = tokenStore ?? InMemoryPcHubDeviceTokenStore();

  final int _port;
  String _pairingCode;
  final PcHubStorage _storage;
  final PcHubDeviceRegistry deviceRegistry;
  final PcHubDeviceTokenStore tokenStore;

  /// 配对码持久化存储；为空时刷新仅内存生效（测试/嵌入场景）。
  final PcHubCredentialStore? credentialStore;

  /// 设备生命周期操作日志；为空时不写文件。
  final PcOperationLog? operationLog;
  final bool autoApprovePairing;
  final Duration authorizationTimeout;

  /// 在线设备延迟探测周期；0 表示不自动探测（测试可设 0）。
  final Duration latencyInterval;
  final String _discoveryToken = generateDeviceToken();

  /// WPS 表格接入的本地固定 Token；为空表示未启用（接口一律 401）。
  String? wpsToken;
  final Map<String, CustomerContact> _store = <String, CustomerContact>{};

  /// 是否已从持久化存储读过数据；锁定恢复时据此跳过重复读库。
  bool _dataLoaded = false;

  /// 内存中是否已有完整持久化数据。
  bool get dataLoaded => _dataLoaded;

  /// 未删除联系人的展示快照缓存：`records` 被 UI 多处高频读取，
  /// 不能每次调用都过滤 + 排序上万条（见 plan.md §22.2）。
  List<CustomerContact>? _recordsCache;
  int _recordsRevision = 0;

  /// 联系人数据版本号；每次 `_store` 变更递增，供 UI 派生缓存失效。
  int get recordsRevision => _recordsRevision;

  void _invalidateRecords() {
    _recordsCache = null;
    _recordsRevision++;
  }

  final Map<String, CallBatch> _batchStore = <String, CallBatch>{};
  final Map<String, CallLog> _callLogStore = <String, CallLog>{};

  /// 待增量写盘的脏行；SQLite 只写这些行（plan.md §21.17）。
  final Set<String> _dirtyContacts = <String>{};
  final Set<String> _dirtyBatches = <String>{};
  final Set<String> _dirtyCalls = <String>{};

  /// 串行化落盘，避免并发 `_persist` 事务交错。
  Future<void> _persistChain = Future<void>.value();
  final List<WebSocket> _sockets = <WebSocket>[];
  final Map<WebSocket, PcDeviceSession> _sessions =
      <WebSocket, PcDeviceSession>{};
  final Map<WebSocket, PcHubAuthContext> _socketAuth =
      <WebSocket, PcHubAuthContext>{};
  final Map<WebSocket, String> _socketIps = <WebSocket, String>{};
  final Map<String, DateTime> _serverChangedAt = <String, DateTime>{};
  final Map<String, DateTime> _serverBatchChangedAt = <String, DateTime>{};
  final Map<String, DateTime> _serverCallChangedAt = <String, DateTime>{};
  final Map<String, String> _pendingSyncRequests = <String, String>{};

  /// 拨号控制台单一状态源（懒初始化，闭包复用本服务会话与下发能力）。
  ConsoleController? _consoleController;

  int _authorizationSeq = 0;

  /// 设备上下线 / 进度变化时通知 UI 刷新。
  void Function()? onDevicesChanged;

  /// 手机推送成功写入/更新后通知 UI（用于右下角接收提示）。
  void Function(PcRecordsReceived event)? onRecordsReceived;

  /// 手机完成强制同步后回执。
  void Function(String deviceId, bool ok, int pushed, int pulled)?
  onSyncRequestAck;

  /// 手机收到拨号任务后的回执（accepted=false 时 reason 说明拒绝原因）。
  void Function(String deviceId, String taskId, bool accepted, String reason)?
  onDialAck;

  /// 手机完成远程擦除后的回执。
  void Function(String deviceId, bool ok, String wipeId, String message)?
  onWipeAck;

  /// 配对码被手动刷新时通知 UI（参数为新配对码）。
  void Function(String pairingCode)? onPairingCodeChanged;

  DateTime? _lastRecordsReceivedAt;

  /// 首次连接时请求 UI 授权；返回 true 表示同意并信任。
  PcHubAuthorizationHandler? onAuthorizationRequest;

  Iterable<PcDeviceSession> get devices => _sessions.values;
  int get onlineDeviceCount => _sessions.length;

  /// 当前所有在线设备 ID（同一设备多条 socket 时去重）。
  Set<String> get onlineDeviceIds =>
      _sessions.values.map((PcDeviceSession item) => item.deviceId).toSet();

  HttpServer? _server;
  StreamSubscription<HttpRequest>? _subscription;
  Timer? _latencyTimer;
  Timer? _tombstoneTimer;
  String? _persistenceError;

  int get port => _server?.port ?? _port;
  String get pairingCode => _pairingCode;
  String get discoveryToken => _discoveryToken;
  String get serverId => deviceRegistry.localIdentity.deviceId;
  String get serverName => deviceRegistry.localIdentity.name;
  bool get running => _server != null;
  int get recordCount => _store.length;

  /// 手动刷新配对码：生成全新 6 位码，尽力持久化并通知 UI。
  ///
  /// 旧配对码立即失效；已配对设备各持独立令牌，不受影响。
  Future<String> rotatePairingCode() async {
    final String next = PcHubCredentials.generatePairingCode();
    _pairingCode = next;
    try {
      await credentialStore?.save(PcHubCredentials(pairingCode: next));
    } catch (_) {
      // 持久化失败不影响本次运行，内存值仍生效。
    }
    onPairingCodeChanged?.call(next);
    return next;
  }

  /// 未删除、按创建时间倒序的拨号批次快照。
  List<CallBatch> get batches {
    final List<CallBatch> result = _batchStore.values
        .where((CallBatch batch) => !batch.deleted)
        .toList();
    result.sort((CallBatch a, CallBatch b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      final DateTime? at = a.createdAt;
      final DateTime? bt = b.createdAt;
      if (at == null || bt == null) return 0;
      return bt.compareTo(at);
    });
    return result;
  }

  /// 批次总数（含 tombstone），用于幂等测试与状态展示。
  int get batchCount => _batchStore.length;

  /// 通话记录快照（事件型，含作废标记），按拨号时间倒序。只读展示用。
  List<CallLog> get callLogs {
    final List<CallLog> result = _callLogStore.values.toList();
    result.sort((CallLog a, CallLog b) {
      final DateTime? at = a.dialedAt;
      final DateTime? bt = b.dialedAt;
      if (at == null || bt == null) return 0;
      return bt.compareTo(at);
    });
    return result;
  }

  /// 通话记录总数（含作废），用于幂等测试与状态展示。
  int get callLogCount => _callLogStore.length;

  /// 未删除、按更新时间倒序的联系人快照（供桌面 UI 展示）。
  ///
  /// 结果缓存到下一次 `_store` 变更；返回的列表按约定只读，调用方不得修改。
  List<CustomerContact> get records {
    final List<CustomerContact>? cached = _recordsCache;
    if (cached != null) return cached;
    final List<CustomerContact> result = _store.values
        .where((CustomerContact contact) => !contact.deleted)
        .toList();
    result.sort(
      (CustomerContact a, CustomerContact b) =>
          b.updatedAt.compareTo(a.updatedAt),
    );
    _recordsCache = result;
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

  /// 当前 SQLite 库路径；非 SQLite 存储时为 null。
  String? get storagePath {
    final PcHubStorage storage = _storage;
    return storage is SqlitePcHubStorage ? storage.path : null;
  }

  /// 生成一致性备份，返回实际备份文件路径。
  Future<String> backupStorage(String targetPath) async {
    final PcHubStorage storage = _storage;
    if (storage is! SqlitePcHubStorage) {
      throw StateError('当前存储不支持数据库备份');
    }
    return storage.backupTo(targetPath);
  }

  /// 最近一次从手机接收到有效变更的时间。
  DateTime? get lastRecordsReceivedAt => _lastRecordsReceivedAt;

  /// 某台设备是否有未回执的强制同步请求。
  bool isSyncRequestPending(String deviceId) =>
      _pendingSyncRequests.containsKey(deviceId);

  /// 按 UID 取存储里的原始记录（含墓碑）；不存在返回 null。
  ///
  /// 界面做「操作前快照 / 撤销回退」时需要拿到当前真实版本号，
  /// [records] 会过滤墓碑，不适用于此处。
  CustomerContact? recordOf(String uid) => _store[uid];

  Future<void> start({bool loadPersisted = true}) async {
    if (_server != null) return;
    await deviceRegistry.load();
    if (loadPersisted || !_dataLoaded) {
      await _loadPersisted();
    }
    final HttpServer server = await HttpServer.bind(
      InternetAddress.anyIPv4,
      _port,
    );
    _server = server;
    _subscription = server.listen(_handleRequest);
    _latencyTimer?.cancel();
    if (latencyInterval > Duration.zero) {
      _latencyTimer = Timer.periodic(latencyInterval, (_) => requestLatency());
    }
    // 启动即清理过期墓碑（同步完成，避免与测试/退出期的删除竞态），随后每 24h 复查。
    await purgeExpiredTombstones();
    _tombstoneTimer?.cancel();
    _tombstoneTimer = Timer.periodic(const Duration(hours: 24), (_) {
      unawaited(purgeExpiredTombstones());
    });
  }

  Future<void> _loadPersisted() async {
    try {
      final List<CustomerContact> loaded = await _storage.load();
      final DateTime loadedAt = DateTime.now().toUtc();
      for (final CustomerContact contact in loaded) {
        _store[contact.uid] = contact;
        _serverChangedAt[contact.uid] = loadedAt;
      }
      _invalidateRecords();
      final List<CallBatch> loadedBatches = await _storage.loadBatches();
      for (final CallBatch batch in loadedBatches) {
        _batchStore[batch.recordId] = batch;
        _serverBatchChangedAt[batch.recordId] = loadedAt;
      }
      final List<CallLog> loadedCalls = await _storage.loadCallLogs();
      for (final CallLog call in loadedCalls) {
        _callLogStore[call.recordId] = call;
        _serverCallChangedAt[call.recordId] = loadedAt;
      }
      _persistenceError = null;
      _dataLoaded = true;
    } catch (error) {
      _persistenceError = error.toString();
    }
  }

  Future<void> _persist() {
    final Future<void> next = _persistChain.then((_) => _persistOnce());
    _persistChain = next;
    return next;
  }

  /// 等待落盘队列清空，并返回本次写入是否成功。
  ///
  /// [_persistOnce] 把失败记录到 [_persistenceError] 而不抛出，因此 push 端点
  /// 需要显式取回结果：失败时不回 ACK，让手机保留 outbox 重试（plan §16.15.7）。
  Future<bool> _persistAndVerify() async {
    await _persist();
    return _persistenceError == null;
  }

  Future<void> _persistOnce() async {
    try {
      final PcHubStorage storage = _storage;
      if (storage is PcHubIncrementalStorage) {
        final PcHubIncrementalStorage incremental =
            storage as PcHubIncrementalStorage;
        final List<String> contactUids = _dirtyContacts.toList(growable: false);
        final List<String> batchIds = _dirtyBatches.toList(growable: false);
        final List<String> callIds = _dirtyCalls.toList(growable: false);
        final List<CustomerContact> contacts = <CustomerContact>[
          for (final String uid in contactUids)
            if (_store[uid] != null) _store[uid]!,
        ];
        final List<CallBatch> batches = <CallBatch>[
          for (final String id in batchIds)
            if (_batchStore[id] != null) _batchStore[id]!,
        ];
        final List<CallLog> calls = <CallLog>[
          for (final String id in callIds)
            if (_callLogStore[id] != null) _callLogStore[id]!,
        ];
        if (contacts.isNotEmpty) await incremental.upsertContacts(contacts);
        if (batches.isNotEmpty) await incremental.upsertBatches(batches);
        if (calls.isNotEmpty) await incremental.upsertCallLogs(calls);
        // 只移除已成功写入的键；期间新增的脏行保留。
        _dirtyContacts.removeAll(contactUids);
        _dirtyBatches.removeAll(batchIds);
        _dirtyCalls.removeAll(callIds);
      } else {
        await storage.save(_store.values.toList(growable: false));
        await storage.saveBatches(_batchStore.values.toList(growable: false));
        await storage.saveCallLogs(
          _callLogStore.values.toList(growable: false),
        );
        _dirtyContacts.clear();
        _dirtyBatches.clear();
        _dirtyCalls.clear();
      }
      _persistenceError = null;
    } catch (error) {
      _persistenceError = error.toString();
    }
  }

  Future<void> stop() async {
    _latencyTimer?.cancel();
    _latencyTimer = null;
    _tombstoneTimer?.cancel();
    _tombstoneTimer = null;
    for (final WebSocket socket in List<WebSocket>.of(_sockets)) {
      await socket.close(WebSocketStatus.goingAway, 'server stopping');
    }
    _sockets.clear();
    _sessions.clear();
    _socketAuth.clear();
    _socketIps.clear();
    await _subscription?.cancel();
    _subscription = null;
    await _server?.close(force: true);
    _server = null;
  }

  /// 停止服务并释放可关闭的存储句柄（锁定 / 退出时调用）。
  Future<void> shutdown() async {
    await stop();
    final PcHubStorage storage = _storage;
    if (storage is PcHubClosableStorage) {
      (storage as PcHubClosableStorage).close();
    }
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
          'serverId': serverId,
          'serverName': serverName,
          'lanIp': '',
          'records': recordCount,
          'pairingRequired': true,
        });
        return;
      }

      if (path == ConsoleApi.statePath) {
        await _handleConsoleState(request);
        return;
      }

      if (path == ConsoleApi.batchesPath) {
        await _handleConsoleBatches(request);
        return;
      }

      if (path == ConsoleApi.devicesPath) {
        await _handleConsoleDevices(request);
        return;
      }

      if (path == ConsoleApi.actionPath) {
        await _handleConsoleAction(request);
        return;
      }

      if (path == WpsApi.dialTaskPath) {
        await _handleWpsDialTask(request);
        return;
      }

      if (path == WpsApi.devicesPath) {
        await _handleWpsDevices(request);
        return;
      }

      if (path == WpsApi.dialControlPath) {
        await _handleWpsDialControl(request);
        return;
      }

      if (path == WpsApi.statusPath) {
        await _handleWpsStatus(request);
        return;
      }

      if (path == SyncProtocol.pairPath && request.method == 'POST') {
        await _pair(request);
        return;
      }

      if (path == SyncProtocol.websocketPath) {
        final PcHubAuthContext? auth = await _authorized(request);
        if (auth == null) {
          await _json(
            request.response,
            HttpStatus.unauthorized,
            <String, dynamic>{'error': 'unauthorized'},
          );
          return;
        }
        final WebSocket socket = await WebSocketTransformer.upgrade(request);
        _sockets.add(socket);
        _socketAuth[socket] = auth;
        _socketIps[socket] =
            request.connectionInfo?.remoteAddress.address ?? '';
        socket.listen(
          (dynamic data) => _onSocketMessage(socket, data),
          onDone: () {
            _removeSocket(socket);
          },
          onError: (_) {
            _removeSocket(socket);
          },
          cancelOnError: true,
        );
        return;
      }

      final PcHubAuthContext? auth = await _authorized(request);
      if (auth == null) {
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

      if (path == SyncProtocol.batchesChangesPath && request.method == 'GET') {
        await _batchChanges(request);
        return;
      }

      if (path == SyncProtocol.batchesPushPath && request.method == 'POST') {
        await _batchPush(request, auth);
        return;
      }

      if (path == SyncProtocol.callsChangesPath && request.method == 'GET') {
        await _callChanges(request);
        return;
      }

      if (path == SyncProtocol.callsPushPath && request.method == 'POST') {
        await _callPush(request, auth);
        return;
      }

      if (path == SyncProtocol.pushPath && request.method == 'POST') {
        await _push(request, auth);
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
    final String deviceId = '${body['deviceId'] ?? ''}'.trim();
    if (!isValidDeviceUuid(deviceId)) {
      await _json(request.response, HttpStatus.badRequest, <String, dynamic>{
        'error': 'device_id_required',
      });
      return;
    }

    final String ip = request.connectionInfo?.remoteAddress.address ?? '';
    if (deviceRegistry.isBlacklisted(deviceId)) {
      await _json(request.response, HttpStatus.forbidden, <String, dynamic>{
        'error': 'device_blacklisted',
      });
      return;
    }

    final String code = '${body['pairingCode'] ?? ''}'.trim();
    final String discoveryHint = '${body['discoveryToken'] ?? ''}'.trim();
    final bool codeValid = _constantTimeEquals(code, _pairingCode);
    final bool discoveryValid =
        discoveryHint.isNotEmpty &&
        _constantTimeEquals(discoveryHint, _discoveryToken);
    if (!codeValid && !discoveryValid) {
      await _json(request.response, HttpStatus.unauthorized, <String, dynamic>{
        'error': 'invalid_pairing_code',
      });
      return;
    }

    final String deviceName = sanitizeAlias(
      '${body['deviceName'] ?? '手机'}',
      fallback: '手机',
    );
    PcDeviceRecord? record = deviceRegistry.byDeviceId(deviceId);
    if (record == null || !record.isTrusted) {
      final PcHubAuthorizationResult result = await _askAuthorization(
        deviceId: deviceId,
        deviceName: deviceName,
        ip: ip,
        platform: '${body['platform'] ?? ''}',
        systemVersion: '${body['systemVersion'] ?? ''}',
        batteryLevel: body['batteryLevel'] is num
            ? (body['batteryLevel'] as num).toInt()
            : null,
      );
      if (result != PcHubAuthorizationResult.approved) {
        final int status = result == PcHubAuthorizationResult.timeout
            ? HttpStatus.requestTimeout
            : HttpStatus.forbidden;
        await _json(request.response, status, <String, dynamic>{
          'error': result == PcHubAuthorizationResult.timeout
              ? 'authorization_timeout'
              : 'device_rejected',
        });
        return;
      }
      await deviceRegistry.approve(deviceId, alias: deviceName, ip: ip);
      record = deviceRegistry.byDeviceId(deviceId);
    } else {
      await deviceRegistry.touchConnected(
        record,
        ip: ip,
        reportedName: deviceName,
      );
    }

    if (record == null || deviceRegistry.isBlacklisted(deviceId)) {
      await _json(request.response, HttpStatus.forbidden, <String, dynamic>{
        'error': 'device_blacklisted',
      });
      return;
    }

    final String token = await tokenStore.issueToken(deviceId);
    await _json(request.response, HttpStatus.ok, <String, dynamic>{
      'token': token,
      'deviceId': deviceId,
      'service': SyncProtocol.serviceType,
      'protocol': SyncProtocol.version,
      'port': port,
      'serverId': serverId,
      'serverName': serverName,
      'lanIp': '',
    });
  }

  Future<PcHubAuthorizationResult> _askAuthorization({
    required String deviceId,
    required String deviceName,
    required String ip,
    required String platform,
    required String systemVersion,
    required int? batteryLevel,
  }) async {
    if (autoApprovePairing) return PcHubAuthorizationResult.approved;
    final PcHubAuthorizationHandler? handler = onAuthorizationRequest;
    if (handler == null) return PcHubAuthorizationResult.rejected;
    final PcHubAuthorizationRequest request = PcHubAuthorizationRequest(
      requestId: 'auth-${++_authorizationSeq}',
      deviceId: deviceId,
      deviceName: deviceName,
      ip: ip,
      platform: platform,
      systemVersion: systemVersion,
      batteryLevel: batteryLevel,
    );
    try {
      final bool approved = await handler(request)
          .timeout(authorizationTimeout);
      return approved
          ? PcHubAuthorizationResult.approved
          : PcHubAuthorizationResult.rejected;
    } on TimeoutException {
      return PcHubAuthorizationResult.timeout;
    }
  }

  Future<void> _push(HttpRequest request, PcHubAuthContext auth) async {
    final Map<String, dynamic> body = await _readJson(request);
    final _ParsedItems<CustomerContact> parsed = _contactsOf(body['records']);
    final _PcMergeOutcome outcome = await _applyIncoming(
      parsed.items,
      deviceId: auth.deviceId,
      rejected: parsed.rejected,
    );
    if (!outcome.persisted) {
      await _json(
        request.response,
        HttpStatus.serviceUnavailable,
        <String, dynamic>{'error': 'storage_error'},
      );
      return;
    }
    final SyncAck ack = SyncAck(
      acked: <String, List<String>>{
        SyncProtocol.entityContact: outcome.ackedIds,
      },
      rejected: outcome.rejected,
      toAdopt: outcome.result.toPush,
      serverTime: DateTime.now().toUtc(),
      inserted: outcome.inserted,
      updated: outcome.updated,
      unchanged: outcome.unchanged,
    );
    final Map<String, dynamic> payload = ack.toJson()
      ..['saved'] = _toWireList(outcome.result.toSave)
      ..['toPush'] = _toWireList(outcome.result.toPush)
      ..['remoteNewer'] = outcome.result.remoteNewer
      ..['localNewer'] = outcome.result.localNewer;
    await _json(request.response, HttpStatus.ok, payload);
  }

  Future<_PcMergeOutcome> _applyIncoming(
    List<CustomerContact> incoming, {
    String deviceId = '',
    List<SyncRejection> rejected = const <SyncRejection>[],
  }) async {
    final List<String> ackedIds = <String>[];
    final List<SyncRejection> rejections = List<SyncRejection>.of(rejected);
    final Set<String> seen = <String>{};
    for (final CustomerContact contact in incoming) {
      final String id = contact.recordId.trim();
      if (id.isEmpty) {
        rejections.add(
          const SyncRejection(
            entityType: SyncProtocol.entityContact,
            recordId: '',
            reason: SyncRejection.reasonMissingRecordId,
          ),
        );
        continue;
      }
      if (!seen.add(id)) continue;
      ackedIds.add(id);
    }

    final CustomerMergeResult result = CustomerSyncEngine.merge(
      local: _store.values.toList(growable: false),
      remote: incoming,
    );
    int inserted = 0;
    int updated = 0;
    int unchanged = 0;
    final List<CustomerContact> persisted = <CustomerContact>[];
    bool storageOk = true;
    for (final CustomerContact contact in result.toSave) {
      final CustomerContact? existing = _store[contact.uid];
      final CustomerContact stored = _withPcExtras(
        contact,
        fallbackSourceId: deviceId,
        preserveFollowUpsFromLocal: deviceId.isNotEmpty,
      );
      if (existing == null) {
        inserted++;
      } else if (_sameRevision(existing, stored)) {
        unchanged++;
      } else {
        updated++;
      }
      _store[contact.uid] = stored;
      _serverChangedAt[contact.uid] = DateTime.now().toUtc();
      _dirtyContacts.add(contact.uid);
      persisted.add(stored);
    }
    if (persisted.isNotEmpty) {
      _invalidateRecords();
      _broadcast(<String, dynamic>{
        'type': SyncProtocol.msgChanges,
        'records': _toWireList(persisted),
      });
      // 先落盘再返回 outcome：端点据此决定是否 ACK。
      storageOk = await _persistAndVerify();
    }
    if (deviceId.isNotEmpty && inserted + updated > 0) {
      _lastRecordsReceivedAt = DateTime.now();
      final String alias =
          deviceRegistry.byDeviceId(deviceId)?.displayAlias ?? '';
      onRecordsReceived?.call(
        PcRecordsReceived(
          deviceId: deviceId,
          deviceAlias: alias,
          inserted: inserted,
          updated: updated,
          receivedAt: _lastRecordsReceivedAt!,
        ),
      );
    }
    return _PcMergeOutcome(
      result: result,
      inserted: inserted,
      updated: updated,
      unchanged: unchanged,
      ackedIds: ackedIds,
      rejected: rejections,
      persisted: storageOk,
    );
  }

  static bool _sameRevision(CustomerContact a, CustomerContact b) =>
      a.updatedAt == b.updatedAt &&
      a.version == b.version &&
      a.deletedAt == b.deletedAt;

  /// 供桌面 UI 直接新增/更新联系人：落库、广播给已连接客户端并持久化。
  Future<CustomerContact> upsert(CustomerContact contact) async {
    await upsertMany(<CustomerContact>[contact]);
    return contact;
  }

  /// 批量写入（表格编辑防抖后调用）：只广播一次、只落盘一次。
  Future<void> upsertMany(Iterable<CustomerContact> contacts) async {
    final List<CustomerContact> list = contacts.toList(growable: false);
    if (list.isEmpty) return;
    final DateTime changedAt = DateTime.now().toUtc();
    for (final CustomerContact contact in list) {
      _store[contact.uid] = contact;
      _serverChangedAt[contact.uid] = changedAt;
      _dirtyContacts.add(contact.uid);
    }
    _invalidateRecords();
    _broadcast(<String, dynamic>{
      'type': SyncProtocol.msgChanges,
      'records': _toWireList(list),
    });
    await _persist();
  }

  /// 批量导入（如固定模板）：走合并引擎，返回合并结果并落盘。
  Future<CustomerMergeResult> importContacts(
    List<CustomerContact> contacts,
  ) async {
    // `_applyIncoming` 内部已等待落盘完成，这里不再重复写一次。
    final _PcMergeOutcome outcome = await _applyIncoming(contacts);
    return outcome.result;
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
    _serverChangedAt[uid] = now.toUtc();
    _dirtyContacts.add(uid);
    _invalidateRecords();
    _broadcast(<String, dynamic>{
      'type': SyncProtocol.msgChanges,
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
      sourceDeviceId: existing.sourceDeviceId,
    );
    _store[uid] = restored;
    _serverChangedAt[uid] = now.toUtc();
    _dirtyContacts.add(uid);
    _invalidateRecords();
    _broadcast(<String, dynamic>{
      'type': SyncProtocol.msgChanges,
      'records': _toWireList(<CustomerContact>[restored]),
    });
    await _persist();
  }

  /// 墓碑保留期：超过该时长后，软删除记录由维护任务清理（plan §16.15.7）。
  ///
  /// 墓碑只在同步窗口内需要（让另一端感知删除）；长期保留只会让库无限增长。
  static const Duration kTombstoneRetention = Duration(days: 30);

  /// 清理超过 [retention] 的墓碑（联系人 + 批次），返回清理条数。
  ///
  /// 先落盘删除、成功后才从内存移除，避免内存与磁盘出现“看到旧数据”的分歧；
  /// 落盘失败时记录 [persistenceError] 并返回 0，下次维护周期重试。
  Future<int> purgeExpiredTombstones({
    Duration retention = kTombstoneRetention,
  }) async {
    final DateTime cutoff = DateTime.now().toUtc().subtract(retention);
    final List<String> contactUids = <String>[
      for (final CustomerContact contact in _store.values)
        if (contact.deletedAt != null &&
            contact.deletedAt!.toUtc().isBefore(cutoff))
          contact.uid,
    ];
    final List<String> batchIds = <String>[
      for (final CallBatch batch in _batchStore.values)
        if (batch.deletedAt != null &&
            batch.deletedAt!.toUtc().isBefore(cutoff))
          batch.recordId,
    ];
    if (contactUids.isEmpty && batchIds.isEmpty) return 0;

    final Set<String> removingContacts = contactUids.toSet();
    final Set<String> removingBatches = batchIds.toSet();
    final PcHubStorage storage = _storage;
    try {
      if (storage is PcHubIncrementalStorage) {
        final PcHubIncrementalStorage incremental =
            storage as PcHubIncrementalStorage;
        if (contactUids.isNotEmpty) {
          await incremental.deleteContacts(contactUids);
        }
        if (batchIds.isNotEmpty) await incremental.deleteBatches(batchIds);
      } else {
        await storage.save(<CustomerContact>[
          for (final CustomerContact contact in _store.values)
            if (!removingContacts.contains(contact.uid)) contact,
        ]);
        if (batchIds.isNotEmpty) {
          await storage.saveBatches(<CallBatch>[
            for (final CallBatch batch in _batchStore.values)
              if (!removingBatches.contains(batch.recordId)) batch,
          ]);
        }
      }
      _persistenceError = null;
    } catch (error) {
      _persistenceError = error.toString();
      return 0;
    }

    for (final String uid in contactUids) {
      _store.remove(uid);
      _serverChangedAt.remove(uid);
      _dirtyContacts.remove(uid);
    }
    for (final String id in batchIds) {
      _batchStore.remove(id);
      _serverBatchChangedAt.remove(id);
      _dirtyBatches.remove(id);
    }
    if (contactUids.isNotEmpty) _invalidateRecords();
    return contactUids.length + batchIds.length;
  }

  void _onSocketMessage(WebSocket socket, dynamic data) async {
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
    final PcHubAuthContext? auth = _socketAuth[socket];
    if (auth == null ||
        deviceRegistry.isBlacklisted(auth.deviceId) ||
        !deviceRegistry.isTrusted(auth.deviceId)) {
      await socket.close(4003, 'device_not_trusted');
      return;
    }
    if (type == 'ping') {
      socket.add(
        jsonEncode(<String, dynamic>{
          'type': 'pong',
          'protocol': SyncProtocol.version,
        }),
      );
      return;
    }
    if (type == SyncProtocol.msgPush) {
      final _ParsedItems<CustomerContact> parsed = _contactsOf(body['records']);
      final _PcMergeOutcome outcome = await _applyIncoming(
        parsed.items,
        deviceId: auth.deviceId,
        rejected: parsed.rejected,
      );
      if (!outcome.persisted) {
        socket.add(
          jsonEncode(<String, dynamic>{
            'type': 'error',
            'error': 'storage_error',
          }),
        );
        return;
      }
      final SyncAck ack = SyncAck(
        acked: <String, List<String>>{
          SyncProtocol.entityContact: outcome.ackedIds,
        },
        rejected: outcome.rejected,
        toAdopt: outcome.result.toPush,
        serverTime: DateTime.now().toUtc(),
        inserted: outcome.inserted,
        updated: outcome.updated,
        unchanged: outcome.unchanged,
      );
      socket.add(
        jsonEncode(<String, dynamic>{
          'type': SyncProtocol.msgPushAck,
          ...ack.toJson(),
          'savedCount': outcome.result.toSave.length,
          'toPush': _toWireList(outcome.result.toPush),
        }),
      );
      return;
    }
    if (type == SyncProtocol.msgWipeAck) {
      final PcDeviceSession? session = _sessions[socket];
      final String deviceId = session?.deviceId ?? auth.deviceId;
      final String wipeId = '${body['wipeId'] ?? ''}'.trim();
      final bool ok = body['ok'] == true;
      final String message = '${body['message'] ?? ''}'.trim();
      final PcDeviceRecord? record = deviceRegistry.byDeviceId(deviceId);
      final String expectedWipeId = (record?.wipeId ?? '').trim();
      if (record == null ||
          record.wipeStatus == PcDeviceWipeStatus.completed ||
          wipeId.isEmpty ||
          (expectedWipeId.isNotEmpty && wipeId != expectedWipeId)) {
        // 过期、空 ID 或已完成回执不能再次改写擦除状态，避免误标成功。
        await operationLog?.record(
          action: 'remote_wipe_ack_ignored',
          result: 'ignored',
          deviceId: deviceId,
          alias: record?.displayAlias,
          wipeId: wipeId,
        );
        return;
      }
      if (ok) {
        await deviceRegistry.markWipeCompleted(deviceId);
        await tokenStore.removeToken(deviceId);
      } else {
        await deviceRegistry.markWipeFailed(
          deviceId,
          error: message.isEmpty ? '手机端擦除失败' : message,
        );
      }
      await operationLog?.record(
        action: 'remote_wipe_ack',
        result: ok ? 'completed' : 'failed',
        deviceId: deviceId,
        alias: record.displayAlias,
        wipeId: wipeId,
        error: ok ? null : message,
      );
      onWipeAck?.call(deviceId, ok, wipeId, message);
      if (ok) {
        await _closeDeviceSockets(deviceId, 'remote_wipe_completed');
      }
      _notifyDevices();
      return;
    }
    if (type == SyncProtocol.msgSyncRequestAck) {
      final PcDeviceSession? session = _sessions[socket];
      final String deviceId = session?.deviceId ?? auth.deviceId;
      final String requestId = '${body['requestId'] ?? ''}'.trim();
      final String? pending = _pendingSyncRequests[deviceId];
      if (pending != null && (requestId.isEmpty || requestId == pending)) {
        _pendingSyncRequests.remove(deviceId);
      }
      final bool ok = body['ok'] as bool? ?? false;
      final int pushed = (body['pushed'] as num?)?.toInt() ?? 0;
      final int pulled = (body['pulled'] as num?)?.toInt() ?? 0;
      onSyncRequestAck?.call(deviceId, ok, pushed, pulled);
      _notifyDevices();
      return;
    }
    if (type == SyncProtocol.msgSyncModeSet) {
      // 手机用户切换模式后上报，PC 侧持久化为权威记录。
      final PcDeviceSession? session = _sessions[socket];
      final String deviceId = session?.deviceId ?? auth.deviceId;
      final String mode = '${body['mode'] ?? ''}'.trim();
      final int version = (body['version'] as num?)?.toInt() ?? 0;
      if (mode == SyncProtocol.syncModeAuto ||
          mode == SyncProtocol.syncModeManual) {
        await deviceRegistry.setSyncMode(deviceId, mode, version: version);
        _notifyDevices();
      }
      return;
    }
    if (type == SyncProtocol.msgSyncModeAck) {
      // 模式回执无需额外处理：手机已应用并持久化。
      return;
    }
    if (type == SyncProtocol.msgHello) {
      final PcHubAuthContext? auth = _socketAuth[socket];
      if (auth == null) {
        await socket.close(4003, 'unauthorized');
        return;
      }
      final String bodyDeviceId = '${body['deviceId'] ?? ''}'.trim();
      if (bodyDeviceId.isEmpty || bodyDeviceId != auth.deviceId) {
        await socket.close(4003, 'device_mismatch');
        return;
      }
      final PcDeviceRecord? record = deviceRegistry.byDeviceId(auth.deviceId);
      if (record == null ||
          !record.isTrusted ||
          record.isBlacklisted ||
          deviceRegistry.isBlacklisted(auth.deviceId)) {
        await socket.close(4003, 'device_not_trusted');
        return;
      }
      final String deviceName = sanitizeAlias(
        '${body['deviceName'] ?? record.displayAlias}',
        fallback: record.displayAlias,
      );
      final String ip = _socketIps[socket] ?? '';
      _sessions[socket] = PcDeviceSession(
        socket: socket,
        deviceId: auth.deviceId,
        deviceName: deviceName,
        platform: '${body['platform'] ?? ''}',
        appVersion: '${body['appVersion'] ?? ''}',
        deviceModel: '${body['deviceModel'] ?? ''}',
        systemVersion: '${body['systemVersion'] ?? ''}',
        batteryLevel: body['batteryLevel'] is num
            ? (body['batteryLevel'] as num).toInt()
            : null,
        lastIp: ip,
      );
      unawaited(
        deviceRegistry.touchConnected(record, ip: ip, reportedName: deviceName),
      );
      final PcDeviceSession session = _sessions[socket]!;
      // 先回 hello_ack，确保手机完成握手后再接收擦除指令；
      // 擦除成功会立即关闭连接，避免后续写入已关闭的 socket。
      socket.add(
        jsonEncode(<String, dynamic>{
          'type': SyncProtocol.msgHelloAck,
          'serverId': serverId,
          'serverName': serverName,
          'protocol': SyncProtocol.version,
          'port': port,
          'trusted': true,
          'syncMode': record.syncMode,
          'syncModeVersion': record.syncModeVersion,
          'serverTime': DateTime.now().toUtc().toIso8601String(),
        }),
      );
      await _sendPendingWipeIfNeeded(session, record);
      _notifyDevices();
      return;
    }
    if (type == SyncProtocol.msgDeviceTelemetry) {
      final PcDeviceSession? session = _sessions[socket];
      if (session != null) {
        session.deviceModel = '${body['deviceModel'] ?? session.deviceModel}';
        session.systemVersion =
            '${body['systemVersion'] ?? session.systemVersion}';
        session.appVersion = '${body['appVersion'] ?? session.appVersion}';
        session.batteryLevel = body['batteryLevel'] is num
            ? (body['batteryLevel'] as num).toInt()
            : session.batteryLevel;
        session.lastSeenAt = DateTime.now();
        _notifyDevices();
      }
      return;
    }
    if (type == SyncProtocol.msgLatencyPong) {
      final PcDeviceSession? session = _sessions[socket];
      final DateTime? sentAt = session?.latencySentAt;
      if (session != null && sentAt != null) {
        final int elapsed = DateTime.now().difference(sentAt).inMilliseconds;
        session.latencyMs = elapsed < 0 ? 0 : elapsed;
        session.lastSeenAt = DateTime.now();
        _notifyDevices();
      }
      return;
    }
    if (type == SyncProtocol.msgDialAck) {
      final PcDeviceSession? session = _sessions[socket];
      if (session != null) {
        final String taskId = '${body['taskId'] ?? ''}'.trim();
        final bool accepted = body['accepted'] == true;
        final String reason = '${body['reason'] ?? ''}'.trim();
        session
          ..lastDialTaskId = taskId
          ..lastDialAccepted = accepted
          ..lastDialReason = reason
          ..lastDialAckAt = DateTime.now()
          ..lastSeenAt = DateTime.now();
        onDialAck?.call(session.deviceId, taskId, accepted, reason);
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

  bool isDeviceOnline(String deviceId) =>
      _sessions.values.any((PcDeviceSession item) => item.deviceId == deviceId);

  /// 主动断开某台设备，但保留信任/历史。
  Future<void> disconnectDevice(String deviceId) async {
    await _closeDeviceSockets(deviceId, 'disconnected_by_host');
  }

  Future<void> renameDevice(String deviceId, String alias) async {
    await deviceRegistry.rename(deviceId, alias);
    _notifyDevices();
  }

  /// 拉黑：写标记、删令牌、断 socket；后续 pair/WS/API 全部拒绝。
  Future<void> addToBlacklist(String deviceId) async {
    await deviceRegistry.addToBlacklist(deviceId);
    await tokenStore.removeToken(deviceId);
    await _closeDeviceSockets(deviceId, 'device_blacklisted');
    _notifyDevices();
  }

  Future<void> unblockDevice(String deviceId) async {
    await deviceRegistry.unblock(deviceId);
    _notifyDevices();
  }

  /// 在线设备不能删除；黑名单记录必须先解除拉黑（由 registry 保证）。
  Future<bool> removeDeviceRecord(String deviceId) async {
    if (isDeviceOnline(deviceId)) return false;
    final bool removed = await deviceRegistry.removeRecord(deviceId);
    if (removed) await tokenStore.removeToken(deviceId);
    _notifyDevices();
    return removed;
  }

  /// 请求某台在线手机立即执行 Push + Pull；离线返回 false。
  bool requestDeviceSync(String deviceId, {String reason = 'manual'}) {
    final PcDeviceRecord? record = deviceRegistry.byDeviceId(deviceId);
    if (record == null || record.hasPendingWipe) return false;
    final String requestId = 'sync-${DateTime.now().microsecondsSinceEpoch}';
    bool sent = false;
    for (final PcDeviceSession session in _sessions.values) {
      if (session.deviceId != deviceId) continue;
      final WebSocket socket = session.socket;
      if (socket.readyState != WebSocket.open) continue;
      socket.add(
        jsonEncode(<String, dynamic>{
          'type': SyncProtocol.msgSyncRequest,
          'requestId': requestId,
          'reason': reason,
        }),
      );
      _pendingSyncRequests[deviceId] = requestId;
      sent = true;
    }
    if (sent) _notifyDevices();
    return sent;
  }

  /// PC 端切换某设备的业务同步模式：持久化，并在设备在线时实时下发。
  /// 离线时仅更新记录，手机下次 hello 握手会拿到最新模式。
  Future<bool> setDeviceSyncMode(
    String deviceId,
    String mode, {
    int? version,
  }) async {
    final String safeMode = mode == SyncProtocol.syncModeAuto
        ? SyncProtocol.syncModeAuto
        : SyncProtocol.syncModeManual;
    final int v = version ?? DateTime.now().millisecondsSinceEpoch;
    final bool ok = await deviceRegistry.setSyncMode(
      deviceId,
      safeMode,
      version: v,
    );
    if (!ok) return false;
    for (final PcDeviceSession session in _sessions.values) {
      if (session.deviceId != deviceId) continue;
      final WebSocket socket = session.socket;
      if (socket.readyState != WebSocket.open) continue;
      socket.add(
        jsonEncode(<String, dynamic>{
          'type': SyncProtocol.msgSyncMode,
          'mode': safeMode,
          'version': v,
        }),
      );
    }
    _notifyDevices();
    return true;
  }

  /// 发起远程擦除：在线立即下发，离线记录待执行。
  Future<PcRemoteWipeDispatchResult> requestRemoteWipe(
    String deviceId, {
    bool pullFirst = false,
  }) async {
    final PcDeviceRecord? record = deviceRegistry.byDeviceId(deviceId);
    if (record == null) {
      return const PcRemoteWipeDispatchResult(
        found: false,
        sent: false,
        pending: false,
      );
    }
    final String wipeId = 'wipe-${DateTime.now().microsecondsSinceEpoch}';
    final DateTime requestedAt = DateTime.now().toUtc();
    final List<WebSocket> targets = <WebSocket>[];
    for (final PcDeviceSession session in _sessions.values) {
      if (session.deviceId != deviceId) continue;
      final WebSocket socket = session.socket;
      if (socket.readyState != WebSocket.open) continue;
      targets.add(socket);
    }
    final bool sent = targets.isNotEmpty;
    // 先落库再发送：手机回执可能极快到达，避免随后把 completed 覆盖回 dispatched。
    if (sent) {
      await deviceRegistry.markWipeDispatched(
        deviceId,
        wipeId: wipeId,
        requestedAt: requestedAt,
      );
    } else {
      await deviceRegistry.markWipePending(
        deviceId,
        wipeId: wipeId,
        requestedAt: requestedAt,
      );
    }
    if (sent) {
      final String payload = jsonEncode(<String, dynamic>{
        'type': SyncProtocol.msgWipeRequest,
        'wipeId': wipeId,
        'pullFirst': pullFirst,
        'requestedAt': requestedAt.toIso8601String(),
      });
      for (final WebSocket socket in targets) {
        try {
          socket.add(payload);
        } catch (_) {
          // 发送瞬间断开：记录已是 dispatched，下次 hello 会重新补发。
        }
      }
    }
    await operationLog?.record(
      action: 'remote_wipe_request',
      result: sent ? 'dispatched' : 'pending',
      deviceId: deviceId,
      alias: record.displayAlias,
      wipeId: wipeId,
    );
    _notifyDevices();
    return PcRemoteWipeDispatchResult(
      found: true,
      sent: sent,
      pending: !sent,
      wipeId: wipeId,
    );
  }

  /// 在设备下一次 hello 时补发待执行的擦除指令。
  Future<void> _sendPendingWipeIfNeeded(
    PcDeviceSession session,
    PcDeviceRecord record,
  ) async {
    if (!record.hasPendingWipe) return;
    final WebSocket socket = session.socket;
    if (socket.readyState != WebSocket.open) return;
    final String wipeId = (record.wipeId ?? '').trim().isEmpty
        ? 'wipe-${DateTime.now().microsecondsSinceEpoch}'
        : record.wipeId!;
    final String requestedAt =
        (record.wipeRequestedAt ?? DateTime.now().toUtc()).toIso8601String();
    // 先落库再发送，避免手机极快回执被后续 dispatched 状态覆盖。
    await deviceRegistry.markWipeDispatched(
      record.deviceId,
      wipeId: wipeId,
      requestedAt: record.wipeRequestedAt,
    );
    try {
      socket.add(
        jsonEncode(<String, dynamic>{
          'type': SyncProtocol.msgWipeRequest,
          'wipeId': wipeId,
          'pullFirst': false,
          'requestedAt': requestedAt,
        }),
      );
    } catch (_) {
      // 记录已落为 dispatched，下一次 hello 会重新补发。
    }
    await operationLog?.record(
      action: 'remote_wipe_dispatched_on_reconnect',
      result: 'dispatched',
      deviceId: record.deviceId,
      alias: record.displayAlias,
      wipeId: wipeId,
    );
    _notifyDevices();
  }

  /// 清除某台设备的强制同步等待状态（超时或用户取消）。
  void clearSyncRequest(String deviceId) {
    _pendingSyncRequests.remove(deviceId);
    _notifyDevices();
  }

  /// 在线时刷新会话（重发 hello_ack）；离线返回 false，由 UI 展示重新邀请。
  Future<bool> refreshDeviceSession(String deviceId) async {
    bool found = false;
    for (final PcDeviceSession session in _sessions.values) {
      if (session.deviceId != deviceId) continue;
      found = true;
      session.latencySentAt = DateTime.now();
      session.socket.add(
        jsonEncode(<String, dynamic>{
          'type': SyncProtocol.msgLatencyPing,
          'ts': DateTime.now().toUtc().toIso8601String(),
        }),
      );
      final PcDeviceRecord? rec = deviceRegistry.byDeviceId(deviceId);
      session.socket.add(
        jsonEncode(<String, dynamic>{
          'type': SyncProtocol.msgHelloAck,
          'serverId': serverId,
          'serverName': serverName,
          'protocol': SyncProtocol.version,
          'port': port,
          'trusted': true,
          if (rec != null) 'syncMode': rec.syncMode,
          if (rec != null) 'syncModeVersion': rec.syncModeVersion,
          'serverTime': DateTime.now().toUtc().toIso8601String(),
        }),
      );
    }
    return found;
  }

  /// 对所有在线设备发起延迟探测。
  void requestLatency() {
    final String ts = DateTime.now().toUtc().toIso8601String();
    for (final PcDeviceSession session in _sessions.values) {
      session.latencySentAt = DateTime.now();
      final WebSocket socket = session.socket;
      if (socket.readyState != WebSocket.open) continue;
      socket.add(
        jsonEncode(<String, dynamic>{
          'type': SyncProtocol.msgLatencyPing,
          'ts': ts,
        }),
      );
    }
  }

  Future<void> _closeDeviceSockets(String deviceId, String reason) async {
    final List<WebSocket> targets = _sessions.entries
        .where(
          (MapEntry<WebSocket, PcDeviceSession> entry) =>
              entry.value.deviceId == deviceId,
        )
        .map((MapEntry<WebSocket, PcDeviceSession> entry) => entry.key)
        .toList();
    for (final WebSocket socket in targets) {
      _removeSocket(socket);
      await socket.close(4001, reason);
    }
  }

  /// 下发拨号任务（广播给所有在线手机，保留旧调用语义）。
  void sendDialTask(DialTask task) => _broadcast(<String, dynamic>{
    'type': SyncProtocol.msgDialTask,
    ...task.toJson(),
  });

  /// 只向指定设备下发拨号任务；返回是否至少发送给一台在线设备。
  bool sendDialTaskTo(Iterable<String> deviceIds, DialTask task) {
    return _sendToDevices(deviceIds, <String, dynamic>{
      'type': SyncProtocol.msgDialTask,
      ...task.toJson(),
    });
  }

  /// 远程控制（暂停 / 继续 / 停止），广播给所有在线手机。
  void sendControl(DialControl control) => _broadcast(<String, dynamic>{
    'type': SyncProtocol.msgDialControl,
    ...control.toJson(),
  });

  /// 只向指定设备发送拨号控制；返回是否至少发送给一台在线设备。
  bool sendControlTo(Iterable<String> deviceIds, DialControl control) {
    return _sendToDevices(deviceIds, <String, dynamic>{
      'type': SyncProtocol.msgDialControl,
      ...control.toJson(),
    });
  }

  /// 请求手机回传批次列表（广播）。
  void requestBatches(String requestId) => _broadcast(<String, dynamic>{
    'type': SyncProtocol.msgBatchQuery,
    'requestId': requestId,
  });

  /// 只向指定设备请求批次列表；返回是否至少发送给一台在线设备。
  bool requestBatchesFrom(Iterable<String> deviceIds, String requestId) {
    return _sendToDevices(deviceIds, <String, dynamic>{
      'type': SyncProtocol.msgBatchQuery,
      'requestId': requestId,
    });
  }

  /// 向一组设备发送同一条 JSON 消息。
  bool _sendToDevices(
    Iterable<String> deviceIds,
    Map<String, dynamic> message,
  ) {
    final Set<String> target = deviceIds.toSet();
    if (target.isEmpty) return false;
    final String payload = jsonEncode(message);
    bool sent = false;
    for (final PcDeviceSession session in _sessions.values) {
      if (!target.contains(session.deviceId)) continue;
      final WebSocket socket = session.socket;
      if (socket.readyState != WebSocket.open) continue;
      if (deviceRegistry.isBlacklisted(session.deviceId)) continue;
      if (deviceRegistry.byDeviceId(session.deviceId)?.hasPendingWipe == true) {
        continue;
      }
      socket.add(payload);
      sent = true;
    }
    return sent;
  }

  void _broadcast(Map<String, dynamic> message) {
    final String payload = jsonEncode(message);
    for (final WebSocket socket in List<WebSocket>.of(_sockets)) {
      if (socket.readyState != WebSocket.open) continue;
      final PcHubAuthContext? auth = _socketAuth[socket];
      if (auth != null && deviceRegistry.isBlacklisted(auth.deviceId)) {
        continue;
      }
      if (auth != null &&
          deviceRegistry.byDeviceId(auth.deviceId)?.hasPendingWipe == true) {
        continue;
      }
      socket.add(payload);
    }
  }

  void _removeSocket(WebSocket socket) {
    final PcDeviceSession? session = _sessions[socket];
    _sockets.remove(socket);
    _sessions.remove(socket);
    _socketAuth.remove(socket);
    _socketIps.remove(socket);
    if (session != null && !isDeviceOnline(session.deviceId)) {
      _pendingSyncRequests.remove(session.deviceId);
    }
    _notifyDevices();
  }

  Future<PcHubAuthContext?> _authorized(HttpRequest request) async {
    String? token = request.uri.queryParameters['token'];
    if (token == null || token.isEmpty) {
      final String header =
          request.headers.value(HttpHeaders.authorizationHeader) ?? '';
      const String prefix = 'bearer ';
      if (!header.toLowerCase().startsWith(prefix)) return null;
      token = header.substring(prefix.length).trim();
    }
    if (token.isEmpty) return null;
    final String? deviceId = await tokenStore.deviceIdForToken(token);
    if (deviceId == null) return null;
    final PcDeviceRecord? record = deviceRegistry.byDeviceId(deviceId);
    if (record == null || !record.isTrusted || record.isBlacklisted) {
      return null;
    }
    return PcHubAuthContext(deviceId: deviceId, record: record);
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

  /// 供同进程的 PC 界面直接读取/操作控制台状态源（无需走本机回环 HTTP）。
  ConsoleController get console => _console();

  /// 懒初始化控制台状态源；闭包直接绑定本服务的链路与下发能力。
  ConsoleController _console() => _consoleController ??= ConsoleController(
    deviceSnapshot: _consoleDeviceSnapshot,
    sendDialTask: sendDialTaskTo,
    sendControl: sendControlTo,
    requestBatches: requestBatchesFrom,
    isOnline: (String id) => _sendableDeviceIdSet().contains(id),
  );

  /// 控制台设备快照：合并设备登记表与在线会话的实时状态 / 批次。
  List<Map<String, dynamic>> _consoleDeviceSnapshot() {
    final Set<String> online = _sendableDeviceIdSet();
    final List<Map<String, dynamic>> out = <Map<String, dynamic>>[];
    final Set<String> seen = <String>{};
    for (final PcDeviceRecord record in deviceRegistry.records) {
      if (!record.isTrusted || record.isBlacklisted) continue;
      if (!seen.add(record.deviceId)) continue;
      final bool isOnline = online.contains(record.deviceId);
      DialStatus? st;
      List<BatchSummary> batches = const <BatchSummary>[];
      if (isOnline) {
        for (final PcDeviceSession session in _sessions.values) {
          if (session.deviceId != record.deviceId) continue;
          st = session.status;
          batches = session.batches;
          break;
        }
      }
      out.add(<String, dynamic>{
        'deviceId': record.deviceId,
        'alias': record.displayAlias,
        'online': isOnline,
        'taskId': st?.taskId ?? '',
        'batchId': st?.batchId ?? '',
        'running': st?.running ?? false,
        'paused': st?.paused ?? false,
        'phase': st?.phase ?? '',
        'index': st?.index ?? 0,
        'total': st?.total ?? 0,
        'countdown': st?.countdown ?? 0,
        'nextPhone': st?.nextPhone ?? '',
        'lastPhone': st?.lastPhone ?? '',
        'batches': <Map<String, dynamic>>[
          for (final BatchSummary b in batches) b.toJson(),
        ],
      });
    }
    return out;
  }

  /// 处理 GET /api/console/state[?sinceRevision=n]：返回统一状态快照。
  Future<void> _handleConsoleState(HttpRequest request) async {
    if (!await _wpsEnsureLoopback(request)) return;
    if (request.method != 'GET') {
      await _json(
        request.response,
        HttpStatus.methodNotAllowed,
        <String, dynamic>{
          'success': false,
          'code': ConsoleApi.codeInvalidBody,
          'message': '请使用 GET',
        },
      );
      return;
    }
    if (!_wpsTokenOk(request)) {
      await _json(request.response, HttpStatus.unauthorized, <String, dynamic>{
        'success': false,
        'code': ConsoleApi.codeInvalidToken,
        'message': '电脑端未启用 Token 或 Token 不匹配',
      });
      return;
    }
    final ConsoleState state = _console().snapshot();
    final int since =
        int.tryParse(request.uri.queryParameters['sinceRevision'] ?? '') ?? -1;
    final bool changed = since < 0 || since != state.revision;
    await _json(request.response, HttpStatus.ok, <String, dynamic>{
      'success': true,
      'code': ConsoleApi.codeOk,
      'revision': state.revision,
      'changed': changed,
      if (changed) 'state': state.toJson(),
    });
  }

  /// 处理 GET /api/console/batches[?deviceId=xxx]：返回手机本地批次。
  Future<void> _handleConsoleBatches(HttpRequest request) async {
    if (!await _wpsEnsureLoopback(request)) return;
    if (request.method != 'GET') {
      await _json(
        request.response,
        HttpStatus.methodNotAllowed,
        <String, dynamic>{
          'success': false,
          'code': ConsoleApi.codeInvalidBody,
          'message': '请使用 GET',
        },
      );
      return;
    }
    if (!_wpsTokenOk(request)) {
      await _json(request.response, HttpStatus.unauthorized, <String, dynamic>{
        'success': false,
        'code': ConsoleApi.codeInvalidToken,
        'message': '电脑端未启用 Token 或 Token 不匹配',
      });
      return;
    }
    final String filter = (request.uri.queryParameters['deviceId'] ?? '')
        .trim();
    final Set<String> online = _sendableDeviceIdSet();
    final Set<String> seen = <String>{};
    final List<Map<String, dynamic>> out = <Map<String, dynamic>>[];
    for (final PcDeviceSession session in _sessions.values) {
      if (!online.contains(session.deviceId)) continue;
      if (filter.isNotEmpty && session.deviceId != filter) continue;
      if (!seen.add(session.deviceId)) continue;
      out.add(<String, dynamic>{
        'deviceId': session.deviceId,
        'alias':
            deviceRegistry.byDeviceId(session.deviceId)?.displayAlias ??
            session.deviceName,
        'batches': <Map<String, dynamic>>[
          for (final BatchSummary b in session.batches) b.toJson(),
        ],
      });
    }
    await _json(request.response, HttpStatus.ok, <String, dynamic>{
      'success': true,
      'code': ConsoleApi.codeOk,
      'devices': out,
    });
  }

  /// 处理 GET /api/console/devices：返回一键设备快照。
  Future<void> _handleConsoleDevices(HttpRequest request) async {
    if (!await _wpsEnsureLoopback(request)) return;
    if (request.method != 'GET') {
      await _json(
        request.response,
        HttpStatus.methodNotAllowed,
        <String, dynamic>{
          'success': false,
          'code': ConsoleApi.codeInvalidBody,
          'message': '请使用 GET',
        },
      );
      return;
    }
    if (!_wpsTokenOk(request)) {
      await _json(request.response, HttpStatus.unauthorized, <String, dynamic>{
        'success': false,
        'code': ConsoleApi.codeInvalidToken,
        'message': '电脑端未启用 Token 或 Token 不匹配',
      });
      return;
    }
    await _json(request.response, HttpStatus.ok, <String, dynamic>{
      'success': true,
      'code': ConsoleApi.codeOk,
      'devices': _consoleDeviceSnapshot(),
    });
  }

  /// 处理 POST /api/console/action：由控制台状态源统一分发。
  Future<void> _handleConsoleAction(HttpRequest request) async {
    if (!await _wpsEnsureLoopback(request)) return;
    if (request.method != 'POST') {
      await _json(
        request.response,
        HttpStatus.methodNotAllowed,
        <String, dynamic>{
          'success': false,
          'code': ConsoleApi.codeInvalidBody,
          'message': '请使用 POST',
        },
      );
      return;
    }
    if (!_wpsTokenOk(request)) {
      await _json(request.response, HttpStatus.unauthorized, <String, dynamic>{
        'success': false,
        'code': ConsoleApi.codeInvalidToken,
        'message': '电脑端未启用 Token 或 Token 不匹配',
      });
      return;
    }
    Map<String, dynamic> body;
    try {
      body = await _readJson(request);
    } catch (_) {
      await _json(request.response, HttpStatus.badRequest, <String, dynamic>{
        'success': false,
        'code': ConsoleApi.codeInvalidBody,
        'message': '请求体不是合法 JSON 对象',
      });
      return;
    }
    if ('${body['action'] ?? ''}'.trim() == ConsoleApi.actionCreateTask) {
      await _handleConsoleCreateTask(request, body);
      return;
    }
    final ConsoleActionResult result = _console().handleAction(body);
    await _json(request.response, HttpStatus.ok, result.toJson());
  }

  /// 处理控制台 `create_task`：把号码按容量分配到所选手机，创建待启动批次。
  /// 复用旧 WPS 提交的分配逻辑，使 WPS 预览页统一走 `/api/console/action`。
  Future<void> _handleConsoleCreateTask(
    HttpRequest request,
    Map<String, dynamic> body,
  ) async {
    final dynamic rawNumbers = body['numbers'];
    if (rawNumbers is! List || rawNumbers.isEmpty) {
      await _json(request.response, HttpStatus.badRequest, <String, dynamic>{
        'success': false,
        'code': ConsoleApi.reasonInvalidState,
        'message': 'numbers 不能为空',
      });
      return;
    }
    final List<String> numbers =
        rawNumbers.map((dynamic e) => '${e ?? ''}').toList(growable: false);
    // 参数按控制台口径校准：单机 0-100 / 轮次 1-10 / 总量≥0。
    final int per = _intField(body['perPhoneLimit'], 10).clamp(0, 100).toInt();
    final int rounds =
        _intField(body['roundsPerPhone'], 1).clamp(1, 10).toInt();
    final int total = _intField(body['totalLimit'], 0).clamp(0, 1 << 31).toInt();

    final Set<String> sendable = _sendableDeviceIdSet();
    final dynamic rawTargets = body['targetDeviceIds'];
    final List<String> targets = rawTargets is List && rawTargets.isNotEmpty
        ? rawTargets.map((dynamic e) => '${e ?? ''}').toList()
        : sendable.toList();
    final List<String> offline = <String>[
      for (final String id in targets)
        if (!sendable.contains(id)) id,
    ];
    if (targets.isEmpty || offline.isNotEmpty) {
      await _json(request.response, HttpStatus.conflict, <String, dynamic>{
        'success': false,
        'code': ConsoleApi.reasonDeviceOffline,
        'message':
            targets.isEmpty ? '没有在线的手机' : '目标手机已离线：${offline.join(',')}',
        'offlineDeviceIds': offline,
      });
      return;
    }

    final WpsPlanResult plan = validateAndPlan(
      rawNumbers: numbers,
      deviceIds: targets,
      perPhoneLimit: per,
      roundsPerPhone: rounds,
      totalLimit: total,
    );
    if (plan.limitExceeded || plan.accepted.isEmpty) {
      await _json(request.response, HttpStatus.badRequest, <String, dynamic>{
        'success': false,
        'code': ConsoleApi.reasonInvalidState,
        'message': plan.limitExceeded
            ? '本次总数量超过所选手机容量（容量 ${plan.capacity}）'
            : '没有有效号码（非法 ${plan.rejected.length}，重复 ${plan.duplicated}）',
        'capacity': plan.capacity,
        'rejected': plan.rejected,
      });
      return;
    }

    final String batchName = _wpsBatchName(body['batchName']);
    final bool autoStart =
        body['autoStart'] is bool ? body['autoStart'] as bool : false;
    final String batchId = 'wps_${DateTime.now().millisecondsSinceEpoch}';
    final Set<String> sent = <String>{};
    for (final WpsDevicePlan dp in plan.deviceTasks) {
      for (int r = 0; r < dp.rounds.length; r++) {
        final List<DialTaskItem> items = <DialTaskItem>[
          for (final String phone in dp.rounds[r])
            DialTaskItem(uid: '', phone: phone),
        ];
        if (items.isEmpty) continue;
        final bool ok = sendDialTaskTo(
          <String>[dp.deviceId],
          DialTask(
            taskId: '${batchId}_${_shortDeviceId(dp.deviceId)}_$r',
            batchName: batchName,
            items: items,
            autoStart: autoStart,
          ),
        );
        if (ok) sent.add(dp.deviceId);
      }
    }
    if (sent.isEmpty) {
      await _json(request.response, HttpStatus.conflict, <String, dynamic>{
        'success': false,
        'code': ConsoleApi.reasonDeviceOffline,
        'message': '目标手机已离线',
      });
      return;
    }
    // 让 PC/WPS 控制台通过 revision 感知新批次。
    _console().markExternalMutation();
    await _json(request.response, HttpStatus.ok, <String, dynamic>{
      'success': true,
      'code': ConsoleApi.codeOk,
      'batchId': batchId,
      'accepted': plan.accepted.length,
      'duplicated': plan.duplicated,
      'rejected': plan.rejected,
      'message': '已下发 ${plan.accepted.length} 个号码到 ${sent.length} 台手机',
    });
  }

  /// /api/wps/* 回环校验：非本机回环返回 false 并写 403。
  Future<bool> _wpsEnsureLoopback(HttpRequest request) async {
    final bool loopback =
        request.connectionInfo?.remoteAddress.isLoopback ?? false;
    if (loopback) return true;
    await _json(request.response, HttpStatus.forbidden, <String, dynamic>{
      'success': false,
      'code': WpsApi.codeNotLoopback,
      'message': '仅允许本机回环调用',
    });
    return false;
  }

  /// 读取 `Authorization: Bearer <token>` 中的 token；无则返回空串。
  String _bearerToken(HttpRequest request) {
    final String header =
        request.headers.value(HttpHeaders.authorizationHeader) ?? '';
    const String prefix = 'bearer ';
    if (header.toLowerCase().startsWith(prefix)) {
      return header.substring(prefix.length).trim();
    }
    return '';
  }

  /// WPS Token 校验：Token 必须启用；未配置或为空一律拒绝（不放行）；
  /// 启用后匹配 Authorization: Bearer 或旧 X-Autocall-Token。
  bool _wpsTokenOk(HttpRequest request) {
    final String expected = (wpsToken ?? '').trim();
    if (expected.isEmpty) return false;
    final String bearer = _bearerToken(request);
    final String legacy = (request.headers.value(WpsApi.tokenHeader) ?? '')
        .trim();
    final String provided = bearer.isNotEmpty ? bearer : legacy;
    return provided.isNotEmpty && _constantTimeEquals(provided, expected);
  }

  /// 处理 GET /api/wps/devices：返回已知手机的在线状态。
  Future<void> _handleWpsDevices(HttpRequest request) async {
    if (!await _wpsEnsureLoopback(request)) return;
    if (request.method != 'GET') {
      await _json(
        request.response,
        HttpStatus.methodNotAllowed,
        <String, dynamic>{
          'success': false,
          'code': WpsApi.codeInvalidBody,
          'message': '请使用 GET',
        },
      );
      return;
    }
    if (!_wpsTokenOk(request)) {
      await _json(request.response, HttpStatus.unauthorized, <String, dynamic>{
        'success': false,
        'code': WpsApi.codeInvalidToken,
        'message': '电脑端未启用 Token 或 Token 不匹配',
      });
      return;
    }
    final Set<String> online = _sendableDeviceIdSet();
    final List<Map<String, dynamic>> devices = <Map<String, dynamic>>[];
    for (final PcDeviceRecord record in deviceRegistry.records) {
      if (!record.isTrusted || record.isBlacklisted) continue;
      final bool isOnline = online.contains(record.deviceId);
      devices.add(<String, dynamic>{
        'deviceId': record.deviceId,
        'alias': record.displayAlias,
        'online': isOnline,
        'status': isOnline ? '在线' : '离线',
      });
    }
    final bool hasOnline = devices.any(
      (Map<String, dynamic> d) => d['online'] == true,
    );
    await _json(request.response, HttpStatus.ok, <String, dynamic>{
      'success': true,
      'code': hasOnline ? WpsApi.codeOk : WpsApi.codeNoOnlinePhone,
      'devices': devices,
    });
  }

  /// 处理 POST /api/wps/dial-control：对【单台】手机下发拨号控制动作。
  ///
  /// 请求体：`{ "deviceId": "...", "action": "pause|resume|stop|next|redial|start_batch",
  /// "taskId?": "...", "batchId?": "..." }`。一次仅一台手机。
  Future<void> _handleWpsDialControl(HttpRequest request) async {
    if (!await _wpsEnsureLoopback(request)) return;
    if (request.method != 'POST') {
      await _json(
        request.response,
        HttpStatus.methodNotAllowed,
        <String, dynamic>{
          'success': false,
          'code': WpsApi.codeInvalidBody,
          'message': '请使用 POST',
        },
      );
      return;
    }
    if (!_wpsTokenOk(request)) {
      await _json(request.response, HttpStatus.unauthorized, <String, dynamic>{
        'success': false,
        'code': WpsApi.codeInvalidToken,
        'message': '电脑端未启用 Token 或 Token 不匹配',
      });
      return;
    }

    Map<String, dynamic> body;
    try {
      body = await _readJson(request);
    } catch (_) {
      await _json(request.response, HttpStatus.badRequest, <String, dynamic>{
        'success': false,
        'code': WpsApi.codeInvalidBody,
        'message': '请求体不是合法 JSON 对象',
      });
      return;
    }

    final String deviceId = '${body['deviceId'] ?? ''}'.trim();
    final String action = '${body['action'] ?? ''}'.trim();
    const Set<String> allowed = <String>{
      'pause',
      'resume',
      'stop',
      'next',
      'redial',
      'start_batch',
      'refresh_batches',
    };
    if (deviceId.isEmpty) {
      await _json(request.response, HttpStatus.badRequest, <String, dynamic>{
        'success': false,
        'code': WpsApi.codeInvalidBody,
        'message': 'deviceId 不能为空',
      });
      return;
    }
    if (!allowed.contains(action)) {
      await _json(request.response, HttpStatus.badRequest, <String, dynamic>{
        'success': false,
        'code': WpsApi.codeInvalidBody,
        'message': '不支持的 action',
      });
      return;
    }

    // 仅允许单机在线目标。
    if (!_sendableDeviceIdSet().contains(deviceId)) {
      await _json(request.response, HttpStatus.conflict, <String, dynamic>{
        'success': false,
        'code': WpsApi.codeDeviceOffline,
        'message': '目标手机已离线，请重新选择',
      });
      return;
    }

    // 刷新批次：请求手机回传批次列表（供「开始-选批次」）。
    if (action == 'refresh_batches') {
      requestBatchesFrom(<String>[
        deviceId,
      ], 'wps_b_${DateTime.now().millisecondsSinceEpoch}');
      await _json(request.response, HttpStatus.ok, <String, dynamic>{
        'success': true,
        'code': WpsApi.codeOk,
        'deviceId': deviceId,
      });
      return;
    }

    // taskId 兜底：请求体优先，否则取该会话最新状态的 taskId。
    String taskId = '${body['taskId'] ?? ''}'.trim();
    if (taskId.isEmpty) {
      for (final PcDeviceSession session in _sessions.values) {
        if (session.deviceId == deviceId && session.status != null) {
          taskId = session.status!.taskId;
          break;
        }
      }
    }
    final String batchId = '${body['batchId'] ?? ''}'.trim();
    final bool sent = sendControlTo(<String>[
      deviceId,
    ], DialControl(taskId: taskId, action: action, batchId: batchId));
    if (!sent) {
      await _json(request.response, HttpStatus.conflict, <String, dynamic>{
        'success': false,
        'code': WpsApi.codeDeviceOffline,
        'message': '目标手机已离线，请重新选择',
      });
      return;
    }
    await _json(request.response, HttpStatus.ok, <String, dynamic>{
      'success': true,
      'code': WpsApi.codeOk,
      'deviceId': deviceId,
      'action': action,
    });
  }

  /// 处理 GET /api/wps/status[?deviceId=xxx]：返回手机拨号实时进度（含倒计时）。
  Future<void> _handleWpsStatus(HttpRequest request) async {
    if (!await _wpsEnsureLoopback(request)) return;
    if (request.method != 'GET') {
      await _json(
        request.response,
        HttpStatus.methodNotAllowed,
        <String, dynamic>{
          'success': false,
          'code': WpsApi.codeInvalidBody,
          'message': '请使用 GET',
        },
      );
      return;
    }
    if (!_wpsTokenOk(request)) {
      await _json(request.response, HttpStatus.unauthorized, <String, dynamic>{
        'success': false,
        'code': WpsApi.codeInvalidToken,
        'message': '电脑端未启用 Token 或 Token 不匹配',
      });
      return;
    }

    final String filter = (request.uri.queryParameters['deviceId'] ?? '')
        .trim();
    final Set<String> online = _sendableDeviceIdSet();
    final Set<String> seen = <String>{};
    final List<Map<String, dynamic>> result = <Map<String, dynamic>>[];
    for (final PcDeviceSession session in _sessions.values) {
      if (!online.contains(session.deviceId)) continue;
      if (filter.isNotEmpty && session.deviceId != filter) continue;
      // 同一设备可能有多条 socket，按 deviceId 去重。
      if (!seen.add(session.deviceId)) continue;
      final DialStatus? s = session.status;
      final String alias =
          deviceRegistry.byDeviceId(session.deviceId)?.displayAlias ??
          session.deviceName;
      result.add(<String, dynamic>{
        'deviceId': session.deviceId,
        'alias': alias,
        'online': true,
        'taskId': s?.taskId ?? '',
        'batchId': s?.batchId ?? '',
        'running': s?.running ?? false,
        'paused': s?.paused ?? false,
        'index': s?.index ?? 0,
        'total': s?.total ?? 0,
        'phase': s?.phase ?? '',
        'countdown': s?.countdown ?? 0,
        'nextPhone': s?.nextPhone ?? '',
        'lastPhone': s?.lastPhone ?? '',
        'batches': <Map<String, dynamic>>[
          for (final BatchSummary b in session.batches)
            <String, dynamic>{
              'id': b.id,
              'name': b.name,
              'total': b.total,
              'dialed': b.dialed,
            },
        ],
      });
    }
    await _json(request.response, HttpStatus.ok, <String, dynamic>{
      'success': true,
      'code': result.isEmpty ? WpsApi.codeNoOnlinePhone : WpsApi.codeOk,
      'devices': result,
    });
  }

  /// 处理 WPS 表格接入的拨号任务提交（仅本机回环 + Token）。
  Future<void> _handleWpsDialTask(HttpRequest request) async {
    if (!await _wpsEnsureLoopback(request)) return;
    if (request.method != 'POST') {
      await _json(
        request.response,
        HttpStatus.methodNotAllowed,
        <String, dynamic>{
          'success': false,
          'code': WpsApi.codeInvalidBody,
          'message': '请使用 POST',
        },
      );
      return;
    }
    if (!_wpsTokenOk(request)) {
      await _json(request.response, HttpStatus.unauthorized, <String, dynamic>{
        'success': false,
        'code': WpsApi.codeInvalidToken,
        'message': '电脑端未启用 Token 或 Token 不匹配',
      });
      return;
    }

    Map<String, dynamic> body;
    try {
      body = await _readJson(request);
    } catch (_) {
      return _wpsBad(
        request.response,
        WpsApi.codeInvalidBody,
        '请求体不是合法 JSON 对象',
      );
    }

    final dynamic rawNumbers = body['numbers'];
    if (rawNumbers is! List) {
      return _wpsBad(request.response, WpsApi.codeInvalidBody, 'numbers 必须是数组');
    }
    if (rawNumbers.isEmpty) {
      return _wpsBad(request.response, WpsApi.codeEmptyNumbers, 'numbers 不能为空');
    }
    final List<String> numbers = rawNumbers
        .map((dynamic item) => '${item ?? ''}')
        .toList(growable: false);

    final int perPhoneLimit = _intField(body['perPhoneLimit'], 10);
    final int roundsPerPhone = _intField(body['roundsPerPhone'], 1);
    final int totalLimit = _intField(body['totalLimit'], 0);
    if (perPhoneLimit < 0 || perPhoneLimit > 1000) {
      return _wpsBad(
        request.response,
        WpsApi.codeInvalidBody,
        'perPhoneLimit 需在 0..1000',
      );
    }
    if (roundsPerPhone < 1 || roundsPerPhone > 100) {
      return _wpsBad(
        request.response,
        WpsApi.codeInvalidBody,
        'roundsPerPhone 需在 1..100',
      );
    }
    if (totalLimit < 0) {
      return _wpsBad(
        request.response,
        WpsApi.codeInvalidBody,
        'totalLimit 不能为负',
      );
    }

    final Set<String> sendable = _sendableDeviceIdSet();
    final dynamic rawTargets = body['targetDeviceIds'];
    List<String> targets;
    if (rawTargets is List && rawTargets.isNotEmpty) {
      targets = rawTargets.map((dynamic e) => '${e ?? ''}').toList();
      final List<String> offline = <String>[
        for (final String id in targets)
          if (!sendable.contains(id)) id,
      ];
      if (offline.isNotEmpty) {
        await _json(request.response, HttpStatus.conflict, <String, dynamic>{
          'success': false,
          'code': WpsApi.codeDeviceOffline,
          'message': '目标手机已离线，请重新勾选',
          'offlineDeviceIds': offline,
        });
        return;
      }
    } else if (rawTargets is List && rawTargets.isEmpty) {
      await _json(request.response, HttpStatus.badRequest, <String, dynamic>{
        'success': false,
        'code': WpsApi.codeNoTargetDevice,
        'message': '请至少选择一台在线手机',
      });
      return;
    } else {
      targets = sendable.toList();
    }
    if (targets.isEmpty) {
      await _json(request.response, HttpStatus.conflict, <String, dynamic>{
        'success': false,
        'code': WpsApi.codeNoOnlinePhone,
        'message': '没有在线的手机，请先在手机端连接本机',
      });
      return;
    }

    final WpsPlanResult plan = validateAndPlan(
      rawNumbers: numbers,
      deviceIds: targets,
      perPhoneLimit: perPhoneLimit,
      roundsPerPhone: roundsPerPhone,
      totalLimit: totalLimit,
    );
    if (plan.limitExceeded) {
      await _json(request.response, HttpStatus.badRequest, <String, dynamic>{
        'success': false,
        'code': WpsApi.codeLimitExceeded,
        'message': '本次总数量超过所选手机容量（容量 ${plan.capacity}）',
        'capacity': plan.capacity,
      });
      return;
    }
    if (plan.accepted.isEmpty) {
      await _json(request.response, HttpStatus.badRequest, <String, dynamic>{
        'success': false,
        'code': WpsApi.codeEmptyNumbers,
        'message': '没有有效号码（非法 ${plan.rejected.length}，重复 ${plan.duplicated}）',
        'rejected': plan.rejected,
      });
      return;
    }

    final String batchName = _wpsBatchName(body['batchName']);
    final bool autoStart = body['autoStart'] is bool
        ? body['autoStart'] as bool
        : false;
    final String batchId = 'wps_${DateTime.now().millisecondsSinceEpoch}';
    final Set<String> sentDeviceSet = <String>{};
    for (final WpsDevicePlan dp in plan.deviceTasks) {
      for (int r = 0; r < dp.rounds.length; r++) {
        final List<DialTaskItem> items = <DialTaskItem>[
          for (final String phone in dp.rounds[r])
            DialTaskItem(uid: '', phone: phone),
        ];
        if (items.isEmpty) continue;
        final bool ok = sendDialTaskTo(
          <String>[dp.deviceId],
          DialTask(
            taskId: '${batchId}_${_shortDeviceId(dp.deviceId)}_$r',
            batchName: batchName,
            items: items,
            autoStart: autoStart,
          ),
        );
        if (ok) sentDeviceSet.add(dp.deviceId);
      }
    }
    if (sentDeviceSet.isEmpty) {
      await _json(request.response, HttpStatus.conflict, <String, dynamic>{
        'success': false,
        'code': WpsApi.codeNoOnlinePhone,
        'message': '目标手机已离线',
      });
      return;
    }
    final String extra = plan.rejected.isNotEmpty
        ? '，已过滤非法 ${plan.rejected.length} 个'
        : '';
    await _json(request.response, HttpStatus.ok, <String, dynamic>{
      'success': true,
      'code': WpsApi.codeOk,
      'batchId': batchId,
      'accepted': plan.accepted.length,
      'duplicated': plan.duplicated,
      'rejected': plan.rejected,
      'message':
          '已下发 ${plan.accepted.length} 个号码到 ${sentDeviceSet.length} 台手机$extra',
    });
  }

  /// 校验失败时统一返回 400 + code。
  Future<void> _wpsBad(HttpResponse response, String code, String message) =>
      _json(response, HttpStatus.badRequest, <String, dynamic>{
        'success': false,
        'code': code,
        'message': message,
      });

  int _intField(dynamic raw, int fallback) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    if (raw is String) return int.tryParse(raw.trim()) ?? fallback;
    return fallback;
  }

  String _shortDeviceId(String id) => id.length >= 6 ? id.substring(0, 6) : id;

  /// 当前可接收拨号任务的设备集合（在线、可信、非黑名单、非待擦除、socket 打开）。
  Set<String> _sendableDeviceIdSet() {
    final Set<String> ids = <String>{};
    for (final PcDeviceSession session in _sessions.values) {
      if (session.socket.readyState != WebSocket.open) continue;
      if (deviceRegistry.isBlacklisted(session.deviceId)) continue;
      if (deviceRegistry.byDeviceId(session.deviceId)?.hasPendingWipe == true) {
        continue;
      }
      ids.add(session.deviceId);
    }
    return ids;
  }

  /// WPS 批次名：优先用请求里的 batchName，否则按时间生成。
  String _wpsBatchName(dynamic raw) {
    final String name = '${raw ?? ''}'.trim();
    if (name.isNotEmpty) return name;
    final DateTime now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return 'WPS-${now.year}${two(now.month)}${two(now.day)}'
        '-${two(now.hour)}${two(now.minute)}${two(now.second)}';
  }

  /// 面向手机端的记录列表：剔除 PC 专属字段后序列化。
  List<Map<String, dynamic>> _toWireList(Iterable<CustomerContact> contacts) =>
      contacts.map(_toWire).toList(growable: false);

  /// 单条记录序列化：电话3/跟进3 与 callLog 都属于同步契约，不再剔除。
  Map<String, dynamic> _toWire(CustomerContact contact) => contact.toJson();

  /// 手机推送的旧版 note 可能缺少 phone3/records3；写入前把本地已有的补回。
  ///
  /// 跟进记录（records/records2/records3）与 phone3 以 PC 为准：当
  /// [preserveFollowUpsFromLocal] 为真（即本次来自手机推送）时，一律保留
  /// PC 本地已有值，避免手机整行同步覆盖掉 PC 维护的跟进记录。
  CustomerContact _withPcExtras(
    CustomerContact incoming, {
    String fallbackSourceId = '',
    bool preserveFollowUpsFromLocal = false,
  }) {
    final CustomerContact? local = _store[incoming.uid];
    final Map<String, dynamic> note = Map<String, dynamic>.from(incoming.note);
    bool changed = false;
    if (local != null) {
      if (preserveFollowUpsFromLocal) {
        changed = true;
        for (final String key in const <String>[
          'phone3',
          'records',
          'records2',
          'records3',
        ]) {
          final Object? value = local.note[key];
          if (value == null) {
            note.remove(key);
          } else {
            note[key] = value;
          }
        }
      } else {
        for (final String key in <String>['phone3', 'records3']) {
          if (note.containsKey(key)) continue;
          final Object? value = local.note[key];
          if (value == null) continue;
          note[key] = value;
          changed = true;
        }
      }
    }
    final String? sourceDeviceId =
        (incoming.sourceDeviceId != null && incoming.sourceDeviceId!.isNotEmpty)
        ? incoming.sourceDeviceId
        : (fallbackSourceId.isNotEmpty
              ? fallbackSourceId
              : local?.sourceDeviceId);
    if (!changed && sourceDeviceId == incoming.sourceDeviceId) return incoming;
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
      sourceDeviceId: sourceDeviceId,
    );
  }

  _ParsedItems<CustomerContact> _contactsOf(dynamic raw) {
    final List<CustomerContact> contacts = <CustomerContact>[];
    final List<SyncRejection> rejected = <SyncRejection>[];
    if (raw is! List) {
      return _ParsedItems<CustomerContact>(items: contacts, rejected: rejected);
    }
    for (final dynamic item in raw) {
      if (item is! Map) {
        rejected.add(_invalidPayload(SyncProtocol.entityContact));
        continue;
      }
      try {
        contacts.add(
          CustomerContact.fromJson(
            item.map(
              (dynamic key, dynamic value) =>
                  MapEntry<String, dynamic>(key.toString(), value),
            ),
          ),
        );
      } catch (_) {
        rejected.add(_invalidPayload(SyncProtocol.entityContact));
      }
    }
    return _ParsedItems<CustomerContact>(items: contacts, rejected: rejected);
  }

  /// 载荷无法解析时统一的拒绝项（recordId 未知，留空）。
  static SyncRejection _invalidPayload(String entityType) => SyncRejection(
    entityType: entityType,
    recordId: '',
    reason: SyncRejection.reasonInvalidPayload,
  );

  void _applyCors(HttpResponse response) {
    response.headers.set('Access-Control-Allow-Origin', '*');
    response.headers.set(
      'Access-Control-Allow-Headers',
      'Content-Type, Authorization, ${SyncProtocol.deviceIdHeader}, '
          '${WpsApi.tokenHeader}',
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

  Future<void> _changes(HttpRequest request) async {
    final DateTime? since = DateTime.tryParse(
      request.uri.queryParameters['since'] ?? '',
    );
    final List<CustomerContact> records = _store.values
        .where((CustomerContact contact) {
          if (since == null) return true;
          final DateTime? changedAt = _serverChangedAt[contact.uid];
          if (changedAt == null) return true;
          return !changedAt.isBefore(since);
        })
        .toList(growable: false);
    await _json(request.response, HttpStatus.ok, <String, dynamic>{
      'protocol': SyncProtocol.version,
      'serverTime': DateTime.now().toUtc().toIso8601String(),
      'records': _toWireList(records),
    });
  }

  Future<void> _batchChanges(HttpRequest request) async {
    final DateTime? since = DateTime.tryParse(
      request.uri.queryParameters['since'] ?? '',
    );
    final List<CallBatch> list = _batchStore.values
        .where((CallBatch batch) {
          if (since == null) return true;
          final DateTime? changedAt = _serverBatchChangedAt[batch.recordId];
          if (changedAt == null) return true;
          return !changedAt.isBefore(since);
        })
        .toList(growable: false);
    await _json(request.response, HttpStatus.ok, <String, dynamic>{
      'protocol': SyncProtocol.version,
      'serverTime': DateTime.now().toUtc().toIso8601String(),
      'batches': list.map((CallBatch b) => b.toJson()).toList(growable: false),
    });
  }

  Future<void> _batchPush(HttpRequest request, PcHubAuthContext auth) async {
    final Map<String, dynamic> body = await _readJson(request);
    final _ParsedItems<CallBatch> parsed = _batchesOf(body['batches']);
    final _BatchMergeOutcome outcome = await _applyIncomingBatches(
      parsed.items,
      deviceId: auth.deviceId,
      rejected: parsed.rejected,
    );
    if (!outcome.persisted) {
      await _json(
        request.response,
        HttpStatus.serviceUnavailable,
        <String, dynamic>{'error': 'storage_error'},
      );
      return;
    }
    await _json(request.response, HttpStatus.ok, <String, dynamic>{
      'protocol': SyncProtocol.version,
      'serverTime': DateTime.now().toUtc().toIso8601String(),
      'acked': <String, List<String>>{
        SyncProtocol.entityCallBatch: outcome.ackedIds,
      },
      'rejected': outcome.rejected
          .map((SyncRejection item) => item.toJson())
          .toList(growable: false),
      'toAdopt': outcome.toAdopt
          .map((CallBatch b) => b.toJson())
          .toList(growable: false),
      'stats': <String, dynamic>{
        'inserted': outcome.inserted,
        'updated': outcome.updated,
        'unchanged': outcome.unchanged,
      },
    });
  }

  Future<_BatchMergeOutcome> _applyIncomingBatches(
    List<CallBatch> incoming, {
    String deviceId = '',
    List<SyncRejection> rejected = const <SyncRejection>[],
  }) async {
    // 同一请求内按 recordId 去重，保留 updatedAt 最新的一条。
    final Map<String, CallBatch> byId = <String, CallBatch>{};
    final List<SyncRejection> rejections = List<SyncRejection>.of(rejected);
    for (final CallBatch batch in incoming) {
      final String id = batch.recordId;
      if (id.isEmpty) {
        rejections.add(
          const SyncRejection(
            entityType: SyncProtocol.entityCallBatch,
            recordId: '',
            reason: SyncRejection.reasonMissingRecordId,
          ),
        );
        continue;
      }
      final CallBatch? existing = byId[id];
      if (existing == null || batch.isNewerThan(existing)) byId[id] = batch;
    }

    final List<String> ackedIds = <String>[];
    final List<CallBatch> changed = <CallBatch>[];
    final List<CallBatch> toAdopt = <CallBatch>[];
    int inserted = 0;
    int updated = 0;
    int unchanged = 0;
    bool storageOk = true;
    final DateTime changedAt = DateTime.now().toUtc();
    for (final MapEntry<String, CallBatch> entry in byId.entries) {
      ackedIds.add(entry.key);
      final CallBatch candidate = entry.value;
      final CallBatch? existing = _batchStore[entry.key];
      if (existing == null) {
        inserted++;
        _batchStore[entry.key] = candidate;
        _dirtyBatches.add(entry.key);
        changed.add(candidate);
      } else if (_sameBatchRevision(existing, candidate)) {
        unchanged++;
      } else if (candidate.isNewerThan(existing)) {
        updated++;
        _batchStore[entry.key] = candidate;
        _dirtyBatches.add(entry.key);
        changed.add(candidate);
      } else {
        // PC 端版本更新，回传给手机写回本地。
        toAdopt.add(existing);
      }
      _serverBatchChangedAt[entry.key] = changedAt;
    }

    if (changed.isNotEmpty) {
      _broadcast(<String, dynamic>{
        'type': SyncProtocol.msgChanges,
        'batches': changed
            .map((CallBatch b) => b.toJson())
            .toList(growable: false),
      });
      storageOk = await _persistAndVerify();
    }
    if (deviceId.isNotEmpty && inserted + updated > 0) {
      _lastRecordsReceivedAt = DateTime.now();
      final String alias =
          deviceRegistry.byDeviceId(deviceId)?.displayAlias ?? '';
      onRecordsReceived?.call(
        PcRecordsReceived(
          deviceId: deviceId,
          deviceAlias: alias,
          inserted: inserted,
          updated: updated,
          receivedAt: _lastRecordsReceivedAt!,
        ),
      );
    }
    return _BatchMergeOutcome(
      inserted: inserted,
      updated: updated,
      unchanged: unchanged,
      ackedIds: ackedIds,
      toAdopt: toAdopt,
      rejected: rejections,
      persisted: storageOk,
    );
  }

  Future<void> _callChanges(HttpRequest request) async {
    final DateTime? since = DateTime.tryParse(
      request.uri.queryParameters['since'] ?? '',
    );
    final List<CallLog> list = _callLogStore.values
        .where((CallLog call) {
          if (since == null) return true;
          final DateTime? changedAt = _serverCallChangedAt[call.recordId];
          if (changedAt == null) return true;
          return !changedAt.isBefore(since);
        })
        .toList(growable: false);
    await _json(request.response, HttpStatus.ok, <String, dynamic>{
      'protocol': SyncProtocol.version,
      'serverTime': DateTime.now().toUtc().toIso8601String(),
      'calls': list
          .map((CallLog call) => call.toJson())
          .toList(growable: false),
    });
  }

  Future<void> _callPush(HttpRequest request, PcHubAuthContext auth) async {
    final Map<String, dynamic> body = await _readJson(request);
    final _ParsedItems<CallLog> parsed = _callsOf(body['calls']);
    final _CallMergeOutcome outcome = await _applyIncomingCalls(
      parsed.items,
      deviceId: auth.deviceId,
      rejected: parsed.rejected,
    );
    if (!outcome.persisted) {
      await _json(
        request.response,
        HttpStatus.serviceUnavailable,
        <String, dynamic>{'error': 'storage_error'},
      );
      return;
    }
    await _json(request.response, HttpStatus.ok, <String, dynamic>{
      'protocol': SyncProtocol.version,
      'serverTime': DateTime.now().toUtc().toIso8601String(),
      'acked': <String, List<String>>{
        SyncProtocol.entityCallLog: outcome.ackedIds,
      },
      'rejected': outcome.rejected
          .map((SyncRejection item) => item.toJson())
          .toList(growable: false),
      'stats': <String, dynamic>{
        'inserted': outcome.inserted,
        'unchanged': outcome.unchanged,
        'merged': outcome.merged,
      },
    });
  }

  /// 事件合并：并集 + 同 recordId 幂等 + 跨来源指纹去重，永不覆盖事实。
  Future<_CallMergeOutcome> _applyIncomingCalls(
    List<CallLog> incoming, {
    String deviceId = '',
    List<SyncRejection> rejected = const <SyncRejection>[],
  }) async {
    // 同一请求内按 recordId 去重；事件事实不可覆盖，保留先到者。
    final Map<String, CallLog> byId = <String, CallLog>{};
    final List<SyncRejection> rejections = List<SyncRejection>.of(rejected);
    for (final CallLog call in incoming) {
      if (call.recordId.isEmpty) {
        rejections.add(
          const SyncRejection(
            entityType: SyncProtocol.entityCallLog,
            recordId: '',
            reason: SyncRejection.reasonMissingRecordId,
          ),
        );
        continue;
      }
      byId.putIfAbsent(call.recordId, () => call);
    }

    final List<String> ackedIds = <String>[];
    final List<CallLog> changed = <CallLog>[];
    int inserted = 0;
    int unchanged = 0;
    int merged = 0;
    bool storageOk = true;
    final DateTime changedAt = DateTime.now().toUtc();
    for (final CallLog candidate in byId.values) {
      ackedIds.add(candidate.recordId);
      final CallLog? existing = _callLogStore[candidate.recordId];
      if (existing != null) {
        // 同 recordId 视为同一事实：只接受作废标记，事实字段保持不变。
        if (existing.voidedAt == null && candidate.voidedAt != null) {
          final CallLog voided = _withVoided(existing, candidate.voidedAt!);
          _callLogStore[candidate.recordId] = voided;
          _serverCallChangedAt[candidate.recordId] = changedAt;
          _dirtyCalls.add(candidate.recordId);
          changed.add(voided);
          merged++;
        } else {
          unchanged++;
        }
        continue;
      }
      // 跨来源指纹命中：同一通电话已被另一端记录过，并入已有，不新增。
      if (_findCallTwin(candidate) != null) {
        merged++;
        continue;
      }
      _callLogStore[candidate.recordId] = candidate;
      _serverCallChangedAt[candidate.recordId] = changedAt;
      _dirtyCalls.add(candidate.recordId);
      changed.add(candidate);
      inserted++;
    }

    if (changed.isNotEmpty) {
      _broadcast(<String, dynamic>{
        'type': SyncProtocol.msgChanges,
        'calls': changed
            .map((CallLog call) => call.toJson())
            .toList(growable: false),
      });
      storageOk = await _persistAndVerify();
    }
    if (deviceId.isNotEmpty && inserted + merged > 0) {
      _lastRecordsReceivedAt = DateTime.now();
      final String alias =
          deviceRegistry.byDeviceId(deviceId)?.displayAlias ?? '';
      onRecordsReceived?.call(
        PcRecordsReceived(
          deviceId: deviceId,
          deviceAlias: alias,
          inserted: inserted,
          updated: merged,
          receivedAt: _lastRecordsReceivedAt!,
        ),
      );
    }
    return _CallMergeOutcome(
      inserted: inserted,
      unchanged: unchanged,
      merged: merged,
      ackedIds: ackedIds,
      rejected: rejections,
      persisted: storageOk,
    );
  }

  CallLog? _findCallTwin(CallLog candidate) {
    for (final CallLog existing in _callLogStore.values) {
      if (existing.sameCallAs(candidate)) return existing;
    }
    return null;
  }

  static CallLog _withVoided(CallLog base, DateTime voidedAt) => CallLog(
    recordId: base.recordId,
    number: base.number,
    dialedAt: base.dialedAt,
    connected: base.connected,
    durationSec: base.durationSec,
    dialSeconds: base.dialSeconds,
    timeLabel: base.timeLabel,
    batchId: base.batchId,
    batchName: base.batchName,
    source: base.source,
    origin: base.origin,
    createdAt: base.createdAt,
    voidedAt: voidedAt,
  );

  _ParsedItems<CallLog> _callsOf(dynamic raw) {
    final List<CallLog> result = <CallLog>[];
    final List<SyncRejection> rejected = <SyncRejection>[];
    if (raw is! List) {
      return _ParsedItems<CallLog>(items: result, rejected: rejected);
    }
    for (final dynamic item in raw) {
      if (item is! Map) {
        rejected.add(_invalidPayload(SyncProtocol.entityCallLog));
        continue;
      }
      try {
        result.add(
          CallLog.fromJson(
            item.map(
              (dynamic key, dynamic value) =>
                  MapEntry<String, dynamic>(key.toString(), value),
            ),
          ),
        );
      } catch (_) {
        rejected.add(_invalidPayload(SyncProtocol.entityCallLog));
      }
    }
    return _ParsedItems<CallLog>(items: result, rejected: rejected);
  }

  static bool _sameBatchRevision(CallBatch a, CallBatch b) =>
      a.updatedAt == b.updatedAt &&
      a.version == b.version &&
      a.deletedAt == b.deletedAt;

  _ParsedItems<CallBatch> _batchesOf(dynamic raw) {
    final List<CallBatch> result = <CallBatch>[];
    final List<SyncRejection> rejected = <SyncRejection>[];
    if (raw is! List) {
      return _ParsedItems<CallBatch>(items: result, rejected: rejected);
    }
    for (final dynamic item in raw) {
      if (item is! Map) {
        rejected.add(_invalidPayload(SyncProtocol.entityCallBatch));
        continue;
      }
      try {
        result.add(
          CallBatch.fromJson(
            item.map(
              (dynamic key, dynamic value) =>
                  MapEntry<String, dynamic>(key.toString(), value),
            ),
          ),
        );
      } catch (_) {
        rejected.add(_invalidPayload(SyncProtocol.entityCallBatch));
      }
    }
    return _ParsedItems<CallBatch>(items: result, rejected: rejected);
  }
}
