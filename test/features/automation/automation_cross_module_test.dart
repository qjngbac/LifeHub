import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/automation/application/automation_engine.dart';
import 'package:lifehub/features/automation/data/automation_repository.dart';
import 'package:lifehub/features/automation/presentation/automation_page.dart';
import 'package:lifehub/features/finance/data/subscription_repository.dart';
import 'package:lifehub/features/finance/domain/subscription_rules.dart';
import 'package:lifehub/features/household/data/household_repository.dart';
import 'package:lifehub/features/task/data/task_repository.dart';
import 'package:lifehub/shared/ui/lifehub_theme.dart';

void main() {
  test('LOW_STOCK rule adds low consumables to shopping list and previews safely',
      () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    await HouseholdRepository(db).create(
      const HouseholdDraft(
        name: '抽纸',
        itemKind: HouseholdItemKind.consumable,
        quantity: 1,
        minimumQuantity: 2,
      ),
    );

    final rule = await AutomationRepository(db).create(
      const AutomationRuleDraft(
        name: '低库存自动补货',
        triggerType: 'LOW_STOCK',
        triggerJson: '{}',
        actionType: 'ADD_TO_SHOPPING_LIST',
        actionJson: '{}',
      ),
    );

    final engine = AutomationEngine(db);
    final preview = await engine.dryRunPreview(rule, DateTime(2026, 8, 9, 9));
    expect(preview, contains('抽纸'));
    // Preview must not mutate database.
    expect(await db.select(db.lists).get(), isEmpty);

    expect(await engine.runDue(DateTime(2026, 8, 9, 9)), 1);
    final lists = await db.select(db.lists).get();
    expect(lists.single.title, '购物');
    final items = await db.select(db.listItems).get();
    expect(items.single.textValue, '抽纸');
  });

  test('SUBSCRIPTION_BEFORE rule creates renewal check task', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    await SubscriptionRepository(db).create(
      SubscriptionDraft(
        name: '云盘会员',
        amountMinor: 2500,
        cycleUnit: SubscriptionCycleUnit.month,
        nextRenewalDate: DateTime(2026, 8, 11),
      ),
    );

    final rule = await AutomationRepository(db).create(
      AutomationRuleDraft(
        name: '订阅续费前提醒',
        triggerType: 'SUBSCRIPTION_BEFORE',
        triggerJson: jsonEncode({'daysBefore': 3}),
        actionType: 'CREATE_TASK',
        actionJson: jsonEncode({'title': '确认续费：{subscription}'}),
      ),
    );

    final engine = AutomationEngine(db);
    final preview = await engine.dryRunPreview(rule, DateTime(2026, 8, 9, 9));
    expect(preview, contains('云盘会员'));

    expect(await engine.runDue(DateTime(2026, 8, 9, 9)), 1);
    final tasks = await TaskRepository(db).list();
    expect(tasks.single.title, '确认续费：云盘会员');
  });

  testWidgets('AutomationPage creates low-stock rule and supports dry-run preview in dark 340px 1.2x',
      (tester) async {
    tester.view.physicalSize = const Size(340, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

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
          home: const AutomationPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('新建规则'));
    await tester.pumpAndSettle();
    expect(find.text('低库存自动补货'), findsOneWidget);
    expect(find.text('订阅续费前提醒'), findsOneWidget);

    await tester.tap(find.text('低库存自动补货'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('创建'));
    await tester.pumpAndSettle();

    expect(find.text('低库存自动补货'), findsOneWidget);
    await tester.tap(find.text('低库存自动补货'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('试运行预览'));
    await tester.pumpAndSettle();
    expect(find.textContaining('当前未命中'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
