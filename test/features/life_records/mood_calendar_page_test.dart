import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/core/time/date_keys.dart';
import 'package:lifehub/features/life_records/data/life_event_repository.dart';
import 'package:lifehub/features/life_records/data/mood_repository.dart';
import 'package:lifehub/features/life_records/domain/mood_catalog.dart';
import 'package:lifehub/features/life_records/presentation/life_month_calendar.dart';
import 'package:lifehub/features/life_records/presentation/mood_calendar_page.dart';
import 'package:lifehub/shared/ui/lifehub_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('historical quick logging labels and saves the selected date', (
    tester,
  ) async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(database)],
        child: const MaterialApp(home: MoodCalendarPage()),
      ),
    );
    await tester.pumpAndSettle();
    tester
        .widget<LifeMonthCalendar>(find.byType(LifeMonthCalendar))
        .onSelected(DateTime(2020, 1, 2));
    await tester.pumpAndSettle();
    expect(find.text('今日心情极速速记'), findsNothing);
    expect(find.text('当天心情极速速记'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('quick-mood-HAPPY')));
    await tester.pumpAndSettle();
    expect(
      (await MoodRepository(database).forDate(DateTime(2020, 1, 2)))!.moodCode,
      MoodCatalog.happy,
    );
    expect(await MoodRepository(database).forDate(DateTime.now()), isNull);
  });

  testWidgets('quick mood logging records mood on tap and updates the page', (
    tester,
  ) async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);

    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(database)],
        child: const MaterialApp(home: MoodCalendarPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('今日心情极速速记'), findsOneWidget);
    expect(find.text('开心'), findsOneWidget);
    expect(find.text('平静'), findsOneWidget);
    expect(find.text('疲惫'), findsOneWidget);
    expect(find.text('低落'), findsOneWidget);
    expect(find.text('烦躁'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('quick-mood-HAPPY')));
    await tester.pumpAndSettle();

    expect(find.text('已记录为 😊 开心，点击可修改'), findsOneWidget);
    expect(find.text('今日心情极速速记'), findsNothing);
    expect(find.text('开心 · 强度 3/5'), findsOneWidget);

    final now = DateTime.now();
    final entry = await MoodRepository(database).forDate(now);
    expect(entry, isNotNull);
    expect(entry!.moodCode, MoodCatalog.happy);
    expect(entry.intensity, 3);
    expect(entry.localDate, DateKeys.toLocalDateKey(now));
  });

  testWidgets('tapping tired quick emoji logs TIRED mood properly', (
    tester,
  ) async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);

    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(database)],
        child: const MaterialApp(home: MoodCalendarPage()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('quick-mood-TIRED')));
    await tester.pumpAndSettle();

    expect(find.text('疲惫 · 强度 3/5'), findsOneWidget);
    final now = DateTime.now();
    final entry = await MoodRepository(database).forDate(now);
    expect(entry, isNotNull);
    expect(entry!.moodCode, MoodCatalog.tired);
  });

  testWidgets('horizontal swiping on calendar switches month', (tester) async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);

    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(database)],
        child: const MaterialApp(home: MoodCalendarPage()),
      ),
    );
    await tester.pumpAndSettle();

    final now = DateTime.now();
    final currentMonthTitle = '${now.year}年${now.month}月';
    expect(find.text(currentMonthTitle), findsOneWidget);

    await tester.fling(
      find.byType(LifeMonthCalendar),
      const Offset(-400, 0),
      1000,
    );
    await tester.pumpAndSettle();

    final nextMonth = DateTime(now.year, now.month + 1);
    final nextMonthTitle = '${nextMonth.year}年${nextMonth.month}月';
    expect(find.text(nextMonthTitle), findsOneWidget);

    await tester.fling(
      find.byType(LifeMonthCalendar),
      const Offset(400, 0),
      1000,
    );
    await tester.pumpAndSettle();

    expect(find.text(currentMonthTitle), findsOneWidget);
  });

  testWidgets(
    'dark mode narrow layout with large text scale, mood summary chip, and return-to-month work without overflow',
    (tester) async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final now = DateTime.now();
      await MoodRepository(database).save(
        MoodDraft(
          date: DateTime(now.year, now.month, now.day),
          moodCode: MoodCatalog.calm,
          intensity: 4,
          note: '夜晚散步后心绪平静',
        ),
      );
      await LifeEventRepository(database).create(
        LifeEventDraft(
          title: '整理下周读书笔记',
          date: DateTime(now.year, now.month, now.day),
          timeMinutes: 21 * 60 + 15,
          note: '完成两章摘录',
        ),
      );

      await tester.binding.setSurfaceSize(const Size(340, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(database)],
          child: MaterialApp(
            theme: LifeHubTheme.dark(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.2)),
              child: child!,
            ),
            home: const MoodCalendarPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.textContaining('平静 1天'), findsOneWidget);
      expect(find.text('生理周期'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('平静 · 强度 4/5'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('平静 · 强度 4/5'), findsOneWidget);
      expect(find.text('夜晚散步后心绪平静'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.scrollUntilVisible(
        find.text('整理下周读书笔记'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('21:15 · 完成两章摘录'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.drag(find.byType(Scrollable).first, const Offset(0, 600));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byTooltip('上个月'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('上个月'));
      await tester.pumpAndSettle();

      expect(find.text('回本月'), findsOneWidget);
      await tester.tap(find.text('回本月'));
      await tester.pumpAndSettle();

      expect(find.text('回本月'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
