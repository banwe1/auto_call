import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_storage.dart';
import 'package:auto_call_pc/pc_hub/storage/pc_db_opener.dart';
import 'package:sqlite3/sqlite3.dart';

const Set<String> _recordNoteKeys = <String>{'records', 'records2', 'records3'};

/// SQLite 持久化（B：明文库）。
///
/// 表结构按 plan.md §21.17：联系人主表 + 跟进记录子表，批次/通话记录以 JSON
/// 载荷存放。首次启动若同目录存在旧 JSON 三件套，会自动导入并改名备份。
class SqlitePcHubStorage
    implements PcHubStorage, PcHubIncrementalStorage, PcHubClosableStorage {
  SqlitePcHubStorage.atPath(this.path, {this.legacyStoreFile});

  /// `autocall.db` 的绝对路径。
  final String path;

  /// 旧 JSON 快照路径；为空时按同目录 `pc_hub_store.json` 推断。
  final File? legacyStoreFile;

  Database? _db;

  /// 数据库加密密钥；为空时按明文打开（测试或未启用加密的场景）。
  Uint8List? _key;

  /// 设置 SQLCipher 原始密钥；必须在首次访问 [database] 前调用。
  void setDatabaseKey(Uint8List key) {
    _key = key;
  }

  Database get database => _db ??= _open();

  Database _open() {
    final File dbFile = File(path);
    dbFile.parent.createSync(recursive: true);
    final Uint8List? key = _key;
    Database? db;
    try {
      db = key != null ? PcDbOpener.openWithKey(path, key) : sqlite3.open(path);
      PcDbOpener.applyConnectionPragmas(db);
      _createSchema(db);
      return db;
    } catch (_) {
      // 打开或校验失败（如不带密钥打开加密库）时关闭已获得的句柄，避免泄漏占用。
      db?.close();
      rethrow;
    }
  }

  void _createSchema(Database db) {
    db.execute('''
      CREATE TABLE IF NOT EXISTS meta (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');
    db.execute('''
      CREATE TABLE IF NOT EXISTS contacts (
        uid TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        phone TEXT NOT NULL,
        phone2 TEXT,
        tag TEXT NOT NULL,
        rating INTEGER NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        deleted_at TEXT,
        version INTEGER NOT NULL,
        source_device_id TEXT,
        note_json TEXT NOT NULL,
        search_text TEXT NOT NULL
      )
    ''');
    db.execute('''
      CREATE TABLE IF NOT EXISTS contact_records (
        contact_uid TEXT NOT NULL,
        group_key TEXT NOT NULL,
        seq INTEGER NOT NULL,
        at TEXT NOT NULL,
        text TEXT NOT NULL,
        PRIMARY KEY (contact_uid, group_key, seq)
      )
    ''');
    db.execute('''
      CREATE TABLE IF NOT EXISTS call_batches (
        record_id TEXT PRIMARY KEY,
        payload TEXT NOT NULL
      )
    ''');
    db.execute('''
      CREATE TABLE IF NOT EXISTS call_logs (
        record_id TEXT PRIMARY KEY,
        payload TEXT NOT NULL
      )
    ''');
    db.execute('CREATE INDEX IF NOT EXISTS idx_contacts_tag ON contacts(tag)');
    db.execute(
      'CREATE INDEX IF NOT EXISTS idx_contacts_updated ON contacts(updated_at)',
    );
    db.execute(
      'CREATE INDEX IF NOT EXISTS idx_records_contact ON contact_records(contact_uid, group_key, seq)',
    );
    db.execute(
      "INSERT OR IGNORE INTO meta(key, value) VALUES('schema_version', '1')",
    );
  }

  String? _meta(Database db, String key) {
    final ResultSet rows = db.select(
      'SELECT value FROM meta WHERE key = ?',
      <Object?>[key],
    );
    if (rows.isEmpty) return null;
    return '${rows.first['value']}';
  }

  void _setMeta(Database db, String key, String value) {
    db.execute(
      'INSERT INTO meta(key, value) VALUES(?, ?) '
      'ON CONFLICT(key) DO UPDATE SET value = excluded.value',
      <Object?>[key, value],
    );
  }

  int _contactCount(Database db) {
    final ResultSet rows = db.select('SELECT COUNT(*) AS n FROM contacts');
    return (rows.first['n'] as num?)?.toInt() ?? 0;
  }

  @override
  Future<List<CustomerContact>> load() async {
    final Database db = database;
    await _migrateLegacyIfNeeded(db);
    return _loadContacts(db);
  }

  Future<void> _migrateLegacyIfNeeded(Database db) async {
    if (_meta(db, 'migrated_from_json') != null) return;
    if (_contactCount(db) > 0) {
      _setMeta(db, 'migrated_from_json', 'existing-db');
      return;
    }
    final File legacy =
        legacyStoreFile ??
        File(
          '${File(path).parent.path}${Platform.pathSeparator}pc_hub_store.json',
        );
    if (!await legacy.exists()) {
      _setMeta(db, 'migrated_from_json', 'none');
      return;
    }
    final FilePcHubStorage json = FilePcHubStorage(legacy);
    final List<CustomerContact> contacts = await json.load();
    final List<CallBatch> batches = await json.loadBatches();
    final List<CallLog> calls = await json.loadCallLogs();
    if (contacts.isEmpty && batches.isEmpty && calls.isEmpty) {
      _setMeta(db, 'migrated_from_json', 'empty-json');
      return;
    }
    await save(contacts);
    await saveBatches(batches);
    await saveCallLogs(calls);
    _setMeta(
      db,
      'migrated_from_json',
      DateTime.now().toUtc().toIso8601String(),
    );
    await _backupLegacyFiles(legacy);
  }

  Future<void> _backupLegacyFiles(File legacy) async {
    final String stamp = DateTime.now()
        .toUtc()
        .toIso8601String()
        .replaceAll(':', '-')
        .replaceAll('.', '-');
    for (final File file in <File>[
      legacy,
      File('${legacy.path}.batches.json'),
      File('${legacy.path}.calls.json'),
    ]) {
      if (!await file.exists()) continue;
      File target = File('${file.path}.bak-$stamp');
      int suffix = 1;
      while (await target.exists()) {
        target = File('${file.path}.bak-$stamp-$suffix');
        suffix++;
      }
      try {
        await file.rename(target.path);
      } catch (_) {
        // 备份改名失败不影响已导入的 SQLite 数据。
      }
    }
  }

  List<CustomerContact> _loadContacts(Database db) {
    final Map<String, Map<String, List<Map<String, dynamic>>>> records =
        <String, Map<String, List<Map<String, dynamic>>>>{};
    final ResultSet recordRows = db.select(
      'SELECT contact_uid, group_key, seq, at, text FROM contact_records '
      'ORDER BY contact_uid, group_key, seq',
    );
    for (final Row row in recordRows) {
      final String uid = '${row['contact_uid']}';
      final String group = '${row['group_key']}';
      final Map<String, List<Map<String, dynamic>>> byGroup = records
          .putIfAbsent(uid, () => <String, List<Map<String, dynamic>>>{});
      byGroup.putIfAbsent(group, () => <Map<String, dynamic>>[]).add(
        <String, dynamic>{
          'at': '${row['at'] ?? ''}',
          'text': '${row['text'] ?? ''}',
        },
      );
    }

    final List<CustomerContact> result = <CustomerContact>[];
    final ResultSet contactRows = db.select(
      'SELECT uid, name, phone, phone2, tag, rating, created_at, updated_at, '
      'deleted_at, version, source_device_id, note_json FROM contacts',
    );
    for (final Row row in contactRows) {
      final Map<String, dynamic> note = _decodeNote(row['note_json']);
      final Map<String, List<Map<String, dynamic>>>? byGroup =
          records['${row['uid']}'];
      if (byGroup != null) {
        byGroup.forEach((String key, List<Map<String, dynamic>> items) {
          note[key] = items;
        });
      }
      result.add(
        CustomerContact.fromJson(<String, dynamic>{
          'uid': '${row['uid']}',
          'name': '${row['name'] ?? ''}',
          'phone': '${row['phone'] ?? ''}',
          'phone2': row['phone2'],
          'tag': '${row['tag'] ?? ''}',
          'rating': row['rating'],
          'createdAt': '${row['created_at'] ?? ''}',
          'updatedAt': '${row['updated_at'] ?? ''}',
          'deletedAt': row['deleted_at'],
          'version': row['version'],
          'sourceDeviceId': row['source_device_id'],
          'note': note,
        }),
      );
    }
    return result;
  }

  Map<String, dynamic> _decodeNote(Object? raw) {
    if (raw is! String || raw.trim().isEmpty) return <String, dynamic>{};
    try {
      final dynamic decoded = jsonDecode(raw);
      if (decoded is Map) {
        return decoded.map(
          (dynamic key, dynamic value) =>
              MapEntry<String, dynamic>(key.toString(), value),
        );
      }
    } catch (_) {
      // 损坏的 note 按空处理，避免一条坏数据阻塞整库加载。
    }
    return <String, dynamic>{};
  }

  @override
  Future<void> save(Iterable<CustomerContact> contacts) async {
    final List<CustomerContact> list = contacts.toList(growable: false);
    final Database db = database;
    _inTransaction(db, () {
      db.execute('DELETE FROM contact_records');
      db.execute('DELETE FROM contacts');
      _writeContacts(db, list);
    });
  }

  @override
  Future<void> upsertContacts(Iterable<CustomerContact> contacts) async {
    final List<CustomerContact> list = contacts.toList(growable: false);
    if (list.isEmpty) return;
    final Database db = database;
    _inTransaction(db, () => _writeContacts(db, list));
  }

  void _inTransaction(Database db, void Function() action) {
    db.execute('BEGIN IMMEDIATE');
    try {
      action();
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void _writeContacts(Database db, Iterable<CustomerContact> contacts) {
    final PreparedStatement insert = db.prepare('''
      INSERT INTO contacts(
        uid, name, phone, phone2, tag, rating, created_at, updated_at,
        deleted_at, version, source_device_id, note_json, search_text
      ) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(uid) DO UPDATE SET
        name = excluded.name,
        phone = excluded.phone,
        phone2 = excluded.phone2,
        tag = excluded.tag,
        rating = excluded.rating,
        created_at = excluded.created_at,
        updated_at = excluded.updated_at,
        deleted_at = excluded.deleted_at,
        version = excluded.version,
        source_device_id = excluded.source_device_id,
        note_json = excluded.note_json,
        search_text = excluded.search_text
    ''');
    final PreparedStatement deleteRecords = db.prepare(
      'DELETE FROM contact_records WHERE contact_uid = ?',
    );
    final PreparedStatement insertRecord = db.prepare(
      'INSERT INTO contact_records(contact_uid, group_key, seq, at, text) '
      'VALUES(?, ?, ?, ?, ?)',
    );
    try {
      for (final CustomerContact contact in contacts) {
        insert.execute(<Object?>[
          contact.uid,
          contact.name,
          contact.phone,
          contact.phone2,
          contact.tag,
          contact.rating,
          contact.createdAt.toIso8601String(),
          contact.updatedAt.toIso8601String(),
          contact.deletedAt?.toIso8601String(),
          contact.version,
          contact.sourceDeviceId,
          _noteJson(contact),
          _searchText(contact),
        ]);
        deleteRecords.execute(<Object?>[contact.uid]);
        for (final _RecordRow row in _recordsRows(contact)) {
          insertRecord.execute(<Object?>[
            contact.uid,
            row.group,
            row.seq,
            row.at,
            row.text,
          ]);
        }
      }
    } finally {
      insert.close();
      deleteRecords.close();
      insertRecord.close();
    }
  }

  List<_RecordRow> _recordsRows(CustomerContact contact) {
    final List<_RecordRow> rows = <_RecordRow>[];
    for (final String key in _recordNoteKeys) {
      final Object? raw = contact.note[key];
      if (raw is! List) continue;
      int seq = 0;
      for (final Object? item in raw) {
        String at = '';
        String text = '';
        if (item is Map) {
          at = '${item['at'] ?? item['time'] ?? ''}'.trim();
          text = '${item['text'] ?? item['content'] ?? ''}'.trim();
        } else {
          text = '${item ?? ''}'.trim();
        }
        if (at.isEmpty && text.isEmpty) continue;
        rows.add(_RecordRow(key, seq, at, text));
        seq++;
      }
    }
    return rows;
  }

  String _noteJson(CustomerContact contact) {
    final Map<String, dynamic> note = Map<String, dynamic>.from(contact.note);
    for (final String key in _recordNoteKeys) {
      note.remove(key);
    }
    return jsonEncode(note);
  }

  String _searchText(CustomerContact contact) {
    final StringBuffer buffer = StringBuffer()
      ..write(contact.name)
      ..write(' ')
      ..write(contact.phone)
      ..write(' ')
      ..write(contact.phone2 ?? '')
      ..write(' ')
      ..write(contact.tag);
    contact.note.forEach((String key, Object? value) {
      if (_recordNoteKeys.contains(key)) return;
      buffer
        ..write(' ')
        ..write(value ?? '');
    });
    for (final _RecordRow row in _recordsRows(contact)) {
      buffer
        ..write(' ')
        ..write(row.text);
    }
    return buffer.toString().toLowerCase();
  }

  @override
  Future<List<CallBatch>> loadBatches() async {
    final ResultSet rows = database.select('SELECT payload FROM call_batches');
    return rows
        .map((Row row) => CallBatch.fromJson(_decodePayload(row['payload'])))
        .where((CallBatch batch) => batch.recordId.isNotEmpty)
        .toList(growable: false);
  }

  @override
  Future<void> saveBatches(Iterable<CallBatch> batches) async {
    final List<CallBatch> list = batches.toList(growable: false);
    final Database db = database;
    _inTransaction(db, () {
      db.execute('DELETE FROM call_batches');
      _writeBatches(db, list);
    });
  }

  @override
  Future<void> upsertBatches(Iterable<CallBatch> batches) async {
    final List<CallBatch> list = batches.toList(growable: false);
    if (list.isEmpty) return;
    final Database db = database;
    _inTransaction(db, () => _writeBatches(db, list));
  }

  void _writeBatches(Database db, Iterable<CallBatch> batches) {
    final PreparedStatement stmt = db.prepare(
      'INSERT INTO call_batches(record_id, payload) VALUES(?, ?) '
      'ON CONFLICT(record_id) DO UPDATE SET payload = excluded.payload',
    );
    try {
      for (final CallBatch batch in batches) {
        stmt.execute(<Object?>[batch.recordId, jsonEncode(batch.toJson())]);
      }
    } finally {
      stmt.close();
    }
  }

  @override
  Future<void> deleteContacts(Iterable<String> uids) async {
    final List<String> list = uids.toList(growable: false);
    if (list.isEmpty) return;
    final Database db = database;
    _inTransaction(db, () {
      final PreparedStatement deleteRecords = db.prepare(
        'DELETE FROM contact_records WHERE contact_uid = ?',
      );
      final PreparedStatement deleteContact = db.prepare(
        'DELETE FROM contacts WHERE uid = ?',
      );
      try {
        for (final String uid in list) {
          deleteRecords.execute(<Object?>[uid]);
          deleteContact.execute(<Object?>[uid]);
        }
      } finally {
        deleteRecords.close();
        deleteContact.close();
      }
    });
  }

  @override
  Future<void> deleteBatches(Iterable<String> recordIds) async {
    final List<String> list = recordIds.toList(growable: false);
    if (list.isEmpty) return;
    final Database db = database;
    _inTransaction(db, () {
      final PreparedStatement stmt = db.prepare(
        'DELETE FROM call_batches WHERE record_id = ?',
      );
      try {
        for (final String id in list) {
          stmt.execute(<Object?>[id]);
        }
      } finally {
        stmt.close();
      }
    });
  }

  @override
  Future<List<CallLog>> loadCallLogs() async {
    final ResultSet rows = database.select('SELECT payload FROM call_logs');
    return rows
        .map((Row row) => CallLog.fromJson(_decodePayload(row['payload'])))
        .where((CallLog call) => call.recordId.isNotEmpty)
        .toList(growable: false);
  }

  @override
  Future<void> saveCallLogs(Iterable<CallLog> calls) async {
    final List<CallLog> list = calls.toList(growable: false);
    final Database db = database;
    _inTransaction(db, () {
      db.execute('DELETE FROM call_logs');
      _writeCallLogs(db, list);
    });
  }

  @override
  Future<void> upsertCallLogs(Iterable<CallLog> calls) async {
    final List<CallLog> list = calls.toList(growable: false);
    if (list.isEmpty) return;
    final Database db = database;
    _inTransaction(db, () => _writeCallLogs(db, list));
  }

  void _writeCallLogs(Database db, Iterable<CallLog> calls) {
    final PreparedStatement stmt = db.prepare(
      'INSERT INTO call_logs(record_id, payload) VALUES(?, ?) '
      'ON CONFLICT(record_id) DO UPDATE SET payload = excluded.payload',
    );
    try {
      for (final CallLog call in calls) {
        stmt.execute(<Object?>[call.recordId, jsonEncode(call.toJson())]);
      }
    } finally {
      stmt.close();
    }
  }

  Map<String, dynamic> _decodePayload(Object? raw) {
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        final dynamic decoded = jsonDecode(raw);
        if (decoded is Map) {
          return decoded.map(
            (dynamic key, dynamic value) =>
                MapEntry<String, dynamic>(key.toString(), value),
          );
        }
      } catch (_) {
        // 忽略单条损坏载荷。
      }
    }
    return <String, dynamic>{};
  }

  /// 用 `VACUUM INTO` 生成一致性备份；目标存在时覆盖用户刚选择的位置。
  Future<String> backupTo(String targetPath) async {
    final String safePath = _safeBackupPath(targetPath);
    final File target = File.fromUri(Uri.file(safePath));
    target.parent.createSync(recursive: true);
    final String temp =
        '$safePath.tmp-${DateTime.now().microsecondsSinceEpoch}';
    final File tempFile = File.fromUri(Uri.file(temp));
    if (tempFile.existsSync()) tempFile.deleteSync();
    database.execute('VACUUM INTO ${_sqlQuote(temp)}');
    final String status = integrityCheck();
    if (status != 'ok') {
      if (tempFile.existsSync()) tempFile.deleteSync();
      throw StateError('备份完整性检查失败：$status');
    }
    if (target.existsSync()) target.deleteSync();
    tempFile.renameSync(target.path);
    return target.path;
  }

  /// 备份目标必须来自本机文件选择器；拒绝空路径与 `..` 片段，避免目录穿越。
  String _safeBackupPath(String targetPath) {
    final String trimmed = targetPath.trim();
    if (trimmed.isEmpty) throw ArgumentError('备份路径为空');
    final String normalized = trimmed.replaceAll('\\', '/');
    final List<String> segments = <String>[];
    for (final String segment in normalized.split('/')) {
      if (segment.isEmpty || segment == '.') continue;
      if (segment == '..') {
        throw ArgumentError('备份路径不能包含上级目录');
      }
      segments.add(segment);
    }
    if (segments.isEmpty) throw ArgumentError('备份路径无效');
    final String prefix = normalized.startsWith('/') ? '/' : '';
    return '$prefix${segments.join('/')}';
  }

  String integrityCheck() {
    final ResultSet rows = database.select('PRAGMA integrity_check');
    if (rows.isEmpty) return 'unknown';
    return '${rows.first['integrity_check']}';
  }

  String _sqlQuote(String value) => "'${value.replaceAll("'", "''")}'";

  @override
  void close() {
    _db?.close();
    _db = null;
  }
}

class _RecordRow {
  const _RecordRow(this.group, this.seq, this.at, this.text);

  final String group;
  final int seq;
  final String at;
  final String text;
}
