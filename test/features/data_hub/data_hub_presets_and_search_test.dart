import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifehub/app/app.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/data_hub/application/data_hub_preferences.dart';
import 'package:lifehub/features/data_hub/application/module_usage_tracker.dart';
import 'package:lifehub/features/data_hub/presentation/data_hub_page.dart';
import 'package:lifehub/shared/ui/lifehub_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('DataHubPreset builds valid layouts and ModuleUsageTracker tracks recents',
      () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    final student = DataHubPreset.byId('student')!;
    final layout = student.buildLayout(kDataHubModuleIds);
    expect(layout.pinned, contains('courses'));
    expect(layout.hidden, contains('household'));

    final minimal = DataHubPreset.byId('minimal')!;
    final minLayout = minimal.buildLayout(kDataHubModuleIds);
    expect(minLayout.visibleOrder.length, lessThan(kDataHubModuleIds.length));
    expect(minLayout.visibleOrder, contains('tasks'));

    final tracker = ModuleUsageTracker(prefs);
    await tracker.recordOpen('tasks', now: DateTime.utc(2026, 8, 1, 10));
    await tracker.recordOpen('finance', now: DateTime.utc(2026, 8, 1, 12));
    expect(tracker.recentModules(kDataHubModuleIds), ['finance', 'tasks']);
  });

  testWidgets(
      'DataHubPage filters modules, displays recents, and applies preset only on confirm',
      (tester) async {
    tester.view.physicalSize = const Size(340, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await ModuleUsageTracker(prefs)
        .recordOpen('tasks', now: DateTime.utc(2026, 8, 1, 12));

    await tester.pumpWidget(
      MaterialApp(
        theme: LifeHubTheme.dark(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.2)),
          child: child!,
        ),
        home: const DataHubPage(),
      ),
    );
    await tester.pumpAndSettle();

    // Recent module shortcut chip appears at the top, without a duplicate inline TextField.
    expect(find.text('最近'), findsOneWidget);
    expect(find.byType(ActionChip), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.byTooltip('全局搜索'), findsOneWidget);

    // Preset in manage sheet does not persist on cancel.
    await tester.tap(find.byTooltip('管理模块'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('极简模式'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(
      DataHubPreferences(prefs).loadLayout(kDataHubModuleIds).hidden,
      isEmpty,
    );

    // Preset persists on confirm.
    await tester.tap(find.byTooltip('管理模块'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('极简模式'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(
      DataHubPreferences(prefs).loadLayout(kDataHubModuleIds).hidden,
      isNotEmpty,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('OnboardingPage lets user pick a DataHub preset on slide 3',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final shared = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(shared),
        ],
        child: const LifeHubApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();

    expect(find.text('学生模式'), findsOneWidget);
    await tester.tap(find.text('学生模式'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始使用'));
    await tester.pumpAndSettle();

    final saved = DataHubPreferences(shared).loadLayout(kDataHubModuleIds);
    expect(saved.pinned, contains('courses'));
    expect(saved.hidden, contains('household'));
    expect(tester.takeException(), isNull);
  });
}
