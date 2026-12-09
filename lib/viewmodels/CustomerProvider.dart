import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/NumberMeta.dart';
import '../stores/StorageService.dart';
import 'Customer.dart';

// Storage Provider
final storageServiceProvider = Provider<StorageService>((ref) {
  return StorageService();
});

abstract class CustomerBackend {
  Future<void> upsertCustomer(Customer customer);
}

class NoopCustomerBackend implements CustomerBackend {
  @override
  Future<void> upsertCustomer(Customer customer) async {}
}

final customerBackendProvider = Provider<CustomerBackend>((ref) {
  return NoopCustomerBackend();
});

// Customer List Provider
class CustomerListController extends StateNotifier<AsyncValue<List<Customer>>> {
  final StorageService _storage;
  final CustomerBackend _backend;
  CustomerListController(this._storage, this._backend)
      : super(const AsyncValue.loading()) {
    loadCustomers();
  }

  Future<void> loadCustomers() async {
    state = const AsyncValue.loading();
    try {
      final List<Customer> customers = await _storage.getAllCustomers();
      final List<Customer> changed = <Customer>[];
      for (final Customer customer in customers) {
        final bool migrated = NumberMeta.migrateLegacyProfile(customer);
        final bool meta = NumberMeta.ensureSyncMeta(customer);
        if (migrated || meta) changed.add(customer);
      }
      if (changed.isNotEmpty) {
        await _storage.updateCustomers(changed);
      }
      state = AsyncValue.data(
        customers
            .where((Customer e) => !NumberMeta.isDeleted(e))
            .toList(growable: false),
      );
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> saveCustomer(Customer customer) async {
    NumberMeta.prepareForSave(customer);
    await _storage.saveCustomer(customer);
    try {
      await _backend.upsertCustomer(customer);
    } catch (_) {}
    await loadCustomers();
  }

  Future<void> addCustomer(Customer customer) async {
    await saveCustomer(customer);
  }

  /// 批量导入客户（单事务写入后统一刷新列表）
  Future<void> importCustomers(List<Customer> customers) async {
    if (customers.isEmpty) return;
    for (final Customer customer in customers) {
      NumberMeta.prepareForSave(customer);
    }
    await _storage.saveCustomers(customers);
    await loadCustomers();
  }

  /// 查询某批次下的号码
  Future<List<Customer>> customersOfBatch(String batchId) async {
    final List<Customer> customers =
        await _storage.getCustomersByBatch(batchId);
    return customers
        .where((Customer e) => !NumberMeta.isDeleted(e))
        .toList(growable: false);
  }

  /// 删除某批次的全部号码
  Future<void> deleteBatchCustomers(String batchId) async {
    final List<Customer> customers =
        await _storage.getCustomersByBatch(batchId);
    final List<Customer> changed = <Customer>[];
    for (final Customer customer in customers) {
      if (!NumberMeta.isDeleted(customer)) {
        NumberMeta.markDeleted(customer);
        changed.add(customer);
      }
    }
    if (changed.isNotEmpty) await _storage.updateCustomers(changed);
    await loadCustomers();
  }

  Future<void> deleteCustomer(int id) async {
    final List<Customer> all = await _storage.getAllCustomers();
    final List<Customer> changed = <Customer>[];
    for (final Customer customer in all) {
      if (customer.id == id && !NumberMeta.isDeleted(customer)) {
        NumberMeta.markDeleted(customer);
        changed.add(customer);
        break;
      }
    }
    if (changed.isNotEmpty) await _storage.updateCustomers(changed);
    await loadCustomers();
  }

  /// 批量删除客户并原地刷新列表，避免整表 loading 闪白。
  Future<void> deleteCustomers(List<int> ids) async {
    if (ids.isEmpty) return;
    final Set<int> idSet = ids.toSet();
    final List<Customer> all = await _storage.getAllCustomers();
    final List<Customer> changed = <Customer>[];
    for (final Customer customer in all) {
      if (idSet.contains(customer.id) && !NumberMeta.isDeleted(customer)) {
        NumberMeta.markDeleted(customer);
        changed.add(customer);
      }
    }
    if (changed.isNotEmpty) await _storage.updateCustomers(changed);
    final List<Customer>? current = state.valueOrNull;
    if (current == null) {
      await loadCustomers();
      return;
    }
    state = AsyncValue.data(
      current.where((Customer e) => !idSet.contains(e.id)).toList(),
    );
  }

  /// 切换收藏（note.fav）并原地刷新列表。
  ///
  /// 不走 [loadCustomers]：整表回到 loading 会让列表闪一下白屏，
  /// 而收藏只是单个客户的变化，用同一批对象重建 state 即可触发重绘。
  Future<void> toggleFavorite(Customer customer) async {
    NumberMeta.setFavorite(customer, !NumberMeta.isFavorite(customer));
    NumberMeta.prepareForSave(customer);
    await _storage.saveCustomer(customer);
    final List<Customer>? current = state.valueOrNull;
    if (current == null) {
      await loadCustomers();
      return;
    }
    state = AsyncValue.data(List<Customer>.of(current));
  }

  /// 原地更新一个客户，避免整表重新 loading 造成闪白。
  ///
  /// 客户资料页的字段是即时保存的，保存后只需要替换当前对象。
  Future<void> updateCustomerInPlace(Customer customer) async {
    await updateCustomersInPlace(<Customer>[customer]);
  }

  /// 批量原地更新客户（批量改类型/标签/间隔时使用）。
  Future<void> updateCustomersInPlace(List<Customer> customers) async {
    if (customers.isEmpty) return;
    for (final Customer customer in customers) {
      NumberMeta.prepareForSave(customer);
    }
    await _storage.updateCustomers(customers);
    final List<Customer>? current = state.valueOrNull;
    if (current == null) {
      await loadCustomers();
      return;
    }
    final Map<int, Customer> byId = <int, Customer>{
      for (final Customer customer in customers) customer.id: customer,
    };
    state = AsyncValue.data(
      current.map((Customer e) => byId[e.id] ?? e).toList(growable: false),
    );
  }

  Future<void> search(String query) async {
    if (query.isEmpty) {
      await loadCustomers();
      return;
    }
    state = const AsyncValue.loading();
    try {
      final results = await _storage.searchCustomers(query);
      state = AsyncValue.data(
        results.where((Customer e) => !NumberMeta.isDeleted(e)).toList(),
      );
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }
}

final customerListProvider =
    StateNotifierProvider<CustomerListController, AsyncValue<List<Customer>>>(
        (ref) {
  final storage = ref.watch(storageServiceProvider);
  final backend = ref.watch(customerBackendProvider);
  return CustomerListController(storage, backend);
});
