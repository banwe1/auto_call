import 'package:flutter_test/flutter_test.dart';

import 'package:auto_call_pc/main.dart';

void main() {
  testWidgets('PC Hub 显示共享契约状态', (WidgetTester tester) async {
    await tester.pumpWidget(const PcHubApp());
    expect(find.text('Auto Call PC Hub'), findsOneWidget);
    expect(find.text('共享契约已接通'), findsOneWidget);
    expect(find.textContaining('协议 v1'), findsOneWidget);
    expect(find.textContaining('远端更新 1 条'), findsOneWidget);
  });
}
