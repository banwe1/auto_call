import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:test/test.dart';

CustomerContact buildContact({
  String uid = 'u1',
  String name = '张三',
  String phone = '13800138000',
  String? phone2,
  String tag = '客户',
  int rating = 1,
  Map<String, dynamic> note = const <String, dynamic>{
    'uid': 'u1',
    'type': 'A',
  },
  int version = 1,
  DateTime? updatedAt,
  DateTime? deletedAt,
  String? sourceDeviceId,
}) {
  return CustomerContact(
    uid: uid,
    name: name,
    phone: phone,
    phone2: phone2,
    tag: tag,
    rating: rating,
    createdAt: DateTime.utc(2026, 1, 1, 9),
    note: note,
    version: version,
    updatedAt: updatedAt ?? DateTime.utc(2026, 1, 2, 10),
    deletedAt: deletedAt,
    sourceDeviceId: sourceDeviceId,
  );
}

void main() {
  group('CustomerContact JSON', () {
    test('往返保留全部字段', () {
      final CustomerContact original = buildContact(
        phone2: '13700137000',
        rating: 4,
        note: <String, dynamic>{'uid': 'u1', 'type': 'B', 'remark': '老客户'},
        version: 7,
        deletedAt: DateTime.utc(2026, 2, 1),
      );

      final CustomerContact decoded =
          CustomerContact.fromJson(original.toJson());

      expect(decoded.uid, 'u1');
      expect(decoded.name, '张三');
      expect(decoded.phone, '13800138000');
      expect(decoded.phone2, '13700137000');
      expect(decoded.tag, '客户');
      expect(decoded.rating, 4);
      expect(decoded.createdAt, DateTime.utc(2026, 1, 1, 9));
      expect(decoded.note['type'], 'B');
      expect(decoded.note['remark'], '老客户');
      expect(decoded.version, 7);
      expect(decoded.updatedAt, DateTime.utc(2026, 1, 2, 10));
      expect(decoded.deletedAt, DateTime.utc(2026, 2, 1));
      expect(decoded.deleted, isTrue);
    });

    test('缺字段时回退默认值，空 phone2 归一为 null', () {
      final CustomerContact decoded =
          CustomerContact.fromJson(<String, dynamic>{
        'uid': 'u2',
        'phone': '13800138001',
        'phone2': '   ',
      });

      expect(decoded.uid, 'u2');
      expect(decoded.name, '');
      expect(decoded.phone2, isNull);
      expect(decoded.tag, '');
      expect(decoded.rating, 1);
      expect(decoded.version, 0);
      expect(decoded.note, isEmpty);
      expect(decoded.createdAt, DateTime.fromMillisecondsSinceEpoch(0));
      // updatedAt 缺失时回退到 createdAt，避免排序把空值当"最新"。
      expect(decoded.updatedAt, decoded.createdAt);
      expect(decoded.deleted, isFalse);
    });

    test('recordId 与 uid 同值，sourceDeviceId 可往返', () {
      final CustomerContact original = buildContact(
        sourceDeviceId: 'phone-device-1',
      );
      final Map<String, dynamic> json = original.toJson();

      expect(original.recordId, 'u1');
      expect(json['recordId'], 'u1');
      expect(json['sourceDeviceId'], 'phone-device-1');

      final CustomerContact decoded = CustomerContact.fromJson(json);
      expect(decoded.uid, 'u1');
      expect(decoded.recordId, 'u1');
      expect(decoded.sourceDeviceId, 'phone-device-1');
    });

    test('旧载体只有 recordId 时回退为 uid', () {
      final CustomerContact decoded = CustomerContact.fromJson(
        <String, dynamic>{'recordId': 'rid-9', 'phone': '13800138000'},
      );
      expect(decoded.uid, 'rid-9');
      expect(decoded.recordId, 'rid-9');
      expect(decoded.sourceDeviceId, isNull);
    });

    test('sourceDeviceId 为空时不写入 JSON', () {
      final Map<String, dynamic> json = buildContact().toJson();
      expect(json.containsKey('sourceDeviceId'), isFalse);
    });

    test('空 phone2 与未删除时不写入 JSON', () {
      final Map<String, dynamic> json = buildContact().toJson();
      expect(json.containsKey('phone2'), isFalse);
      expect(json.containsKey('deletedAt'), isFalse);
      expect(json.containsKey('note'), isTrue);
    });

    test('note 为不可变视图', () {
      final CustomerContact contact = buildContact();
      expect(
        () => contact.note['type'] = 'C',
        throwsUnsupportedError,
      );
    });
  });

  group('CustomerContact.copyWith', () {
    test('只覆盖传入字段，未传字段保持原值', () {
      final CustomerContact base =
          buildContact(phone2: '13700137000', version: 3);
      final CustomerContact copy = base.copyWith(name: '李四', version: 4);

      expect(copy.name, '李四');
      expect(copy.version, 4);
      expect(copy.uid, base.uid);
      expect(copy.phone2, '13700137000');
      expect(copy.updatedAt, base.updatedAt);
    });

    test('传 null 无法清除 deletedAt（恢复需重建对象）', () {
      final CustomerContact tombstone =
          buildContact(deletedAt: DateTime.utc(2026, 3, 1));
      expect(tombstone.copyWith(version: 9).deleted, isTrue);
    });
  });
}
