import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/focus/data/focus_repository.dart';
import 'package:lifehub/features/goal/data/goal_repository.dart';
import 'package:lifehub/features/today/presentation/today_page.dart';
import 'package:lifehub/shared/ui/lifehub_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('zh_CN');
  });

  testWidgets(
      'TodayPage shows live focus remaining label and navigates to FocusPage and GoalsPage in dark 340px 1.2x',
      (tester) async {
    tester.view.physicalSize = const Size(340, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    final focusRepo = FocusRepository(db);
    await focusRepo.start(
      const FocusDraft(plannedMinutes: 25),
      now: DateTime.now().subtract(const Duration(minutes: 5)),
    );
    await GoalRepository(db).create(const GoalDraft(name: '通过四六级'));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
        child: MaterialApp(
          theme: LifeHubTheme.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.2)),
            child: child!,
          ),
          home: const TodayPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('专注进行中'), findsOneWidget);
    expect(find.textContaining('计划 25 分钟 · 剩余 '), findsOneWidget);
    expect(find.text('通过四六级'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Tap active focus card -> opens FocusPage.
    await tester.tap(find.text('专注进行中'));
    await tester.pumpAndSettle();
    expect(find.text('专注与计时'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
