import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/contact_dedupe.dart';
import 'package:auto_call_pc/pc_hub/contact_grid_adapter.dart';
import 'package:auto_call_pc/pc_hub/device/device_authorization_dialog.dart';
import 'package:auto_call_pc/pc_hub/device/pc_device_registry.dart';
import 'package:auto_call_pc/pc_hub/device/pc_device_registry_storage.dart';
import 'package:auto_call_pc/pc_hub/device/pc_device_token_store.dart';
import 'package:auto_call_pc/pc_hub/device/device_management_dialog.dart';
import 'package:auto_call_pc/pc_hub/dial/phone_batches_dialog.dart';
import 'package:auto_call_pc/pc_hub/dial/dial_selection.dart';
import 'package:auto_call_pc/pc_hub/dial/dial_task_distributor.dart';
import 'package:auto_call_pc/pc_hub/dial/send_dial_task_dialog.dart';
import 'package:auto_call_pc/pc_hub/device/pc_discovery_responder.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_credentials.dart';
import 'package:auto_call_pc/pc_hub/security/pc_lock_gate.dart';
import 'package:auto_call_pc/pc_hub/security/pc_security_controller.dart';
import 'package:auto_call_pc/pc_hub/pc_font_loader.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_mdns.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_server.dart';
import 'package:auto_call_pc/pc_hub/call_log_viewer_dialog.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_settings_page.dart';
import 'package:auto_call_pc/pc_hub/pc_product_info.dart';
import 'package:auto_call_pc/pc_hub/audit/pc_operation_log.dart';
import 'package:auto_call_pc/pc_hub/storage/pc_hub_config.dart';
import 'package:auto_call_pc/pc_hub/storage/pc_hub_sqlite_storage.dart';
import 'package:auto_call_pc/pc_hub/storage/pc_database_key_store.dart';
import 'package:auto_call_pc/pc_hub/storage/pc_db_migration.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_ui_state.dart';
import 'package:auto_call_pc/pc_hub/wps/wps_token_store.dart';
import 'package:auto_call_pc/pc_hub/table/contact_table.dart';
import 'package:auto_call_pc/pc_hub/table/contact_table_columns.dart';
import 'package:auto_call_pc/pc_hub/table/contact_table_controller.dart';
import 'package:auto_call_pc/pc_hub/pc_xlsx_file_gateway.dart';
import 'package:auto_call_pc/pc_hub/pc_xlsx_fixed_template.dart';
import 'package:auto_call_pc/pc_hub/import/pc_contact_importer.dart';
import 'package:auto_call_pc/pc_hub/import/pc_import_models.dart';
import 'package:auto_call_pc/pc_hub/tsv_paste.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart'
    show
        Clipboard,
        ClipboardData,
        HardwareKeyboard,
        KeyDownEvent,
        KeyEvent,
        LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

/// 回收站列表显示的删除时间（本地时区，精确到分钟）。
String _formatDeletedAt(DateTime value) {
  final DateTime local = value.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}';
}

/// 启动前先恢复 PC Hub 凭据，保证配对码与 token 跨重启稳定。
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final PcHubCredentials credentials = await loadOrCreatePcHubCredentials(
    SecurePcHubCredentialStore(),
  );
  runApp(PcHubApp(credentials: credentials));
}

/// 应用根组件。
class PcHubApp extends StatefulWidget {
  const PcHubApp({super.key, this.credentials});

  /// PC Hub 长期凭据；测试可不传，由服务自行生成。
  final PcHubCredentials? credentials;

  @override
  State<PcHubApp> createState() => _PcHubAppState();
}

class _PcHubAppState extends State<PcHubApp> {
  /// 界面整体缩放（由首页设置页写入）。
  final ValueNotifier<double> _uiScale = ValueNotifier<double>(1);

  /// 全应用唯一的安全控制器：锁屏门与主页/设置页共用同一实例。
  late final PcSecurityController _security;

  @override
  void initState() {
    super.initState();
    _security = PcSecurityController();
  }

  @override
  void dispose() {
    _security.dispose();
    _uiScale.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: PcProductInfo.displayName,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        useMaterial3: true,
      ),
      builder: (BuildContext context, Widget? child) {
        return ValueListenableBuilder<double>(
          valueListenable: _uiScale,
          builder: (BuildContext context, double scale, Widget? _) =>
              _UiScaleHost(
                scale: scale,
                child: PcLockGate(
                  controller: _security,
                  child: child ?? const SizedBox.shrink(),
                ),
              ),
        );
      },
      home: PcHubHomePage(
        security: _security,
        credentials: widget.credentials,
        uiScaleNotifier: _uiScale,
      ),
    );
  }
}

/// 按比例整体缩放应用；同步 MediaQuery 尺寸，保证布局与命中测试一致。
class _UiScaleHost extends StatelessWidget {
  const _UiScaleHost({required this.scale, required this.child});

  final double scale;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if ((scale - 1).abs() < 0.001) return child;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final Size logical = Size(
          constraints.maxWidth / scale,
          constraints.maxHeight / scale,
        );
        final MediaQueryData data = MediaQuery.of(context);
        return Transform.scale(
          scale: scale,
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: logical.width,
            height: logical.height,
            child: MediaQuery(
              data: data.copyWith(size: logical),
              child: child,
            ),
          ),
        );
      },
    );
  }
}

/// PC Hub 主页：启动服务、展示配对信息、管理客户、导入导出固定模板。
class PcHubHomePage extends StatefulWidget {
  const PcHubHomePage({
    super.key,
    this.server,
    this.credentials,
    this.storeFile,
    this.fileGateway,
    this.uiStateFile,
    this.autoStart = true,
    this.uiScaleNotifier,
    this.security,
  });

  /// 可注入的服务实例（测试用）；为空时按默认路径创建。
  final PcHubServer? server;

  /// 持久化凭据（token / 配对码）；为空时服务自己随机生成（测试用）。
  final PcHubCredentials? credentials;

  /// 持久化文件路径（默认 `Documents/auto_call/pc_hub_store.json`）。
  final File? storeFile;

  /// 文件选择器（测试可注入 fake）；为空时用系统对话框。
  final PcXlsxFileGateway? fileGateway;

  /// 表格外观状态文件（默认 `Documents/auto_call/pc_hub_ui_state.json`）。
  final File? uiStateFile;

  /// 是否在 initState 中启动服务（测试可关闭）。
  final bool autoStart;

  /// 全局界面缩放通知（由 PcHubApp 注入；测试可为空）。
  final ValueNotifier<double>? uiScaleNotifier;

  /// 全应用安全控制器；为空时不接入自动锁定/锁定前停服务（测试可省略）。
  final PcSecurityController? security;

  @override
  State<PcHubHomePage> createState() => _PcHubHomePageState();
}

class _PcHubHomePageState extends State<PcHubHomePage> {
  late final PcHubServer _server;

  /// 自建的 SQLite 存储（注入 server 时为空），用于在开库前注入数据库密钥。
  SqlitePcHubStorage? _sqliteStorage;

  /// 数据库随机密钥存储（仅 secure storage）。
  final PcDatabaseKeyStore _dbKeyStore = PcDatabaseKeyStore();

  bool _starting = true;
  bool _serverStarting = false;
  String? _error;
  String _query = '';
  bool _filterRowVisible = false;
  PcHubMdnsBroadcaster? _mdns;
  PcDiscoveryResponder? _discoveryResponder;

  final ContactTableController _tableController = ContactTableController();
  final Map<String, CustomerContact> _pendingEdits =
      <String, CustomerContact>{};

  /// 行内编辑的即时显示覆盖：落盘前先用它渲染，避免输入后回闪旧值。
  final Map<String, CustomerContact> _inlineDrafts =
      <String, CustomerContact>{};

  /// 新增草稿行（尚未落库）；电话为空不写盘，切换页签即丢弃。
  CustomerContact? _draft;
  String? _autoEditUid;

  /// 最近一次下发拨号任务的目标设备与 taskId（远程控制只作用于这些设备）。
  final Set<String> _dialTargetDeviceIds = <String>{};
  final Map<String, String> _lastTaskIds = <String, String>{};
  Timer? _flushTimer;

  /// 当前搜索（仅作用于选中页签）。
  bool _searchExpanded = false;
  final FocusNode _searchFocus = FocusNode();
  String _activeTag = '客户';
  final Set<String> _extraTags = <String>{};

  /// 工作表页签拖动后的自定义顺序（与 [PcHubUiState.tagOrder] 同步）。
  List<String> _tagOrder = <String>[];

  /// 底部页签横向滚动控制器（WPS 式导航按钮驱动）。
  final ScrollController _tagScroll = ScrollController();
  bool _tagCanLeft = false;
  bool _tagCanRight = false;

  /// 各标签页独立的排序状态（key=标签名）。切页恢复该页自己的排序，互不影响。
  final Map<String, _TagSort> _tagSorts = <String, _TagSort>{};
  String? _sortKey;
  bool _sortAscending = true;
  final Map<String, String> _filters = <String, String>{};

  /// 各列筛选的运算方式（key→op；缺省 contains）。配合 _filters 的值。
  final Map<String, String> _filterOps = <String, String>{};

  /// 单元格光标：当前行（当前页内下标）与当前列 key。
  int _activeRow = 0;
  String? _activeColKey;

  /// F2/Enter 请求进入编辑的令牌；表格收到变化后让活动单元格进入编辑。
  int _editRequestId = 0;
  int _filterResetToken = 0;
  int _pageSize = 20;
  int _page = 0;

  /// 表格纵向滚动偏移的恢复请求；令牌变化时由 ContactTable 重新应用。
  double _tableScrollRestoreOffset = 0;
  int _tableScrollRestoreToken = 0;

  /// 全量记录的行顺序快照（UID 顺序）。
  /// 只有用户点击表头切换排序时才重新排序；行内编辑/新增只增删快照条目，
  /// 保留既有行位置，避免“输入后行/页跳动”。
  List<String> _orderSnapshot = <String>[];
  String? _appliedSortKey;
  bool _appliedSortAscending = true;
  String? _appliedTag;
  bool _orderInitialized = false;

  /// 行内草稿版本号：草稿变更时递增，用于派生缓存失效（见 plan.md §22.3）。
  int _draftsRevision = 0;
  List<CustomerContact>? _displayRecordsCache;
  String? _displayRecordsCacheKey;

  /// 可见记录缓存：key 覆盖数据版本、草稿版本、搜索/筛选/页签/排序。
  String? _visibleCacheKey;
  List<CustomerContact>? _visibleCache;

  /// 过滤结果缓存（不含排序）：排序变化时复用，避免每次点表头都全量重过滤。
  String? _filteredCacheKey;
  List<CustomerContact>? _filteredCache;

  /// 页签与页签计数缓存：避免每个页签都全量扫描联系人。
  String? _tagsCacheKey;
  List<String> _tagsCache = const <String>[];
  Map<String, int> _tagCountsCache = const <String, int>{};

  /// 表格底部状态提示（替代 SnackBar，避免遮挡底部页签）。
  String? _statusMessage;
  Timer? _statusTimer;

  /// 上一次锁定失败提示，避免控制器重复通知时刷屏。
  String? _lastLockError;

  /// 右下角“收到手机数据”轻提示。
  OverlayEntry? _recordsToastEntry;
  Timer? _recordsToastTimer;

  /// 回收站对话框的刷新句柄；关闭后置 null，撤销恢复时用它同步列表。
  StateSetter? _trashDialogRefresh;

  late final FilePcHubUiStateStorage _uiStorage;
  late final WpsApiTokenStore _wpsTokenStore;
  PcHubUiState _viewState = PcHubUiState.empty;
  Timer? _viewStateTimer;
  bool _viewStateDirty = false;

  /// 界面偏好是否已从磁盘读取完成；未完成前禁止回写，避免用空状态覆盖磁盘。
  bool _viewStateLoaded = false;

  /// 行 Hover「📞+」加入的本次拨号队列（按加入顺序去重）。
  final LinkedHashMap<String, CustomerContact> _quickDialContacts =
      LinkedHashMap<String, CustomerContact>();

  final List<_PendingAuthorization> _pendingAuthorizations =
      <_PendingAuthorization>[];
  bool _showingAuthorization = false;

  /// 快捷键说明（帮助对话框按两列渲染）。
  static const List<List<String>> _shortcutRows = <List<String>>[
    <String>['Ctrl + C / X / V', '复制 / 剪切 / 粘贴（Excel 表格内容）'],
    <String>['Ctrl + A', '全选当前筛选结果'],
    <String>['Ctrl + F', '展开并聚焦搜索框'],
    <String>['Ctrl + H', '查找替换（当前筛选结果）'],
    <String>['Ctrl + N / O', '新增一行 / 导入 Excel'],
    <String>['Ctrl + ;', '在单元格编辑时插入今天日期'],
    <String>['Delete', '删除已勾选的行（可 Ctrl+Z 撤销）'],
    <String>['Ctrl + Z', '撤销最近一步：删除 / 恢复 / 查重合并 / 替换'],
    <String>['双击行', '打开编辑弹窗'],
    <String>['点击列标题', '排序：升序 → 降序 → 取消'],
    <String>['底部页签', '单击切换；按住约 150ms 拖动排序；右键重命名；+ 新建空页签'],
    <String>['搜索框', '标题栏搜索图标展开，Esc 收起'],
    <String>['筛选', '打开每列下方的筛选行，与搜索叠加'],
    <String>['粘贴表格', '先在 Excel 复制一块区域，再点此按钮导入'],
  ];

  @override
  void initState() {
    super.initState();
    final String base = _defaultBaseDir();
    final String defaultDbPath = _join(base, 'autocall.db');
    final PcHubConfig config = PcHubConfig.loadSync(
      defaultDbPath: defaultDbPath,
    );
    final File legacyStore =
        widget.storeFile ?? File(_join(base, 'pc_hub_store.json'));
    final String dbPath = widget.storeFile == null
        ? config.dbPath
        : '${widget.storeFile!.path}.db';
    final PcHubServer? injectedServer = widget.server;
    if (injectedServer != null) {
      _server = injectedServer;
    } else {
      final SqlitePcHubStorage sqliteStorage = SqlitePcHubStorage.atPath(
        dbPath,
        legacyStoreFile: legacyStore,
      );
      _sqliteStorage = sqliteStorage;
      _server = PcHubServer(
        storage: sqliteStorage,
        pairingCode: widget.credentials?.pairingCode,
        deviceRegistry: PcHubDeviceRegistry(
          storage: FilePcHubDeviceRegistryStorage(
            File(_join(base, 'pc_hub_devices.json')),
          ),
          identityMirror: SecurePcHubIdentityMirror(),
        ),
        tokenStore: SecurePcHubDeviceTokenStore(),
        credentialStore: SecurePcHubCredentialStore(),
        operationLog: PcOperationLog(File(_join(base, 'pc_hub_audit.jsonl'))),
      );
    }
    _uiStorage = FilePcHubUiStateStorage.atPath(
      widget.uiStateFile ?? File(_join(base, 'pc_hub_ui_state.json')),
    );
    _wpsTokenStore = WpsApiTokenStore();
    _server.onDevicesChanged = () {
      final Set<String> online = _server.onlineDeviceIds;
      _dialTargetDeviceIds.removeWhere((String id) => !online.contains(id));
      _lastTaskIds.removeWhere((String id, String _) => !online.contains(id));
      if (mounted) setState(() {});
    };
    _server.onRecordsReceived = _handleRecordsReceived;
    _server.onSyncRequestAck = _handleSyncRequestAck;
    _server.onWipeAck = _handleWipeAck;
    _server.onDialAck = _handleDialAck;
    _server.onPairingCodeChanged = (String _) {
      if (mounted) setState(() {});
    };
    _server.onAuthorizationRequest = _requestAuthorization;
    final PcSecurityController? security = widget.security;
    security?.onBeforeLock = _prepareForLock;
    security?.addListener(_handleSecurityChanged);
    _tagScroll.addListener(_updateTagScrollState);
    unawaited(_loadViewState());
    unawaited(_loadWpsToken());
    HardwareKeyboard.instance.addHandler(_handleGlobalKey);
    final bool securityReady =
        widget.security == null || widget.security!.accessGranted;
    if (widget.autoStart && securityReady) {
      unawaited(_startServer());
    } else {
      _starting = widget.autoStart;
    }
  }

  @override
  void dispose() {
    widget.security?.removeListener(_handleSecurityChanged);
    widget.security?.onBeforeLock = null;
    for (final _PendingAuthorization pending in _pendingAuthorizations) {
      if (!pending.completer.isCompleted) pending.completer.complete(false);
    }
    _pendingAuthorizations.clear();
    _flushTimer?.cancel();
    _viewStateTimer?.cancel();
    _statusTimer?.cancel();
    _recordsToastTimer?.cancel();
    _recordsToastEntry?.remove();
    _recordsToastEntry = null;
    _tableController.dispose();
    _tagScroll.dispose();
    HardwareKeyboard.instance.removeHandler(_handleGlobalKey);
    if (_viewStateDirty) unawaited(_saveViewState());
    final PcHubMdnsBroadcaster? mdns = _mdns;
    if (mdns != null) unawaited(mdns.stop());
    final PcDiscoveryResponder? responder = _discoveryResponder;
    if (responder != null) unawaited(responder.stop());
    unawaited(_stopServer());
    super.dispose();
  }

