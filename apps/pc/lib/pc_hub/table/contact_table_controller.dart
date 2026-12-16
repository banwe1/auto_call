import 'dart:math' as math;

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:flutter/foundation.dart';

/// 一步可撤销的业务操作（删除 / 恢复 / 查重合并）。
class ContactTableUndoEntry {
  ContactTableUndoEntry({
    required this.label,
    required this.revert,
    this.reapply,
  });

  final String label;
  final Future<void> Function() revert;

  /// 重做该操作（可空：没有前进动作的操作不支持重做）。
  final Future<void> Function()? reapply;
}

/// 联系人表格的共享状态：勾选、批量撤销栈。
///
/// 行内编辑在 P1 接入；当前撤销栈只存主页发起的业务操作，语义与旧
/// `ContactGridState.pushOperationUndo` 保持一致。
class ContactTableController extends ChangeNotifier {
  final Set<String> _checkedUids = <String>{};
  final List<ContactTableUndoEntry> _undoStack = <ContactTableUndoEntry>[];
  final List<ContactTableUndoEntry> _redoStack = <ContactTableUndoEntry>[];

  /// Shift 范围选择的起点（当前页内的 UID）。
  String? _anchorUid;

  static const int _undoLimit = 50;

  bool isChecked(String uid) => _checkedUids.contains(uid);

  int get checkedCount => _checkedUids.length;

  String? get anchorUid => _anchorUid;

  void setChecked(String uid, bool checked) {
    final bool changed = checked
        ? _checkedUids.add(uid)
        : _checkedUids.remove(uid);
    if (changed) notifyListeners();
  }

  /// 点击行复选框：普通点击切换单行；[range] 为 true（Shift）时，
  /// 从上次点击的锚点到当前行整段设为同一状态（仅限当前页）。
  void toggleChecked(
    String uid,
    List<String> pageUids, {
    bool range = false,
  }) {
    final String? anchor = _anchorUid;
    if (range && anchor != null && anchor != uid) {
      final int from = pageUids.indexOf(anchor);
      final int to = pageUids.indexOf(uid);
      if (from >= 0 && to >= 0) {
        final bool checked = !isChecked(uid);
        final int start = math.min(from, to);
        final int end = math.max(from, to);
        bool changed = false;
        for (int i = start; i <= end; i++) {
          changed =
              (checked
                  ? _checkedUids.add(pageUids[i])
                  : _checkedUids.remove(pageUids[i])) ||
              changed;
        }
        _anchorUid = uid;
        if (changed) notifyListeners();
        return;
      }
    }
    _anchorUid = uid;
    setChecked(uid, !isChecked(uid));
  }

  /// 表头全选 / 取消全选。
  void setAll(Iterable<String> uids, bool checked) {
    bool changed = false;
    for (final String uid in uids) {
      changed =
          (checked ? _checkedUids.add(uid) : _checkedUids.remove(uid)) ||
          changed;
    }
    if (changed) notifyListeners();
  }

  void clearChecked() {
    _anchorUid = null;
    if (_checkedUids.isEmpty) return;
    _checkedUids.clear();
    notifyListeners();
  }

  /// 按 UID 取当前勾选的记录（保持传入顺序）。
  List<CustomerContact> checkedContacts(Iterable<CustomerContact> source) {
    return source
        .where((CustomerContact contact) => _checkedUids.contains(contact.uid))
        .toList(growable: false);
  }

  /// 行被删除 / 移除后同步清理勾选。
  void removeUids(Iterable<String> uids) {
    bool changed = false;
    for (final String uid in uids) {
      if (_checkedUids.remove(uid)) changed = true;
    }
    if (changed) notifyListeners();
  }

  bool get canUndo => _undoStack.isNotEmpty;

  String? get nextUndoLabel =>
      _undoStack.isEmpty ? null : _undoStack.last.label;

  /// 压入一步业务操作；超过上限丢最旧的一条。
  void pushOperationUndo({
    required String label,
    required Future<void> Function() revert,
    Future<void> Function()? reapply,
  }) {
    _undoStack.add(
      ContactTableUndoEntry(label: label, revert: revert, reapply: reapply),
    );
    if (_undoStack.length > _undoLimit) _undoStack.removeAt(0);
    _redoStack.clear();
    notifyListeners();
  }

  /// 执行最近一步撤销；失败或空栈返回 false。
  Future<bool> undoAsync() async {
    if (_undoStack.isEmpty) return false;
    final ContactTableUndoEntry entry = _undoStack.removeLast();
    try {
      await entry.revert();
      _redoStack.add(entry);
      notifyListeners();
      return true;
    } catch (_) {
      notifyListeners();
      return false;
    }
  }

  bool get canRedo =>
      _redoStack.isNotEmpty && _redoStack.last.reapply != null;

  String? get nextRedoLabel =>
      _redoStack.isEmpty ? null : _redoStack.last.label;

  /// 执行最近一步重做；无可重做项返回 false。
  Future<bool> redoAsync() async {
    if (_redoStack.isEmpty) return false;
    final ContactTableUndoEntry entry = _redoStack.last;
    final Future<void> Function()? reapply = entry.reapply;
    if (reapply == null) return false;
    _redoStack.removeLast();
    try {
      await reapply();
      _undoStack.add(entry);
      notifyListeners();
      return true;
    } catch (_) {
      notifyListeners();
      return false;
    }
  }
}
