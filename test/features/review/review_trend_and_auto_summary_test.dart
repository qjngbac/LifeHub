import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/review/data/review_repository.dart';
import 'package:lifehub/features/review/presentation/reviews_page.dart';
import 'package:lifehub/shared/ui/lifehub_theme.dart';

void main() {
  test('ReviewRepository trendSeries and buildAutoSummary compute period deltas',
      () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = ReviewRepository(db);
    final monday = DateTime(2026, 8, 10);

    await db.into(db.tasks).insert(
          TasksCompanion.insert(
            title: '上周任务',
            status: const Value('DONE'),
            completedAt: Value(
              DateTime(2026, 8, 5, 10).toUtc().millisecondsSinceEpoch,
            ),
          ),
        );
    await db.into(db.tasks).insert(
          TasksCompanion.insert(
            title: '本周任务1',
            status: const Value('DONE'),
            completedAt: Value(
              DateTime(2026, 8, 11, 10).toUtc().millisecondsSinceEpoch,
            ),
          ),
        );
    await db.into(db.tasks).insert(
          TasksCompanion.insert(
            title: '本周任务2',
            status: const Value('DONE'),
            completedAt: Value(
              DateTime(2026, 8, 12, 10).toUtc().millisecondsSinceEpoch,
            ),
          ),
        );

    final series = await repo.trendSeries('WEEK', monday, count: 4);
    expect(series, hasLength(4));
    expect(series[2].summary.completedTasks, 1);
    expect(series[3].summary.completedTasks, 2);

    final auto = ReviewRepository.buildAutoSummary(
      periodType: 'WEEK',
      current: series[3].summary,
      previous: series[2].summary,
    );
    expect(auto, contains('本周完成任务 2 项'));
    expect(auto, contains('任务+1 项'));
  });

  testWidgets(
      'ReviewsPage renders delta badges, trend chart, and one-tap summary in dark 340px 1.2x',
      (tester) async {
    tester.view.physicalSize = const Size(340, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await initializeDateFormatting('zh_CN');

    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final now = DateTime.now();
    await db.into(db.tasks).insert(
          TasksCompanion.insert(
            title: '本周完成项',
            status: const Value('DONE'),
            completedAt: Value(now.toUtc().millisecondsSinceEpoch),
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
          home: const ReviewsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('+1'), findsOneWidget);
    expect(find.text('近 4 期趋势（分钟）'), findsOneWidget);
    await tester.tap(find.text('任务'));
    await tester.pumpAndSettle();
    expect(find.text('近 4 期趋势（项）'), findsOneWidget);

    await tester.ensureVisible(find.text('一键汇总'));
    await tester.tap(find.text('一键汇总'));
    await tester.pumpAndSettle();

    final winsField = tester.widget<TextField>(
      find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == '做得好的事',
      ),
    );
    expect(winsField.controller!.text, contains('本周完成任务 1 项'));
    expect(tester.takeException(), isNull);
  });
}
