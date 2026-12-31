import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/task/data/task_repository.dart';
import 'package:lifehub/features/task/presentation/tasks_page.dart';
import 'package:lifehub/shared/ui/lifehub_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
      'TasksPage quick-focus chips filter today, overdue, and high priority tasks in dark 340px 1.2x',
      (tester) async {
    tester.view.physicalSize = const Size(340, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    final now = DateTime.now();
    final repo = TaskRepository(db);
    await repo.create(
      TaskDraft(
        title: '今日普通任务',
        dueAt: DateTime(now.year, now.month, now.day, 18),
        priority: 3,
      ),
    );
    await repo.create(
      TaskDraft(
        title: '高优紧急任务',
        dueAt: DateTime(now.year, now.month, now.day + 3, 12),
        priority: 1,
      ),
    );
    await repo.create(
      TaskDraft(
        title: '昨天逾期任务',
        dueAt: DateTime(now.year, now.month, now.day - 2, 12),
        priority: 3,
      ),
    );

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
          home: const TasksPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('全部 3'), findsOneWidget);
    expect(find.text('今日 1'), findsOneWidget);
    expect(find.text('逾期 1'), findsOneWidget);
    expect(find.text('高优 1'), findsOneWidget);

    await tester.ensureVisible(find.text('高优 1'));
    await tester.tap(find.text('高优 1'));
    await tester.pumpAndSettle();

    expect(find.text('高优紧急任务'), findsOneWidget);
    expect(find.text('今日普通任务'), findsNothing);
    expect(find.text('昨天逾期任务'), findsNothing);

    await tester.tap(find.text('今日 1'));
    await tester.pumpAndSettle();
    expect(find.text('今日普通任务'), findsOneWidget);
    expect(find.text('高优紧急任务'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
