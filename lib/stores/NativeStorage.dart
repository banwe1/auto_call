import 'dart:convert';

import 'package:auto_call/viewmodels/CustomerNative.dart';
import 'package:isar/isar.dart';
import 'package:path_provider/path_provider.dart';

class StorageService {
  Isar? _isar;

  Future<Isar> get isar async {
    if (_isar != null) return _isar!;
    _isar = await _initIsar();
    return _isar!;
  }

  Future<Isar> _initIsar() async {
    final dir = await getApplicationDocumentsDirectory();
    return await Isar.open(
      [CustomerSchema],
      directory: dir.path,
    );
  }

  /// 显式初始化（在 main() 中调用，便于捕获启动期错误）
  Future<void> init() async {
    await isar;
  }

  // Customers
  Future<List<Customer>> getAllCustomers() async {
    final db = await isar;
    return await db.customers.where().findAll();
  }

  Future<void> saveCustomer(Customer customer) async {
    final db = await isar;
    await db.writeTxn(() async {
      await db.customers.put(customer);
    });
  }

  /// 按 id 查询单个客户（任务号码回写原客户时使用）
  Future<Customer?> getCustomerById(int id) async {
    final db = await isar;
    return db.customers.get(id);
  }

  /// 按全局 UID 查询客户（任务号码回写原客户时使用）。
  Future<Customer?> getCustomerByUid(String uid) async {
    final String target = uid.trim();
    if (target.isEmpty) return null;
    final db = await isar;
    final List<Customer> all = await db.customers.where().findAll();
    for (final Customer customer in all) {
      final String note = customer.note ?? '';
      if (note.isEmpty) continue;
      try {
        final dynamic decoded = jsonDecode(note);
        if (decoded is Map && decoded['uid'] == target) return customer;
      } catch (_) {
        // 非 JSON 老数据没有 uid，跳过
      }
    }
    return null;
  }

  /// 批量保存（导入场景，单事务写入，避免逐条事务开销）
  Future<void> saveCustomers(List<Customer> customers) async {
    if (customers.isEmpty) return;
    final db = await isar;
    await db.writeTxn(() async {
      await db.customers.putAll(customers);
    });
  }

  /// 批量更新（拨号结果、情况标记回写等场景，按 id 覆盖）
  Future<void> updateCustomers(List<Customer> customers) async {
    if (customers.isEmpty) return;
    final db = await isar;
    await db.writeTxn(() async {
      await db.customers.putAll(customers);
    });
  }

  /// 按批次查询号码
  Future<List<Customer>> getCustomersByBatch(String batchId) async {
    final db = await isar;
    return await db.customers.filter().noteContains(batchId).findAll();
  }

  /// 删除某批次的全部号码
  Future<void> deleteCustomersByBatch(String batchId) async {
    final db = await isar;
    await db.writeTxn(() async {
      await db.customers.filter().noteContains(batchId).deleteAll();
    });
  }

  Future<void> deleteCustomer(int id) async {
    final db = await isar;
    await db.writeTxn(() async {
      await db.customers.delete(id);
    });
  }

  /// 批量删除客户（按 id，一次事务）
  Future<void> deleteCustomers(List<int> ids) async {
    if (ids.isEmpty) return;
    final db = await isar;
    await db.writeTxn(() async {
      for (final int id in ids) {
        await db.customers.delete(id);
      }
    });
  }

  /// 清空全部联系人（数据管理页与远程擦除使用）。
  Future<void> clearAllCustomers() async {
    final db = await isar;
    await db.writeTxn(() async {
      await db.customers.clear();
    });
  }

  Future<List<Customer>> searchCustomers(String query) async {
    final db = await isar;
    return await db.customers
        .filter()
        .nameContains(query, caseSensitive: false)
        .or()
        .phoneContains(query)
        .findAll();
  }
}
