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
    this.hiddenColumns = const <String>[],
    this.reminderFilter = 'all',
    this.dataFontFamily = '',
    this.dataFontSize = 12.5,
    this.uiScale = 1.0,
    this.customFontPath,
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
    List<String>? hiddenColumns,
    String? reminderFilter,
    String? dataFontFamily,
    double? dataFontSize,
    double? uiScale,
    String? customFontPath,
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
      hiddenColumns: hiddenColumns ?? this.hiddenColumns,
      reminderFilter: reminderFilter ?? this.reminderFilter,
      dataFontFamily: dataFontFamily ?? this.dataFontFamily,
      dataFontSize: dataFontSize ?? this.dataFontSize,
      uiScale: uiScale ?? this.uiScale,
      customFontPath: customFontPath ?? this.customFontPath,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'version': 4,
      'columnWidths': columnWidths,
      'columnOrder': columnOrder,
      'sortKeys': sortKeys,
      'showFilterRow': showFilterRow,
      'searchExpanded': searchExpanded,
      'activeTag': activeTag,
      'tagOrder': tagOrder,
      'pageSize': pageSize,
      'hiddenColumns': hiddenColumns,
      'reminderFilter': reminderFilter,
      'dataFontFamily': dataFontFamily,
      'dataFontSize': dataFontSize,
      'uiScale': uiScale,
      'customFontPath': customFontPath,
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
      hiddenColumns: hidden,
      reminderFilter: reminderFilter,
      dataFontFamily: dataFontFamily,
      dataFontSize: dataFontSize,
      uiScale: uiScale,
      customFontPath: customFontPath,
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
        reminderFilter == other.reminderFilter &&
        dataFontFamily == other.dataFontFamily &&
        dataFontSize == other.dataFontSize &&
        uiScale == other.uiScale &&
        customFontPath == other.customFontPath &&
        _mapEquals(columnWidths, other.columnWidths) &&
        _listEquals(columnOrder, other.columnOrder) &&
        _listEquals(sortKeys, other.sortKeys) &&
        _listEquals(hiddenColumns, other.hiddenColumns);
  }

  @override
  int get hashCode => Object.hash(
    showFilterRow,
    searchExpanded,
    activeTag,
    Object.hashAll(tagOrder),
    pageSize,
    reminderFilter,
    dataFontFamily,
    dataFontSize,
    uiScale,
    customFontPath,
    Object.hashAll(columnOrder),
    Object.hashAll(sortKeys),
    Object.hashAll(hiddenColumns),
    Object.hashAll(
      columnWidths.entries.map(
        (MapEntry<String, double> entry) => '${entry.key}=${entry.value}',
      ),
    ),
  );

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
      if (!await file.exists()) return PcHubUiState.empty;
      final dynamic decoded = jsonDecode(await file.readAsString());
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
