import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/life_records/data/cycle_repository.dart';
import 'package:lifehub/features/life_records/data/life_event_repository.dart';
import 'package:lifehub/features/life_records/data/mood_repository.dart';
import 'package:lifehub/features/life_records/data/relationship_repository.dart';
import 'package:lifehub/features/life_records/domain/mood_catalog.dart';
import 'package:lifehub/features/life_records/presentation/relationship_space_page.dart';
import 'package:lifehub/shared/ui/lifehub_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'empty state prompts creating profile, and existing profile shows FAB immediately in dark narrow layout',
    (tester) async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);

      await tester.binding.setSurfaceSize(const Size(340, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(database)],
          child: MaterialApp(
            theme: LifeHubTheme.dark(),
            home: const RelationshipSpacePage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('还没有关系档案'), findsOneWidget);
      expect(find.text('建立关系档案'), findsOneWidget);
      expect(find.text('记录'), findsNothing);
      expect(tester.takeException(), isNull);

      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final profile = await RelationshipRepository(database).create(
        RelationshipDraft(
          name: '林晚',
          nickname: '小晚',
          startDate: today.subtract(const Duration(days: 99)),
          birthday: today.add(const Duration(days: 5)),
        ),
      );
      await CycleRepository(database).create(
        CycleDraft(
          relationshipId: profile.id,
          start: today.subtract(const Duration(days: 1)),
          end: today.add(const Duration(days: 3)),
          note: '注意保暖',
        ),
      );
      await MoodRepository(database).save(
        MoodDraft(
          date: today,
          moodCode: MoodCatalog.hopeful,
          intensity: 5,
          note: '期待周末旅行',
          relationshipId: profile.id,
        ),
      );
      await LifeEventRepository(database).create(
        LifeEventDraft(
          title: '一起挑纪念礼物',
          date: today,
          timeMinutes: 18 * 60 + 20,
          note: '选定手工相册',
          relationshipId: profile.id,
        ),
      );

      final container = ProviderScope.containerOf(
        tester.element(find.byType(RelationshipSpacePage)),
      );
      container.read(refreshProvider.notifier).state++;
      await tester.pumpAndSettle();

      expect(find.text('记录'), findsOneWidget);
      expect(find.text('林晚'), findsOneWidget);
      expect(find.text('小晚'), findsOneWidget);
      expect(find.text('已经相伴 100 天'), findsOneWidget);
      expect(find.textContaining('生日'), findsOneWidget);
      expect(find.textContaining('还有 5 天'), findsOneWidget);
      expect(find.text('当前处于生理周期关怀期，请多给予温暖与陪伴'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.scrollUntilVisible(
        find.text('一起挑纪念礼物'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('18:20 · 选定手工相册'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
