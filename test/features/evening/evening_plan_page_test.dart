import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/core/time/date_keys.dart';
import 'package:lifehub/features/evening/presentation/evening_plan_page.dart';
import 'package:lifehub/features/event/data/event_repository.dart';
import 'package:lifehub/features/task/data/task_repository.dart';
import 'package:lifehub/shared/ui/lifehub_theme.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('zh_CN');
  });

  testWidgets(
    'evening plan renders all-day event cleanly, formats default 23:59 task as 当天, and deduplicates prep suggestions',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 840));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final now = DateTime.now();
      final tomorrow = DateTime(now.year, now.month, now.day + 1);

      await EventRepository(database).create(
        EventDraft(
          title: '全天培训',
          start: tomorrow,
          end: DateTime(tomorrow.year, tomorrow.month, tomorrow.day, 23, 59),
          allDay: true,
          localDate: DateKeys.toLocalDateKey(tomorrow),
        ),
      );
      await TaskRepository(database).create(
        TaskDraft(
          title: '提交周报',
          dueAt: DateTime(tomorrow.year, tomorrow.month, tomorrow.day, 23, 59),
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(database)],
          child: MaterialApp(
            theme: LifeHubTheme.dark(),
            home: const EveningPlanPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('全天培训'), findsOneWidget);
      expect(find.text('全天'), findsOneWidget);
      expect(find.text('提交周报'), findsOneWidget);
      expect(find.text('当天'), findsOneWidget);
      expect(find.text('23:59'), findsNothing);
      // 背包空时不显示矛盾的“整理妥当”提示
      expect(find.textContaining('出门从容不迫'), findsNothing);

      // 连续点击推荐芯片两次，应去重只保留一条
      await tester.tap(find.text('充电宝'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('充电宝').first);
      await tester.pumpAndSettle();

      final items = await database.select(database.eveningPrepItems).get();
      expect(items.length, 1);
      expect(items.single.title, '充电宝');
      expect(find.textContaining('还差 1 项待确认'), findsOneWidget);

      // 勾选完成后状态提示更新为全部就绪
      final checkbox = find.byType(Checkbox);
      await tester.ensureVisible(checkbox);
      await tester.tap(checkbox);
      await tester.pumpAndSettle();
      expect(find.textContaining('所有物品已就绪'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
