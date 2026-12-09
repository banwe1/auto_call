import 'package:auto_call_contract/auto_call_contract.dart';

void _expect(bool condition, String message) {
  if (!condition) throw StateError(message);
}

CustomerContact _contact({
  required String uid,
  required String name,
  required int version,
  required DateTime updatedAt,
  DateTime? deletedAt,
}) {
  return CustomerContact(
    uid: uid,
    name: name,
    phone: '13800138000',
    tag: '客户',
    rating: 1,
    createdAt: DateTime.utc(2026, 12, 1, 9),
    note: <String, dynamic>{'uid': uid, 'version': version},
    version: version,
    updatedAt: updatedAt,
    deletedAt: deletedAt,
  );
}

void main() {
  // JSON 往返。
  final CustomerContact original = _contact(
    uid: 'u1',
    name: '张三',
    version: 1,
    updatedAt: DateTime.utc(2026, 12, 9, 10),
  );
  final CustomerContact decoded = CustomerContact.fromJson(original.toJson());
  _expect(decoded.uid == 'u1', 'uid round-trip');
  _expect(decoded.name == '张三', 'name round-trip');
  _expect(decoded.version == 1, 'version round-trip');

  // 远端更新：远端胜。
  final CustomerMergeResult newer = CustomerSyncEngine.merge(
    local: <CustomerContact>[
      _contact(
        uid: 'u2',
        name: '本地',
        version: 1,
        updatedAt: DateTime.utc(2026, 12, 9, 10),
      ),
    ],
    remote: <CustomerContact>[
      _contact(
        uid: 'u2',
        name: '远端',
        version: 2,
        updatedAt: DateTime.utc(2026, 12, 9, 11),
      ),
    ],
  );
  _expect(newer.remoteNewer == 1, 'remote newer count');
  _expect(newer.toSave.single.name == '远端', 'remote wins');

  // 本地更新：本地推送。
  final CustomerMergeResult older = CustomerSyncEngine.merge(
    local: <CustomerContact>[
      _contact(
        uid: 'u3',
        name: '本地新',
        version: 3,
        updatedAt: DateTime.utc(2026, 12, 9, 12),
      ),
    ],
    remote: <CustomerContact>[
      _contact(
        uid: 'u3',
        name: '远端旧',
        version: 1,
        updatedAt: DateTime.utc(2026, 12, 9, 10),
      ),
    ],
  );
  _expect(older.localNewer == 1, 'local newer count');
  _expect(older.toPush.single.name == '本地新', 'local pushes');

  // 同版本同时间：PC Hub 为准。
  final CustomerMergeResult tie = CustomerSyncEngine.merge(
    local: <CustomerContact>[
      _contact(
        uid: 'u4',
        name: '本地',
        version: 1,
        updatedAt: DateTime.utc(2026, 12, 9, 10),
      ),
    ],
    remote: <CustomerContact>[
      _contact(
        uid: 'u4',
        name: '远端',
        version: 1,
        updatedAt: DateTime.utc(2026, 12, 9, 10),
      ),
    ],
  );
  _expect(tie.toSave.single.name == '远端', 'PC Hub wins tie');

  // 协议常量。
  _expect(SyncProtocol.version == 1, 'protocol version');
  _expect(SyncProtocol.defaultPort > 0, 'default port');

  print('CONTRACT OK');
}
