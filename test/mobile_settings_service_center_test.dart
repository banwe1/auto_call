import 'package:auto_call/constants/AppConstants.dart';
import 'package:auto_call/pages/settings/index.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('服务中心包含应用锁入口，且不再出现后台管理', (WidgetTester tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: SettingsPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(AppConstants.LABEL_SERVICE_CENTER), findsOneWidget);
    expect(find.text('应用锁'), findsOneWidget);
    expect(find.text('后台管理'), findsNothing);
  });
}
