import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/dial/dial_selection.dart';
import 'package:auto_call_pc/pc_hub/dial/dial_task_distributor.dart';
import 'package:flutter_test/flutter_test.dart';

CustomerContact _c(
  String uid, {
  String? phone,
  String? phone2,
  String? phone3,
  DateTime? createdAt,
}) {
  return CustomerContact(
    uid: uid,
    name: '客户$uid',
    phone: phone ?? '13800000000',
    phone2: phone2,
    tag: '客户',
    rating: 1,
    createdAt: createdAt ?? DateTime(2026, 12, 1),
    note: <String, dynamic>{
      'phone3': ?phone3,
      'intervalDays': 2,
      'contactAt': (createdAt ?? DateTime(2026, 12, 1)).toIso8601String(),
    },
    version: 1,
    updatedAt: DateTime(2026, 12, 2),
  );
}

void main() {
  group('isDialablePhone', () {
    test('非空且至少 3 位数字才算有效', () {
      expect(isDialablePhone('13800000000'), isTrue);
      expect(isDialablePhone('  123  '), isTrue);
      expect(isDialablePhone('12'), isFalse);
      expect(isDialablePhone('无'), isFalse);
      expect(isDialablePhone('   '), isFalse);
    });
  });

  group('buildDialPool', () {
    test('严格按传入顺序自上而下，不按逾期重排', () {
      // 第一行是“未来”日期，第二行才逾期；输入顺序必须原样保留。
      final List<CustomerContact> ordered = <CustomerContact>[
        _c('first', phone: '13800000001', createdAt: DateTime(2026, 12, 20)),
        _c('second', phone: '13800000002', createdAt: DateTime(2026, 11, 1)),
      ];
      final List<DialCandidate> pool = buildDialPool(ordered, maxItems: 10);
      expect(pool.map((DialCandidate c) => c.uid), <String>['first', 'second']);
    });

    test('同一客户 3 个号码都带出，全局按号码去重', () {
      final List<DialCandidate> pool = buildDialPool(<CustomerContact>[
        _c('a', phone: '1111111', phone2: '2222222', phone3: '3333333'),
        _c('b', phone: '2222222', phone2: '4444444'),
      ], maxItems: 10);
      expect(pool.map((DialCandidate c) => c.phone), <String>[
        '1111111',
        '2222222',
        '3333333',
        '4444444',
      ]);
      expect(pool.map((DialCandidate c) => c.source), <DialPhoneSource>[
        DialPhoneSource.phone1,
        DialPhoneSource.phone2,
        DialPhoneSource.phone3,
        DialPhoneSource.phone2,
      ]);
    });

    test('跳过空号/短号，最多取 maxItems 条', () {
      final List<DialCandidate> pool = buildDialPool(<CustomerContact>[
        _c('a', phone: '', phone2: '12'),
        _c('b', phone: '123456'),
        _c('c', phone: '654321'),
      ], maxItems: 1);
      expect(pool, hasLength(1));
      expect(pool.single.phone, '123456');
    });
  });

  group('DialSelectionPlan', () {
    test('智能模式取前 N 条、备用 N 条；删除后自动补位', () {
      final List<CustomerContact> contacts = <CustomerContact>[
        for (int i = 0; i < 15; i++)
          _c('u$i', phone: '13800000${i.toString().padLeft(3, '0')}'),
      ];
      final DialSelectionPlan plan = DialSelectionPlan.smart(contacts, 10);
      expect(plan.activeCount, 10);
      expect(plan.reserveCount, 5);
      expect(plan.active.first.phone, '13800000000');

      plan.removeAt(0);
      expect(plan.activeCount, 10);
      expect(plan.reserveCount, 4);
      // 备用队首补到被删除的位置。
      expect(plan.active[0].phone, '13800000010');
    });

    test('备用耗尽后删除才减少数量', () {
      final List<CustomerContact> contacts = <CustomerContact>[
        for (int i = 0; i < 4; i++) _c('u$i', phone: '1390000000$i'),
      ];
      final DialSelectionPlan plan = DialSelectionPlan.smart(contacts, 3);
      expect(plan.activeCount, 3);
      expect(plan.reserveCount, 1);
      plan.removeAt(0); // 用掉唯一备用
      expect(plan.activeCount, 3);
      expect(plan.reserveCount, 0);
      plan.removeAt(0); // 无备用，数量减少
      expect(plan.activeCount, 2);
    });

    test('手动模式包含全部号码、无备用、不受 N 限制', () {
      final List<CustomerContact> contacts = <CustomerContact>[
        _c('a', phone: '1111111', phone2: '2222222'),
        _c('b', phone: '3333333'),
      ];
      final DialSelectionPlan plan = DialSelectionPlan.manual(contacts);
      expect(plan.smartMode, isFalse);
      expect(plan.activeCount, 3);
      expect(plan.reserveCount, 0);
    });
  });

  group('distributeItems', () {
    test('多台手机按轮询分配，保持顺序', () {
      final List<List<int>> buckets = distributeItems<int>(<int>[
        1,
        2,
        3,
        4,
        5,
      ], 2);
      expect(buckets, <List<int>>[
        <int>[1, 3, 5],
        <int>[2, 4],
      ]);
    });

    test('单台手机获得全部，0 台返回空', () {
      expect(distributeItems<String>(<String>['a', 'b'], 1), <List<String>>[
        <String>['a', 'b'],
      ]);
      expect(distributeItems<String>(<String>['a'], 0), isEmpty);
    });
  });
}
