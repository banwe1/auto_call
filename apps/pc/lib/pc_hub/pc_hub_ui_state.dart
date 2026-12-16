import 'dart:convert';
import 'dart:io';

/// PC Hub 网格外观状态：列宽、列顺序、排序键与筛选行可见性。
///
/// 与联系人快照分文件存放：这些是纯界面偏好，不参与同步，也不该污染业务数据。
class PcHubUiState {
  const PcHubUiState({
    this.columnWidths = const <String, double>{},
    this.columnOrder = const <String>[],
    this.sortKeys = const <String>[],
    this.showFilterRow = false,
    this.searchExpanded = false,
    this.activeTag = '客户',
    this.tagOrder = const <String>[],
    this.pageSize = 20,
    this.currentPage = 0,
    this.scrollOffset = 0,
    this.hiddenColumns = const <String>[],
    this.reminderFilter = 'all',
    this.dataFontFamily = '',
    this.dataFontSize = 12.5,
    this.uiScale = 1.0,
    this.customFontPath,
    this.showGridBorders = false,
    this.eyeCareEnabled = false,
    this.eyeCareColor = 0xFFC7EDCC,
    this.autoLockMinutes = 5,
    this.recordsMaxLines = 10,
    this.extraTags = const <String>[],
    this.dialMaxItems = 10,
    this.dialAutoStart = true,
    this.dialLastDeviceIds = const <String>[],
  });

  /// 列字段 → 列宽（逻辑像素）。
  final Map<String, double> columnWidths;

  /// 列字段顺序；缺列自动忽略，多出的新列接在末尾。
  final List<String> columnOrder;

  /// 形如 `nextAt:asc` / `updatedAt:desc`，按记录顺序作为多列排序的优先级。
  final List<String> sortKeys;

  /// 是否显示每列下方的筛选行。
  final bool showFilterRow;

  /// 搜索框是否展开（默认隐藏，由标题栏搜索图标切换）。
  final bool searchExpanded;

  /// 当前选中的标签页（Excel 工作表页签）。
  final String activeTag;

  /// 工作表页签的自定义顺序（拖动排序后保存）；未列出的标签接在末尾。
  final List<String> tagOrder;

  /// 每页行数；0 表示「全部」。
  final int pageSize;

  /// 当前页码（从 0 开始）；启动时用于恢复到上次查看位置。
  final int currentPage;

  /// 表格纵向滚动偏移（逻辑像素）；启动时用于恢复到上次查看位置。
  final double scrollOffset;

  /// 被隐藏的数据列 key（复选框列不受影响）。
  final List<String> hiddenColumns;

  /// 提醒快速筛选：all / overdue / today / overdueToday。
  final String reminderFilter;

  /// 表格数据字体名；空串表示系统默认。
  final String dataFontFamily;

  /// 表格数据字号（10–20）。
  final double dataFontSize;

  /// 界面整体缩放（0.5–1.5，1 为原始大小）。
  final double uiScale;

  /// 自定义字体文件绝对路径（ttf/otf），仅本地使用。
  final String? customFontPath;

  /// 是否显示表格网格边框（1px #E0E0E0，接近 Excel）；默认关闭（极简）。
  final bool showGridBorders;

  /// 是否开启护眼模式（页面与表格数据区使用 [eyeCareColor] 背景）。
  final bool eyeCareEnabled;

  /// 护眼背景色（ARGB），默认豆沙绿 #C7EDCC。
  final int eyeCareColor;

  /// 闲置自动锁定分钟数；0 表示永不自动锁定。
  final int autoLockMinutes;

  /// 跟进记录单元格最大显示行数（5/10/15/20/30，默认 10）。
  final int recordsMaxLines;

  /// `+` 新建的空工作表页签（无数据也要在重启后恢复并可见）。
  final List<String> extraTags;

  /// 发送拨号任务默认取号数量（1–999，默认 10）。
  final int dialMaxItems;

  /// 发送拨号任务默认执行方式：true=立即拨号，false=只生成批次。
  final bool dialAutoStart;

  /// 上次发送拨号任务选中的目标手机（deviceId），用于下次默认勾选。
  final List<String> dialLastDeviceIds;

  /// 默认状态（首次启动或状态文件损坏时使用）。
  static const PcHubUiState empty = PcHubUiState();

