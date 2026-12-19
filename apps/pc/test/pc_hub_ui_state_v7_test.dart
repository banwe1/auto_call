import 'package:auto_call_pc/pc_hub/pc_hub_ui_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PcHubUiState v7 拨号与空页签偏好', () {
    test(
      'extraTags / dialMaxItems / dialAutoStart / dialLastDeviceIds 往返保留',
      () {
        const PcHubUiState state = PcHubUiState(
          extraTags: <String>['空表A', '空表B'],
          dialMaxItems: 15,
          dialAutoStart: false,
          dialLastDeviceIds: <String>['dev-1', 'dev-2'],
        );
        final PcHubUiState restored = PcHubUiState.fromJson(state.toJson());
        expect(restored, state);
        expect(restored.extraTags, <String>['空表A', '空表B']);
        expect(restored.dialMaxItems, 15);
        expect(restored.dialAutoStart, isFalse);
        expect(restored.dialLastDeviceIds, <String>['dev-1', 'dev-2']);
      },
    );

    test('旧版 JSON 缺失字段用默认值', () {
      final PcHubUiState state = PcHubUiState.fromJson(<String, dynamic>{});
      expect(state.extraTags, isEmpty);
      expect(state.dialMaxItems, 10);
      expect(state.dialAutoStart, isTrue);
      expect(state.dialLastDeviceIds, isEmpty);
    });

    test('非法取号数量与重复项被校正', () {
      final PcHubUiState bad = PcHubUiState.fromJson(<String, dynamic>{
        'dialMaxItems': 0,
        'extraTags': <dynamic>['A', 'A', '', 3],
        'dialLastDeviceIds': <dynamic>['d1', 'd1', ''],
      });
      expect(bad.dialMaxItems, 10);
      expect(bad.extraTags, <String>['A']);
      expect(bad.dialLastDeviceIds, <String>['d1']);

      expect(
        PcHubUiState.fromJson(<String, dynamic>{'dialMaxItems': 1000})
            .dialMaxItems,
        10,
      );
    });
  });
}
