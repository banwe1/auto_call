import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:flutter/foundation.dart';

/// 一步可撤销的业务操作（删除 / 恢复 / 查重合并）。
class ContactTableUndoEntry {
  ContactTableUndoEntry({required this.label, required this.revert});

  final String label;
  final Future<void> Function() revert;
}

/// 联系人表格的共享状态：勾选、批量撤销栈。
///
/// 行内编辑在 P1 接入；当前撤销栈只存主页发起的业务操作，语义与旧
/// `ContactGridState.pushOperationUndo` 保持一致。
class ContactTableController extends ChangeNotifier {
  final Set<String> _checkedUids = <String>{};
  final List<ContactTableUndoEntry> _undoStack = <ContactTableUndoEntry>[];

  static const int _undoLimit = 50;

  bool isChecked(String uid) => _checkedUids.contains(uid);

  int get checkedCount => _checkedUids.length;

  void setChecked(String uid, bool checked) {
    final bool changed = checked
        ? _checkedUids.add(uid)
        : _checkedUids.remove(uid);
    if (changed) notifyListeners();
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
  }) {
    _undoStack.add(ContactTableUndoEntry(label: label, revert: revert));
    if (_undoStack.length > _undoLimit) _undoStack.removeAt(0);
    notifyListeners();
  }

  /// 执行最近一步撤销；失败或空栈返回 false。
  Future<bool> undoAsync() async {
    if (_undoStack.isEmpty) return false;
    final ContactTableUndoEntry entry = _undoStack.removeLast();
    try {
      await entry.revert();
      notifyListeners();
      return true;
    } catch (_) {
      notifyListeners();
      return false;
    }
  }
}
