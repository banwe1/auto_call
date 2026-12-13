import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:test/test.dart';

CustomerContact contact({
  required String uid,
  required String name,
  int version = 1,
  required DateTime updatedAt,
}) {
  return CustomerContact(
    uid: uid,
    name: name,
    phone: '13800138000',
    tag: '客户',
    rating: 1,
    createdAt: DateTime.utc(2026, 1, 1),
    note: <String, dynamic>{'uid': uid},
    version: version,
    updatedAt: updatedAt,
  );
}

void main() {
  final DateTime base = DateTime.utc(2026, 2, 1, 10);

  group('CustomerSyncEngine.merge 覆盖率判定', () {
    test('远端独有写入 toSave', () {
      final CustomerMergeResult result = CustomerSyncEngine.merge(
        local: <CustomerContact>[],
        remote: <CustomerContact>[
          contact(uid: 'r1', name: '远端', updatedAt: base),
        ],
      );

      expect(result.toSave.single.uid, 'r1');
      expect(result.toPush, isEmpty);
      expect(result.remoteNewer, 1);
      expect(result.localNewer, 0);
    });

    test('本地独有写入 toPush', () {
      final CustomerMergeResult result = CustomerSyncEngine.merge(
        local: <CustomerContact>[
          contact(uid: 'l1', name: '本地', updatedAt: base),
        ],
        remote: <CustomerContact>[],
      );

      expect(result.toPush.single.uid, 'l1');
      expect(result.toSave, isEmpty);
      expect(result.remoteNewer, 0);
      expect(result.localNewer, 1);
    });

    test('远端更新时间更晚则远端胜', () {
      final CustomerMergeResult result = CustomerSyncEngine.merge(
        local: <CustomerContact>[
          contact(uid: 'u1', name: '本地旧', updatedAt: base),
        ],
        remote: <CustomerContact>[
          contact(
            uid: 'u1',
            name: '远端新',
            updatedAt: base.add(const Duration(minutes: 1)),
          ),
        ],
      );

      expect(result.toSave.single.name, '远端新');
      expect(result.toPush, isEmpty);
      expect(result.remoteNewer, 1);
    });

    test('本地更新时间更晚则本地胜', () {
      final CustomerMergeResult result = CustomerSyncEngine.merge(
        local: <CustomerContact>[
          contact(
            uid: 'u1',
            name: '本地新',
            updatedAt: base.add(const Duration(minutes: 2)),
          ),
        ],
        remote: <CustomerContact>[
          contact(uid: 'u1', name: '远端旧', updatedAt: base),
        ],
      );

      expect(result.toPush.single.name, '本地新');
      expect(result.toSave, isEmpty);
      expect(result.localNewer, 1);
    });

    test('时间相同靠版本号区分', () {
      final CustomerMergeResult remoteWins = CustomerSyncEngine.merge(
        local: <CustomerContact>[
          contact(uid: 'u1', name: '本地', version: 2, updatedAt: base),
        ],
        remote: <CustomerContact>[
          contact(uid: 'u1', name: '远端', version: 3, updatedAt: base),
        ],
      );
      expect(remoteWins.toSave.single.name, '远端');

      final CustomerMergeResult localWins = CustomerSyncEngine.merge(
        local: <CustomerContact>[
          contact(uid: 'u1', name: '本地', version: 5, updatedAt: base),
        ],
        remote: <CustomerContact>[
          contact(uid: 'u1', name: '远端', version: 4, updatedAt: base),
        ],
      );
      expect(localWins.toPush.single.name, '本地');
    });

    test('时间与版本都相同则以 PC Hub（远端）为准', () {
      final CustomerMergeResult result = CustomerSyncEngine.merge(
        local: <CustomerContact>[
          contact(uid: 'u1', name: '手机版', updatedAt: base),
        ],
        remote: <CustomerContact>[
          contact(uid: 'u1', name: 'PC 版', updatedAt: base),
        ],
      );

      expect(result.toSave.single.name, 'PC 版');
      expect(result.toPush, isEmpty);
    });
  });

  group('CustomerSyncEngine.merge 边界', () {
    test('同一请求内重复 uid 只取 updatedAt 最新的一条', () {
      final CustomerMergeResult result = CustomerSyncEngine.merge(
        local: <CustomerContact>[],
        remote: <CustomerContact>[
          contact(uid: 'dup', name: '旧', updatedAt: base),
          contact(
            uid: 'dup',
            name: '新',
            updatedAt: base.add(const Duration(minutes: 3)),
          ),
          contact(
              uid: 'dup',
              name: '更旧',
              updatedAt: base.subtract(const Duration(minutes: 1))),
        ],
      );

      expect(result.toSave.single.name, '新');
      expect(result.remoteNewer, 1);
    });

    test('uid 为空的记录被忽略', () {
      final CustomerMergeResult result = CustomerSyncEngine.merge(
        local: <CustomerContact>[
          contact(uid: '', name: '无 uid 本地', updatedAt: base),
        ],
        remote: <CustomerContact>[
          contact(uid: '', name: '无 uid 远端', updatedAt: base),
        ],
      );

      expect(result.toSave, isEmpty);
      expect(result.toPush, isEmpty);
      expect(result.remoteNewer, 0);
      expect(result.localNewer, 0);
    });

    test('多条混合时计数与内容互不串扰', () {
      final CustomerMergeResult result = CustomerSyncEngine.merge(
        local: <CustomerContact>[
          contact(uid: 'a', name: 'a-本地', updatedAt: base),
          contact(
            uid: 'b',
            name: 'b-本地新',
            updatedAt: base.add(const Duration(minutes: 5)),
          ),
          contact(uid: 'c', name: 'c-本地独有', updatedAt: base),
        ],
        remote: <CustomerContact>[
          contact(
            uid: 'a',
            name: 'a-远端新',
            updatedAt: base.add(const Duration(minutes: 1)),
          ),
          contact(uid: 'b', name: 'b-远端旧', updatedAt: base),
          contact(uid: 'd', name: 'd-远端独有', updatedAt: base),
        ],
      );

      expect(result.remoteNewer, 2);
      expect(result.localNewer, 2);
      expect(
        result.toSave.map((CustomerContact c) => c.uid).toSet(),
        <String>{'a', 'd'},
      );
      expect(
        result.toPush.map((CustomerContact c) => c.uid).toSet(),
        <String>{'b', 'c'},
      );
    });

    test('内容完全一致时以远端为准回传（幂等写回，不反向推送）', () {
      final CustomerContact same =
          contact(uid: 'u1', name: '同名', updatedAt: base);
      final CustomerMergeResult result = CustomerSyncEngine.merge(
        local: <CustomerContact>[same],
        remote: <CustomerContact>[same],
      );

      // 契约的兜底是「PC Hub 为准」，因此同版本同时间仍判远端胜。
      expect(result.toSave.single.uid, 'u1');
      expect(result.toPush, isEmpty);
      expect(result.remoteNewer, 1);
      expect(result.localNewer, 0);
    });
  });
}
