import 'dart:convert';
import 'dart:io';

import 'package:auto_call_contract/auto_call_contract.dart';

/// PC Hub 联系人存储抽象。
///
/// 抽象出存储层的目的：单元测试用内存实现、运行时用文件实现，服务端逻辑
/// 与落盘方式解耦。保存语义为“覆盖式全量快照”，实现方需自行处理并发与原子性。
abstract class PcHubStorage {
  /// 读取已持久化的联系人快照（按 UID 去重，后者覆盖前者）。
  Future<List<CustomerContact>> load();

  /// 覆盖式持久化全部联系人快照（含 tombstone 删除记录）。
  Future<void> save(Iterable<CustomerContact> contacts);

  /// 读取已持久化的拨号批次快照（含 tombstone）；默认实现返回空。
  Future<List<CallBatch>> loadBatches() async => const <CallBatch>[];

  /// 覆盖式持久化全部拨号批次快照；默认实现不落盘。
  Future<void> saveBatches(Iterable<CallBatch> batches) async {}

  /// 读取已持久化的通话记录快照（事件型，含作废标记）；默认实现返回空。
  Future<List<CallLog>> loadCallLogs() async => const <CallLog>[];

  /// 覆盖式持久化全部通话记录快照；默认实现不落盘。
  Future<void> saveCallLogs(Iterable<CallLog> calls) async {}
}

/// 可显式释放底层句柄的存储（如 SQLite）。仅需要释放资源的实现才实现本接口。
abstract class PcHubClosableStorage {
  /// 关闭数据库句柄；重复调用应保持幂等。
  void close();
}

/// 增量持久化能力：SQLite 等实现只为变更行写盘，避免每次编辑全量重写。
/// 仅实现 [PcHubStorage] 的存储（如 JSON）会走全量覆盖路径。
abstract class PcHubIncrementalStorage {
  /// 写入或更新一批联系人（含 tombstone）。
  Future<void> upsertContacts(Iterable<CustomerContact> contacts);

  /// 写入或更新一批拨号批次（含 tombstone）。
  Future<void> upsertBatches(Iterable<CallBatch> batches);

  /// 写入或更新一批通话记录（含作废标记）。
  Future<void> upsertCallLogs(Iterable<CallLog> callLogs);

  /// 删除指定 uid 的联系人行（墓碑过期清理用，同时清掉其记录行）。
  Future<void> deleteContacts(Iterable<String> uids);

  /// 删除指定 recordId 的批次行（墓碑过期清理用）。
  Future<void> deleteBatches(Iterable<String> recordIds);
}

/// 内存实现：测试与无持久化场景使用，不做任何磁盘写入。
class InMemoryPcHubStorage implements PcHubStorage {
  InMemoryPcHubStorage([
    Iterable<CustomerContact> initial = const <CustomerContact>[],
  ]) : _contacts = <String, CustomerContact>{
         for (final CustomerContact contact in initial) contact.uid: contact,
       };

  final Map<String, CustomerContact> _contacts;
  final Map<String, CallBatch> _batches = <String, CallBatch>{};
  final Map<String, CallLog> _callLogs = <String, CallLog>{};

  @override
  Future<List<CustomerContact>> load() async =>
      _contacts.values.toList(growable: false);

  @override
  Future<void> save(Iterable<CustomerContact> contacts) async {
    _contacts
      ..clear()
      ..addEntries(
        contacts.map(
          (CustomerContact contact) =>
              MapEntry<String, CustomerContact>(contact.uid, contact),
        ),
      );
  }

  @override
  Future<List<CallBatch>> loadBatches() async =>
      _batches.values.toList(growable: false);

  @override
  Future<void> saveBatches(Iterable<CallBatch> batches) async {
    _batches
      ..clear()
      ..addEntries(
        batches.map(
          (CallBatch batch) =>
              MapEntry<String, CallBatch>(batch.recordId, batch),
        ),
      );
  }

  @override
  Future<List<CallLog>> loadCallLogs() async =>
      _callLogs.values.toList(growable: false);

  @override
  Future<void> saveCallLogs(Iterable<CallLog> calls) async {
    _callLogs
      ..clear()
      ..addEntries(
        calls.map(
          (CallLog call) => MapEntry<String, CallLog>(call.recordId, call),
        ),
      );
  }
}

