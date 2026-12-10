import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/contact_grid_adapter.dart';
import 'package:flutter/material.dart' as fm; // ignore: deprecated_member_use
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
  });

  final List<CustomerContact> contacts;
  final fm.ValueChanged<CustomerContact> onContactChanged;
  final fm.ValueChanged<CustomerContact> onEditRequested;

  /// 搜索时隐藏草稿行，避免未保存的数据混进结果。
  final bool showDrafts;

  @override
  ContactGridState createState() => ContactGridState();
}

class ContactGridState extends fm.State<ContactGrid> {
  late final List<TrinaColumn> _columns = ContactGridAdapter.columns();
  final List<CustomerContact> _drafts = <CustomerContact>[];
  final Map<String, CustomerContact> _localEdits =
      <String, CustomerContact>{};
  final Map<TrinaRow, String> _rowUids = <TrinaRow, String>{};

  TrinaGridStateManager? _stateManager;
  bool _applyingDerived = false;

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
  }

  /// 新增一行空白草稿（由主页工具栏调用）。
  void addDraftRow() {
    final CustomerContact draft = ContactGridAdapter.newDraft();
    setState(() {
      _drafts.insert(0, draft);
    });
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

  /// 删除成功后丢弃对应的草稿与本地覆盖，避免界面残留。
  void removeDrafts(Iterable<String> uids) {
    final Set<String> targets = uids.toSet();
    if (_drafts.any((CustomerContact d) => targets.contains(d.uid))) {
      setState(() {
        _drafts.removeWhere((CustomerContact d) => targets.contains(d.uid));
      });
    }
    for (final String uid in targets) {
      _localEdits.remove(uid);
    }
  }

  @override
  fm.Widget build(fm.BuildContext context) {
    final List<TrinaRow> rows = <TrinaRow>[];
    _rowUids.clear();

    if (widget.showDrafts) {
      for (final CustomerContact draft in _drafts) {
        final TrinaRow row = ContactGridAdapter.toRow(draft);
        rows.add(row);
        _rowUids[row] = draft.uid;
      }
    }

    final Set<String> draftUids = widget.showDrafts
        ? _drafts.map((CustomerContact d) => d.uid).toSet()
        : <String>{};
    for (final CustomerContact contact in widget.contacts) {
      if (draftUids.contains(contact.uid)) continue;
      final CustomerContact? local = _localEdits[contact.uid];
      final CustomerContact display =
          local != null && local.version > contact.version ? local : contact;
      final TrinaRow row = ContactGridAdapter.toRow(display);
      rows.add(row);
      _rowUids[row] = display.uid;
    }

    return fm.Theme(
      data: _gridTheme(context),
      child: fm.Material(
        type: fm.MaterialType.transparency,
        child: TrinaGrid(
          columns: _columns,
          rows: rows,
          onLoaded: (TrinaGridOnLoadedEvent event) {
            _stateManager = event.stateManager;
          },
          onChanged: _handleChanged,
          onRowDoubleTap: _handleRowDoubleTap,
          noRowsWidget: fm.Center(
            child: fm.Text(
              widget.showDrafts ? '暂无客户，点“新增”或“导入模板”开始' : '没有匹配的客户',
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
      colorScheme: fm.ColorScheme.fromSeed(
        seedColor: base.colorScheme.primary,
      ),
    );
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
    widget.onContactChanged(updated);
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
      ContactGridAdapter.formatDateTime(contact.updatedAt),
    );
  }

  /// 只读派生列即时刷新；不触发 onChanged，避免递归。
  void _setCell(TrinaRow row, String field, String value) {
    final TrinaCell? cell = row.cells[field];
    if (cell == null || cell.value == value) return;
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
