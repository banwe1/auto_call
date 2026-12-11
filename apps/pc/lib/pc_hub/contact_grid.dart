import 'dart:async';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/contact_grid_adapter.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_ui_state.dart';
import 'package:flutter/material.dart' as fm; // ignore: deprecated_member_use
import 'package:flutter/services.dart'
    show HardwareKeyboard, KeyDownEvent, KeyEvent, LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart' as mui;
import 'package:trina_grid/trina_grid.dart';

/// Excel 风格联系人表格。
///
/// - 行内编辑电话/类型/标签/备注/联系时间/间隔；
/// - 首列勾选框用于批量删除；
/// - 双击已有行打开详细编辑对话框；
/// - 新增行先作为草稿存在，电话有效后才通过 [onContactChanged] 落库。
class ContactGrid extends fm.StatefulWidget {
  const ContactGrid({
    super.key,
    required this.contacts,
    required this.onContactChanged,
    required this.onEditRequested,
    this.showDrafts = true,
    this.initialViewState,
    this.onViewStateChanged,
  });

  final List<CustomerContact> contacts;
  final fm.ValueChanged<CustomerContact> onContactChanged;
  final fm.ValueChanged<CustomerContact> onEditRequested;

  /// 搜索时隐藏草稿行，避免未保存的数据混进结果。
  final bool showDrafts;

  /// 启动时套用的列宽 / 列序 / 排序 / 筛选行状态；变化后重新套用。
  final PcHubUiState? initialViewState;

  /// 排序、列移动、筛选行开关变化时回调，供主页持久化。
  final fm.ValueChanged<PcHubUiState>? onViewStateChanged;

  @override
  ContactGridState createState() => ContactGridState();
}

class ContactGridState extends fm.State<ContactGrid> {
  late final List<TrinaColumn> _columns = ContactGridAdapter.columns();

  /// 允许 Shift / Ctrl + 点表头做多列排序（库默认关闭）。
  static final TrinaGridConfiguration _gridConfiguration =
      TrinaGridConfiguration(
        enableMultiColumnSort: true,
        // 表头菜单 / 筛选 / 排序面板统一中文（trina_grid 内置中文文案）。
        localeText: const TrinaGridLocaleText.china(),
      );
  final List<CustomerContact> _drafts = <CustomerContact>[];
  final Map<String, CustomerContact> _localEdits = <String, CustomerContact>{};
  final Map<TrinaRow, String> _rowUids = <TrinaRow, String>{};

  TrinaGridStateManager? _stateManager;
  bool _applyingDerived = false;

  /// 列宽拖拽没有专用回调，只能监听 stateManager：任何尺寸/排序变化
  /// 都会 notify，去抖后比对上次快照再回传，避免拖一次写一次。
  TrinaGridStateManager? _listenedManager;
  Timer? _viewStateDebounce;
  PcHubUiState? _lastEmittedViewState;

  /// 首次喂给 [TrinaGrid] 的行列表。
  ///
  /// trina_grid 只在 `_initStateManager()` 时读取 `rows`，之后的增删改必须经
  /// `stateManager`，因此这里只缓存初始化结果，重建时不再覆盖。
  List<TrinaRow> _rowsCache = const <TrinaRow>[];

  /// 撤销栈上限；草稿行编辑不入栈（草稿本身还没落库）。
  ///
  /// 栈里同时容纳单元格编辑与主页发起的业务操作（删除 / 恢复 / 查重合并），
  /// 保证 Ctrl+Z 总是按发生顺序回退最近一步。
  static const int _undoLimit = 50;
  final List<_UndoEntry> _undoStack = <_UndoEntry>[];

  /// 是否有可撤销的步骤（工具栏据此提示）。
  bool get canUndo => _undoStack.isNotEmpty;

