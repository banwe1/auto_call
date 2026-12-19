import 'package:auto_call_pc/pc_hub/wps/wps_dial_planner.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('computeCapacity', () {
    test('单台上限 × 次数 × 在线机数', () {
      expect(computeCapacity(10, 1, 2), 20);
      expect(computeCapacity(5, 3, 4), 60);
    });

    test('单次上限为 0 视为不限（返回大值）', () {
      expect(computeCapacity(0, 1, 2), greaterThan(1000000));
    });

    test('无在线机容量为 0', () {
      expect(computeCapacity(10, 1, 0), 0);
    });
  });

  group('validateAndPlan', () {
    test('规范化/去重/过滤非法', () {
      final WpsPlanResult r = validateAndPlan(
        rawNumbers: <String>[
          '13800000000',
          '138-0000-0000',
          'abc',
          '12345678901',
        ],
        deviceIds: <String>['d1'],
        perPhoneLimit: 10,
        roundsPerPhone: 1,
        totalLimit: 0,
      );
      expect(r.accepted, <String>['13800000000', '12345678901']);
      expect(r.duplicated, 1);
      expect(r.rejected, <String>['abc']);
      expect(r.deviceTasks.length, 1);
      expect(r.deviceTasks.first.rounds.length, 1);
    });

    test('按容量截断并记录 truncated', () {
      final List<String> nums = <String>[
        for (int i = 0; i < 5; i++) '1380000000$i',
      ];
      final WpsPlanResult r = validateAndPlan(
        rawNumbers: nums,
        deviceIds: <String>['d1'],
        perPhoneLimit: 2,
        roundsPerPhone: 1,
        totalLimit: 0,
      );
      expect(r.accepted.length, 2);
      expect(r.truncated, 3);
    });

    test('每台按次数分轮，每轮不超过单次上限', () {
      final List<String> nums = <String>[
        for (int i = 0; i < 4; i++) '1380000000$i',
      ];
      final WpsPlanResult r = validateAndPlan(
        rawNumbers: nums,
        deviceIds: <String>['d1'],
        perPhoneLimit: 2,
        roundsPerPhone: 2,
        totalLimit: 0,
      );
      expect(r.deviceTasks.length, 1);
      expect(r.deviceTasks.first.rounds.length, 2);
      expect(r.deviceTasks.first.rounds[0].length, 2);
      expect(r.deviceTasks.first.rounds[1].length, 2);
    });

    test('多机轮转：号码不重复且覆盖全部', () {
      final List<String> nums = <String>[
        for (int i = 0; i < 5; i++) '1380000000$i',
      ];
      final WpsPlanResult r = validateAndPlan(
        rawNumbers: nums,
        deviceIds: <String>['d1', 'd2'],
        perPhoneLimit: 10,
        roundsPerPhone: 1,
        totalLimit: 0,
      );
      final List<String> merged = <String>[
        for (final WpsDevicePlan dp in r.deviceTasks)
          for (final List<String> round in dp.rounds) ...round,
      ];
      expect(merged.toSet().length, merged.length);
      expect(merged.toSet(), r.accepted.toSet());
    });

    test('totalLimit 超过容量时 limitExceeded', () {
      final List<String> nums = <String>[
        for (int i = 0; i < 5; i++) '1380000000$i',
      ];
      final WpsPlanResult r = validateAndPlan(
        rawNumbers: nums,
        deviceIds: <String>['d1'],
        perPhoneLimit: 1,
        roundsPerPhone: 1,
        totalLimit: 5,
      );
      expect(r.limitExceeded, isTrue);
      expect(r.capacity, 1);
    });
  });
}