  PcHubUiState copyWith({
    Map<String, double>? columnWidths,
    List<String>? columnOrder,
    List<String>? sortKeys,
    bool? showFilterRow,
    bool? searchExpanded,
    String? activeTag,
    List<String>? tagOrder,
    int? pageSize,
    int? currentPage,
    double? scrollOffset,
    List<String>? hiddenColumns,
    String? reminderFilter,
    String? dataFontFamily,
    double? dataFontSize,
    double? uiScale,
    String? customFontPath,
    bool? showGridBorders,
    bool? eyeCareEnabled,
    int? eyeCareColor,
    int? autoLockMinutes,
    int? recordsMaxLines,
    List<String>? extraTags,
    int? dialMaxItems,
    bool? dialAutoStart,
    List<String>? dialLastDeviceIds,
  }) {
    return PcHubUiState(
      columnWidths: columnWidths ?? this.columnWidths,
      columnOrder: columnOrder ?? this.columnOrder,
      sortKeys: sortKeys ?? this.sortKeys,
      showFilterRow: showFilterRow ?? this.showFilterRow,
      searchExpanded: searchExpanded ?? this.searchExpanded,
      activeTag: activeTag ?? this.activeTag,
      tagOrder: tagOrder ?? this.tagOrder,
      pageSize: pageSize ?? this.pageSize,
      currentPage: currentPage ?? this.currentPage,
      scrollOffset: scrollOffset ?? this.scrollOffset,
      hiddenColumns: hiddenColumns ?? this.hiddenColumns,
      reminderFilter: reminderFilter ?? this.reminderFilter,
      dataFontFamily: dataFontFamily ?? this.dataFontFamily,
      dataFontSize: dataFontSize ?? this.dataFontSize,
      uiScale: uiScale ?? this.uiScale,
      customFontPath: customFontPath ?? this.customFontPath,
      showGridBorders: showGridBorders ?? this.showGridBorders,
      eyeCareEnabled: eyeCareEnabled ?? this.eyeCareEnabled,
      eyeCareColor: eyeCareColor ?? this.eyeCareColor,
      autoLockMinutes: autoLockMinutes ?? this.autoLockMinutes,
      recordsMaxLines: recordsMaxLines ?? this.recordsMaxLines,
      extraTags: extraTags ?? this.extraTags,
      dialMaxItems: dialMaxItems ?? this.dialMaxItems,
      dialAutoStart: dialAutoStart ?? this.dialAutoStart,
      dialLastDeviceIds: dialLastDeviceIds ?? this.dialLastDeviceIds,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'version': 8,
      'columnWidths': columnWidths,
      'columnOrder': columnOrder,
      'sortKeys': sortKeys,
      'showFilterRow': showFilterRow,
      'searchExpanded': searchExpanded,
      'activeTag': activeTag,
      'tagOrder': tagOrder,
      'pageSize': pageSize,
      'currentPage': currentPage,
      'scrollOffset': scrollOffset,
      'hiddenColumns': hiddenColumns,
      'reminderFilter': reminderFilter,
      'dataFontFamily': dataFontFamily,
      'dataFontSize': dataFontSize,
      'uiScale': uiScale,
      'customFontPath': customFontPath,
      'showGridBorders': showGridBorders,
      'eyeCareEnabled': eyeCareEnabled,
      'eyeCareColor': eyeCareColor,
      'autoLockMinutes': autoLockMinutes,
      'recordsMaxLines': recordsMaxLines,
      'extraTags': extraTags,
      'dialMaxItems': dialMaxItems,
      'dialAutoStart': dialAutoStart,
      'dialLastDeviceIds': dialLastDeviceIds,
    };
  }

