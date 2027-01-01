import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/finance/application/finance_preferences.dart';
import 'package:lifehub/features/finance/data/finance_repository.dart';
import 'package:lifehub/features/finance/presentation/finance_page.dart';
import 'package:lifehub/shared/ui/lifehub_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pump(
  WidgetTester tester,
  AppDatabase database, {
  Size size = const Size(390, 844),
  ThemeData? theme,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [databaseProvider.overrideWithValue(database)],
      child: MaterialApp(theme: theme, home: const FinancePage()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => initializeDateFormatting('zh_CN'));
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets(
    'quick additions preserve cents and evaluate the entered expression',
    (tester) async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      await _pump(tester, database);
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      final amount = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            (widget.decoration?.labelText?.startsWith('金额') ?? false),
      );
      await tester.ensureVisible(amount);
      await tester.enterText(amount, '12.34');
      await tester.tap(find.text('+10'));
      await tester.pump();
      expect(tester.widget<TextField>(amount).controller!.text, '22.34');
      await tester.enterText(amount, '25+15');
      await tester.tap(find.text('+10'));
      await tester.pump();
      expect(tester.widget<TextField>(amount).controller!.text, '50.00');
      await tester.enterText(amount, '12.34');
      await tester.tap(find.text('+50'));
      await tester.pump();
      expect(tester.widget<TextField>(amount).controller!.text, '62.34');
      await tester.enterText(amount, '0');
      await tester.tap(find.text('+10'));
      await tester.pump();
      expect(tester.widget<TextField>(amount).controller!.text, '10.00');
      await tester.enterText(amount, '无效算式');
      await tester.tap(find.text('+10'));
      await tester.pump();
      expect(tester.widget<TextField>(amount).controller!.text, '无效算式');
      await tester.tap(find.text('取消').last);
      await tester.pumpAndSettle();
    },
  );
  testWidgets('saving an unchanged decimal budget preserves its minor units', (
    tester,
  ) async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final preferences = await SharedPreferences.getInstance();
    final now = DateTime.now();
    await FinancePreferences(
      preferences,
    ).setMonthlyBudget(now.year, now.month, 123456);
    await _pump(tester, database);
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('设定月度支出预算'));
    await tester.pumpAndSettle();
    final amount = find.byType(TextField);
    expect(tester.widget<TextField>(amount).controller!.text, '1234.56');
    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await tester.pumpAndSettle();
    expect(
      FinancePreferences(preferences).getMonthlyBudget(now.year, now.month),
      123456,
    );
  });
  testWidgets('loading failure offers a retry instead of spinning forever', (
    tester,
  ) async {
    final database = AppDatabase.forTesting(
      NativeDatabase.memory(
        setup: (_) => throw StateError('test database unavailable'),
      ),
    );
    addTearDown(database.close);
    await _pump(tester, database);
    expect(find.text('财务数据加载失败，请重试'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '重试'), findsOneWidget);
  });

  testWidgets(
    'dark mode narrow layout, entry timestamps, and return-to-current-month shortcut work without overflow',
    (tester) async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final repo = FinanceRepository(database);
      final now = DateTime.now();
      final prefs = await SharedPreferences.getInstance();
      await FinancePreferences(
        prefs,
      ).setMonthlyBudget(now.year, now.month, 50000);

      await repo.create(
        FinanceDraft(
          direction: FinanceDirection.income,
          amountMinor: 120000,
          category: 'SALARY',
          occurredAt: DateTime(now.year, now.month, now.day, 9, 15),
          note: '月度工资入账',
        ),
      );
      await repo.create(
        FinanceDraft(
          direction: FinanceDirection.expense,
          amountMinor: 42050,
          category: 'FOOD',
          expenseNature: ExpenseNature.need,
          occurredAt: DateTime(now.year, now.month, now.day, 12, 30),
          note: '日常买菜与午餐',
        ),
      );
      await repo.create(
        FinanceDraft(
          direction: FinanceDirection.expense,
          amountMinor: 18500,
          category: 'ENTERTAINMENT',
          expenseNature: ExpenseNature.want,
          occurredAt: DateTime(now.year, now.month, now.day, 20, 45),
          note: '周末观影聚餐',
        ),
      );

      await _pump(
        tester,
        database,
        size: const Size(340, 800),
        theme: LifeHubTheme.dark(),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('回本月'), findsNothing);
      expect(find.byIcon(Icons.more_horiz), findsNothing);
      expect(find.text('本月已超支，请注意节约开支'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('日常买菜与午餐'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('12:30'), findsOneWidget);
      expect(find.text('20:45'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.drag(find.byType(Scrollable).first, const Offset(0, 500));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byTooltip('上个月'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('上个月'));
      await tester.pumpAndSettle();

      expect(find.text('回本月'), findsOneWidget);
      expect(find.text('本月暂无记录，轻触右下角「记一笔」添加'), findsOneWidget);

      await tester.tap(find.text('回本月'));
      await tester.pumpAndSettle();

      expect(find.text('回本月'), findsNothing);
      expect(find.text('${now.year}年${now.month}月'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