  /// 锁定前：先把防抖中的表格编辑与界面状态落盘，再停止 Hub 并关闭数据库。
  ///
  /// 不销毁主页 State，解锁后可直接复用内存数据与页码/滚动位置。
  Future<void> _prepareForLock() async {
    await _flushPendingEdits();
    await _saveViewState();
    await _stopBroadcasters();
    await _server.shutdown();
  }

  /// 打开数据库前：读取随机密钥、按需把旧明文库改名保留、再注入密钥。
  ///
  /// 仅对自建的 SQLite 存储生效；注入 server（测试）时不处理。
  Future<void> _prepareDatabaseEncryption() async {
    final SqlitePcHubStorage? storage = _sqliteStorage;
    if (storage == null) return;
    final key = await _dbKeyStore.getOrCreateKey();
    PcDbMigration.backupPlaintextIfNeeded(storage.path);
    storage.setDatabaseKey(key);
  }

  void _handleSecurityChanged() {
    final PcSecurityController? security = widget.security;
    if (security == null) return;
    if (security.accessGranted &&
        widget.autoStart &&
        !_serverStarting &&
        !_server.running) {
      unawaited(_startServer(resume: _server.dataLoaded));
    }
    final String? error = security.lockError;
    if (error == null) {
      _lastLockError = null;
      return;
    }
    if (error == _lastLockError) return;
    _lastLockError = error;
    if (mounted) _toast('锁定失败：$error');
  }

  /// 标题栏锁定入口；失败时由底部状态提示原因，不弹锁屏。
  Future<void> _lockNow() async {
    final PcSecurityController? security = widget.security;
    if (security == null) return;
    final bool locked = await security.requestLock();
    if (!locked && mounted) {
      _toast(security.lockError ?? '锁定失败，请重试');
    }
  }

  /// 关闭前先把防抖中的表格编辑落库，并释放 SQLite 句柄。
  Future<void> _stopServer() async {
    await _flushPendingEdits();
    await _stopBroadcasters();
    await _server.shutdown();
  }

  Future<bool> _requestAuthorization(PcHubAuthorizationRequest request) {
    final _PendingAuthorization pending = _PendingAuthorization(
      request: request,
      completer: Completer<bool>(),
    );
    _pendingAuthorizations.add(pending);
    unawaited(_drainAuthorizationQueue());
    return pending.completer.future;
  }

  Future<void> _drainAuthorizationQueue() async {
    if (_showingAuthorization || !mounted) return;
    _showingAuthorization = true;
    try {
      while (mounted && _pendingAuthorizations.isNotEmpty) {
        final _PendingAuthorization pending = _pendingAuthorizations.removeAt(
          0,
        );
        bool approved = false;
        try {
          approved = await showDeviceAuthorizationDialog(
            context,
            pending.request,
          );
        } catch (_) {
          approved = false;
        }
        if (!pending.completer.isCompleted) {
          pending.completer.complete(approved);
        }
      }
    } finally {
      _showingAuthorization = false;
    }
  }

  Future<void> _startServer({bool resume = false}) async {
    if (!mounted || _serverStarting || _server.running) return;
    _serverStarting = true;
    final bool needsLoad = !resume || !_server.dataLoaded;
    if (mounted) {
      setState(() {
        if (needsLoad) _starting = true;
        _error = null;
      });
    }
    try {
      await _prepareDatabaseEncryption();
      await _server.start(loadPersisted: needsLoad);
      await _startMdns();
      await _startUdpResponder();
      if (mounted) setState(() => _starting = false);
    } catch (error) {
      if (mounted) {
        setState(() {
          _starting = false;
          _error = '$error';
        });
      }
    } finally {
      _serverStarting = false;
    }
  }

  Future<void> _stopBroadcasters() async {
    final PcHubMdnsBroadcaster? mdns = _mdns;
    _mdns = null;
    if (mdns != null) await mdns.stop();
    final PcDiscoveryResponder? responder = _discoveryResponder;
    _discoveryResponder = null;
    if (responder != null) await responder.stop();
  }

  Future<void> _startMdns() async {
    final PcHubMdnsBroadcaster mdns = PcHubMdnsBroadcaster(
      port: _server.port,
      attributes: <String, String>{
        'protocol': '${SyncProtocol.version}',
        'path': SyncProtocol.healthPath,
        'serverId': _server.serverId,
        'serverName': _server.serverName,
        'pairHint': _server.discoveryToken,
      },
    );
    await mdns.start(SyncProtocol.serviceType);
    _mdns = mdns;
  }

  /// 本机改名后刷新 mDNS 广播与 UDP 响应，扫码/搜索立即看到新名称。
  Future<void> _onLocalNameChanged() async {
    if (!_server.running) return;
    final PcHubMdnsBroadcaster? old = _mdns;
    _mdns = null;
    if (old != null) await old.stop();
    await _startMdns();
    _discoveryResponder?.updateServerName(_server.serverName);
    if (mounted) setState(() {});
  }

  Future<void> _startUdpResponder() async {
    final PcDiscoveryResponder responder = PcDiscoveryResponder(
      httpPort: _server.port,
      serverId: _server.serverId,
      serverName: _server.serverName,
      discoveryToken: _server.discoveryToken,
    );
    await responder.start();
    _discoveryResponder = responder;
  }

  static String _defaultBaseDir() {
    final String home =
        Platform.environment['USERPROFILE'] ??
        Platform.environment['HOME'] ??
        Directory.current.path;
    return _join(_join(home, 'Documents'), 'auto_call');
  }

  static String _join(String a, String b) =>
      <String>[a, b].join(Platform.pathSeparator);

  /// 展示用记录：行内编辑落盘前用 [_inlineDrafts] 覆盖，避免输入后回闪旧值。
  /// 合并结果按数据版本 + 草稿版本缓存，避免每次 build 复制上万条。
  List<CustomerContact> get _displayRecords {
    final String key = '${_server.recordsRevision}|$_draftsRevision';
    final List<CustomerContact>? cached = _displayRecordsCache;
    if (key == _displayRecordsCacheKey && cached != null) return cached;
    final List<CustomerContact> result = _inlineDrafts.isEmpty
        ? _server.records
        : _server.records
              .map((CustomerContact c) => _inlineDrafts[c.uid] ?? c)
              .toList(growable: false);
    _displayRecordsCacheKey = key;
    _displayRecordsCache = result;
    return result;
  }

  /// 可见记录缓存签名：任一影响结果的条件变化都会失效。
  String _visibleCacheSignature() {
    final List<String> keys = <String>{
      ..._filters.keys,
      ..._filterOps.keys,
    }.toList()..sort();
    final String filters = keys
        .map(
          (String key) =>
              '$key=${_filterOps[key] ?? 'contains'}:${_filters[key] ?? ''}',
        )
        .join('&');
    return '${_server.recordsRevision}|$_draftsRevision|$_query|$filters|'
        '$_activeTag|${_viewState.reminderFilter}|$_sortKey|$_sortAscending';
  }

  List<CustomerContact> _cachedVisibleContacts() {
    final String key = _visibleCacheSignature();
    final List<CustomerContact>? cached = _visibleCache;
    if (key == _visibleCacheKey && cached != null) return cached;
    final List<CustomerContact> result = _visibleContacts();
    _visibleCacheKey = key;
    _visibleCache = result;
    return result;
  }

  /// 过滤结果缓存签名：只覆盖过滤相关条件（不含排序），排序变化时可直接复用。
  String _filteredCacheSignature() {
    final List<String> keys = <String>{
      ..._filters.keys,
      ..._filterOps.keys,
    }.toList()..sort();
    final String filters = keys
        .map(
          (String key) =>
              '$key=${_filterOps[key] ?? 'contains'}:${_filters[key] ?? ''}',
        )
        .join('&');
    return '${_server.recordsRevision}|$_draftsRevision|$_query|$filters|'
        '$_activeTag|${_viewState.reminderFilter}';
  }

  List<CustomerContact> _cachedFilteredContacts() {
    final String key = _filteredCacheSignature();
    final List<CustomerContact>? cached = _filteredCache;
    if (key == _filteredCacheKey && cached != null) return cached;
    final List<CustomerContact> result = _filteredContacts();
    _filteredCacheKey = key;
    _filteredCache = result;
    return result;
  }

  String _tagsCacheSignature() {
    final List<String> extra = _extraTags.toList()..sort();
    return '${_server.recordsRevision}|${extra.join(',')}|${_tagOrder.join(',')}';
  }

  /// 页签列表 + 每页签数量一次算好；`_buildTagTab` / 弹窗只做 O(1) 查询。
  List<String> _cachedAllTags() {
    final String key = _tagsCacheSignature();
    if (key == _tagsCacheKey) return _tagsCache;
    final List<String> tags = _allTags();
    final Map<String, int> counts = <String, int>{};
    for (final CustomerContact contact in _server.records) {
      final String tag = contactTagOf(contact);
      counts[tag] = (counts[tag] ?? 0) + 1;
    }
    _tagsCacheKey = key;
    _tagsCache = tags;
    _tagCountsCache = counts;
    return tags;
  }

  int _tagCount(String tag) => _tagCountsCache[tag] ?? 0;

  /// 把草稿行放在当前页首行。
  List<CustomerContact> _withDraftRow(List<CustomerContact> rows) {
    final CustomerContact? draft = _draft;
    if (draft == null) return rows;
    return <CustomerContact>[draft, ...rows];
  }

  /// 提醒快速筛选：全部 / 只看逾期 / 只看今天 / 只看逾期+今天。
  bool _matchesReminderFilter(CustomerContact contact) {
    switch (_viewState.reminderFilter) {
      case 'overdue':
        final int? diff = contactReminderDiff(contact);
        return diff != null && diff < 0;
      case 'today':
        final int? diff = contactReminderDiff(contact);
        return diff == 0;
      case 'overdueToday':
        final int? diff = contactReminderDiff(contact);
        return diff != null && diff <= 0;
      default:
        return true;
    }
  }

  /// 单列筛选：按 [_filterOps] 指定的运算方式判断是否命中。
  bool _matchColumnFilter(ContactTableColumn column, CustomerContact contact) {
    final String op = _filterOps[column.key] ?? 'contains';
    final String raw = contactCellText(column, contact);
    final String text = raw.toLowerCase();
    if (op == 'blank') return raw.trim().isEmpty;
    if (op == 'notBlank') return raw.trim().isNotEmpty;
    final String value = (_filters[column.key] ?? '').trim();
    if (value.isEmpty) return true; // 无关键字视为不筛选
    final String v = value.toLowerCase();
    switch (op) {
      case 'equals':
        return text == v;
      case 'notEquals':
        return text != v;
      case 'startsWith':
        return text.startsWith(v);
      case 'endsWith':
        return text.endsWith(v);
      case 'notContains':
        return !text.contains(v);
      case 'gt':
      case 'ge':
      case 'lt':
      case 'le':
        final double? a = double.tryParse(text.replaceAll(',', ''));
        final double? b = double.tryParse(v.replaceAll(',', ''));
        if (a == null || b == null) return false;
        if (op == 'gt') return a > b;
        if (op == 'ge') return a >= b;
        if (op == 'lt') return a < b;
        return a <= b;
      case 'inValues':
        return value.split('\u0001').contains(raw.trim());
      case 'dateBefore':
        return raw.trim().isNotEmpty && raw.trim().compareTo(value) < 0;
      case 'dateAfter':
        return raw.trim().isNotEmpty && raw.trim().compareTo(value) > 0;
      case 'dateBetween':
        final int sep = value.indexOf('|');
        if (sep <= 0) return true;
        final String start = value.substring(0, sep);
        final String end = value.substring(sep + 1);
        final String r = raw.trim();
        return r.isNotEmpty && r.compareTo(start) >= 0 && r.compareTo(end) <= 0;
      case 'contains':
      default:
        return text.contains(v);
    }
  }

  /// 过滤（页签 + 提醒 + 搜索 + 列筛选），不含排序。
  List<CustomerContact> _filteredContacts() {
    final String query = _query.trim().toLowerCase();
    final List<CustomerContact> result = _displayRecords
        .where((CustomerContact contact) => contactTagOf(contact) == _activeTag)
        .where(_matchesReminderFilter)
        .where((CustomerContact contact) {
          if (query.isEmpty) return true;
          final String haystack =
              '${contact.name} ${contact.phone} ${contact.phone2 ?? ''} '
                      '${contact.note['phone3'] ?? ''} ${contact.tag} '
                      '${contact.note['type'] ?? ''} '
                      '${contact.note['remark'] ?? ''} '
                      '${ContactGridAdapter.fullRecordsText(contact.note['records'])} '
                      '${ContactGridAdapter.fullRecordsText(contact.note['records2'])} '
                      '${ContactGridAdapter.fullRecordsText(contact.note['records3'])}'
                  .toLowerCase();
          return haystack.contains(query);
        })
        .where((CustomerContact contact) {
          final Set<String> keys = <String>{
            ..._filters.keys,
            ..._filterOps.keys,
          };
          for (final String key in keys) {
            final ContactTableColumn? column = kContactTableColumns
                .where((ContactTableColumn item) => item.key == key)
                .firstOrNull;
            if (column == null) continue;
            if (!_matchColumnFilter(column, contact)) return false;
          }
          return true;
        })
        .toList();
    return result;
  }

  /// 当前可见记录：只对**当前标签页**的记录过滤 + 排序后，按顺序快照输出。
  /// 排序仅作用于当前标签页（不再全库排序），各标签页互不影响；
  /// 行内编辑/新增只增删快照条目，保持既有行位置，避免输入后跳动。
  List<CustomerContact> _visibleContacts() {
    final List<CustomerContact> filtered = _cachedFilteredContacts();
    if (filtered.isEmpty) {
      _orderSnapshot = <String>[];
      _orderInitialized = false;
      return filtered;
    }
    final Set<String> filteredUids = filtered
        .map((CustomerContact c) => c.uid)
        .toSet();
    bool sortNeeded =
        !_orderInitialized ||
        _appliedSortKey != _sortKey ||
        _appliedSortAscending != _sortAscending ||
        _appliedTag != _activeTag;
    if (!sortNeeded) {
      // 当前标签页数据整体切换（如导入/切换来源）时与旧快照无交集，重算一次顺序。
      final int overlap = _orderSnapshot.where(filteredUids.contains).length;
      if (overlap == 0) sortNeeded = true;
    }
    if (sortNeeded) {
      final List<CustomerContact> ordered = List<CustomerContact>.of(filtered);
      _sortContacts(ordered);
      _orderSnapshot = ordered
          .map((CustomerContact c) => c.uid)
          .toList(growable: true);
      _appliedSortKey = _sortKey;
      _appliedSortAscending = _sortAscending;
      _appliedTag = _activeTag;
      _orderInitialized = true;
    } else {
      // 保留既有顺序：删除已消失记录；新增记录前插到顶部（保持可见、不打断编辑行）。
      final Set<String> seen = <String>{};
      final List<String> next = <String>[];
      for (final String uid in _orderSnapshot) {
        if (filteredUids.contains(uid) && seen.add(uid)) next.add(uid);
      }
      final List<String> newcomers = <String>[];
      for (final CustomerContact c in filtered) {
        if (seen.add(c.uid)) newcomers.add(c.uid);
      }
      _orderSnapshot = <String>[...newcomers, ...next];
    }
    final Map<String, CustomerContact> byUid = <String, CustomerContact>{
      for (final CustomerContact c in filtered) c.uid: c,
    };
    final List<CustomerContact> result = <CustomerContact>[];
    for (final String uid in _orderSnapshot) {
      final CustomerContact? c = byUid.remove(uid);
      if (c != null) result.add(c);
    }
    // 兜底：快照尚未收录的可见记录（正常已在上方追加）。
    result.addAll(byUid.values);
    return result;
  }

  /// 对当前标签页的记录排序：日期类排序键预计算，避免 O(N log N) 次重复解析。
  void _sortContacts(List<CustomerContact> rows) {
    final String? key = _sortKey;
    final bool asc = _sortAscending;
    if (key == null) {
      // 默认：按下次联系升序，同天按更新时间倒序（与 compareByNextContact 一致）。
      final Map<String, DateTime?> next = <String, DateTime?>{
        for (final CustomerContact c in rows)
          c.uid: ContactGridAdapter.nextContactAt(c),
      };
      rows.sort((CustomerContact a, CustomerContact b) {
        final DateTime? na = next[a.uid];
        final DateTime? nb = next[b.uid];
        if (na == null && nb == null) return 0;
        if (na == null) return 1;
        if (nb == null) return -1;
        final int byDate = na.compareTo(nb);
        if (byDate != 0) return byDate;
        return b.updatedAt.compareTo(a.updatedAt);
      });
      return;
    }
    if (key == 'contactAt' || key == 'nextAt' || key == 'reminder') {
      final Map<String, DateTime?> dates = <String, DateTime?>{
        for (final CustomerContact c in rows)
          c.uid: key == 'contactAt'
              ? ContactGridAdapter.contactTimeOf(c)
              : ContactGridAdapter.nextContactAt(c),
      };
      rows.sort((CustomerContact a, CustomerContact b) {
        final DateTime? x = dates[a.uid];
        final DateTime? y = dates[b.uid];
        int v;
        if (x == null && y == null) {
          v = 0;
        } else if (x == null) {
          v = 1;
        } else if (y == null) {
          v = -1;
        } else {
          v = x.compareTo(y);
        }
        return asc ? v : -v;
      });
      return;
    }
    rows.sort((CustomerContact a, CustomerContact b) {
      final int value = compareContacts(a, b, key);
      return asc ? value : -value;
    });
  }