/// 文件实现：把全部快照写成一个 JSON 数组。
///
/// 写入先写临时文件再替换，尽量避免半截文件；个人本机工具场景下足够。
class FilePcHubStorage implements PcHubStorage {
  FilePcHubStorage(this.file);

  /// 用绝对路径构造。
  FilePcHubStorage.atPath(String path) : file = File(path);

  final File file;

  @override
  Future<List<CustomerContact>> load() async {
    if (!await file.exists()) return <CustomerContact>[];
    final String text = await file.readAsString();
    if (text.trim().isEmpty) return <CustomerContact>[];
    final dynamic decoded = jsonDecode(text);
    if (decoded is! List) return <CustomerContact>[];
    final Map<String, CustomerContact> byUid = <String, CustomerContact>{};
    for (final dynamic item in decoded) {
      if (item is! Map) continue;
      final CustomerContact contact = CustomerContact.fromJson(
        item.map(
          (dynamic key, dynamic value) =>
              MapEntry<String, dynamic>(key.toString(), value),
        ),
      );
      if (contact.uid.isNotEmpty) byUid[contact.uid] = contact;
    }
    return byUid.values.toList(growable: false);
  }

  @override
  Future<void> save(Iterable<CustomerContact> contacts) async {
    await file.parent.create(recursive: true);
    final List<Map<String, dynamic>> data = contacts
        .map((CustomerContact contact) => contact.toJson())
        .toList(growable: false);
    final String text = const JsonEncoder.withIndent('  ').convert(data);
    final File temp = File('${file.path}.tmp');
    await temp.writeAsString(text, flush: true);
    if (await file.exists()) {
      await file.delete();
    }
    await temp.rename(file.path);
  }

  File get _batchFile => File('${file.path}.batches.json');

  @override
  Future<List<CallBatch>> loadBatches() async {
    if (!await _batchFile.exists()) return <CallBatch>[];
    final String text = await _batchFile.readAsString();
    if (text.trim().isEmpty) return <CallBatch>[];
    final dynamic decoded = jsonDecode(text);
    if (decoded is! List) return <CallBatch>[];
    final Map<String, CallBatch> byId = <String, CallBatch>{};
    for (final dynamic item in decoded) {
      if (item is! Map) continue;
      final CallBatch batch = CallBatch.fromJson(
        item.map(
          (dynamic key, dynamic value) =>
              MapEntry<String, dynamic>(key.toString(), value),
        ),
      );
      if (batch.recordId.isNotEmpty) byId[batch.recordId] = batch;
    }
    return byId.values.toList(growable: false);
  }

  @override
  Future<void> saveBatches(Iterable<CallBatch> batches) async {
    final File target = _batchFile;
    await target.parent.create(recursive: true);
    final List<Map<String, dynamic>> data = batches
        .map((CallBatch batch) => batch.toJson())
        .toList(growable: false);
    final String text = const JsonEncoder.withIndent('  ').convert(data);
    final File temp = File('${target.path}.tmp');
    await temp.writeAsString(text, flush: true);
    if (await target.exists()) {
      await target.delete();
    }
    await temp.rename(target.path);
  }

  File get _callLogFile => File('${file.path}.calls.json');

  @override
  Future<List<CallLog>> loadCallLogs() async {
    if (!await _callLogFile.exists()) return <CallLog>[];
    final String text = await _callLogFile.readAsString();
    if (text.trim().isEmpty) return <CallLog>[];
    final dynamic decoded = jsonDecode(text);
    if (decoded is! List) return <CallLog>[];
    final Map<String, CallLog> byId = <String, CallLog>{};
    for (final dynamic item in decoded) {
      if (item is! Map) continue;
      final CallLog call = CallLog.fromJson(
        item.map(
          (dynamic key, dynamic value) =>
              MapEntry<String, dynamic>(key.toString(), value),
        ),
      );
      if (call.recordId.isNotEmpty) byId[call.recordId] = call;
    }
    return byId.values.toList(growable: false);
  }

  @override
  Future<void> saveCallLogs(Iterable<CallLog> calls) async {
    final File target = _callLogFile;
    await target.parent.create(recursive: true);
    final List<Map<String, dynamic>> data = calls
        .map((CallLog call) => call.toJson())
        .toList(growable: false);
    final String text = const JsonEncoder.withIndent('  ').convert(data);
    final File temp = File('${target.path}.tmp');
    await temp.writeAsString(text, flush: true);
    if (await target.exists()) {
      await target.delete();
    }
    await temp.rename(target.path);
  }
}
