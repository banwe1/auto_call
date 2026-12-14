import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/contact_dedupe.dart';
import 'package:flutter_test/flutter_test.dart';

CustomerContact buildContact({
  required String uid,
  required String phone,
  String name = '老王',
  String tag = '客户',
  String? phone2,
  int version = 1,
  int rating = 1,
  DateTime? updatedAt,
  DateTime? deletedAt,
  Map<String, dynamic> extraNote = const <String, dynamic>{},
}) {
  return CustomerContact(
    uid: uid,
    name: name,
    phone: phone,
    phone2: phone2,
    tag: tag,
    rating: rating,
    createdAt: DateTime(2026, 1, 1),
    note: <String, dynamic>{
      'uid': uid,
      'type': 'A',
      'intervalDays': 7,
      ...extraNote,
    },
    version: version,
    updatedAt: updatedAt ?? DateTime(2026, 2, 1),
    deletedAt: deletedAt,
  );
}

void main() {
  group('ContactDedupe.scan', () {
    test('电话按数字归一化分到同一组', () {
      final List<DedupeGroup> groups = ContactDedupe.scan(<CustomerContact>[
        buildContact(uid: 'u1', phone: '13800000001'),
        buildContact(uid: 'u2', phone: '138-0000-0001'),
        buildContact(uid: 'u3', phone: '13900000002'),
      ]);
      expect(groups.length, 1);
      expect(groups.single.primary.uid, 'u1');
      expect(groups.single.duplicates.single.uid, 'u2');
    });

    test('已删除记录与空电话不参与查重', () {
      final List<DedupeGroup> groups = ContactDedupe.scan(<CustomerContact>[
        buildContact(uid: 'u1', phone: '13800000001'),
        buildContact(
          uid: 'u2',
          phone: '13800000001',
          deletedAt: DateTime(2026, 3, 1),
        ),
        buildContact(uid: 'u3', phone: ''),
        buildContact(uid: 'u4', phone: '--'),
      ]);
      expect(groups, isEmpty);
    });

    test('primary 取更新时间最新，其次版本最高', () {
      final List<DedupeGroup> groups = ContactDedupe.scan(<CustomerContact>[
        buildContact(uid: 'old', phone: '13800000001', version: 9),
        buildContact(
          uid: 'fresh',
          phone: '13800000001',
          version: 2,
          updatedAt: DateTime(2026, 5, 1),
        ),
      ]);
      expect(groups.single.primary.uid, 'fresh');
      expect(groups.single.duplicates.single.uid, 'old');
    });
  });

  group('ContactDedupe.merge', () {
    test('保留 UID / 创建时间 / 评分，空字段从重复项补齐', () {
      final DateTime now = DateTime(2026, 6, 1);
      final DedupeGroup group = DedupeGroup(
        primary: buildContact(
          uid: 'keep',
          phone: '13800000001',
          name: '13800000001',
          rating: 4,
          version: 3,
        ),
        duplicates: <CustomerContact>[
          buildContact(
            uid: 'dup',
            phone: '138-0000-0001',
            name: '张三',
            phone2: '13700000009',
            tag: 'VIP',
            version: 5,
            extraNote: <String, dynamic>{
              'remark': '老客户',
              'contactAt': '2026-03-02T10:00:00.000',
              'intervalDays': 30,
            },
          ),
        ],
      );

      final CustomerContact merged = ContactDedupe.merge(group, now: now);

      expect(merged.uid, 'keep');
      expect(merged.createdAt, DateTime(2026, 1, 1));
      expect(merged.rating, 4);
      expect(merged.name, '张三');
      expect(merged.phone2, '13700000009');
      expect(merged.tag, 'VIP');
      expect(merged.phone, '13800000001');
      expect(merged.note['remark'], '老客户');
      expect(merged.note['intervalDays'], 30);
      expect(merged.note['contactAt'], contains('2026-03-02'));
      expect(merged.note['uid'], 'keep');
      expect(merged.version, 6);
      expect(merged.updatedAt, now);
      expect(merged.deletedAt, isNull);
    });

    test('records 拼接去重并保持首次出现顺序', () {
      final DedupeGroup group = DedupeGroup(
        primary: buildContact(
          uid: 'a',
          phone: '13800000001',
          extraNote: <String, dynamic>{
            'records': <dynamic>['2026-01-02 已拨', '2026-01-05 未接'],
          },
        ),
        duplicates: <CustomerContact>[
          buildContact(
            uid: 'b',
            phone: '13800000001',
            extraNote: <String, dynamic>{
              'records': <dynamic>['2026-01-05 未接', '2026-01-09 已接通'],
            },
          ),
        ],
      );

      final CustomerContact merged = ContactDedupe.merge(group);
      expect(merged.note['records'], <dynamic>[
        '2026-01-02 已拨',
        '2026-01-05 未接',
        '2026-01-09 已接通',
      ]);
    });
  });

  group('ContactDedupe.findActiveByPhone', () {
    test('按归一化号码命中活跃记录，跳过已删除与空号', () {
      final List<CustomerContact> contacts = <CustomerContact>[
        buildContact(uid: 'a', phone: '13800000001'),
        buildContact(
          uid: 'b',
          phone: '13800000001',
          deletedAt: DateTime(2026, 3, 1),
        ),
      ];

      expect(
        ContactDedupe.findActiveByPhone(contacts, '138-0000-0001')?.uid,
        'a',
      );
      expect(ContactDedupe.findActiveByPhone(contacts, '13700000000'), isNull);
      expect(ContactDedupe.findActiveByPhone(contacts, ''), isNull);
      expect(ContactDedupe.findActiveByPhone(contacts, '--'), isNull);
    });
  });

  group('ContactDedupe.tombstones', () {
    test('重复项写删除标记并提升版本', () {
      final DateTime now = DateTime(2026, 6, 1);
      final DedupeGroup group = DedupeGroup(
        primary: buildContact(uid: 'a', phone: '13800000001'),
        duplicates: <CustomerContact>[
          buildContact(uid: 'b', phone: '13800000001', version: 4),
        ],
      );

      final List<CustomerContact> tombstones = ContactDedupe.tombstones(
        group,
        now: now,
      );
      expect(tombstones.length, 1);
      expect(tombstones.single.uid, 'b');
      expect(tombstones.single.deleted, isTrue);
      expect(tombstones.single.deletedAt, now);
      expect(tombstones.single.version, 5);
      expect(tombstones.single.updatedAt, now);
    });
  });
}