  /// 所有标签页：数据里出现的标签 + 空白页签；「客户」固定第一，
  /// 其余按用户拖动后的 [_tagOrder] 排序，未记录的新标签按名称追加在末尾。
  List<String> _allTags() {
    final Set<String> tags = <String>{'客户', ..._extraTags};
    for (final CustomerContact contact in _server.records) {
      tags.add(contactTagOf(contact));
    }
    final List<String> result = <String>['客户'];
    for (final String tag in _tagOrder) {
      if (tag != '客户' && tags.contains(tag) && !result.contains(tag)) {
        result.add(tag);
      }
    }
    final List<String> rest =
        tags.where((String tag) => !result.contains(tag)).toList()..sort();
    result.addAll(rest);
    return result;
  }

  /// 把当前标签顺序写回界面状态（300ms 防抖持久化）。
  void _persistTagOrder() {
    _viewState = _viewState.copyWith(
      tagOrder: List<String>.of(_tagOrder),
      // 空页签不会出现在数据里，必须单独持久化才能重启后恢复。
      extraTags: _extraTags.toList(growable: false),
    );
    _markViewStateDirty();
  }

  /// 拖动排序：把 [from] 移动到 [to] 的位置（「客户」固定第一，不参与）。
  void _reorderTag(String from, String to) {
    if (from == to || from == '客户' || to == '客户') return;
    final List<String> all = _allTags();
    for (final String tag in all) {
      if (tag != '客户' && !_tagOrder.contains(tag)) _tagOrder.add(tag);
    }
    _tagOrder.removeWhere((String tag) => tag != '客户' && !all.contains(tag));
    final int fromIndex = _tagOrder.indexOf(from);
    final int toIndex = _tagOrder.indexOf(to);
    if (fromIndex < 0 || toIndex < 0) return;
    final String moved = _tagOrder.removeAt(fromIndex);
    _tagOrder.insert(toIndex, moved);
    setState(() {});
    _persistTagOrder();
  }

  /// 在 setState 内把页码重置到第一页，并请求表格回到顶部。
  void _resetPageState() {
    _page = 0;
    _tableScrollRestoreOffset = 0;
    _tableScrollRestoreToken += 1;
    _viewState = _viewState.copyWith(currentPage: 0, scrollOffset: 0);
  }

  /// 页码变化：更新时间状态，并让表格回到该页顶部。
  void _setPage(int next) {
    if (next < 0 || next == _page) return;
    setState(() {
      _page = next;
      _tableScrollRestoreOffset = 0;
      _tableScrollRestoreToken += 1;
      _viewState = _viewState.copyWith(currentPage: next, scrollOffset: 0);
    });
    _markViewStateDirty();
  }

  /// 表格纵向滚动：只更新待持久化值，不触发页面重建。
  void _handleTableScrollOffset(double offset) {
    if ((offset - _tableScrollRestoreOffset).abs() < 0.5) return;
    _tableScrollRestoreOffset = offset;
    _viewState = _viewState.copyWith(scrollOffset: offset);
    _markViewStateDirty();
  }

  int _pagesFor(int total) {
    if (_pageSize <= 0 || total == 0) return 1;
    return (total + _pageSize - 1) ~/ _pageSize;
  }

  List<CustomerContact> _pageRows(List<CustomerContact> visible) {
    if (_pageSize <= 0) return visible;
    final int pages = _pagesFor(visible.length);
    if (_page >= pages) _page = pages - 1;
    if (_page < 0) _page = 0;
    final int start = _page * _pageSize;
    final int end = start + _pageSize;
    return visible.sublist(start, end > visible.length ? visible.length : end);
  }

  void _persistSortKeys() {
    // 各标签页排序独立持久化：编码为「标签名\u0001key:asc/desc」。
    final List<String> encoded = <String>[
      for (final MapEntry<String, _TagSort> entry in _tagSorts.entries)
        if (entry.value.key != null)
          '${entry.key}\u0001${entry.value.key}:${entry.value.ascending ? 'asc' : 'desc'}',
    ];
    _viewState = _viewState.copyWith(sortKeys: encoded);
    _markViewStateDirty();
  }

  void _handleSortRequested(String key) {
    setState(() {
      if (_sortKey == key) {
        if (_sortAscending) {
          _sortAscending = false;
        } else {
          _sortKey = null;
          _sortAscending = true;
        }
      } else {
        _sortKey = key;
        _sortAscending = true;
      }
      // 只更新当前标签页自己的排序，其它标签页不受影响。
      _tagSorts[_activeTag] = _TagSort(_sortKey, _sortAscending);
      _resetPageState();
    });
    _persistSortKeys();
  }

  void _handleFilterChanged(String key, String value) {
    setState(() {
      if (value.trim().isEmpty) {
        _filters.remove(key);
        final String? op = _filterOps[key];
        if (op != 'blank' && op != 'notBlank') _filterOps.remove(key);
      } else {
        _filters[key] = value;
        _filterOps.putIfAbsent(key, () => 'contains');
      }
      _resetPageState();
    });
    _markViewStateDirty();
  }

  String _filterOpLabel(String op) {
    switch (op) {
      case 'equals':
        return '等于';
      case 'notEquals':
        return '不等于';
      case 'startsWith':
        return '开头是';
      case 'endsWith':
        return '结尾是';
      case 'contains':
        return '包含';
      case 'notContains':
        return '不包含';
      case 'blank':
        return '为空';
      case 'notBlank':
        return '不为空';
      case 'gt':
        return '大于';
      case 'ge':
        return '大于等于';
      case 'lt':
        return '小于';
      case 'le':
        return '小于等于';
      default:
        return op;
    }
  }

