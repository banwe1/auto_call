import 'package:auto_call_pc/main.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_server.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('PC Hub 首页渲染状态与工具栏', (WidgetTester tester) async {
    final PcHubServer server = PcHubServer(
      port: 0,
      storage: InMemoryPcHubStorage(),
    );
    addTearDown(server.stop);

    await tester.pumpWidget(
      MaterialApp(home: PcHubHomePage(server: server, autoStart: false)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Auto Call PC Hub'), findsOneWidget);
    expect(find.textContaining('配对码'), findsOneWidget);
    expect(find.text('新增'), findsWidgets);
    expect(find.textContaining('暂无客户'), findsOneWidget);
  });
}