  factory PcHubUiState.fromJson(Map<String, dynamic> json) {
    final Map<String, double> widths = <String, double>{};
    final Object? rawWidths = json['columnWidths'];
    if (rawWidths is Map) {
      rawWidths.forEach((Object? key, Object? value) {
        if (key is String && key.isNotEmpty && value is num && value > 0) {
          widths[key] = value.toDouble();
        }
      });
    }

    final List<String> order = <String>[];
    final Object? rawOrder = json['columnOrder'];
    if (rawOrder is List) {
      for (final Object? item in rawOrder) {
        if (item is String && item.isNotEmpty && !order.contains(item)) {
          order.add(item);
        }
      }
    }

    final List<String> tagOrder = <String>[];
    final Object? rawTagOrder = json['tagOrder'];
    if (rawTagOrder is List) {
      for (final Object? item in rawTagOrder) {
        if (item is String && item.isNotEmpty && !tagOrder.contains(item)) {
          tagOrder.add(item);
        }
      }
    }

    final List<String> sortKeys = <String>[];
    final Object? rawSort = json['sortKeys'];
    if (rawSort is List) {
      for (final Object? item in rawSort) {
        if (item is String && item.contains(':')) sortKeys.add(item);
      }
    }

    final int pageSize = switch (json['pageSize']) {
      final num value when value >= 0 && value <= 1000 => value.toInt(),
      _ => 20,
    };

    final int currentPage = switch (json['currentPage']) {
      final num value when value >= 0 && value <= 100000 => value.toInt(),
      _ => 0,
    };

    final double scrollOffset = switch (json['scrollOffset']) {
      final num value when value.isFinite && value >= 0 && value <= 1e9 =>
        value.toDouble(),
      _ => 0,
    };

    final List<String> hidden = <String>[];
    final Object? rawHidden = json['hiddenColumns'];
    if (rawHidden is List) {
      for (final Object? item in rawHidden) {
        if (item is String && item.isNotEmpty && !hidden.contains(item)) {
          hidden.add(item);
        }
      }
    }

    const Set<String> reminderFilters = <String>{
      'all',
      'overdue',
      'today',
      'overdueToday',
    };
    final String reminderFilter =
        json['reminderFilter'] is String &&
            reminderFilters.contains(json['reminderFilter'])
        ? json['reminderFilter'] as String
        : 'all';

    final String dataFontFamily =
        json['dataFontFamily'] is String &&
            (json['dataFontFamily'] as String).trim().isNotEmpty
        ? (json['dataFontFamily'] as String).trim()
        : '';

    final double dataFontSize = switch (json['dataFontSize']) {
      final num value when value >= 8 && value <= 24 => value.toDouble(),
      _ => 12.5,
    };

    final double uiScale = switch (json['uiScale']) {
      final num value when value >= 0.5 && value <= 1.5 => value.toDouble(),
      _ => 1.0,
    };

    final String? customFontPath =
        json['customFontPath'] is String &&
            (json['customFontPath'] as String).trim().isNotEmpty
        ? (json['customFontPath'] as String).trim()
        : null;

    final bool showGridBorders = json['showGridBorders'] == true;
    final bool eyeCareEnabled = json['eyeCareEnabled'] == true;
    final int eyeCareColor = switch (json['eyeCareColor']) {
      final num value when value >= 0 && value <= 0xFFFFFFFF => value.toInt(),
      _ => 0xFFC7EDCC,
    };
    const Set<int> autoLockPresets = <int>{0, 1, 5, 10, 15, 30};
    final int autoLockMinutes = switch (json['autoLockMinutes']) {
      final num value when autoLockPresets.contains(value.toInt()) =>
        value.toInt(),
      _ => 5,
    };
    const Set<int> recordLinePresets = <int>{5, 10, 15, 20, 30};
    final int recordsMaxLines = switch (json['recordsMaxLines']) {
      final num value when recordLinePresets.contains(value.toInt()) =>
        value.toInt(),
      _ => 10,
    };

    final List<String> extraTags = <String>[];
    final Object? rawExtraTags = json['extraTags'];
    if (rawExtraTags is List) {
      for (final Object? item in rawExtraTags) {
        final String tag = item is String ? item.trim() : '';
        if (tag.isNotEmpty && !extraTags.contains(tag)) extraTags.add(tag);
      }
    }

    final int dialMaxItems = switch (json['dialMaxItems']) {
      final num value when value >= 1 && value <= 999 => value.toInt(),
      _ => 10,
    };
    final bool dialAutoStart = json['dialAutoStart'] != false;

    final List<String> dialLastDeviceIds = <String>[];
    final Object? rawDialDevices = json['dialLastDeviceIds'];
    if (rawDialDevices is List) {
      for (final Object? item in rawDialDevices) {
        final String id = item is String ? item.trim() : '';
        if (id.isNotEmpty && !dialLastDeviceIds.contains(id)) {
          dialLastDeviceIds.add(id);
        }
      }
    }

    return PcHubUiState(
      columnWidths: widths,
      columnOrder: order,
      sortKeys: sortKeys,
      showFilterRow: json['showFilterRow'] == true,
      searchExpanded: json['searchExpanded'] == true,
      activeTag:
          json['activeTag'] is String &&
              (json['activeTag'] as String).trim().isNotEmpty
          ? (json['activeTag'] as String).trim()
          : '客户',
      tagOrder: tagOrder,
      pageSize: pageSize,
      currentPage: currentPage,
      scrollOffset: scrollOffset,
      hiddenColumns: hidden,
      reminderFilter: reminderFilter,
      dataFontFamily: dataFontFamily,
      dataFontSize: dataFontSize,
      uiScale: uiScale,
      customFontPath: customFontPath,
      showGridBorders: showGridBorders,
      eyeCareEnabled: eyeCareEnabled,
      eyeCareColor: eyeCareColor,
      autoLockMinutes: autoLockMinutes,
      recordsMaxLines: recordsMaxLines,
      extraTags: extraTags,
      dialMaxItems: dialMaxItems,
      dialAutoStart: dialAutoStart,
      dialLastDeviceIds: dialLastDeviceIds,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! PcHubUiState) return false;
    return showFilterRow == other.showFilterRow &&
        searchExpanded == other.searchExpanded &&
        activeTag == other.activeTag &&
        _listEquals(tagOrder, other.tagOrder) &&
        pageSize == other.pageSize &&
        currentPage == other.currentPage &&
        scrollOffset == other.scrollOffset &&
        reminderFilter == other.reminderFilter &&
        dataFontFamily == other.dataFontFamily &&
        dataFontSize == other.dataFontSize &&
        uiScale == other.uiScale &&
        customFontPath == other.customFontPath &&
        showGridBorders == other.showGridBorders &&
        eyeCareEnabled == other.eyeCareEnabled &&
        eyeCareColor == other.eyeCareColor &&
        autoLockMinutes == other.autoLockMinutes &&
        recordsMaxLines == other.recordsMaxLines &&
        _listEquals(extraTags, other.extraTags) &&
        dialMaxItems == other.dialMaxItems &&
        dialAutoStart == other.dialAutoStart &&
        _listEquals(dialLastDeviceIds, other.dialLastDeviceIds) &&
        _mapEquals(columnWidths, other.columnWidths) &&
        _listEquals(columnOrder, other.columnOrder) &&
        _listEquals(sortKeys, other.sortKeys) &&
        _listEquals(hiddenColumns, other.hiddenColumns);
  }