  /// 表头筛选菜单：文本条件（等于/不等于/开头是/结尾是/包含/不包含）+ 为空/不为空 + 数值比较。
  Future<void> _showFilterMenu(String key, Offset globalPosition) async {
    final ContactTableColumn? column = kContactTableColumns
        .where((ContactTableColumn item) => item.key == key)
        .firstOrNull;
    if (column == null) return;
    final RenderBox overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final List<PopupMenuEntry<String>> items = <PopupMenuEntry<String>>[
      const PopupMenuItem<String>(value: 'clear', child: Text('清除此列筛选')),
      const PopupMenuDivider(),
      for (final MapEntry<String, String> e in const <String, String>{
        'equals': '等于',
        'notEquals': '不等于',
        'startsWith': '开头是',
        'endsWith': '结尾是',
        'contains': '包含',
        'notContains': '不包含',
        'blank': '为空',
        'notBlank': '不为空',
        'gt': '大于',
        'ge': '大于等于',
        'lt': '小于',
        'le': '小于等于',
      }.entries)
        PopupMenuItem<String>(value: e.key, child: Text(e.value)),
      const PopupMenuDivider(),
      const PopupMenuItem<String>(value: 'inValues', child: Text('按值选择…')),
      if (_isDateColumn(key)) ...<PopupMenuEntry<String>>[
        const PopupMenuDivider(),
        const PopupMenuItem<String>(value: 'dateBefore', child: Text('日期早于')),
        const PopupMenuItem<String>(value: 'dateAfter', child: Text('日期晚于')),
        const PopupMenuItem<String>(value: 'dateBetween', child: Text('日期介于')),
      ],
    ];
    final String? op = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 1, 1),
        Offset.zero & overlay.size,
      ),
      items: items,
    );
    if (op == null || !mounted) return;
    if (op == 'clear') {
      setState(() {
        _filters.remove(key);
        _filterOps.remove(key);
        _resetPageState();
      });
      _markViewStateDirty();
      return;
    }
    if (op == 'blank' || op == 'notBlank') {
      setState(() {
        _filters.remove(key);
        _filterOps[key] = op;
        _filterRowVisible = true;
        _viewState = _viewState.copyWith(showFilterRow: true);
        _resetPageState();
      });
      _markViewStateDirty();
      _toast('已筛选：${column.title} ${op == 'blank' ? '为空' : '不为空'}');
      return;
    }
    if (op == 'inValues') {
      final List<String>? selected = await _pickColumnValues(column, key);
      if (selected == null) return;
      setState(() {
        if (selected.isEmpty) {
          _filters.remove(key);
          _filterOps.remove(key);
        } else {
          _filterOps[key] = 'inValues';
          _filters[key] = selected.join('\u0001');
        }
        _filterRowVisible = true;
        _viewState = _viewState.copyWith(showFilterRow: true);
        _resetPageState();
      });
      _markViewStateDirty();
      return;
    }
    if (op == 'dateBefore' || op == 'dateAfter' || op == 'dateBetween') {
      final String? range = await _pickDateRange(op, _filters[key]);
      if (range == null) return;
      setState(() {
        _filterOps[key] = op;
        _filters[key] = range;
        _filterRowVisible = true;
        _viewState = _viewState.copyWith(showFilterRow: true);
        _resetPageState();
      });
      _markViewStateDirty();
      return;
    }
    final TextEditingController c = TextEditingController(
      text: _filters[key] ?? '',
    );
    final String? value = await showDialog<String>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text('筛选：${column.title}（${_filterOpLabel(op)}）'),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: const InputDecoration(hintText: '输入筛选值'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(c.text),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    c.dispose();
    if (value == null || !mounted) return;
    setState(() {
      _filterOps[key] = op;
      if (value.trim().isEmpty) {
        _filters.remove(key);
      } else {
        _filters[key] = value;
      }
      _filterRowVisible = true;
      _viewState = _viewState.copyWith(showFilterRow: true);
      _resetPageState();
    });
    _markViewStateDirty();
  }

  static const Set<String> _dateFilterKeys = <String>{
    'contactAt',
    'nextAt',
    'reminder',
    'lastDialedAt',
  };
  bool _isDateColumn(String key) => _dateFilterKeys.contains(key);

  /// 按值多选：列出该列去重值供勾选。
  Future<List<String>?> _pickColumnValues(
    ContactTableColumn column,
    String key,
  ) async {
    final Set<String> candidates = <String>{};
    for (final CustomerContact c in _displayRecords) {
      if (contactTagOf(c) != _activeTag) continue;
      final String t = contactCellText(column, c).trim();
      if (t.isNotEmpty) candidates.add(t);
    }
    final List<String> all = candidates.toList()..sort();
    final Set<String> selected = <String>{
      if (_filterOps[key] == 'inValues')
        ...(_filters[key] ?? '').split('\u0001'),
    };
    return showDialog<List<String>>(
      context: context,
      builder: (BuildContext ctx) => StatefulBuilder(
        builder: (BuildContext ctx, StateSetter setSt) => AlertDialog(
          title: Text('按值筛选：${column.title}'),
          content: SizedBox(
            width: 360,
            height: 420,
            child: all.isEmpty
                ? const Center(child: Text('无可选值'))
                : ListView(
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          TextButton(
                            onPressed: () => setSt(() => selected.addAll(all)),
                            child: const Text('全选'),
                          ),
                          TextButton(
                            onPressed: () => setSt(selected.clear),
                            child: const Text('清空'),
                          ),
                        ],
                      ),
                      for (final String v in all)
                        CheckboxListTile(
                          dense: true,
                          value: selected.contains(v),
                          title: Text(
                            v,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onChanged: (bool? b) => setSt(() {
                            if (b == true) {
                              selected.add(v);
                            } else {
                              selected.remove(v);
                            }
                          }),
                        ),
                    ],
                  ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(selected.toList()),
              child: const Text('确定'),
            ),
          ],
        ),
      ),
    );
  }

  /// 日期范围：早于/晚于（单值）/ 介于（起|止）。
  Future<String?> _pickDateRange(String op, String? current) async {
    if (op == 'dateBetween') {
      final List<String> parts = (current ?? '').split('|');
      final TextEditingController a = TextEditingController(
        text: parts.isNotEmpty ? parts[0] : '',
      );
      final TextEditingController b = TextEditingController(
        text: parts.length > 1 ? parts[1] : '',
      );
      final String? r = await showDialog<String>(
        context: context,
        builder: (BuildContext ctx) => AlertDialog(
          title: const Text('日期介于'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              TextField(
                controller: a,
                decoration: const InputDecoration(labelText: '起始 yyyy-MM-dd'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: b,
                decoration: const InputDecoration(labelText: '结束 yyyy-MM-dd'),
              ),
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(ctx).pop('${a.text.trim()}|${b.text.trim()}'),
              child: const Text('确定'),
            ),
          ],
        ),
      );
      a.dispose();
      b.dispose();
      return r;
    }
    final TextEditingController c = TextEditingController(text: current ?? '');
    final String? r = await showDialog<String>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(op == 'dateBefore' ? '日期早于' : '日期晚于'),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'yyyy-MM-dd'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(c.text.trim()),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    c.dispose();
    return r;
  }

  /// 单元格右键菜单：按此值 / 排除此值 / 复制该值 + 行操作。
  Future<void> _showCellContextMenu(
    CustomerContact contact,
    ContactTableColumn column,
    Offset globalPosition,
  ) async {
    final RenderBox overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final String? action = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 1, 1),
        Offset.zero & overlay.size,
      ),
      items: const <PopupMenuEntry<String>>[
        PopupMenuItem<String>(value: 'filterValue', child: Text('按此值筛选')),
        PopupMenuItem<String>(value: 'excludeValue', child: Text('排除此值')),
        PopupMenuItem<String>(value: 'copyValue', child: Text('复制该值')),
        PopupMenuDivider(),
        PopupMenuItem<String>(value: 'edit', child: Text('编辑该行')),
        PopupMenuItem<String>(value: 'dial', child: Text('加入拨号队列')),
        PopupMenuItem<String>(value: 'deleteRow', child: Text('删除该行')),
      ],
    );
    if (action == null || !mounted) return;
    final String cellText = contactCellText(column, contact).trim();
    switch (action) {
      case 'filterValue':
      case 'excludeValue':
        setState(() {
          _filterOps[column.key] = action == 'filterValue'
              ? 'equals'
              : 'notEquals';
          if (cellText.isEmpty) {
            _filters.remove(column.key);
          } else {
            _filters[column.key] = cellText;
          }
          _filterRowVisible = true;
          _viewState = _viewState.copyWith(showFilterRow: true);
          _resetPageState();
        });
        _markViewStateDirty();
        break;
      case 'copyValue':
        await Clipboard.setData(ClipboardData(text: cellText));
        _toast('已复制该值');
        break;
      case 'edit':
        await _openEditor(existing: contact);
        break;
      case 'dial':
        _handleQuickDial(contact);
        break;
      case 'deleteRow':
        await _flushPendingEdits();
        final CustomerContact before = _server.recordOf(contact.uid) ?? contact;
        await _server.delete(contact.uid);
        _tableController.removeUids(<String>[contact.uid]);
        if (mounted) setState(() {});
        _pushSnapshotUndo('删除客户', <String, CustomerContact>{
          contact.uid: before,
        });
        _toast('已删除：${contact.name}');
        break;
    }
  }

  void _setActiveTag(String tag) {
    setState(() {
      _draft = null;
      _autoEditUid = null;
      _activeTag = tag;
      _applyTagSort(tag);
      _resetPageState();
      _filters.clear();
      _filterOps.clear();
      _filterResetToken += 1;
      _tableController.clearChecked();
    });
    _viewState = _viewState.copyWith(activeTag: tag);
    _markViewStateDirty();
  }

  /// 恢复某标签页自己的排序到当前生效状态（无记录则回到默认顺序）。
  void _applyTagSort(String tag) {
    final _TagSort? sort = _tagSorts[tag];
    _sortKey = sort?.key;
    _sortAscending = sort?.ascending ?? true;
  }

  /// 打开 Hub 设置页（端口 / 配对码 / mDNS / 持久化状态）。
  Future<void> _openSettings() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext ctx) => PcHubSettingsPage(
          server: _server,
          mdns: _mdns,
          starting: _starting,
          startError: _error,
          uiState: _viewState,
          onUiStateChanged: _applyUiState,
          onLocalNameChanged: _onLocalNameChanged,
          security: widget.security,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  void _toast(String message) {
    if (!mounted) return;
    _statusTimer?.cancel();
    setState(() => _statusMessage = message);
    _statusTimer = Timer(const Duration(milliseconds: 1800), () {
      if (mounted && _statusMessage == message) {
        setState(() => _statusMessage = null);
      }
    });
  }

  void _handleRecordsReceived(PcRecordsReceived event) {
    if (!mounted) return;
    setState(() {});
    _showRecordsToast(
      '📱 收到来自「${event.deviceLabel}」的 ${event.totalChanged} 条新记录',
    );
  }

  void _handleSyncRequestAck(String deviceId, bool ok, int pushed, int pulled) {
    if (!mounted) return;
    final String label =
        _server.deviceRegistry.byDeviceId(deviceId)?.displayAlias ?? deviceId;
    _toast(ok ? '「$label」同步完成：上传 $pushed 条，获取 $pulled 条' : '「$label」同步失败，请重试');
  }

  void _handleWipeAck(String deviceId, bool ok, String wipeId, String message) {
    if (!mounted) return;
    final String label =
        _server.deviceRegistry.byDeviceId(deviceId)?.displayAlias ?? deviceId;
    _toast(
      ok
          ? '「$label」远程擦除已完成，设备令牌已撤销'
          : '「$label」远程擦除失败：${message.isEmpty ? '请重试' : message}',
    );
  }

  void _showRecordsToast(String text) {
    _recordsToastTimer?.cancel();
    _recordsToastEntry?.remove();
    final OverlayState? overlay = Overlay.maybeOf(context);
    if (overlay == null) return;
    final OverlayEntry entry = OverlayEntry(
      builder: (BuildContext ctx) => Positioned(
        right: 20,
        bottom: 96,
        child: Material(
          elevation: 8,
          color: const Color(0xFF101828),
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Text(
              text,
              style: const TextStyle(color: Colors.white, fontSize: 13),
            ),
          ),
        ),
      ),
    );
    _recordsToastEntry = entry;
    overlay.insert(entry);
    _recordsToastTimer = Timer(const Duration(seconds: 4), () {
      entry.remove();
      if (_recordsToastEntry == entry) _recordsToastEntry = null;
    });
  }

  String _relativeTime(DateTime? value) {
    if (value == null) return '暂无';
    final Duration diff = DateTime.now().difference(value);
    if (diff.inSeconds < 60) return '刚刚';
    if (diff.inMinutes < 60) return '${diff.inMinutes}分钟前';
    if (diff.inHours < 24) return '${diff.inHours}小时前';
    final String hh = value.hour.toString().padLeft(2, '0');
    final String mm = value.minute.toString().padLeft(2, '0');
    return '${value.month}-${value.day} $hh:$mm';
  }

  /// 右上角连接/同步状态（替代原底部“Hub 运行中·等待手机连接”状态行），
  /// 把纵向空间还给表格；信息与底部行等价，悬停可看上次接收时间。
  Widget _buildTopRightStatus() {
    final bool running = _server.running;
    final int online = _server.onlineDeviceCount;
    final DateTime? last = _server.lastRecordsReceivedAt;
    final Color color = running
        ? const Color(0xFF12B76A)
        : const Color(0xFFB42318);
    final IconData icon = !running
        ? Icons.cloud_off
        : (online > 0 ? Icons.sync : Icons.hourglass_empty);
    final String text;
    if (!running) {
      text = '服务未启动';
    } else if (online == 0) {
      text = '等待手机连接';
    } else if (last == null) {
      text = '在线手机 $online';
    } else {
      text = '在线手机 $online · ${_relativeTime(last)}';
    }
    return Padding(
      padding: const EdgeInsets.only(right: 12),
      child: Center(
        child: Tooltip(
          message: running
              ? '自动同步运行中 · 上次接收数据：${_relativeTime(last)}'
              : '服务未启动',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 5),
              Text(text, style: TextStyle(fontSize: 12, color: color)),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _flushPendingEdits() async {
    _flushTimer?.cancel();
    _flushTimer = null;
    if (_pendingEdits.isEmpty) return;
    final List<CustomerContact> contacts = _pendingEdits.values.toList(
      growable: false,
    );
    _pendingEdits.clear();
    await _server.upsertMany(contacts);
    // 落库后清掉即时覆盖，改由真实数据源渲染。
    _inlineDrafts.clear();
    _draftsRevision++;
    _displayRecordsCache = null;
    _visibleCacheKey = null;
    if (mounted) setState(() {});
  }

  /// 行内编辑提交：整条重建、版本+1、即时覆盖显示，300ms 防抖落库。
  void _applyInlineEdit(
    CustomerContact contact,
    ContactTableColumn column,
    String value,
  ) {
    final String? error = validateCellInput(column, value);
    if (error != null) {
      _toast(error);
      return;
    }
    // 草稿行：更新草稿；电话非空才真正落库。
    final CustomerContact? draft = _draft;
    if (draft != null && draft.uid == contact.uid) {
      final CustomerContact updatedDraft = buildContactWithCellEdit(
        draft,
        column,
        value,
      );
      if (updatedDraft.phone.trim().isEmpty) {
        setState(() => _draft = updatedDraft);
        return;
      }
      final DateTime now = DateTime.now();
      final CustomerContact committed = CustomerContact(
        uid: updatedDraft.uid,
        name: updatedDraft.name.trim().isEmpty
            ? updatedDraft.phone
            : updatedDraft.name,
        phone: updatedDraft.phone,
        phone2: updatedDraft.phone2,
        tag: updatedDraft.tag,
        rating: 1,
        createdAt: now,
        note: updatedDraft.note,
        version: 1,
        updatedAt: now,
      );
      unawaited(_server.upsert(committed));
      setState(() {
        _draft = null;
        _autoEditUid = null;
      });
      _toast('已新增客户');
      return;
    }
    final CustomerContact current = _inlineDrafts[contact.uid] ?? contact;
    final CustomerContact updated = buildContactWithCellEdit(
      current,
      column,
      value,
    );
    _queueContactUpdate(updated);
  }

  /// 把一条修改写入即时覆盖与防抖队列（300ms 后单次广播、单次落盘）。
  void _queueContactUpdate(CustomerContact updated) {
    _inlineDrafts[updated.uid] = updated;
    _pendingEdits[updated.uid] = updated;
    _draftsRevision++;
    _displayRecordsCache = null;
    _visibleCacheKey = null;
    _flushTimer?.cancel();
    _flushTimer = Timer(const Duration(milliseconds: 300), () {
      unawaited(_flushPendingEdits());
    });
    setState(() {});
  }

  /// 追加一条跟进记录：在现有记录末尾追加 `{at: now, text}`，防抖落库。
  void _appendRecord(CustomerContact contact, String groupKey, String text) {
    final String value = text.trim();
    if (value.isEmpty) return;
    final CustomerContact current = _inlineDrafts[contact.uid] ?? contact;
    final List<Map<String, dynamic>> items = ContactGridAdapter.recordItems(
      current.note[groupKey],
    ).toList();
    items.add(<String, dynamic>{
      'at': DateTime.now().toIso8601String(),
      'text': value,
    });
    _writeRecords(current, groupKey, items);
  }

  /// 移除第 index 条跟进记录（清空则删键），防抖落库。
  void _deleteRecord(CustomerContact contact, String groupKey, int index) {
    final CustomerContact current = _inlineDrafts[contact.uid] ?? contact;
    final List<Map<String, dynamic>> items = ContactGridAdapter.recordItems(
      current.note[groupKey],
    ).toList();
    if (index < 0 || index >= items.length) return;
    items.removeAt(index);
    _writeRecords(current, groupKey, items);
  }

  /// 写回某组跟进记录：`note[groupKey]` 存 `[{at, text}]`（空则删键）。
  void _writeRecords(
    CustomerContact current,
    String groupKey,
    List<Map<String, dynamic>> items,
  ) {
    final Map<String, dynamic> note = <String, dynamic>{...current.note};
    if (items.isEmpty) {
      note.remove(groupKey);
    } else {
      note[groupKey] = items;
    }
    final CustomerContact updated = CustomerContact(
      uid: current.uid,
      name: current.name,
      phone: current.phone,
      phone2: current.phone2,
      tag: current.tag,
      rating: current.rating,
      createdAt: current.createdAt,
      note: note,
      version: current.version + 1,
      updatedAt: DateTime.now(),
      deletedAt: current.deletedAt,
    );
    _queueContactUpdate(updated);
  }

  /// 读取表格外观状态；读失败按默认值继续，不影响联系人数据。
  /// 启动时从安全存储读取 WPS 接入 Token 并注入服务器。
  Future<void> _loadWpsToken() async {
    final String? token = await _wpsTokenStore.load();
    if (!mounted) return;
    _server.wpsToken = token;
  }

  Future<void> _loadViewState() async {
    final PcHubUiState state = await _uiStorage.load();
    if (!mounted) return;
    _viewStateLoaded = true;
    setState(() {
      _viewState = state;
      _filterRowVisible = state.showFilterRow;
      _searchExpanded = state.searchExpanded;
      _activeTag = state.activeTag;
      _extraTags
        ..clear()
        ..addAll(state.extraTags);
      _tagOrder = List<String>.of(state.tagOrder);
      _pageSize = state.pageSize;
      if (!<int>[0, 10, 20, 50, 100].contains(_pageSize)) _pageSize = 20;
      _page = state.currentPage;
      _tableScrollRestoreOffset = state.scrollOffset;
      _tableScrollRestoreToken += 1;
      if (state.sortKeys.isNotEmpty) {
        for (final String entry in state.sortKeys) {
          final int sep = entry.indexOf('\u0001');
          if (sep > 0) {
            final String tag = entry.substring(0, sep);
            final List<String> parts = entry.substring(sep + 1).split(':');
            if (parts.length == 2 && parts.first.isNotEmpty) {
              _tagSorts[tag] = _TagSort(parts.first, parts.last != 'desc');
            }
          } else {
            // 兼容旧格式 "key:asc"：作为当前标签页的排序。
            final List<String> parts = entry.split(':');
            if (parts.length == 2 && parts.first.isNotEmpty) {
              _tagSorts[_activeTag] = _TagSort(
                parts.first,
                parts.last != 'desc',
              );
            }
          }
        }
        _applyTagSort(_activeTag);
      }
    });
    widget.security?.updateAutoLockMinutes(state.autoLockMinutes);
    widget.uiScaleNotifier?.value = state.uiScale;
    if (state.dataFontFamily == kCustomFontFamily &&
        state.customFontPath != null) {
      await loadPcCustomFont(state.customFontPath!);
      if (mounted) setState(() {});
    }
  }

  /// 应用设置页回写的界面偏好：立即生效并按 300ms 防抖持久化。
  void _applyUiState(PcHubUiState next) {
    setState(() => _viewState = next);
    widget.security?.updateAutoLockMinutes(next.autoLockMinutes);
    widget.uiScaleNotifier?.value = next.uiScale;
    _markViewStateDirty();
  }

  void _markViewStateDirty() {
    // 启动早期（磁盘状态尚未读回）不得回写，否则会用默认值覆盖用户偏好。
    if (!_viewStateLoaded) return;
    _viewStateDirty = true;
    _viewStateTimer?.cancel();
    _viewStateTimer = Timer(const Duration(milliseconds: 300), () {
      unawaited(_saveViewState());
    });
  }

  Future<void> _saveViewState() async {
    _viewStateTimer?.cancel();
    _viewStateTimer = null;
    if (!_viewStateDirty) return;
    _viewStateDirty = false;
    try {
      await _uiStorage.save(_viewState);
    } catch (_) {
      // 只是界面偏好：写盘失败不打断业务，下次状态变化时会重试。
    }
  }

  /// 切换列筛选行（每列下方一行筛选控件）。
  void _handleToggleFilterRow() {
    final bool visible = !_filterRowVisible;
    setState(() {
      _filterRowVisible = visible;
      _viewState = _viewState.copyWith(showFilterRow: visible);
    });
    _markViewStateDirty();
  }

  void _handleClearFilters() {
    setState(() {
      _filters.clear();
      _filterOps.clear();
      _filterResetToken += 1;
      _resetPageState();
    });
    _markViewStateDirty();
    _toast('已清除列筛选');
  }

  /// 列宽调整：夹取 60–600，写回界面状态并持久化。
  void _handleColumnResized(String key, double width) {
    final double clamped = width.clamp(60.0, 600.0);
    setState(() {
      _viewState = _viewState.copyWith(
        columnWidths: <String, double>{
          ..._viewState.columnWidths,
          key: clamped,
        },
      );
    });
    _markViewStateDirty();
  }

  /// 当前完整列序（保存的在前，缺省按定义顺序补齐）。
  List<String> _currentColumnOrder() {
    final List<String> all = kContactTableColumns
        .map((ContactTableColumn c) => c.key)
        .toList();
    final List<String> order = <String>[];
    for (final String key in _viewState.columnOrder) {
      if (all.contains(key) && !order.contains(key)) order.add(key);
    }
    for (final String key in all) {
      if (!order.contains(key)) order.add(key);
    }
    return order;
  }

  /// 列顺序调整：重排可滚动列；当前无冻结数据列（仅左侧复选框列固定）。
  void _handleColumnReordered(int oldIndex, int newIndex) {
    final List<String> order = _currentColumnOrder();
    final List<String> scroll = order
        .where((String key) => !kFrozenColumnKeys.contains(key))
        .toList();
    if (oldIndex < 0 || oldIndex >= scroll.length) return;
    if (newIndex < 0 || newIndex >= scroll.length) return;
    final String moved = scroll.removeAt(oldIndex);
    scroll.insert(newIndex, moved);
    final List<String> frozen = order
        .where((String key) => kFrozenColumnKeys.contains(key))
        .toList();
    setState(() {
      _viewState = _viewState.copyWith(
        columnOrder: <String>[...frozen, ...scroll],
      );
    });
    _markViewStateDirty();
  }

  void _handleAddRow() {
    if (_starting) return;
    _discardEmptyDraft();
    final DateTime now = DateTime.now();
    final String uid = ContactUid.generate();
    setState(() {
      _draft = CustomerContact(
        uid: uid,
        name: '',
        phone: '',
        tag: _activeTag,
        rating: 1,
        createdAt: now,
        note: <String, dynamic>{'uid': uid, 'type': 'A', 'intervalDays': 0},
        version: 0,
        updatedAt: now,
      );
      _autoEditUid = uid;
      _resetPageState();
    });
    _markViewStateDirty();
  }

  /// 丢弃未填电话的草稿行（切换页签 / 再次新增时调用）。
  void _discardEmptyDraft() {
    final CustomerContact? draft = _draft;
    if (draft == null) return;
    if (draft.phone.trim().isNotEmpty) return;
    setState(() {
      _draft = null;
      _autoEditUid = null;
    });
  }

  /// 撤销最近一步（删除 / 恢复 / 查重合并）。
  Future<void> _handleUndo() async {
    if (!_tableController.canUndo) {
      _toast('没有可撤销的操作');
      return;
    }
    final String label = _tableController.nextUndoLabel ?? '上一步';
    final bool done = await _tableController.undoAsync();
    if (!done) {
      _toast('没有可撤销的操作');
      return;
    }
    _toast('已撤销：$label');
  }

  /// 全局快捷键路由（表格类 Excel 快捷键）。
  ///
  /// 正在编辑文本框时让位给文本框本身（仅 Ctrl+Z 走文本撤销）；
  /// 其余组合在此统一分发到已有操作（复制/剪切/粘贴/全选/查找/替换/新增/导入/删除）。
  bool _handleGlobalKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    final bool ctrl = HardwareKeyboard.instance.isControlPressed;
    final LogicalKeyboardKey key = event.logicalKey;
    final BuildContext? focus = FocusManager.instance.primaryFocus?.context;
    final bool editingText =
        focus != null &&
        focus.findAncestorStateOfType<EditableTextState>() != null;

    if (ctrl &&
        key == LogicalKeyboardKey.keyZ &&
        HardwareKeyboard.instance.isShiftPressed) {
      if (editingText) return false;
      unawaited(_handleRedo());
      return true;
    }
    if (ctrl && key == LogicalKeyboardKey.keyZ) {
      if (editingText) return false;
      if (!_tableController.canUndo) return false;
      unawaited(_handleUndo());
      return true;
    }
    if (editingText) return false;

    if (ctrl) {
      if (key == LogicalKeyboardKey.keyC) {
        unawaited(_copyRows(cut: false));
        return true;
      }
      if (key == LogicalKeyboardKey.keyX) {
        unawaited(_copyRows(cut: true));
        return true;
      }
      if (key == LogicalKeyboardKey.keyV) {
        unawaited(_handlePasteRows());
        return true;
      }
      if (key == LogicalKeyboardKey.keyA) {
        _handleSelectAllVisible();
        return true;
      }
      if (key == LogicalKeyboardKey.keyF) {
        _openSearchField();
        return true;
      }
      if (key == LogicalKeyboardKey.keyH) {
        unawaited(_showFindReplaceDialog());
        return true;
      }
      if (key == LogicalKeyboardKey.keyN) {
        _handleAddRow();
        return true;
      }
      if (key == LogicalKeyboardKey.keyO) {
        unawaited(_importTemplate());
        return true;
      }
      return false;
    }
    // 单元格光标导航（仅在无弹窗、非文本编辑态时）。
    final bool canNav = ModalRoute.of(context)?.isCurrent ?? false;
    if (canNav) {
      if (key == LogicalKeyboardKey.arrowDown) {
        _moveActiveRow(1);
        return true;
      }
      if (key == LogicalKeyboardKey.arrowUp) {
        _moveActiveRow(-1);
        return true;
      }
      if (key == LogicalKeyboardKey.arrowRight ||
          key == LogicalKeyboardKey.tab) {
        _moveActiveCol(1);
        return true;
      }
      if (key == LogicalKeyboardKey.arrowLeft) {
        _moveActiveCol(-1);
        return true;
      }
      if (_activeColKey != null &&
          (key == LogicalKeyboardKey.f2 || key == LogicalKeyboardKey.enter)) {
        _editActiveCell();
        return true;
      }
      if (key == LogicalKeyboardKey.escape && _activeColKey != null) {
        setState(() => _activeColKey = null);
        return true;
      }
    }
    if (key == LogicalKeyboardKey.delete) {
      final bool hasChecked = _tableController
          .checkedContacts(_displayRecords)
          .isNotEmpty;
      if (hasChecked) {
        unawaited(_handleDeleteSelected());
        return true;
      }
    }
    return false;
  }

  /// 导航列：可见列（按定义顺序；自定义列序仍按 key 定位高亮）。
  List<ContactTableColumn> _navColumns() => kContactTableColumns
      .where(
        (ContactTableColumn c) => !_viewState.hiddenColumns.contains(c.key),
      )
      .toList();

  void _ensureActiveCol() {
    if (_activeColKey != null) return;
    final List<ContactTableColumn> cols = _navColumns();
    if (cols.isEmpty) return;
    _activeColKey = cols.first.key;
  }

  void _moveActiveRow(int delta) {
    final List<CustomerContact> rows = _pageRows(_cachedVisibleContacts());
    if (rows.isEmpty) return;
    setState(() {
      _ensureActiveCol();
      int next = _activeRow + delta;
      if (next < 0) next = 0;
      if (next > rows.length - 1) next = rows.length - 1;
      _activeRow = next;
    });
  }

  void _moveActiveCol(int delta) {
    final List<ContactTableColumn> cols = _navColumns();
    if (cols.isEmpty) return;
    setState(() {
      _ensureActiveCol();
      int idx = cols.indexWhere(
        (ContactTableColumn c) => c.key == _activeColKey,
      );
      if (idx < 0) idx = 0;
      int next = idx + delta;
      if (next < 0) next = 0;
      if (next > cols.length - 1) next = cols.length - 1;
      _activeColKey = cols[next].key;
    });
  }

  void _editActiveCell() {
    final String? key = _activeColKey;
    if (key == null) return;
    final ContactTableColumn? column = kContactTableColumns
        .where((ContactTableColumn c) => c.key == key)
        .firstOrNull;
    if (column == null) return;
    if (!contactCellEditable(column)) {
      _toast('该列不可直接编辑');
      return;
    }
    setState(() => _editRequestId += 1);
  }

  /// Ctrl+A：全选当前筛选结果（全部可见行）。
  void _handleSelectAllVisible() {
    final List<String> uids = _cachedVisibleContacts()
        .map((CustomerContact c) => c.uid)
        .toList();
    if (uids.isEmpty) {
      _toast('当前没有可全选的记录');
      return;
    }
    _tableController.setAll(uids, true);
    _toast('已全选当前 ${uids.length} 行');
  }

  /// Ctrl+F：展开搜索栏并聚焦。
  void _openSearchField() {
    setState(() {
      _searchExpanded = true;
    });
    _viewState = _viewState.copyWith(searchExpanded: true);
    _markViewStateDirty();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocus.requestFocus();
    });
  }

  /// Ctrl+H：在当前筛选结果内查找替换（姓名 / 电话1 / 电话2 / 电话3 / 类型 / 备注）。
  Future<void> _showFindReplaceDialog() async {
    final TextEditingController findC = TextEditingController();
    final TextEditingController replC = TextEditingController();
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('查找替换（当前筛选结果）'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextField(
              controller: findC,
              autofocus: true,
              decoration: const InputDecoration(labelText: '查找'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: replC,
              decoration: const InputDecoration(labelText: '替换为'),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('替换'),
          ),
        ],
      ),
    );
    final String find = findC.text;
    final String repl = replC.text;
    findC.dispose();
    replC.dispose();
    if (ok != true || find.isEmpty) return;
    String rep(String s) => s.contains(find) ? s.replaceAll(find, repl) : s;

    final DateTime now = DateTime.now();
    final Map<String, CustomerContact> before = <String, CustomerContact>{};
    final List<CustomerContact> updated = <CustomerContact>[];
    for (final CustomerContact c in _cachedVisibleContacts()) {
      final String name = rep(c.name);
      final String phone = rep(c.phone);
      final String phone2 = rep(c.phone2 ?? '');
      final Map<String, dynamic> note = Map<String, dynamic>.of(c.note);
      bool diff =
          name != c.name || phone != c.phone || (c.phone2 ?? '') != phone2;
      for (final String k in <String>['phone3', 'type', 'remark']) {
        final dynamic old = note[k];
        if (old is String) {
          final String next = rep(old);
          if (next != old) {
            note[k] = next;
            diff = true;
          }
        }
      }
      if (!diff) continue;
      before[c.uid] = _server.recordOf(c.uid) ?? c;
      updated.add(
        CustomerContact(
          uid: c.uid,
          name: name,
          phone: phone,
          phone2: phone2.isEmpty ? null : phone2,
          tag: c.tag,
          rating: c.rating,
          createdAt: c.createdAt,
          note: note,
          version: c.version + 1,
          updatedAt: now,
        ),
      );
    }
    if (updated.isEmpty) {
      _toast('未找到「$find」');
      return;
    }
    await _flushPendingEdits();
    await _server.upsertMany(updated);
    if (mounted) setState(() {});
    _pushSnapshotUndo('查找替换', before);
    _toast('已替换 ${updated.length} 条（可 Ctrl+Z 撤销）');
  }

  /// 重建一条记录：`copyWith` 无法把 `deletedAt` 清回 null，只能整对象重造。
  CustomerContact _rebuild(
    CustomerContact source, {
    required int version,
    required DateTime at,
    bool deleted = false,
  }) {
    return CustomerContact(
      uid: source.uid,
      name: source.name,
      phone: source.phone,
      phone2: source.phone2,
      tag: source.tag,
      rating: source.rating,
      createdAt: source.createdAt,
      note: source.note,
      version: version,
      updatedAt: at,
      deletedAt: deleted ? at : null,
    );
  }

  /// 把 [snapshot] 里的记录恢复到操作前的内容。
  ///
  /// 版本号取「当前存储版本 + 1」：删除会写墓碑(+1)、合并会写更高版本，
  /// 回退若沿用快照里的旧版本，会被同步引擎判为更旧而被覆盖。
  Future<void> _revertSnapshot(Map<String, CustomerContact> snapshot) async {
    if (snapshot.isEmpty) return;
    final DateTime now = DateTime.now();
    final List<CustomerContact> restored = snapshot.values
        .map(
          (CustomerContact before) => _rebuild(
            before,
            version: (_server.recordOf(before.uid)?.version ?? 0) + 1,
            at: now,
          ),
        )
        .toList(growable: false);
    await _server.upsertMany(restored);
    if (!mounted) return;
    setState(() {});
    _refreshTrashDialog();
  }

  /// 把一步业务操作压入表格的撤销栈。
  void _pushUndo(
    String label,
    Future<void> Function() revert, {
    Future<void> Function()? reapply,
  }) {
    _tableController.pushOperationUndo(
      label: label,
      revert: revert,
      reapply: reapply,
    );
  }

  /// 快照型操作：before=操作前；after=当前（操作后）在压栈时捕获，用于重做。
  void _pushSnapshotUndo(String label, Map<String, CustomerContact> before) {
    if (before.isEmpty) return;
    final List<CustomerContact> present = <CustomerContact>[];
    final List<String> deleted = <String>[];
    for (final String uid in before.keys) {
      final CustomerContact? rec = _server.recordOf(uid);
      if (rec == null || rec.deletedAt != null) {
        deleted.add(uid);
      } else {
        present.add(rec);
      }
    }
    _pushUndo(
      label,
      () => _revertSnapshot(before),
      reapply: () async {
        final DateTime now = DateTime.now();
        final List<CustomerContact> upserts = <CustomerContact>[
          for (final CustomerContact rec in present)
            _rebuild(
              rec,
              version: (_server.recordOf(rec.uid)?.version ?? 0) + 1,
              at: now,
            ),
        ];
        if (upserts.isNotEmpty) await _server.upsertMany(upserts);
        for (final String uid in deleted) {
          await _server.delete(uid);
        }
        if (mounted) setState(() {});
      },
    );
  }

  Future<void> _handleRedo() async {
    if (!_tableController.canRedo) {
      _toast('没有可重做的操作');
      return;
    }
    final String label = _tableController.nextRedoLabel ?? '下一步';
    final bool done = await _tableController.redoAsync();
    if (!done) {
      _toast('没有可重做的操作');
      return;
    }
    _toast('已重做：$label');
  }

  /// 回收站对话框若还开着，让它重新读一次软删除列表。
  void _refreshTrashDialog() {
    final StateSetter? refresh = _trashDialogRefresh;
    if (refresh != null) refresh(() {});
  }

  /// 从剪贴板粘贴 Excel / 在线表格的一整块内容（制表符分隔）。
  ///
  /// 列顺序：姓名 / 电话1 / 电话2 / 类型 / 标签 / 备注 / 联系时间 / 间隔(天)；
  /// 同电话的已有记录按更新处理，电话为空的行跳过。
  Future<void> _handlePasteRows() async {
    if (_starting) return;
    final ClipboardData? data = await Clipboard.getData(Clipboard.kTextPlain);
    final List<List<String>> rows = TsvPaste.parse(data?.text ?? '');
    if (rows.isEmpty) {
      _toast('剪贴板没有可粘贴的表格内容，请先在 Excel 里复制一块区域');
      return;
    }
    final TsvPasteResult result = TsvPaste.toContacts(
      rows,
      existing: _server.records,
      now: DateTime.now(),
    );
    if (result.contacts.isEmpty) {
      _toast('这 ${rows.length} 行都缺少电话，未写入');
      return;
    }
    await _flushPendingEdits();
    await _server.upsertMany(result.contacts);
    if (mounted) setState(() {});
    final String skipped = result.skipped > 0
        ? '，跳过 ${result.skipped} 条（无电话）'
        : '';
    _toast('粘贴完成：新增 ${result.added} 条，更新 ${result.updated} 条$skipped');
  }

  /// 当前页记录（未勾选时的复制 / 剪切来源）。
  List<CustomerContact> _currentPageRecords() {
    return _pageRows(_cachedVisibleContacts());
  }

  /// 复制 / 剪切：有勾选用勾选行，否则用当前页；剪切额外删除勾选行。
  Future<void> _copyRows({required bool cut}) async {
    final List<CustomerContact> checked = _tableController.checkedContacts(
      _displayRecords,
    );
    final List<CustomerContact> source = checked.isEmpty
        ? _currentPageRecords()
        : checked;
    if (source.isEmpty) {
      _toast('没有可复制的记录');
      return;
    }
    await Clipboard.setData(ClipboardData(text: TsvPaste.toTsv(source)));
    if (!cut) {
      _toast('已复制 ${source.length} 行到剪贴板');
      return;
    }
    if (checked.isEmpty) {
      _toast('已复制 ${source.length} 行；未勾选，未删除');
      return;
    }
    await _handleDeleteSelected();
  }

  void _handleCopyRows() {
    unawaited(_copyRows(cut: false));
  }

  void _handleCutRows() {
    unawaited(_copyRows(cut: true));
  }

  /// 批量移动到其它页签：勾选行改 tag（版本 +1），并写入撤销快照。
  Future<void> _moveCheckedToTag(String target) async {
    if (target == _activeTag) return;
    final List<CustomerContact> selected = _tableController.checkedContacts(
      _displayRecords,
    );
    if (selected.isEmpty) {
      _toast('请先勾选要移动的客户');
      return;
    }
    await _flushPendingEdits();
    final DateTime now = DateTime.now();
    final Map<String, CustomerContact> before = <String, CustomerContact>{
      for (final CustomerContact contact in selected)
        contact.uid: _server.recordOf(contact.uid) ?? contact,
    };
    await _server.upsertMany(
      selected
          .map(
            (CustomerContact contact) => contact.copyWith(
              tag: target,
              version: contact.version + 1,
              updatedAt: now,
            ),
          )
          .toList(),
    );
    _tableController.clearChecked();
    if (mounted) setState(() {});
    _pushSnapshotUndo('批量移动', before);
    _toast('已把 ${selected.length} 位客户移动到「$target」');
  }

  /// 「批量移动到」下拉菜单：列出除当前页签外的目标。
  Widget _buildMoveMenu(List<String> tags) {
    final List<String> targets = tags
        .where((String tag) => tag != _activeTag)
        .toList(growable: false);
    return PopupMenuButton<String>(
      tooltip: '批量移动到其它页签',
      enabled: !_starting && targets.isNotEmpty,
      onSelected: (String tag) => unawaited(_moveCheckedToTag(tag)),
      itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
        for (final String tag in targets)
          PopupMenuItem<String>(value: tag, child: Text('移动到「$tag」')),
      ],
      child: Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          border: Border.all(color: const Color(0xFFD0D5DD)),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(Icons.drive_file_move_outline, size: 18),
            const SizedBox(width: 6),
            const Text('批量移动到'),
            const Icon(Icons.arrow_drop_down, size: 18),
          ],
        ),
      ),
    );
  }

  Future<void> _handleDeleteSelected() async {
    final List<CustomerContact> selected = _tableController.checkedContacts(
      _server.records,
    );
    if (selected.isEmpty) {
      _toast('请先勾选要删除的行');
      return;
    }
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('删除选中客户'),
        content: Text('确认删除选中的 ${selected.length} 位客户？会写入删除标记并参与同步。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _flushPendingEdits();
    // 删除前的完整快照：撤销时按 UID 写回，版本号在回退时再抬高。
    final Map<String, CustomerContact> before = <String, CustomerContact>{
      for (final CustomerContact contact in selected)
        contact.uid: _server.recordOf(contact.uid) ?? contact,
    };
    for (final CustomerContact contact in selected) {
      await _server.delete(contact.uid);
    }
    _tableController.removeUids(
      selected.map((CustomerContact contact) => contact.uid),
    );
    if (mounted) setState(() {});
    _pushSnapshotUndo('删除客户', before);
    _toast('已删除 ${selected.length} 位客户');
  }

  /// 回收站：查看软删除记录并逐条恢复。
  Future<void> _openRecycleBin() async {
    if (_starting) return;
    await _flushPendingEdits();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => StatefulBuilder(
        builder: (BuildContext ctx, StateSetter setDialogState) {
          _trashDialogRefresh = setDialogState;
          final List<CustomerContact> deleted = _server.deletedRecords;
          return AlertDialog(
            title: Text('回收站（${deleted.length} 条）'),
            content: SizedBox(
              width: 520,
              height: 360,
              child: deleted.isEmpty
                  ? const Center(child: Text('回收站是空的'))
                  : ListView.separated(
                      itemCount: deleted.length,
                      separatorBuilder: (BuildContext _, int _) =>
                          const Divider(height: 1),
                      itemBuilder: (BuildContext itemCtx, int index) {
                        final CustomerContact contact = deleted[index];
                        final String name = contact.name.trim();
                        final String label = name.isEmpty
                            ? contact.phone
                            : '$name（${contact.phone}）';
                        final String subtitle =
                            '删除于 ${_formatDeletedAt(contact.deletedAt ?? contact.updatedAt)}'
                            ' · ${contact.tag}';
                        return ListTile(
                          dense: true,
                          title: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: TextButton(
                            onPressed: () =>
                                _restoreFromTrash(contact, setDialogState),
                            child: const Text('恢复'),
                          ),
                        );
                      },
                    ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('关闭'),
              ),
            ],
          );
        },
      ),
    );
    _trashDialogRefresh = null;
    if (mounted) setState(() {});
  }

  /// 恢复一条记录：清删除标记、版本 +1，表格行随数据源自动回填。
  ///
  /// 同号已有活跃记录时先提示（多为查重合并后又把重复项恢复了），
  /// 用户确认才继续，避免悄悄产生同号重复。
  Future<void> _restoreFromTrash(
    CustomerContact contact,
    StateSetter setDialogState,
  ) async {
    final CustomerContact? active = ContactDedupe.findActiveByPhone(
      _server.records,
      contact.phone,
    );
    if (active != null) {
      final String activeName = active.name.trim();
      final bool? proceed = await showDialog<bool>(
        context: context,
        builder: (BuildContext ctx) => AlertDialog(
          title: const Text('该号码已有活跃客户'),
          content: Text(
            '「${activeName.isEmpty ? active.phone : activeName}」正在使用 '
            '${active.phone}。\n'
            '继续恢复会出现两条同号记录，可再用「查重合并」处理。',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('继续恢复'),
            ),
          ],
        ),
      );
      if (proceed != true) return;
      if (!mounted) return;
    }
    await _server.restore(contact.uid);
    // 恢复的撤销 = 重新写一条墓碑：版本在回退时按当前值 +1。
    _pushUndo(
      '恢复客户',
      () async {
        final CustomerContact? current = _server.recordOf(contact.uid);
        if (current == null) return;
        await _server.upsertMany(<CustomerContact>[
          _rebuild(
            current,
            version: current.version + 1,
            at: DateTime.now(),
            deleted: true,
          ),
        ]);
        if (mounted) setState(() {});
        _refreshTrashDialog();
      },
      reapply: () async {
        await _server.restore(contact.uid);
        if (mounted) setState(() {});
      },
    );
    if (!mounted) return;
    setDialogState(() {});
    setState(() {});
    final String name = contact.name.trim();
    _toast('已恢复 ${name.isEmpty ? contact.phone : name}');
  }

  /// 按电话查重合并：保留每组最新一条，其余写软删除标记并参与同步。
  Future<void> _handleDedupe() async {
    if (_starting) return;
    final List<DedupeGroup> groups = ContactDedupe.scan(_server.records);
    if (groups.isEmpty) {
      _toast('没有发现重复电话');
      return;
    }
    final int duplicateCount = groups.fold<int>(
      0,
      (int sum, DedupeGroup group) => sum + group.duplicates.length,
    );
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('查重合并'),
        content: Text(
          '发现 ${groups.length} 组重复电话，共 $duplicateCount 条会被合并。\n'
          '每组保留更新时间最新的一条，其余写删除标记并参与同步。',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('合并'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await _flushPendingEdits();
    final DateTime now = DateTime.now();
    // 合并前的快照（含被合并项）：撤销时按原内容写回并抬高版本。
    final Map<String, CustomerContact> before = <String, CustomerContact>{};
    for (final DedupeGroup group in groups) {
      for (final CustomerContact contact in <CustomerContact>[
        group.primary,
        ...group.duplicates,
      ]) {
        before[contact.uid] = _server.recordOf(contact.uid) ?? contact;
      }
    }
    final List<CustomerContact> merged = groups
        .map((DedupeGroup group) => ContactDedupe.merge(group, now: now))
        .toList(growable: false);
    final List<CustomerContact> removed = groups
        .expand(
          (DedupeGroup group) => ContactDedupe.tombstones(group, now: now),
        )
        .toList(growable: false);
    await _server.upsertMany(<CustomerContact>[...merged, ...removed]);
    if (mounted) setState(() {});
    _pushSnapshotUndo('查重合并', before);
    _toast(
      '合并 ${groups.length} 组：保留 ${merged.length} 条，标记删除 ${removed.length} 条',
    );
  }

  Future<void> _openEditor({CustomerContact? existing}) async {
    final CustomerContact? result = await showDialog<CustomerContact>(
      context: context,
      builder: (BuildContext ctx) => _ContactEditorDialog(
        existing: existing,
        initialTag: existing == null ? _activeTag : null,
      ),
    );
    if (result == null) return;
    await _flushPendingEdits();
    await _server.upsert(result);
    if (mounted) setState(() {});
  }

  /// 用系统「打开文件」对话框选 Excel/CSV，解析后走合并引擎落库。
  ///
  /// 解析走 `PcContactImporter`（§16.4.3）：行级容错、电话号码清洗、
  /// X/Y/Z 通话记录、失败行汇总，导入完成时把跳过/补年份等计入提示。
  Future<void> _importTemplate() async {
    final PcXlsxFileGateway gateway =
        widget.fileGateway ?? const FileSelectorPcXlsxFileGateway();
    try {
      final String? path = await gateway.pickOpenXlsxPath();
      if (path == null) return; // 用户取消
      await _flushPendingEdits();
      final Uint8List bytes = await File(path).readAsBytes();
      final PcContactImportResult imported = PcContactImporter.importBytes(
        bytes,
        fileName: path,
      );
      if (imported.contacts.isEmpty) {
        final String skippedNote = imported.skippedCount > 0
            ? '（跳过 ${imported.skippedCount} 行）'
            : '';
        _toast('未从所选文件解析到联系人$skippedNote');
        return;
      }
      final CustomerMergeResult result = await _server.importContacts(
        imported.contacts,
      );
      if (mounted) setState(() {});
      final List<String> extras = <String>[
        if (imported.skippedCount > 0) '跳过 ${imported.skippedCount} 行',
        if (imported.autoFilledYearCount > 0)
          '补年份 ${imported.autoFilledYearCount} 条',
        if (imported.invalidCallLogCount > 0)
          '异常通话 ${imported.invalidCallLogCount} 行',
      ];
      final String extraText = extras.isEmpty ? '' : '；${extras.join('、')}';
      _toast(
        '导入完成：保存 ${result.toSave.length} 条，'
        '本地待推送 ${result.toPush.length} 条$extraText',
      );
    } catch (error) {
      _toast('导入失败：$error');
    }
  }

  /// 用系统「另存为」对话框选路径；默认文件名带日期，用户可改。
  Future<void> _exportTemplate() async {
    final PcXlsxFileGateway gateway =
        widget.fileGateway ?? const FileSelectorPcXlsxFileGateway();
    try {
      final List<CustomerContact> records = _server.records;
      final Uint8List bytes = PcXlsxFixedTemplate.build(
        contacts: records,
        now: DateTime.now(),
      );
      final String? path = await gateway.pickSaveXlsxPath(
        _suggestedExportName(DateTime.now()),
      );
      if (path == null) return; // 用户取消
      final File target = File(path);
      await target.parent.create(recursive: true);
      await target.writeAsBytes(bytes);
      _toast('已导出 ${records.length} 条到：${target.path}');
    } catch (error) {
      _toast('导出失败：$error');
    }
  }

  /// 默认文件名：客户_20261211.xlsx（可在另存为对话框里改）。
  static String _suggestedExportName(DateTime at) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '客户_${at.year}${two(at.month)}${two(at.day)}.xlsx';
  }

  /// 快捷键与操作说明对话框。
  Future<void> _showShortcutsHelp() async {
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('快捷键与操作说明'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                for (final List<String> row in _shortcutRows)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        SizedBox(
                          width: 200,
                          child: Text(
                            row.first,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        Expanded(child: Text(row.last)),
                      ],
                    ),
                  ),
                const SizedBox(height: 12),
                const Text(
                  '粘贴列顺序：姓名 / 电话1 / 电话2 / 类型 / 标签 / 备注 / 联系时间 / 间隔(天)；'
                  '电话相同的行会更新原有记录，缺电话的行跳过。',
                  style: TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<String> tags = _cachedAllTags();
    final String activeTag = tags.contains(_activeTag)
        ? _activeTag
        : tags.first;
    if (_activeTag != activeTag) {
      _activeTag = activeTag;
      _applyTagSort(activeTag);
    }
    final List<CustomerContact> visible = _cachedVisibleContacts();
    final List<CustomerContact> pageRows = _withDraftRow(_pageRows(visible));
    final int pages = _pagesFor(visible.length);
    return Scaffold(
      // 护眼模式只作用于表格数据区（见下方 dataAreaBackground），
      // 页面背景（工具栏/页签/状态栏等）保持主题默认色。
      appBar: AppBar(
        toolbarHeight: 44,
        titleSpacing: 8,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            IconButton(
              tooltip: _searchExpanded ? '收起搜索' : '搜索',
              visualDensity: VisualDensity.compact,
              icon: Icon(
                _searchExpanded ? Icons.search_off : Icons.search,
                size: 20,
              ),
              onPressed: _toggleSearch,
            ),
            IconButton(
              tooltip: 'Hub 设置',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.settings, size: 20),
              onPressed: _openSettings,
            ),
            IconButton(
              tooltip: '立即锁定',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.lock_outline, size: 20),
              onPressed: _lockNow,
            ),
            IconButton(
              tooltip: '快捷键与操作说明',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.help_outline, size: 20),
              onPressed: _showShortcutsHelp,
            ),
            IconButton(
              tooltip: '刷新',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.refresh, size: 20),
              onPressed: () => setState(() {}),
            ),
          ],
        ),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: Text(
                '当前页签：$activeTag',
                style: const TextStyle(fontSize: 12, color: Color(0xFF667085)),
              ),
            ),
          ),
          _buildTopRightStatus(),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (_searchExpanded) ...<Widget>[
              _buildSearchBar(),
              const SizedBox(height: 8),
            ],
            _buildToolbar(context, tags),
            const SizedBox(height: 12),
            Expanded(
              child: _starting
                  ? const Center(child: CircularProgressIndicator())
                  : Stack(
                      children: <Widget>[
                        Positioned.fill(
                          child: ContactTable(
                            rows: pageRows,
                            controller: _tableController,
                            onCellCommit: _applyInlineEdit,
                            onRecordAppend: _appendRecord,
                            onRecordDelete: _deleteRecord,
                            autoEditUid: _autoEditUid,
                            onEditRequested: (CustomerContact contact) =>
                                _openEditor(existing: contact),
                            sortKey: _sortKey,
                            sortAscending: _sortAscending,
                            onSortRequested: _handleSortRequested,
                            showFilterRow: _filterRowVisible,
                            filterValues: _filters,
                            filterResetToken: _filterResetToken,
                            onFilterChanged: _handleFilterChanged,
                            onFilterMenuRequested: _showFilterMenu,
                            columnOrder: _viewState.columnOrder,
                            columnWidths: _viewState.columnWidths,
                            hiddenColumns: _viewState.hiddenColumns.toSet(),
                            dataFontFamily: _viewState.dataFontFamily,
                            dataFontSize: _viewState.dataFontSize,
                            recordsMaxLines: _viewState.recordsMaxLines,
                            showGridBorders: _viewState.showGridBorders,
                            dataAreaBackground: _viewState.eyeCareEnabled
                                ? Color(_viewState.eyeCareColor)
                                : null,
                            onColumnResized: _handleColumnResized,
                            onColumnReordered: _handleColumnReordered,
                            onSelectAllFiltered: _handleSelectAllFiltered,
                            onQuickDial: _handleQuickDial,
                            onRowContextMenu: _showRowContextMenu,
                            onCellContextMenu: _showCellContextMenu,
                            activeRow: _activeRow,
                            activeColKey: _activeColKey,
                            editRequestId: _editRequestId,
                            restoreScrollOffset: _tableScrollRestoreOffset,
                            scrollRestoreToken: _tableScrollRestoreToken,
                            onScrollOffsetChanged: _handleTableScrollOffset,
                            emptyText:
                                _query.trim().isEmpty &&
                                    _filters.isEmpty &&
                                    _filterOps.isEmpty
                                ? '暂无客户'
                                : '没有匹配的客户',
                          ),
                        ),
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 8,
                          child: AnimatedBuilder(
                            animation: _tableController,
                            builder: (BuildContext ctx, Widget? child) {
                              if (_tableController.checkedCount == 0 &&
                                  _quickDialContacts.isEmpty) {
                                return const SizedBox.shrink();
                              }
                              return Center(child: _buildSelectionBar());
                            },
                          ),
                        ),
                      ],
                    ),
            ),
            if (_statusMessage != null)
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 2),
                child: Center(
                  child: Text(
                    _statusMessage!,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: Color(0xFF667085),
                    ),
                  ),
                ),
              ),
            _buildBottomBar(tags, activeTag, visible.length, pages),
          ],
        ),
      ),
    );
  }

  void _toggleSearch() {
    setState(() {
      _searchExpanded = !_searchExpanded;
      if (!_searchExpanded && _query.isNotEmpty) {
        _query = '';
        _resetPageState();
      }
    });
    _viewState = _viewState.copyWith(searchExpanded: _searchExpanded);
    _markViewStateDirty();
  }

  Widget _buildSearchBar() {
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): _toggleSearch,
      },
      child: TextField(
        autofocus: true,
        focusNode: _searchFocus,
        decoration: const InputDecoration(
          isDense: true,
          border: OutlineInputBorder(),
          prefixIcon: Icon(Icons.search),
          hintText: '搜索姓名 / 电话 / 类型 / 备注 / 跟进记录',
        ),
        onChanged: (String value) => setState(() {
          _query = value;
          _resetPageState();
        }),
      ),
    );
  }

  Widget _buildToolbar(BuildContext context, List<String> tags) {
    return Wrap(
      spacing: 4,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        _toolbarGroup(<Widget>[
          FilledButton.icon(
            onPressed: _starting ? null : _handleAddRow,
            icon: const Icon(Icons.add, size: 18),
            label: const Text('新增'),
            style: FilledButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              minimumSize: const Size(0, 34),
            ),
          ),
          _toolbarButton(
            icon: Icons.delete_outline,
            label: '删除选中',
            onPressed: _starting ? null : _handleDeleteSelected,
            danger: true,
          ),
        ]),
        _toolbarDivider(),
        _toolbarGroup(<Widget>[
          _toolbarButton(
            icon: Icons.copy_outlined,
            label: '复制',
            onPressed: _starting ? null : _handleCopyRows,
          ),
          _toolbarButton(
            icon: Icons.content_cut,
            label: '剪切',
            onPressed: _starting ? null : _handleCutRows,
          ),
          _toolbarButton(
            icon: Icons.content_paste,
            label: '粘贴',
            onPressed: _starting ? null : _handlePasteRows,
          ),
          _toolbarButton(
            icon: Icons.cleaning_services_outlined,
            label: '查重合并',
            onPressed: _starting ? null : _handleDedupe,
          ),
        ]),
        _toolbarDivider(),
        _toolbarGroup(<Widget>[
          _toolbarButton(
            icon: Icons.undo,
            label: '撤销',
            onPressed: _starting ? null : _handleUndo,
          ),
          _toolbarButton(
            icon: Icons.restore_from_trash_outlined,
            label: '回收站',
            onPressed: _starting ? null : _openRecycleBin,
          ),
        ]),
        _toolbarDivider(),
        _toolbarGroup(<Widget>[
          _buildMoveMenu(tags),
          _toolbarButton(
            icon: _filterRowVisible
                ? Icons.filter_alt
                : Icons.filter_alt_outlined,
            label: _filterRowVisible ? '隐藏筛选' : '筛选',
            onPressed: _starting ? null : _handleToggleFilterRow,
          ),
          if (_filterRowVisible)
            _toolbarButton(
              icon: Icons.filter_alt_off_outlined,
              label: '清除筛选',
              onPressed: _handleClearFilters,
            ),
          _buildReminderFilterMenu(),
          _toolbarButton(
            icon: Icons.view_column_outlined,
            label: '列设置',
            onPressed: _openColumnSettings,
          ),
        ]),
        _toolbarDivider(),
        _toolbarGroup(<Widget>[
          _toolbarButton(
            icon: Icons.file_upload_outlined,
            label: '导入 Excel',
            onPressed: _importTemplate,
          ),
          _toolbarButton(
            icon: Icons.file_download_outlined,
            label: '导出 Excel',
            onPressed: _exportTemplate,
          ),
        ]),
        _toolbarDivider(),
        _toolbarGroup(<Widget>[
          _toolbarButton(
            icon: _viewState.showGridBorders ? Icons.grid_on : Icons.grid_off,
            label: _viewState.showGridBorders ? '隐藏边框' : '显示边框',
            onPressed: () => _applyUiState(
              _viewState.copyWith(showGridBorders: !_viewState.showGridBorders),
            ),
          ),
          _toolbarButton(
            icon: _viewState.eyeCareEnabled
                ? Icons.visibility
                : Icons.remove_red_eye_outlined,
            label: _viewState.eyeCareEnabled ? '关闭护眼' : '护眼',
            onPressed: () => _applyUiState(
              _viewState.copyWith(eyeCareEnabled: !_viewState.eyeCareEnabled),
            ),
          ),
        ]),
        _toolbarDivider(),
        _toolbarGroup(<Widget>[
          _toolbarButton(
            icon: Icons.devices_outlined,
            label: '设备',
            onPressed: _openDevicePanel,
          ),
          _toolbarButton(
            icon: Icons.phone_in_talk_outlined,
            label: '发送拨号任务',
            onPressed: _starting ? null : () => unawaited(_sendDialTask()),
          ),
          _toolbarButton(
            icon: Icons.pause_circle_outline,
            label: '暂停',
            onPressed: () => _sendControl('pause'),
          ),
          _toolbarButton(
            icon: Icons.play_circle_outline,
            label: '继续',
            onPressed: () => _sendControl('resume'),
          ),
          _toolbarButton(
            icon: Icons.stop_circle_outlined,
            label: '停止',
            danger: true,
            onPressed: () => _sendControl('stop'),
          ),
          _toolbarButton(
            icon: Icons.list_alt_outlined,
            label: '手机批次',
            onPressed: _requestBatches,
          ),
          _toolbarButton(
            icon: Icons.history,
            label: '通话记录',
            onPressed: _openCallLogViewer,
          ),
        ]),
      ],
    );
  }

  /// 发送拨号任务：勾选 / 快捷队列优先；都没有时按当前页签从上往下智能取号。
  Future<void> _sendDialTask() async {
    if (_server.onlineDeviceCount == 0) {
      _toast('没有在线的手机，请先在手机端连接本机');
      return;
    }
    final List<CustomerContact> ordered = _cachedVisibleContacts();
    final List<CustomerContact> checked = _tableController.checkedContacts(
      _displayRecords,
    );
    final List<CustomerContact> queued = _quickDialContacts.values.toList(
      growable: false,
    );
    final bool smartMode = checked.isEmpty && queued.isEmpty;
    final List<CustomerContact> source = checked.isNotEmpty
        ? checked
        : (queued.isNotEmpty ? queued : ordered);
    if (source.isEmpty) {
      _toast('当前页签没有可拨号的客户');
      return;
    }
    await _flushPendingEdits();
    if (!mounted) return;

    final DateTime now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final String defaultBatchName =
        'PC-${now.year}${two(now.month)}${two(now.day)}'
        '-${two(now.hour)}${two(now.minute)}';
    final Map<String, String> labels = <String, String>{
      for (final PcDeviceSession session in _server.devices)
        session.deviceId:
            _server.deviceRegistry.byDeviceId(session.deviceId)?.displayAlias ??
            session.deviceName,
    };
    final SendDialTaskDecision? decision =
        await showDialog<SendDialTaskDecision>(
          context: context,
          builder: (BuildContext ctx) => SendDialTaskDialog(
            devices: _server.devices.toList(growable: false),
            deviceLabels: labels,
            sourceContacts: source,
            smartMode: smartMode,
            initialBatchName: defaultBatchName,
            initialTargetCount: _viewState.dialMaxItems,
            initialAutoStart: _viewState.dialAutoStart,
            initialDeviceIds: _viewState.dialLastDeviceIds,
          ),
        );
    if (decision == null || !mounted) return;
    if (decision.items.isEmpty) {
      _toast('没有可发送的号码');
      return;
    }

    final List<String> deviceIds = decision.deviceIds.toList()..sort();
    final List<List<DialTaskItem>> groups = distributeItems<DialTaskItem>(
      decision.items,
      deviceIds.length,
    );
    final int stamp = now.millisecondsSinceEpoch;
    final List<String> sentDevices = <String>[];
    final List<String> failedDevices = <String>[];
    for (int i = 0; i < deviceIds.length; i++) {
      final List<DialTaskItem> items = groups[i];
      if (items.isEmpty) continue;
      final String deviceId = deviceIds[i];
      final String taskId = 't_${stamp}_$i';
      final bool ok = _server.sendDialTaskTo(
        <String>[deviceId],
        DialTask(
          taskId: taskId,
          batchName: decision.batchName,
          items: items,
          autoStart: decision.autoStart,
        ),
      );
      if (ok) {
        sentDevices.add(deviceId);
        _lastTaskIds[deviceId] = taskId;
      } else {
        failedDevices.add(deviceId);
      }
    }
    if (sentDevices.isEmpty) {
      _toast('发送失败：目标手机已离线');
      return;
    }
    _dialTargetDeviceIds
      ..clear()
      ..addAll(sentDevices);
    _quickDialContacts.clear();
    _viewState = _viewState.copyWith(
      dialMaxItems: decision.targetCount,
      dialAutoStart: decision.autoStart,
      dialLastDeviceIds: deviceIds,
    );
    _markViewStateDirty();
    final String mode = decision.autoStart ? '立即拨号' : '只生成批次';
    _toast(
      '已发送批次「${decision.batchName}」到 ${sentDevices.length} 台手机'
      '（${decision.items.length} 条 · $mode）',
    );
    if (failedDevices.isNotEmpty) {
      _toast('部分手机未送达（离线）：${failedDevices.length} 台');
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('已发送批次「${decision.batchName}」'),
          action: SnackBarAction(
            label: '再发一批',
            onPressed: () {
              if (mounted) unawaited(_sendDialTask());
            },
          ),
        ),
      );
    }
  }

  /// 表头菜单「全选当前筛选结果」：按当前页签从上往下累计有效号码到上限 N。
  void _handleSelectAllFiltered() {
    final int limit = _viewState.dialMaxItems.clamp(1, 999);
    final List<CustomerContact> ordered = _cachedVisibleContacts();
    final List<String> uids = <String>[];
    int numbers = 0;
    for (final CustomerContact contact in ordered) {
      final int count = buildDialPool(<CustomerContact>[
        contact,
      ], maxItems: 3).length;
      if (count == 0) continue;
      uids.add(contact.uid);
      numbers += count;
      if (numbers >= limit) break;
    }
    if (uids.isEmpty) {
      _toast('当前筛选结果没有可拨号的号码');
      return;
    }
    _tableController.setAll(uids, true);
    _toast('已勾选 ${uids.length} 个客户（约 $numbers 个号码，上限 $limit）');
  }

  /// 行右键菜单：复制该行 / 编辑 / 加入拨号队列 / 删除该行。
  Future<void> _showRowContextMenu(
    CustomerContact contact,
    Offset globalPosition,
  ) async {
    final RenderBox overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final String? action = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 1, 1),
        Offset.zero & overlay.size,
      ),
      items: const <PopupMenuEntry<String>>[
        PopupMenuItem<String>(value: 'copy', child: Text('复制该行')),
        PopupMenuItem<String>(value: 'edit', child: Text('编辑')),
        PopupMenuItem<String>(value: 'dial', child: Text('加入拨号队列')),
        PopupMenuDivider(),
        PopupMenuItem<String>(value: 'delete', child: Text('删除该行')),
      ],
    );
    if (action == null || !mounted) return;
    switch (action) {
      case 'copy':
        await Clipboard.setData(
          ClipboardData(text: TsvPaste.toTsv(<CustomerContact>[contact])),
        );
        _toast('已复制该行');
        break;
      case 'edit':
        await _openEditor(existing: contact);
        break;
      case 'dial':
        _handleQuickDial(contact);
        break;
      case 'delete':
        await _flushPendingEdits();
        final CustomerContact before = _server.recordOf(contact.uid) ?? contact;
        await _server.delete(contact.uid);
        _tableController.removeUids(<String>[contact.uid]);
        if (mounted) setState(() {});
        _pushSnapshotUndo('删除客户', <String, CustomerContact>{
          contact.uid: before,
        });
        _toast('已删除：${contact.name}');
        break;
    }
  }

  /// 行 Hover「📞+」：把该客户加入本次拨号队列（不改变表格勾选）。
  void _handleQuickDial(CustomerContact contact) {
    if (_quickDialContacts.containsKey(contact.uid)) {
      _toast('已在拨号队列：${contact.name}');
      return;
    }
    setState(() => _quickDialContacts[contact.uid] = contact);
    _toast('已加入拨号队列：${contact.name}（共 ${_quickDialContacts.length} 个）');
  }

  void _clearSelection() {
    setState(() {
      _tableController.clearChecked();
      _quickDialContacts.clear();
    });
  }

  Widget _buildSelectionBar() {
    return Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(24),
      color: const Color(0xFF1F2937),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              '已选 ${_tableController.checkedCount} 条'
              '${_quickDialContacts.isEmpty ? '' : ' · 队列 ${_quickDialContacts.length}'}',
              style: const TextStyle(color: Colors.white, fontSize: 13),
            ),
            const SizedBox(width: 12),
            TextButton(
              onPressed: () => unawaited(_sendDialTask()),
              child: const Text(
                '发送拨号任务',
                style: TextStyle(color: Color(0xFF7CC4FF)),
              ),
            ),
            TextButton(
              onPressed: _clearSelection,
              child: const Text(
                '清空选择',
                style: TextStyle(color: Color(0xFFD0D5DD)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 远程控制目标：优先最近一次发送任务选中的手机，否则全部在线手机。
  Set<String> _controlTargets() {
    final Set<String> online = _server.onlineDeviceIds;
    final Set<String> selected = _dialTargetDeviceIds
        .where((String id) => online.contains(id))
        .toSet();
    return selected.isEmpty ? online : selected;
  }

  /// 远程控制：暂停 / 继续 / 停止。
  void _sendControl(String action) {
    final Set<String> targets = _controlTargets();
    if (targets.isEmpty) {
      _toast('没有在线的手机');
      return;
    }
    String label = action;
    if (action == 'pause') label = '暂停';
    if (action == 'resume') label = '继续';
    if (action == 'stop') label = '停止';
    bool sent = false;
    for (final String deviceId in targets) {
      final bool ok = _server.sendControlTo(<String>[
        deviceId,
      ], DialControl(taskId: _lastTaskIds[deviceId] ?? '', action: action));
      sent = sent || ok;
    }
    _toast(sent ? '已向 ${targets.length} 台手机发送：$label' : '发送失败：目标手机已离线');
  }

  /// 请求手机回传批次列表，并打开批次面板。
  void _requestBatches() {
    final Set<String> targets = _controlTargets();
    if (targets.isEmpty) {
      _toast('没有在线的手机');
      return;
    }
    _server.requestBatchesFrom(
      targets,
      'r_${DateTime.now().millisecondsSinceEpoch}',
    );
    _openPhoneBatchesDialog(targets);
  }

  void _openPhoneBatchesDialog(Set<String> deviceIds) {
    showDialog<void>(
      context: context,
      builder: (BuildContext ctx) =>
          PhoneBatchesDialog(server: _server, deviceIds: deviceIds),
    );
  }

  void _handleDialAck(
    String deviceId,
    String taskId,
    bool accepted,
    String reason,
  ) {
    if (!mounted) return;
    final String label =
        _server.deviceRegistry.byDeviceId(deviceId)?.displayAlias ?? deviceId;
    if (accepted) {
      _toast('手机「$label」已接受拨号任务');
      return;
    }
    _toast('手机「$label」未接受任务：${reason.isEmpty ? '未知原因' : reason}');
  }

  void _openDevicePanel() {
    showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => DeviceManagementDialog(server: _server),
    );
  }

  /// 只读查看从手机同步过来的通话记录。
  void _openCallLogViewer() {
    showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => CallLogViewerDialog(server: _server),
    );
  }

  /// 工具栏“提醒筛选”下拉：快速只看逾期/今天。
  Widget _buildReminderFilterMenu() {
    const Map<String, String> labels = <String, String>{
      'all': '全部提醒',
      'overdue': '只看逾期',
      'today': '只看今天',
      'overdueToday': '逾期+今天',
    };
    final String current = labels.containsKey(_viewState.reminderFilter)
        ? _viewState.reminderFilter
        : 'all';
    return PopupMenuButton<String>(
      tooltip: '提醒筛选',
      initialValue: current,
      onSelected: _handleReminderFilterChanged,
      itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
        for (final MapEntry<String, String> entry in labels.entries)
          PopupMenuItem<String>(value: entry.key, child: Text(entry.value)),
      ],
      child: Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          border: Border.all(color: const Color(0xFFD0D5DD)),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(Icons.notifications_active_outlined, size: 18),
            const SizedBox(width: 4),
            Text(labels[current] ?? '全部提醒'),
            const Icon(Icons.arrow_drop_down, size: 18),
          ],
        ),
      ),
    );
  }

  void _handleReminderFilterChanged(String value) {
    setState(() {
      _viewState = _viewState.copyWith(reminderFilter: value);
      _resetPageState();
    });
    _markViewStateDirty();
  }

  /// 列设置：勾选需要显示的列（至少保留 1 列）。
  Future<void> _openColumnSettings() async {
    final Set<String> selected = <String>{
      for (final ContactTableColumn c in kContactTableColumns) c.key,
    }..removeAll(_viewState.hiddenColumns);
    final Set<String>? result = await showDialog<Set<String>>(
      context: context,
      builder: (BuildContext ctx) {
        return StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setLocal) {
            return AlertDialog(
              title: const Text('列设置'),
              content: SizedBox(
                width: 420,
                height: 460,
                child: ListView(
                  children: <Widget>[
                    for (final ContactTableColumn c in kContactTableColumns)
                      CheckboxListTile(
                        dense: true,
                        value: selected.contains(c.key),
                        controlAffinity: ListTileControlAffinity.leading,
                        title: Text(c.title),
                        onChanged: (bool? checked) {
                          setLocal(() {
                            if (checked == true) {
                              selected.add(c.key);
                            } else if (selected.length > 1) {
                              selected.remove(c.key);
                            }
                          });
                        },
                      ),
                  ],
                ),
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () => setLocal(() {
                    selected
                      ..clear()
                      ..addAll(
                        kContactTableColumns.map(
                          (ContactTableColumn c) => c.key,
                        ),
                      );
                  }),
                  child: const Text('全选'),
                ),
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(ctx).pop(<String>{...selected}),
                  child: const Text('确定'),
                ),
              ],
            );
          },
        );
      },
    );
    if (result == null || !mounted) return;
    final List<String> hidden = <String>[
      for (final ContactTableColumn c in kContactTableColumns)
        if (!result.contains(c.key)) c.key,
    ];
    _applyUiState(_viewState.copyWith(hiddenColumns: hidden));
  }

  Widget _toolbarGroup(List<Widget> children) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (final Widget child in children)
          Padding(padding: const EdgeInsets.only(right: 4), child: child),
      ],
    );
  }

  Widget _toolbarDivider() {
    return Container(
      width: 1,
      height: 22,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      color: const Color(0xFFDDE1E6),
    );
  }

  Widget _toolbarButton({
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
    bool danger = false,
  }) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 18),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        minimumSize: const Size(0, 34),
        foregroundColor: danger ? Theme.of(context).colorScheme.error : null,
        side: danger
            ? BorderSide(color: Theme.of(context).colorScheme.error)
            : null,
      ),
    );
  }

  Widget _buildBottomBar(
    List<String> tags,
    String activeTag,
    int total,
    int pages,
  ) {
    final int safePages = pages < 1 ? 1 : pages;
    // 标签数量/宽度变化后，下一帧重算左右可用性。
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _updateTagScrollState(),
    );
    return Container(
      height: 42,
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Color(0xFFDDE1E6))),
      ),
      child: Row(
        children: <Widget>[
          // 左侧 WPS 式四向滚动按钮（未溢出/到头尾时自动置灰）。
          _tagNavButton(
            Icons.first_page,
            _tagCanLeft,
            () => _scrollTagsToEdge(true),
          ),
          _tagNavButton(
            Icons.chevron_left,
            _tagCanLeft,
            () => _scrollTagsBy(-200),
          ),
          _tagNavButton(
            Icons.chevron_right,
            _tagCanRight,
            () => _scrollTagsBy(200),
          ),
          _tagNavButton(
            Icons.last_page,
            _tagCanRight,
            () => _scrollTagsToEdge(false),
          ),
          const SizedBox(width: 4),
          // 中间：横向滚动标签区（隐藏原生滚动条，长按拖动可重排）。
          Expanded(
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(
                scrollbars: false,
                dragDevices: const <PointerDeviceKind>{
                  PointerDeviceKind.touch,
                  PointerDeviceKind.mouse,
                  PointerDeviceKind.trackpad,
                  PointerDeviceKind.stylus,
                },
              ),
              child: SingleChildScrollView(
                controller: _tagScroll,
                scrollDirection: Axis.horizontal,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    for (final String tag in tags)
                      _buildDraggableTab(tag, tag == activeTag),
                    IconButton(
                      tooltip: '新建标签页',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.add, size: 18),
                      onPressed: _createTag,
                    ),
                  ],
                ),
              ),
            ),
          ),
          // 右侧：工作表导航浮层入口。
          IconButton(
            tooltip: '工作表导航',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.list, size: 18, color: Color(0xFF667085)),
            onPressed: _showSheetNavPanel,
          ),
          Text(
            '共 $total 条',
            style: const TextStyle(fontSize: 12, color: Color(0xFF475467)),
          ),
          const SizedBox(width: 10),
          DropdownButton<int>(
            value: _pageSize,
            isDense: true,
            underline: const SizedBox.shrink(),
            style: const TextStyle(fontSize: 12, color: Color(0xFF344054)),
            items: const <DropdownMenuItem<int>>[
              DropdownMenuItem<int>(value: 10, child: Text('10/页')),
              DropdownMenuItem<int>(value: 20, child: Text('20/页')),
              DropdownMenuItem<int>(value: 50, child: Text('50/页')),
              DropdownMenuItem<int>(value: 100, child: Text('100/页')),
              DropdownMenuItem<int>(value: 0, child: Text('全部')),
            ],
            onChanged: (int? value) {
              if (value == null) return;
              setState(() {
                _pageSize = value;
                _resetPageState();
              });
              _viewState = _viewState.copyWith(pageSize: value);
              _markViewStateDirty();
            },
          ),
          const SizedBox(width: 6),
          _pagerIcon(
            Icons.chevron_left,
            _page > 0 ? () => _setPage(_page - 1) : null,
          ),
          Text(
            '${_page + 1}/$safePages',
            style: const TextStyle(fontSize: 12, color: Color(0xFF344054)),
          ),
          _pagerIcon(
            Icons.chevron_right,
            _page < safePages - 1 ? () => _setPage(_page + 1) : null,
          ),
          const SizedBox(width: 8),
        ],
      ),
    );
  }

  Widget _pagerIcon(IconData icon, VoidCallback? onTap) {
    return InkWell(
      onTap: onTap,
      child: SizedBox(
        width: 28,
        height: 28,
        child: Icon(
          icon,
          size: 18,
          color: onTap == null
              ? const Color(0xFFB8C0CC)
              : const Color(0xFF344054),
        ),
      ),
    );
  }

  Widget _buildTagTab(String tag, bool active) {
    final int count = _tagCount(tag);
    final bool closable = tag != '客户' && count == 0;
    return GestureDetector(
      onSecondaryTapDown: (TapDownDetails d) =>
          _showTabContextMenu(tag, d.globalPosition),
      child: InkWell(
        onTap: () => _setActiveTag(tag),
        hoverColor: const Color(0xFFF2F4F7),
        borderRadius: BorderRadius.circular(6),
        child: Container(
          margin: const EdgeInsets.only(right: 4),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          height: 36,
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: active ? const Color(0xFF175CD3) : Colors.transparent,
                width: active ? 2 : 0,
              ),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                tag,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w400,
                  color: active
                      ? const Color(0xFF175CD3)
                      : const Color(0xFF667085),
                ),
              ),
              if (count > 0)
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Text(
                    '$count',
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF98A2B3),
                    ),
                  ),
                ),
              if (closable)
                InkWell(
                  onTap: () => _closeTag(tag),
                  child: const Padding(
                    padding: EdgeInsets.only(left: 4),
                    child: Icon(
                      Icons.close,
                      size: 13,
                      color: Color(0xFF98A2B3),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// 每个页签包一层拖动/接收，实现 WPS 式拖动排序（「客户」固定第一不可拖）。
  ///
  /// 采用「长按约 150ms 再拖动」：短拖动仍交给外层横向滚动（保留鼠标拖拽滚动），
  /// 按住稍等即进入单页签重排，兼顾滚动与排序两种手势。
  Widget _buildDraggableTab(String tag, bool active) {
    final Widget tab = _buildTagTab(tag, active);
    if (tag == '客户') return tab;
    return MouseRegion(
      cursor: SystemMouseCursors.grab,
      child: LongPressDraggable<String>(
        data: tag,
        axis: Axis.horizontal,
        delay: const Duration(milliseconds: 150),
        feedback: Material(
          color: Colors.transparent,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(6),
              boxShadow: const <BoxShadow>[
                BoxShadow(color: Color(0x22000000), blurRadius: 8),
              ],
            ),
            child: Text(
              tag,
              style: const TextStyle(fontSize: 13, color: Color(0xFF175CD3)),
            ),
          ),
        ),
        childWhenDragging: Opacity(opacity: 0.4, child: tab),
        child: DragTarget<String>(
          onWillAcceptWithDetails: (DragTargetDetails<String> d) =>
              d.data != tag,
          onAcceptWithDetails: (DragTargetDetails<String> d) =>
              _reorderTag(d.data, tag),
          builder: (
            BuildContext ctx,
            List<String?> candidates,
            List<dynamic> rejected,
          ) => tab,
        ),
      ),
    );
  }

  /// 左侧四向导航小按钮。
  Widget _tagNavButton(IconData icon, bool enabled, VoidCallback onTap) {
    return InkWell(
      onTap: enabled ? onTap : null,
      child: SizedBox(
        width: 26,
        height: 36,
        child: Icon(
          icon,
          size: 18,
          color: enabled ? const Color(0xFF667085) : const Color(0xFFC0C4CC),
        ),
      ),
    );
  }

  /// 根据当前滚动偏移更新左右按钮可用性。
  void _updateTagScrollState() {
    if (!mounted) return;
    bool canLeft = false;
    bool canRight = false;
    if (_tagScroll.hasClients) {
      canLeft = _tagScroll.offset > 0.5;
      canRight = _tagScroll.offset < _tagScroll.position.maxScrollExtent - 0.5;
    }
    if (canLeft != _tagCanLeft || canRight != _tagCanRight) {
      setState(() {
        _tagCanLeft = canLeft;
        _tagCanRight = canRight;
      });
    }
  }

  void _scrollTagsBy(double dx) {
    if (!_tagScroll.hasClients) return;
    final double target = (_tagScroll.offset + dx).clamp(
      0.0,
      _tagScroll.position.maxScrollExtent,
    );
    _tagScroll.animateTo(
      target,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
  }

  void _scrollTagsToEdge(bool isStart) {
    if (!_tagScroll.hasClients) return;
    final double target = isStart ? 0.0 : _tagScroll.position.maxScrollExtent;
    _tagScroll.animateTo(
      target,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOut,
    );
  }

  void _persistActiveTag() {
    _viewState = _viewState.copyWith(activeTag: _activeTag);
    _markViewStateDirty();
  }

  /// 页签右键菜单：重命名 / 删除工作表 / 定位到该表。
  Future<void> _showTabContextMenu(String tag, Offset globalPosition) async {
    final bool canDelete = tag != '客户' && _tagCount(tag) == 0;
    final RelativeRect position = RelativeRect.fromLTRB(
      globalPosition.dx,
      globalPosition.dy,
      globalPosition.dx,
      globalPosition.dy,
    );
    final String? action = await showMenu<String>(
      context: context,
      position: position,
      items: <PopupMenuEntry<String>>[
        const PopupMenuItem<String>(value: 'rename', child: Text('重命名')),
        PopupMenuItem<String>(
          value: 'delete',
          enabled: canDelete,
          child: Text(
            canDelete ? '删除工作表' : '删除工作表（默认/非空不可删）',
            style: TextStyle(color: canDelete ? null : const Color(0xFFB8C0CC)),
          ),
        ),
        const PopupMenuItem<String>(value: 'locate', child: Text('定位到该表')),
      ],
    );
    if (action == null || !mounted) return;
    switch (action) {
      case 'rename':
        await _renameTag(tag);
      case 'delete':
        if (canDelete) _closeTag(tag);
      case 'locate':
        _setActiveTag(tag);
    }
  }

  /// 工作表导航浮层：竖排滚动列表，高亮当前，点击切换并关闭。
  Future<void> _showSheetNavPanel() async {
    final List<String> tags = _allTags();
    final String? picked = await showDialog<String>(
      context: context,
      builder: (BuildContext ctx) {
        return Dialog(
          alignment: Alignment.bottomLeft,
          insetPadding: const EdgeInsets.only(left: 16, right: 16, bottom: 56),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 280, maxHeight: 360),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text(
                    '工作表导航',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: <Widget>[
                      for (final String tag in tags)
                        ListTile(
                          dense: true,
                          selected: tag == _activeTag,
                          selectedTileColor: const Color(0xFFEEF3FA),
                          leading: Icon(
                            tag == _activeTag
                                ? Icons.check_circle
                                : Icons.article_outlined,
                            size: 18,
                            color: tag == _activeTag
                                ? const Color(0xFF175CD3)
                                : const Color(0xFF667085),
                          ),
                          title: Text(
                            tag,
                            style: TextStyle(
                              fontWeight: tag == _activeTag
                                  ? FontWeight.w700
                                  : FontWeight.w400,
                              color: tag == _activeTag
                                  ? const Color(0xFF175CD3)
                                  : const Color(0xFF344054),
                            ),
                          ),
                          trailing: Text(
                            '${_tagCount(tag)}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF98A2B3),
                            ),
                          ),
                          onTap: () => Navigator.of(ctx).pop(tag),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (picked != null && mounted) _setActiveTag(picked);
  }

  Future<void> _createTag() async {
    final String? input = await _promptTagName('新建标签页', '');
    if (input == null) return;
    final String name = input.trim();
    if (name.isEmpty) return;
    if (_allTags().contains(name)) {
      _toast('标签「$name」已存在');
      return;
    }
    setState(() {
      _extraTags.add(name);
      if (!_tagOrder.contains(name)) _tagOrder.add(name);
      _activeTag = name;
      _applyTagSort(name);
      _resetPageState();
    });
    _persistActiveTag();
    _persistTagOrder();
  }

  Future<void> _renameTag(String oldTag) async {
    final String? input = await _promptTagName('重命名标签页', oldTag);
    if (input == null) return;
    final String name = input.trim();
    if (name.isEmpty || name == oldTag) return;
    if (_allTags().contains(name)) {
      _toast('标签「$name」已存在');
      return;
    }
    await _flushPendingEdits();
    final List<CustomerContact> affected = _server.records
        .where((CustomerContact contact) => contactTagOf(contact) == oldTag)
        .toList();
    final DateTime now = DateTime.now();
    await _server.upsertMany(
      affected
          .map(
            (CustomerContact contact) => contact.copyWith(
              tag: name,
              version: contact.version + 1,
              updatedAt: now,
            ),
          )
          .toList(),
    );
    if (!mounted) return;
    setState(() {
      _extraTags.remove(oldTag);
      if (affected.isEmpty) _extraTags.add(name);
      final int oi = _tagOrder.indexOf(oldTag);
      if (oi >= 0) {
        _tagOrder[oi] = name;
      } else if (!_tagOrder.contains(name)) {
        _tagOrder.add(name);
      }
      // 重命名把该页原有排序带到新名称；切到新名称时恢复它。
      final _TagSort? carriedSort = _tagSorts.remove(oldTag);
      if (carriedSort != null) _tagSorts[name] = carriedSort;
      _activeTag = name;
      _applyTagSort(name);
      _resetPageState();
    });
    _persistActiveTag();
    _persistTagOrder();
    _toast('已重命名标签页：$oldTag → $name');
  }

  void _closeTag(String tag) {
    if (tag == '客户') return;
    setState(() {
      _extraTags.remove(tag);
      _tagOrder.remove(tag);
      _tagSorts.remove(tag);
      if (_activeTag == tag) _activeTag = '客户';
      _applyTagSort(_activeTag);
      _resetPageState();
    });
    _persistActiveTag();
    _persistTagOrder();
  }

  Future<String?> _promptTagName(String title, String initial) async {
    final TextEditingController controller = TextEditingController(
      text: initial,
    );
    final String? result = await showDialog<String>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: '标签名',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (String value) => Navigator.of(ctx).pop(value),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }
}

/// 新增/编辑客户对话框；返回填好的 [CustomerContact]，取消时返回 null。
class _ContactEditorDialog extends StatefulWidget {
  const _ContactEditorDialog({this.existing, this.initialTag});

  final CustomerContact? existing;

  /// 新增时默认落到的标签页（当前页签）。
  final String? initialTag;

  @override
  State<_ContactEditorDialog> createState() => _ContactEditorDialogState();
}

class _ContactEditorDialogState extends State<_ContactEditorDialog> {
  static const List<String> _types = <String>['A', 'B', 'C', 'D', 'E'];

  /// 电话允许数字、前导 +、短横、括号与空格，长度 5–20。
  static final RegExp _phonePattern = RegExp(r'^[+0-9][0-9+\-() ]{4,19}$');

  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _phone2;
  late final TextEditingController _phone3;
  late final TextEditingController _tag;
  late final TextEditingController _remark;
  late final List<_RecordDraft> _records1;
  late final List<_RecordDraft> _records2;
  late final List<_RecordDraft> _records3;
  late String _type;
  int _recordSourceIndex = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    final CustomerContact? e = widget.existing;
    _name = TextEditingController(text: e?.name ?? '');
    _phone = TextEditingController(text: e?.phone ?? '');
    _phone2 = TextEditingController(text: e?.phone2 ?? '');
    final String defaultTag = (e?.tag ?? '').trim().isNotEmpty
        ? e!.tag
        : ((widget.initialTag ?? '').trim().isNotEmpty
              ? widget.initialTag!.trim()
              : '客户');
    _tag = TextEditingController(text: defaultTag);
    _remark = TextEditingController(text: '${e?.note['remark'] ?? ''}');
    _phone3 = TextEditingController(text: '${e?.note['phone3'] ?? ''}');
    _records1 = _draftsFrom(e?.note['records']);
    _records2 = _draftsFrom(e?.note['records2']);
    _records3 = _draftsFrom(e?.note['records3']);
    final String t = '${e?.note['type'] ?? ''}';
    _type = _types.contains(t) ? t : 'A';
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _phone2.dispose();
    _tag.dispose();
    _remark.dispose();
    _phone3.dispose();
    for (final _RecordDraft item in <_RecordDraft>[
      ..._records1,
      ..._records2,
      ..._records3,
    ]) {
      item.controller.dispose();
      item.focusNode.dispose();
    }
    super.dispose();
  }

  void _submit() {
    final String phone = _phone.text.trim();
    if (phone.isEmpty) {
      setState(() => _error = '电话1不能为空');
      return;
    }
    if (!_phonePattern.hasMatch(phone)) {
      setState(() => _error = '电话1只能含数字、+、-、括号和空格，5–20 位');
      return;
    }
    final CustomerContact? e = widget.existing;
    final DateTime now = DateTime.now();
    final String uid = e?.uid ?? ContactUid.generate();
    final int version = (e?.version ?? 0) + 1;
    final Map<String, dynamic> note = <String, dynamic>{
      ...?e?.note,
      'uid': uid,
      'type': _type,
      'remark': _remark.text.trim(),
    };
    final String phone3 = _phone3.text.trim();
    if (phone3.isEmpty) {
      note.remove('phone3');
    } else {
      note['phone3'] = phone3;
    }
    _putRecords(note, 'records', _records1);
    _putRecords(note, 'records2', _records2);
    _putRecords(note, 'records3', _records3);
    final String phone2 = _phone2.text.trim();
    final String name = _name.text.trim();
    final String tag = _tag.text.trim();
    final CustomerContact contact = CustomerContact(
      uid: uid,
      name: name.isEmpty ? phone : name,
      phone: phone,
      phone2: phone2.isEmpty ? null : phone2,
      tag: tag.isEmpty ? '客户' : tag,
      rating: e?.rating ?? 1,
      createdAt: e?.createdAt ?? now,
      note: note,
      version: version,
      updatedAt: now,
    );
    Navigator.of(context).pop(contact);
  }

  /// 把 note 里的记录还原成可编辑草稿；界面按时间倒序展示。
  List<_RecordDraft> _draftsFrom(Object? raw) {
    final List<Map<String, dynamic>> items = ContactGridAdapter.recordItems(
      raw,
    );
    final List<_RecordDraft> drafts = <_RecordDraft>[];
    for (int i = 0; i < items.length; i++) {
      final Map<String, dynamic> item = items[i];
      drafts.add(
        _RecordDraft(
          at:
              ContactGridAdapter.parseDate('${item['at'] ?? ''}') ??
              DateTime.now(),
          text: '${item['text'] ?? ''}',
          sourceIndex: _recordSourceIndex++,
        ),
      );
    }
    drafts.sort(_compareRecordDraftsDescending);
    return drafts;
  }

  static int _compareRecordDraftsDescending(_RecordDraft a, _RecordDraft b) {
    final int byTime = b.at.compareTo(a.at);
    if (byTime != 0) return byTime;
    return b.sourceIndex.compareTo(a.sourceIndex);
  }

  static int _compareRecordDraftsAscending(_RecordDraft a, _RecordDraft b) {
    final int byTime = a.at.compareTo(b.at);
    if (byTime != 0) return byTime;
    return a.sourceIndex.compareTo(b.sourceIndex);
  }

  /// 把草稿写回 note：空内容丢弃，全空时删除该键；保存统一按时间正序。
  static void _putRecords(
    Map<String, dynamic> note,
    String key,
    List<_RecordDraft> items,
  ) {
    final List<_RecordDraft> ordered = List<_RecordDraft>.of(items)
      ..sort(_compareRecordDraftsAscending);
    final List<Map<String, dynamic>> json = <Map<String, dynamic>>[];
    for (final _RecordDraft item in ordered) {
      final String text = item.controller.text.trim();
      if (text.isEmpty) continue;
      json.add(<String, dynamic>{
        'at': item.at.toIso8601String(),
        'text': text,
      });
    }
    if (json.isEmpty) {
      note.remove(key);
    } else {
      note[key] = json;
    }
  }

  /// 一组跟进记录编辑器：逐条输入内容，可增删。
  Widget _buildRecordsField({
    required String label,
    required List<_RecordDraft> items,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
            const Spacer(),
            TextButton.icon(
              onPressed: () {
                final _RecordDraft row = _RecordDraft(
                  at: DateTime.now(),
                  text: '',
                  sourceIndex: _recordSourceIndex++,
                );
                setState(() => items.insert(0, row));
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) row.focusNode.requestFocus();
                });
              },
              icon: const Icon(Icons.add, size: 16),
              label: const Text('添加'),
            ),
          ],
        ),
        if (items.isEmpty)
          const Padding(
            padding: EdgeInsets.only(left: 4, bottom: 6),
            child: Text('暂无记录', style: TextStyle(color: Colors.grey)),
          ),
        for (int i = 0; i < items.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                SizedBox(
                  width: 92,
                  child: Text(
                    ContactGridAdapter.formatDate(items[i].at),
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ),
                Expanded(
                  child: TextField(
                    controller: items[i].controller,
                    focusNode: items[i].focusNode,
                    decoration: const InputDecoration(
                      isDense: true,
                      hintText: '跟进内容',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '删除',
                  onPressed: () => setState(() {
                    final _RecordDraft removed = items.removeAt(i);
                    removed.controller.dispose();
                    removed.focusNode.dispose();
                  }),
                  icon: const Icon(Icons.delete_outline, size: 18),
                ),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null ? '新增客户' : '编辑客户'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              TextField(
                controller: _name,
                autofocus: widget.existing == null,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: '姓名 / 楼盘房号'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _phone,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: '电话1（必填）'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _phone2,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: '电话2（可选）'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _phone3,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: '电话3（可选）'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _tag,
                decoration: const InputDecoration(labelText: '标签'),
              ),
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  const Text('客户类型：'),
                  const SizedBox(width: 12),
                  DropdownButton<String>(
                    value: _type,
                    items: _types
                        .map(
                          (String t) => DropdownMenuItem<String>(
                            value: t,
                            child: Text(t),
                          ),
                        )
                        .toList(),
                    onChanged: (String? value) {
                      if (value != null) setState(() => _type = value);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _remark,
                maxLines: 2,
                decoration: const InputDecoration(labelText: '备注'),
              ),
              const Divider(height: 20),
              _buildRecordsField(label: '电话1跟进记录', items: _records1),
              const SizedBox(height: 8),
              _buildRecordsField(label: '电话2跟进记录', items: _records2),
              const SizedBox(height: 8),
              _buildRecordsField(label: '电话3跟进记录', items: _records3),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _error!,
                    style: const TextStyle(color: Colors.red),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('保存')),
      ],
    );
  }
}

/// 跟进记录的编辑草稿（弹窗内用）。
class _RecordDraft {
  _RecordDraft({
    required this.at,
    required String text,
    required this.sourceIndex,
  }) : controller = TextEditingController(text: text),
       focusNode = FocusNode();

  DateTime at;
  final int sourceIndex;
  final TextEditingController controller;
  final FocusNode focusNode;
}

/// 等待 UI 处理的首次连接授权请求。
class _PendingAuthorization {
  _PendingAuthorization({required this.request, required this.completer});

  final PcHubAuthorizationRequest request;
  final Completer<bool> completer;
}

/// 单个标签页的排序状态：排序键为 null 表示默认顺序（下次联系升序）。
class _TagSort {
  const _TagSort(this.key, this.ascending);

  final String? key;
  final bool ascending;
}
