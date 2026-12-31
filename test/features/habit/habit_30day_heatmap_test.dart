import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/habit/data/habit_repository.dart';
import 'package:lifehub/features/habit/presentation/habits_page.dart';
import 'package:lifehub/shared/ui/lifehub_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('HabitRepository.load30DayDetail computes streak and 30-day stats',
      () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = HabitRepository(db);
    final habit = await repo.create(const HabitDraft(name: '晨读'));
    final today = DateTime(2026, 12, 30);

    await repo.checkIn(habit.id, today, value: 1);
    await repo.checkIn(habit.id, today.subtract(const Duration(days: 1)),
        value: 1);
    await repo.checkIn(habit.id, today.subtract(const Duration(days: 2)),
        value: 1);
    await repo.checkIn(habit.id, today.subtract(const Duration(days: 10)),
        value: 1);

    final stats = await repo.load30DayDetail(habit.id, today);
    expect(stats.currentStreak, 3);
    expect(stats.bestStreak, 3);
    expect(stats.last30DoneDays, 4);
    expect(stats.totalDoneDays, 4);
    expect(stats.last30ScheduledDays, 30);
  });

  testWidgets(
      'HabitsPage opens 30-day heatmap sheet and supports retroactive check-in in dark 340px 1.2x',
      (tester) async {
    tester.view.physicalSize = const Size(340, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    final repo = HabitRepository(db);
    final habit = await repo.create(const HabitDraft(name: '每天喝水'));
    await repo.checkIn(habit.id, DateTime.now(), value: 1);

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
          home: const HabitsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Tap habit title to open 30-day heatmap sheet.
    await tester.tap(find.text('每天喝水'));
    await tester.pumpAndSettle();

    expect(find.textContaining('近 30 天热力图'), findsOneWidget);
    expect(find.text('当前连续'), findsOneWidget);
    expect(find.text('30天达标率'), findsOneWidget);
    expect(find.text('历史最长'), findsOneWidget);
    expect(find.textContaining('累计达标 1 天'), findsOneWidget);

    // Back-fill 15 days ago inside the 30-day grid.
    final pastDay = DateTime.now().subtract(const Duration(days: 15));
    final pastLabel = '${pastDay.month}/${pastDay.day}';
    await tester.ensureVisible(find.text(pastLabel));
    await tester.tap(find.text(pastLabel));
    await tester.pumpAndSettle();

    expect(find.textContaining('累计达标 2 天'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