  @override
  int get hashCode => Object.hashAll(<Object?>[
    showFilterRow,
    searchExpanded,
    activeTag,
    Object.hashAll(tagOrder),
    pageSize,
    currentPage,
    scrollOffset,
    reminderFilter,
    dataFontFamily,
    dataFontSize,
    uiScale,
    customFontPath,
    showGridBorders,
    eyeCareEnabled,
    eyeCareColor,
    autoLockMinutes,
    recordsMaxLines,
    Object.hashAll(extraTags),
    dialMaxItems,
    dialAutoStart,
    Object.hashAll(dialLastDeviceIds),
    Object.hashAll(columnOrder),
    Object.hashAll(sortKeys),
    Object.hashAll(hiddenColumns),
    Object.hashAll(
      columnWidths.entries.map(
        (MapEntry<String, double> entry) => '${entry.key}=${entry.value}',
      ),
    ),
  ]);

  static bool _listEquals(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static bool _mapEquals(Map<String, double> a, Map<String, double> b) {
    if (a.length != b.length) return false;
    for (final MapEntry<String, double> entry in a.entries) {
      if (b[entry.key] != entry.value) return false;
    }
    return true;
  }
}

/// 文件实现：单个 JSON 文件，缺失或损坏时回退 [PcHubUiState.empty]（不阻塞启动）。
class FilePcHubUiStateStorage {
  FilePcHubUiStateStorage.atPath(this.file);

  final File file;

  Future<PcHubUiState> load() async {
    try {
      // 偏好文件很小，同步读取可避免启动阶段多一次异步调度；
      // 不阻塞联系人数据加载。
      if (!file.existsSync()) return PcHubUiState.empty;
      final dynamic decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! Map) return PcHubUiState.empty;
      return PcHubUiState.fromJson(decoded.cast<String, dynamic>());
    } catch (_) {
      // 界面状态只是偏好，读失败按默认值走，不影响联系人数据。
      return PcHubUiState.empty;
    }
  }

  Future<void> save(PcHubUiState state) async {
    await file.parent.create(recursive: true);
    final File temp = File('${file.path}.tmp');
    await temp.writeAsString(
      const JsonEncoder.withIndent('  ').convert(state.toJson()),
      flush: true,
    );
    await temp.rename(file.path);
  }
}
