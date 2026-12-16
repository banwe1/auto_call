import 'package:auto_call_pc/pc_hub/pc_hub_ui_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PcHubUiState v5 新增字段', () {
    test('默认值：边框关、护眼关、豆沙绿、5 分钟', () {
      final PcHubUiState state = PcHubUiState.empty;
      expect(state.showGridBorders, isFalse);
      expect(state.eyeCareEnabled, isFalse);
      expect(state.eyeCareColor, 0xFFC7EDCC);
      expect(state.autoLockMinutes, 5);
    });

    test('copyWith 可单独修改新字段且不影响其它字段', () {
      final PcHubUiState base = PcHubUiState.empty.copyWith(
        dataFontSize: 15,
        showGridBorders: true,
        eyeCareEnabled: true,
        eyeCareColor: 0xFFFFF2CC,
        autoLockMinutes: 0,
      );
      expect(base.showGridBorders, isTrue);
      expect(base.eyeCareEnabled, isTrue);
      expect(base.eyeCareColor, 0xFFFFF2CC);
      expect(base.autoLockMinutes, 0);
      expect(base.dataFontSize, 15);

      final PcHubUiState next = base.copyWith(eyeCareEnabled: false);
      expect(next.eyeCareEnabled, isFalse);
      expect(next.showGridBorders, isTrue);
      expect(next.eyeCareColor, 0xFFFFF2CC);
    });

    test('toJson 版本为 8 且包含新字段', () {
      final Map<String, dynamic> json = PcHubUiState.empty
          .copyWith(showGridBorders: true, recordsMaxLines: 20)
          .toJson();
      expect(json['version'], 8);
      expect(json['showGridBorders'], isTrue);
      expect(json['eyeCareEnabled'], isFalse);
      expect(json['eyeCareColor'], 0xFFC7EDCC);
      expect(json['autoLockMinutes'], 5);
      expect(json['recordsMaxLines'], 20);
    });

    test('JSON 往返保留新字段', () {
      final PcHubUiState original = PcHubUiState.empty.copyWith(
        showGridBorders: true,
        eyeCareEnabled: true,
        eyeCareColor: 0xFFE6F4EA,
        autoLockMinutes: 30,
      );
      final PcHubUiState restored = PcHubUiState.fromJson(original.toJson());
      expect(restored, original);
    });

    test('旧 JSON（v4，无新字段）回退默认值', () {
      final PcHubUiState restored = PcHubUiState.fromJson(<String, dynamic>{
        'version': 4,
        'dataFontSize': 13.5,
      });
      expect(restored.dataFontSize, 13.5);
      expect(restored.showGridBorders, isFalse);
      expect(restored.eyeCareEnabled, isFalse);
      expect(restored.eyeCareColor, 0xFFC7EDCC);
      expect(restored.autoLockMinutes, 5);
      expect(restored.recordsMaxLines, 10);
    });

    test('非法颜色/分钟数回退默认值', () {
      final PcHubUiState restored = PcHubUiState.fromJson(<String, dynamic>{
        'eyeCareColor': -1,
        'autoLockMinutes': -5,
      });
      expect(restored.eyeCareColor, 0xFFC7EDCC);
      expect(restored.autoLockMinutes, 5);

      final PcHubUiState nonPreset = PcHubUiState.fromJson(<String, dynamic>{
        'autoLockMinutes': 7,
      });
      expect(nonPreset.autoLockMinutes, 5);
    });
  });
}
