import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:auto_call/components/CustomerTile.dart';
import 'package:auto_call/constants/AppConstants.dart';
import 'package:auto_call/viewmodels/Customer.dart';

/// 构造一个测试用客户（字段与 Isar 模型一致）
Customer _customer({
  String tag = '初访',
  int rating = 3,
  String? note,
}) {
  return Customer()
    ..id = 1
    ..name = '张三'
    ..phone = '13800138000'
    ..tag = tag
    ..createdAt = DateTime(2026, 12, 2, 9, 5, 7)
    ..rating = rating
    ..note = note;
}

Widget _wrap(Widget child) {
  return MaterialApp(
    theme: ThemeData(useMaterial3: true),
    home: Scaffold(body: child),
  );
}

void main() {
  group('跟进状态配色', () {
    test('五个新选项各用自己的颜色', () {
      expect(AppConstants.followStatusColor('初访'), AppColors.FOLLOW_INITIAL);
      expect(AppConstants.followStatusColor('意向'), AppColors.FOLLOW_INTENT);
      expect(AppConstants.followStatusColor('报价'), AppColors.FOLLOW_QUOTE);
      expect(AppConstants.followStatusColor('成交'), AppColors.FOLLOW_DEAL);
      expect(AppConstants.followStatusColor('流失'), AppColors.FOLLOW_LOST);
    });

    test('旧数据归一化后取同色', () {
      expect(AppConstants.followStatusColor('已成交'), AppColors.FOLLOW_DEAL);
      expect(AppConstants.followStatusColor('无效'), AppColors.FOLLOW_LOST);
      expect(AppConstants.followStatusColor('跟进中'), AppColors.FOLLOW_INTENT);
    });

    test('无法识别的状态回退主题蓝', () {
      expect(AppConstants.followStatusColor(''), AppColors.PRIMARY);
      expect(AppConstants.followStatusColor('别的状态'), AppColors.PRIMARY);
    });
  });

  testWidgets('状态标签按跟进状态配色并显示归一化文案', (WidgetTester tester) async {
    await tester.pumpWidget(
      _wrap(
        CustomerTile(
          customer: _customer(tag: '已成交'),
          onTap: () {},
        ),
      ),
    );

    // 旧数据「已成交」显示为「成交」，颜色为成交橙
    expect(find.text('成交'), findsOneWidget);
    final Container chip = tester.widget<Container>(
      find
          .ancestor(of: find.text('成交'), matching: find.byType(Container))
          .first,
    );
    expect((chip.decoration! as BoxDecoration).color, AppColors.FOLLOW_DEAL);
  });

  testWidgets('创建时间格式为 yyyy年MM月dd日 HH:mm:ss', (WidgetTester tester) async {
    await tester.pumpWidget(
      _wrap(
        CustomerTile(
          customer: _customer(),
          onTap: () {},
        ),
      ),
    );

    expect(find.text('2026年12月02日 09:05:07'), findsOneWidget);
  });

  testWidgets('未收藏为空心灰心，收藏后变红心', (WidgetTester tester) async {
    await tester.pumpWidget(
      _wrap(
        CustomerTile(
          customer: _customer(),
          onTap: () {},
        ),
      ),
    );

    expect(find.byIcon(Icons.favorite_border), findsOneWidget);
    expect(find.byIcon(Icons.favorite), findsNothing);

    await tester.pumpWidget(
      _wrap(
        CustomerTile(
          customer: _customer(note: '{"fav":true}'),
          onTap: () {},
        ),
      ),
    );
    await tester.pump();

    expect(find.byIcon(Icons.favorite), findsOneWidget);
    final Icon heart = tester.widget<Icon>(find.byIcon(Icons.favorite));
    expect(heart.color, AppColors.FAVORITE);
  });

  testWidgets('点击红心触发回调，且不触发整行 onTap', (WidgetTester tester) async {
    int favoriteTaps = 0;
    int rowTaps = 0;

    await tester.pumpWidget(
      _wrap(
        CustomerTile(
          customer: _customer(note: '{"fav":true}'),
          onTap: () => rowTaps++,
          onFavoriteToggle: () => favoriteTaps++,
        ),
      ),
    );

    await tester.tap(find.byIcon(Icons.favorite));
    await tester.pump();

    expect(favoriteTaps, 1);
    expect(rowTaps, 0);
  });

  testWidgets('星级数量跟随 rating', (WidgetTester tester) async {
    await tester.pumpWidget(
      _wrap(
        CustomerTile(
          customer: _customer(rating: 3),
          onTap: () {},
        ),
      ),
    );

    expect(find.byIcon(Icons.star), findsNWidgets(3));
    expect(find.byIcon(Icons.star_border), findsNWidgets(2));
  });
}
