import 'package:auto_call_pc/pc_hub/table/contact_table_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ContactTableController.toggleChecked', () {
    test('普通点击切换单行并记录锚点', () {
      final ContactTableController controller = ContactTableController();
      addTearDown(controller.dispose);
      const List<String> page = <String>['a', 'b', 'c', 'd'];

      controller.toggleChecked('b', page);
      expect(controller.isChecked('b'), isTrue);
      expect(controller.checkedCount, 1);
      expect(controller.anchorUid, 'b');
    });

    test('Shift 从锚点到当前行整段设为同一状态', () {
      final ContactTableController controller = ContactTableController();
      addTearDown(controller.dispose);
      const List<String> page = <String>['a', 'b', 'c', 'd'];

      controller.toggleChecked('b', page);
      controller.toggleChecked('d', page, range: true);
      expect(<String>['a', 'b', 'c', 'd'].where(controller.isChecked), <String>[
        'b',
        'c',
        'd',
      ]);
      expect(controller.checkedCount, 3);

      controller.toggleChecked('a', page, range: true);
      // 当前行 a 未勾选 → 整段 a..d 全部勾选。
      expect(controller.checkedCount, 4);
    });

    test('clearChecked 清空并重置锚点', () {
      final ContactTableController controller = ContactTableController();
      addTearDown(controller.dispose);
      controller.toggleChecked('a', const <String>['a', 'b']);
      controller.clearChecked();
      expect(controller.checkedCount, 0);
      expect(controller.anchorUid, isNull);
    });
  });
}
