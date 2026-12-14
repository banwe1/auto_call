import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:test/test.dart';

void main() {
  group('SyncAck', () {
    test('解析 acked / rejected / toAdopt / serverTime / stats', () {
      final SyncAck ack = SyncAck.fromJson(<String, dynamic>{
        'serverTime': '2026-12-13T10:00:01Z',
        'acked': <String, dynamic>{
          'contact': <dynamic>['u1', '', 'u2'],
          'callLog': <dynamic>['c1'],
        },
        'rejected': <dynamic>[
          <String, dynamic>{
            'entityType': 'contact',
            'recordId': 'u3',
            'reason': 'invalid_payload',
          },
        ],
        'toAdopt': <dynamic>[
          <String, dynamic>{
            'uid': 'u2',
            'recordId': 'u2',
            'name': 'PC 版本',
            'phone': '13800138000',
            'version': 2,
            'updatedAt': '2026-12-13T10:00:00Z',
          },
        ],
        'stats': <String, dynamic>{
          'inserted': 1,
          'updated': 1,
          'unchanged': 0,
        },
      });

      expect(ack.isAcked('contact', 'u1'), isTrue);
      expect(ack.isAcked('contact', 'u2'), isTrue);
      expect(ack.isAcked('contact', 'u3'), isFalse);
      expect(ack.ackedCount, 3);
      expect(ack.rejected.single.entityType, 'contact');
      expect(ack.rejected.single.reason, 'invalid_payload');
      expect(
        ack.rejected.single.reason,
        SyncRejection.reasonInvalidPayload,
      );
      expect(SyncRejection.reasonMissingRecordId, 'missing_record_id');
      expect(ack.toAdopt.single.name, 'PC 版本');
      expect(ack.serverTime, DateTime.utc(2026, 12, 13, 10, 0, 1));
      expect(ack.inserted, 1);
      expect(ack.updated, 1);
      expect(ack.unchanged, 0);
    });

    test('toJson 再 fromJson 保留 ACK 关键字段', () {
      final SyncAck original = SyncAck(
        acked: <String, List<String>>{
          'contact': <String>['u1'],
        },
        serverTime: DateTime.utc(2026, 12, 13, 10),
        inserted: 1,
      );
      final SyncAck decoded = SyncAck.fromJson(original.toJson());

      expect(decoded.isAcked('contact', 'u1'), isTrue);
      expect(decoded.serverTime, original.serverTime);
      expect(decoded.inserted, 1);
    });
  });
}
