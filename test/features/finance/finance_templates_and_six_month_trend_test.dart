import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/finance/application/finance_preferences.dart';
import 'package:lifehub/features/finance/data/finance_repository.dart';
import 'package:lifehub/features/finance/presentation/finance_analytics_page.dart';
import 'package:lifehub/shared/ui/lifehub_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('zh_CN');
  });

  test('FinancePreferences loads defaults, adds and removes quick templates',
      () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final fp = FinancePreferences(prefs);

    final initial = fp.getQuickTemplates();
    expect(initial.length, FinanceQuickTemplate.defaults.length);

    final added = await fp.addQuickTemplate(
      const FinanceQuickTemplate(
        id: 'tpl_gym',
        label: '健身次卡',
        direction: 'EXPENSE',
        category: 'SPORTS',
        amountMinor: 3500,
        note: '健身房',
      ),
    );
    expect(added.first.label, '健身次卡');

    final removed = await fp.removeQuickTemplate('tpl_gym');
    expect(removed.any((t) => t.id == 'tpl_gym'), isFalse);
  });

  testWidgets(
      'FinanceAnalyticsPage renders 6-month income/expense trend in dark 340px 1.2x',
      (tester) async {
    tester.view.physicalSize = const Size(340, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    final repo = FinanceRepository(db);
    final now = DateTime.now();
    await repo.create(
      FinanceDraft(
        direction: FinanceDirection.expense,
        category: 'FOOD',
        amountMinor: 5000,
        occurredAt: DateTime(now.year, now.month, 2),
        note: '午餐',
      ),
    );
    await repo.create(
      FinanceDraft(
        direction: FinanceDirection.income,
        category: 'SALARY',
        amountMinor: 200000,
        occurredAt: DateTime(now.year, now.month, 1),
        note: '工资',
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: LifeHubTheme.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.2)),
            child: child!,
          ),
          home: const FinanceAnalyticsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('近 6 个月收支趋势'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('近 6 个月收支趋势'), findsOneWidget);
    expect(find.textContaining('净结余 +¥1950'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