  /// 下一步撤销的动作名，供工具栏提示；空栈返回 null。
  String? get nextUndoLabel =>
      _undoStack.isEmpty ? null : _undoStack.last.label;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleGlobalKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleGlobalKey);
    _viewStateDebounce?.cancel();
    _listenedManager?.removeListener(_handleManagerNotified);
    _listenedManager = null;
    super.dispose();
  }

  /// Ctrl+Z 兜底：网格内部的焦点节点不一定拿到快捷键，这里直接监听键盘。
  ///
  /// 输入框（单元格编辑器、编辑对话框）自带撤销，这条路径不抢先处理。
  bool _handleGlobalKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (event.logicalKey != LogicalKeyboardKey.keyZ) return false;
    if (!HardwareKeyboard.instance.isControlPressed) return false;
    if (_undoStack.isEmpty) return false;
    final fm.BuildContext? focus =
        fm.FocusManager.instance.primaryFocus?.context;
    if (focus != null &&
        focus.findAncestorStateOfType<fm.EditableTextState>() != null) {
      return false;
    }
    return undo();
  }

  @override
  void didUpdateWidget(ContactGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    final Set<String> persisted = widget.contacts
        .map((CustomerContact contact) => contact.uid)
        .toSet();
    _drafts.removeWhere(
      (CustomerContact draft) => persisted.contains(draft.uid),
    );
    for (final CustomerContact contact in widget.contacts) {
      final CustomerContact? local = _localEdits[contact.uid];
      if (local != null && contact.version >= local.version) {
        _localEdits.remove(contact.uid);
      }
    }
    final PcHubUiState? nextView = widget.initialViewState;
    if (nextView != null && nextView != oldWidget.initialViewState) {
      _applyViewState(nextView);
    }
    _syncRowsFromSource();
  }

  /// 新增一行空白草稿（由主页工具栏调用）。
  ///
  /// 行必须经 `insertRows` 进入网格：trina_grid 只在初始化时读取 `rows`
  /// 参数，仅改本地列表再 `setState` 不会让新行真正出现。
  void addDraftRow() {
    final CustomerContact draft = ContactGridAdapter.newDraft();
    _drafts.insert(0, draft);
    final TrinaGridStateManager? manager = _stateManager;
    if (manager == null) {
      setState(() {});
      return;
    }
    final TrinaRow row = ContactGridAdapter.toRow(draft);
    _rowUids[row] = draft.uid;
    manager.insertRows(0, <TrinaRow>[row]);
  }

  /// 当前勾选的联系人（由主页“删除选中”调用）。
  List<CustomerContact> get checkedContacts {
    final List<TrinaRow> rows =
        _stateManager?.checkedRows ?? const <TrinaRow>[];
    final List<CustomerContact> result = <CustomerContact>[];
    for (final TrinaRow row in rows) {
      final String? uid = _rowUids[row];
      if (uid == null) continue;
      final CustomerContact? contact = _findByUid(uid);
      if (contact == null) continue;
      if (result.any((CustomerContact item) => item.uid == uid)) continue;
      result.add(contact);
    }
    return result;
  }

  /// 删除成功后丢弃对应的草稿与本地覆盖，并把行移出网格。
  void removeDrafts(Iterable<String> uids) {
    final Set<String> targets = uids.toSet();
    _drafts.removeWhere((CustomerContact d) => targets.contains(d.uid));
    for (final String uid in targets) {
      _localEdits.remove(uid);
    }
    final TrinaGridStateManager? manager = _stateManager;
    final List<TrinaRow> rows = <TrinaRow>[];
    _rowUids.forEach((TrinaRow row, String uid) {
      if (targets.contains(uid)) rows.add(row);
    });
    if (manager == null || rows.isEmpty) {
      setState(() {});
      return;
    }
    manager.removeRows(rows);
    for (final TrinaRow row in rows) {
      _rowUids.remove(row);
    }
  }

  /// 显示 / 隐藏列筛选行（每列下方一个筛选控件，由主页工具栏切换）。
  void setShowColumnFilter(bool visible) {
    _stateManager?.setShowColumnFilter(visible);
  }

  /// 当前是否显示列筛选行。
  bool get filterRowVisible => _stateManager?.showColumnFilter ?? false;

  /// 清除所有列筛选条件（筛选行本身保留）。
  void clearColumnFilters() {
    final TrinaGridStateManager? manager = _stateManager;
    if (manager == null) return;
    for (final TrinaColumn column in _columns) {
      manager.removeColumnFilter(column.field);
    }
  }

  /// 采集当前列宽 / 列序 / 排序 / 筛选行状态，供主页持久化。
  PcHubUiState currentViewState() {
    final TrinaGridStateManager? manager = _stateManager;
    final List<TrinaColumn> columns = manager?.columns ?? _columns;
    final List<String> order = <String>[];
    final Map<String, double> widths = <String, double>{};
    final List<String> sortKeys = <String>[];
    for (final TrinaColumn column in columns) {
      order.add(column.field);
      widths[column.field] = column.width;
      if (column.sort == TrinaColumnSort.ascending) {
        sortKeys.add('${column.field}:asc');
      } else if (column.sort == TrinaColumnSort.descending) {
        sortKeys.add('${column.field}:desc');
      }
    }
    return PcHubUiState(
      columnWidths: widths,
      columnOrder: order,
      sortKeys: sortKeys,
      showFilterRow: manager?.showColumnFilter ?? false,
    );
  }

  void _emitViewState() {
    final PcHubUiState next = currentViewState();
    if (next == _lastEmittedViewState) return;
    _lastEmittedViewState = next;
    widget.onViewStateChanged?.call(next);
  }

  /// 接管 stateManager 监听：拖列宽、排序、移动列都会触发 notify。
  void _attachManagerListener(TrinaGridStateManager manager) {
    if (identical(_listenedManager, manager)) return;
    _listenedManager?.removeListener(_handleManagerNotified);
    _listenedManager = manager;
    manager.addListener(_handleManagerNotified);
  }

  void _handleManagerNotified() {
    if (!mounted) return;
    _viewStateDebounce?.cancel();
    _viewStateDebounce = Timer(
      const Duration(milliseconds: 400),
      _emitViewState,
    );
  }

  /// 套用保存的列序、列宽、排序与筛选行状态。
  ///
  /// 列宽必须在首次布局前写入（[TrinaGrid] 的 `onLoaded` 阶段），
  /// 因此主页在拿到保存状态后重新传入 [ContactGrid.initialViewState]。
  void _applyViewState(PcHubUiState state) {
    final TrinaGridStateManager? manager = _stateManager;
    if (manager == null) return;

    final List<String> order = state.columnOrder;
    if (order.isNotEmpty) {
      for (int i = 0; i < order.length; i++) {
        final TrinaColumn? target = _columnOf(order[i]);
        final List<TrinaColumn> current = manager.columns;
        if (target == null || i >= current.length) continue;
        if (identical(current[i], target)) continue;
        manager.moveColumn(column: target, targetColumn: current[i]);
      }
    }

    for (final MapEntry<String, double> entry in state.columnWidths.entries) {
      final TrinaColumn? column = _columnOf(entry.key);
      if (column == null) continue;
      if (column.width == entry.value) continue;
      column.width = entry.value;
    }

    for (int i = 0; i < state.sortKeys.length; i++) {
      final List<String> parts = state.sortKeys[i].split(':');
      final TrinaColumn? column = _columnOf(parts.first);
      if (column == null) continue;
      final bool append = i > 0;
      if (parts.length > 1 && parts.last == 'desc') {
        manager.sortDescending(column, append: append);
      } else {
        manager.sortAscending(column, append: append);
      }
    }

    if (state.showFilterRow != manager.showColumnFilter) {
      manager.setShowColumnFilter(state.showFilterRow);
    }
  }

  TrinaColumn? _columnOf(String field) {
    for (final TrinaColumn column in _columns) {
      if (column.field == field) return column;
    }
    return null;
  }

  @override
  fm.Widget build(fm.BuildContext context) {
    // trina_grid 只在初始化时读取 rows；之后的增删改由 [_syncRowsFromSource]
    // 走 stateManager 完成，因此这里只缓存首次喂给网格的行列表。
    if (_stateManager == null) {
      _rowsCache = _buildInitialRows();
    }

    // 筛选行里的 TextField 需要 flutter 的 MaterialLocalizations；
    // 宿主用的是 material_ui 的 MaterialApp，所以这里补一层本地化桥接。
    return fm.Localizations(
      locale:
          fm.Localizations.maybeLocaleOf(context) ??
          const fm.Locale('zh', 'CN'),
      delegates: const <fm.LocalizationsDelegate<dynamic>>[
        fm.DefaultMaterialLocalizations.delegate,
        fm.DefaultWidgetsLocalizations.delegate,
      ],
      child: fm.Theme(
        data: _gridTheme(context),
        child: fm.Material(
          type: fm.MaterialType.transparency,
          child: TrinaGrid(
            columns: _columns,
            rows: _rowsCache,
            configuration: _gridConfiguration,
            onLoaded: (TrinaGridOnLoadedEvent event) {
              _stateManager = event.stateManager;
              _attachManagerListener(event.stateManager);
              final PcHubUiState? initial = widget.initialViewState;
              if (initial != null) _applyViewState(initial);
            },
            onChanged: _handleChanged,
            onSorted: (TrinaGridOnSortedEvent event) => _emitViewState(),
            onColumnsMoved: (TrinaGridOnColumnsMovedEvent event) =>
                _emitViewState(),
            onRowDoubleTap: _handleRowDoubleTap,
            noRowsWidget: fm.Center(
              child: fm.Text(
                widget.showDrafts ? '暂无客户，点“新增”或“导入模板”开始' : '没有匹配的客户',
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// trina_grid 内部使用 `package:flutter/material.dart`，
  /// PC 应用使用 `material_ui`；这里桥接一套 flutter Material 主题，
  /// 避免网格回退到默认主题。
  fm.ThemeData _gridTheme(fm.BuildContext context) {
    final mui.ThemeData base = mui.Theme.of(context);
    return fm.ThemeData(
      useMaterial3: true,
      visualDensity: fm.VisualDensity.compact,
      colorScheme: fm.ColorScheme.fromSeed(seedColor: base.colorScheme.primary),
    );
  }

  /// 当前应显示的联系人顺序：草稿在前（受 [ContactGrid.showDrafts] 控制），
  /// 其余按 [ContactGrid.contacts] 顺序，未确认的本地编辑优先。
  List<CustomerContact> _displayContacts() {
    final List<CustomerContact> result = <CustomerContact>[];
    final Set<String> draftUids = <String>{};
    if (widget.showDrafts) {
      for (final CustomerContact draft in _drafts) {
        result.add(draft);
        draftUids.add(draft.uid);
      }
    }
    for (final CustomerContact contact in widget.contacts) {
      if (draftUids.contains(contact.uid)) continue;
      final CustomerContact? local = _localEdits[contact.uid];
      result.add(
        local != null && local.version > contact.version ? local : contact,
      );
    }
    return result;
  }

  /// 构造首次喂给网格的行，并建立「行 → UID」映射。
  List<TrinaRow> _buildInitialRows() {
    _rowUids.clear();
    final List<TrinaRow> rows = <TrinaRow>[];
    for (final CustomerContact contact in _displayContacts()) {
      final TrinaRow row = ContactGridAdapter.toRow(contact);
      rows.add(row);
      _rowUids[row] = contact.uid;
    }
    return rows;
  }

  /// 把数据源增量同步进网格。
  ///
  /// 只用 `insertRows` / `removeRows` / `changeCellValue`，避免整体替换行列表
  /// 把排序状态、勾选结果和滚动位置一起冲掉。
  void _syncRowsFromSource() {
    final TrinaGridStateManager? manager = _stateManager;
    if (manager == null) return;
    final List<CustomerContact> desired = _displayContacts();
    final Set<String> desiredUids = desired
        .map((CustomerContact contact) => contact.uid)
        .toSet();

    final Map<String, TrinaRow> byUid = <String, TrinaRow>{};
    final List<TrinaRow> stale = <TrinaRow>[];
    _rowUids.forEach((TrinaRow row, String uid) {
      if (desiredUids.contains(uid)) {
        byUid[uid] = row;
      } else {
        stale.add(row);
      }
    });
    if (stale.isNotEmpty) {
      manager.removeRows(stale);
      for (final TrinaRow row in stale) {
        _rowUids.remove(row);
      }
    }

    for (final CustomerContact contact in desired) {
      final TrinaRow? row = byUid[contact.uid];
      if (row != null) _applyContactCells(row, contact);
    }

    for (int i = 0; i < desired.length; i++) {
      final CustomerContact contact = desired[i];
      if (byUid.containsKey(contact.uid)) continue;
      final TrinaRow row = ContactGridAdapter.toRow(contact);
      _rowUids[row] = contact.uid;
      byUid[contact.uid] = row;
      manager.insertRows(_insertIndexOf(manager, desired, i), <TrinaRow>[row]);
    }

    // 默认顺序由数据源决定（按下次联系升序）；用户点了表头排序后不再干预。
    if (manager.hasSortedColumn) return;
    for (int i = 0; i < desired.length; i++) {
      final List<TrinaRow> current = manager.rows;
      if (i >= current.length) break;
      final String want = desired[i].uid;
      if (_rowUids[current[i]] == want) continue;
      final int from = current.indexWhere(
        (TrinaRow row) => _rowUids[row] == want,
      );
      if (from < 0) continue;
      manager.moveRowsByIndex(<TrinaRow>[current[from]], i);
    }
  }

  /// 新行插入位置：紧贴数据源顺序里下一个已存在的行，找不到就追加到末尾。
  int _insertIndexOf(
    TrinaGridStateManager manager,
    List<CustomerContact> desired,
    int position,
  ) {
    for (int i = position + 1; i < desired.length; i++) {
      final String uid = desired[i].uid;
      final List<TrinaRow> current = manager.rows;
      for (int j = 0; j < current.length; j++) {
        if (_rowUids[current[j]] == uid) return j;
      }
    }
    return manager.rows.length;
  }

  /// 把联系人字段写回已存在的行，只写有差异的单元格。
  void _applyContactCells(TrinaRow row, CustomerContact contact) {
    final Map<String, TrinaCell> source = ContactGridAdapter.toRow(contact)
        .cells;
    for (final MapEntry<String, TrinaCell> entry in source.entries) {
      final TrinaCell? cell = row.cells[entry.key];
      if (cell == null) continue;
      final String value = '${entry.value.value ?? ''}';
      if ('${cell.value ?? ''}' == value) continue;
      _writeCell(cell, value);
    }
  }

  void _handleChanged(TrinaGridOnChangedEvent event) {
    if (_applyingDerived) return;
    final String? uid = _rowUids[event.row];
    if (uid == null) return;
    // 版本号始终以持久化数据为基准 +1，避免连续输入时逐字累加。
    final CustomerContact? base = _findPersisted(uid) ?? _findByUid(uid);
    if (base == null) return;

    final CustomerContact? updated = ContactGridAdapter.contactFromRow(
      row: event.row,
      base: base,
      now: DateTime.now(),
    );
    if (updated == null) return;

    _localEdits[uid] = updated;
    _applyDerivedCells(event.row, updated);

    final bool isDraft = _drafts.any(
      (CustomerContact draft) => draft.uid == uid,
    );
    if (isDraft && updated.phone.trim().isEmpty) return;
    if (!isDraft) {
      _pushUndo(uid: uid, field: event.column.field, oldValue: event.oldValue);
    }
    widget.onContactChanged(updated);
  }

  /// 记录一次可撤销的单元格编辑；同一单元格 1.5 秒内的连续改动合并成一步。
  void _pushUndo({
    required String uid,
    required String field,
    required dynamic oldValue,
  }) {
    final DateTime now = DateTime.now();
    if (_undoStack.isNotEmpty) {
      final _UndoEntry last = _undoStack.last;
      if (last is _CellEdit &&
          last.uid == uid &&
          last.field == field &&
          now.difference(last.at) < const Duration(milliseconds: 1500)) {
        last.at = now;
        return;
      }
    }
    _undoStack.add(
      _CellEdit(uid: uid, field: field, oldValue: oldValue, at: now),
    );
    if (_undoStack.length > _undoLimit) _undoStack.removeAt(0);
  }

  /// 把主页发起的业务操作（删除 / 恢复 / 查重合并）压入同一个撤销栈。
  ///
  /// [revert] 负责把服务端恢复到操作前的状态（一般是一次 `upsertMany`），
  /// 并在完成后自行刷新界面；失败时抛异常表示该步不可撤销，栈会继续回退。
  void pushOperationUndo({
    required String label,
    required Future<void> Function() revert,
  }) {
    _undoStack.add(_OperationUndo(label: label, revert: revert));
    if (_undoStack.length > _undoLimit) _undoStack.removeAt(0);
  }

  /// 撤销最近一步（不等待异步业务操作完成）：键盘兜底用。
  ///
  /// 返回是否发起了撤销；真正的回退由 [undoAsync] 完成。
  bool undo() {
    if (_undoStack.isEmpty) return false;
    unawaited(undoAsync());
    return true;
  }

  /// 撤销最近一步并等待业务操作落库，返回是否真正执行了撤销。
  ///
  /// 单元格编辑沿用旧值回写；业务操作执行主页提供的回退闭包。
  /// 行已删除或闭包失败时跳过该步，继续回退更早的一步。
  Future<bool> undoAsync() async {
    while (_undoStack.isNotEmpty) {
      final _UndoEntry entry = _undoStack.removeLast();
      if (entry is _OperationUndo) {
        try {
          await entry.revert();
          return true;
        } catch (_) {
          continue;
        }
      }
      if (_undoCellEdit(entry as _CellEdit)) return true;
    }
    return false;
  }

  /// 回写单元格旧值并重新持久化；行或基准记录不在时返回 false。
  bool _undoCellEdit(_CellEdit edit) {
    final TrinaRow? row = _rowOfUid(edit.uid);
    if (row == null) return false;
    final TrinaCell? cell = row.cells[edit.field];
    if (cell == null) return false;
    final CustomerContact? base =
        _findPersisted(edit.uid) ?? _findByUid(edit.uid);
    if (base == null) return false;
    _writeCell(cell, '${edit.oldValue ?? ''}');
    final CustomerContact? restored = ContactGridAdapter.contactFromRow(
      row: row,
      base: base,
      now: DateTime.now(),
    );
    if (restored == null) return false;
    _localEdits[edit.uid] = restored;
    _applyDerivedCells(row, restored);
    widget.onContactChanged(restored);
    return true;
  }

  TrinaRow? _rowOfUid(String uid) {
    for (final MapEntry<TrinaRow, String> entry in _rowUids.entries) {
      if (entry.value == uid) return entry.key;
    }
    return null;
  }

  void _handleRowDoubleTap(TrinaGridOnRowDoubleTapEvent event) {
    final String? uid = _rowUids[event.row];
    if (uid == null) return;
    if (_drafts.any((CustomerContact draft) => draft.uid == uid)) return;
    final CustomerContact? contact = _findByUid(uid);
    if (contact == null) return;
    widget.onEditRequested(contact);
  }

  void _applyDerivedCells(TrinaRow row, CustomerContact contact) {
    final DateTime? next = ContactGridAdapter.nextContactAt(contact);
    _setCell(
      row,
      ContactGridFields.nextAt,
      next == null ? '' : ContactGridAdapter.formatDate(next),
    );
    _setCell(
      row,
      ContactGridFields.reminder,
      next == null ? '' : ContactGridAdapter.reminderText(next),
    );
    _setCell(
      row,
      ContactGridFields.updatedAt,
      ContactGridAdapter.formatDate(contact.updatedAt),
    );
  }

  /// 只读派生列即时刷新；不触发 onChanged，避免递归。
  void _setCell(TrinaRow row, String field, String value) {
    final TrinaCell? cell = row.cells[field];
    if (cell == null || cell.value == value) return;
    _writeCell(cell, value);
  }

  /// 改写单元格值但不回调 `onChanged`（派生列刷新与外部同步共用）。
  void _writeCell(TrinaCell cell, String value) {
    final TrinaGridStateManager? manager = _stateManager;
    if (manager == null) {
      cell.value = value;
      return;
    }
    _applyingDerived = true;
    try {
      manager.changeCellValue(
        cell,
        value,
        callOnChangedEvent: false,
        force: true,
      );
    } finally {
      _applyingDerived = false;
    }
  }

  /// 已落库的联系人（不含本地覆盖），用作版本号基准。
  CustomerContact? _findPersisted(String uid) {
    for (final CustomerContact contact in widget.contacts) {
      if (contact.uid == uid) return contact;
    }
    return null;
  }

  CustomerContact? _findByUid(String uid) {
    for (final CustomerContact draft in _drafts) {
      if (draft.uid == uid) return draft;
    }
    final CustomerContact? local = _localEdits[uid];
    if (local != null) return local;
    for (final CustomerContact contact in widget.contacts) {
      if (contact.uid == uid) return contact;
    }
    return null;
  }
}

/// 撤销栈条目基类：只带动作名，供工具栏提示与排查。
abstract class _UndoEntry {
  const _UndoEntry(this.label);

  final String label;
}

/// 一次可撤销的单元格编辑：只记旧值，撤销时写回并重新持久化。
class _CellEdit extends _UndoEntry {
  _CellEdit({
    required this.uid,
    required this.field,
    required this.oldValue,
    required this.at,
  }) : super('单元格编辑');

  final String uid;
  final String field;
  final dynamic oldValue;

  /// 最近一次合并时间，用于把同一单元格的连续改动并成一步。
  DateTime at;
}

/// 一次主页业务操作（删除 / 恢复 / 查重合并）的回退闭包。
class _OperationUndo extends _UndoEntry {
  _OperationUndo({required String label, required this.revert}) : super(label);

  final Future<void> Function() revert;
}
