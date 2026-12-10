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
  });

  /// 列字段 → 列宽（逻辑像素）。
  final Map<String, double> columnWidths;

  /// 列字段顺序；缺列自动忽略，多出的新列接在末尾。
  final List<String> columnOrder;

  /// 形如 `nextAt:asc` / `updatedAt:desc`，按记录顺序作为多列排序的优先级。
  final List<String> sortKeys;

  /// 是否显示每列下方的筛选行。
  final bool showFilterRow;

  /// 默认状态（首次启动或状态文件损坏时使用）。
  static const PcHubUiState empty = PcHubUiState();

  PcHubUiState copyWith({
    Map<String, double>? columnWidths,
    List<String>? columnOrder,
    List<String>? sortKeys,
    bool? showFilterRow,
  }) {
    return PcHubUiState(
      columnWidths: columnWidths ?? this.columnWidths,
      columnOrder: columnOrder ?? this.columnOrder,
      sortKeys: sortKeys ?? this.sortKeys,
      showFilterRow: showFilterRow ?? this.showFilterRow,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'version': 1,
      'columnWidths': columnWidths,
      'columnOrder': columnOrder,
      'sortKeys': sortKeys,
      'showFilterRow': showFilterRow,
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

    final List<String> sortKeys = <String>[];
    final Object? rawSort = json['sortKeys'];
    if (rawSort is List) {
      for (final Object? item in rawSort) {
        if (item is String && item.contains(':')) sortKeys.add(item);
      }
    }

    return PcHubUiState(
      columnWidths: widths,
      columnOrder: order,
      sortKeys: sortKeys,
      showFilterRow: json['showFilterRow'] == true,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! PcHubUiState) return false;
    return showFilterRow == other.showFilterRow &&
        _mapEquals(columnWidths, other.columnWidths) &&
        _listEquals(columnOrder, other.columnOrder) &&
        _listEquals(sortKeys, other.sortKeys);
  }

  @override
  int get hashCode => Object.hash(
    showFilterRow,
    Object.hashAll(columnOrder),
    Object.hashAll(sortKeys),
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
