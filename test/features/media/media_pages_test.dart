import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/media/data/media_repository.dart';
import 'package:lifehub/features/media/domain/media_models.dart';
import 'package:lifehub/features/media/presentation/media_entry_page.dart';
import 'package:lifehub/features/media/presentation/media_home_page.dart';
import 'package:lifehub/features/media/presentation/media_series_page.dart';
import 'package:lifehub/features/media/presentation/media_ui_helpers.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('media home shows an honest empty state', (tester) async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(database)],
        child: const MaterialApp(home: MediaHomePage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('影视进度'), findsOneWidget);
    expect(find.text('还没有影视记录'), findsOneWidget);
    expect(find.text('添加第一项'), findsOneWidget);
  });

  testWidgets('continue watching exposes the next episode', (tester) async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = MediaRepository(database);
    final entry = await repository.createEntry(
      const MediaEntryDraft(
        title: '星河旅程',
        category: MediaCategory.anime,
        entryType: MediaEntryType.season,
        totalEpisodes: 12,
      ),
    );
    await repository.updateEpisodeProgress(entry.id, 3);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(database)],
        child: const MaterialApp(home: MediaHomePage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('继续观看'), findsOneWidget);
    expect(find.text('星河旅程'), findsOneWidget);
    expect(find.text('季 · 已看 3/12 集'), findsOneWidget);
    expect(find.text('看完第 4 集'), findsOneWidget);
    final card = tester.getSize(
      find.byKey(ValueKey('continue-card-${entry.id}')),
    );
    expect(card.height, lessThan(90));
  });

  testWidgets('home counts empty series and works separately', (tester) async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    await MediaRepository(database).createSeries(
      const MediaSeriesDraft(title: '空系列', category: MediaCategory.anime),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(database)],
        child: const MaterialApp(home: MediaHomePage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('1 个系列 · 0 项'), findsOneWidget);
  });

  testWidgets('status shortcuts open the combined filter page directly', (
    tester,
  ) async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = MediaRepository(database);
    final entry = await repository.createEntry(
      const MediaEntryDraft(
        title: '正在追的剧',
        category: MediaCategory.tv,
        entryType: MediaEntryType.season,
        totalEpisodes: 12,
      ),
    );
    await repository.updateEpisodeProgress(entry.id, 1);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(database)],
        child: const MaterialApp(home: MediaHomePage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ActionChip, '在看 1'));
    await tester.pumpAndSettle();

    expect(find.text('全部分类'), findsOneWidget);
    expect(find.text('正在追的剧'), findsOneWidget);
  });

  testWidgets(
    'recent section excludes works already shown in continue watching',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final repository = MediaRepository(database);
      final entry = await repository.createEntry(
        const MediaEntryDraft(
          title: '不要重复展示',
          category: MediaCategory.tv,
          entryType: MediaEntryType.season,
          totalEpisodes: 12,
        ),
      );
      await repository.updateEpisodeProgress(entry.id, 1);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(database)],
          child: const MaterialApp(home: MediaHomePage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('不要重复展示'), findsOneWidget);
      expect(find.text('最近观看'), findsNothing);
    },
  );

  testWidgets('media search stays inside the module', (tester) async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    await MediaRepository(database).createEntry(
      const MediaEntryDraft(
        title: '雪山纪录片',
        category: MediaCategory.movie,
        entryType: MediaEntryType.documentary,
        note: '冬季拍摄',
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(database)],
        child: const MaterialApp(home: MediaHomePage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(SearchBar), '雪山');
    await tester.pumpAndSettle();

    expect(find.text('模块内搜索结果'), findsOneWidget);
    expect(find.text('雪山纪录片'), findsOneWidget);
  });

  testWidgets('finishing a season suggests the next work', (tester) async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = MediaRepository(database);
    final series = await repository.createSeries(
      const MediaSeriesDraft(title: '两季作品', category: MediaCategory.anime),
    );
    final first = await repository.createEntry(
      MediaEntryDraft(
        title: '第一季',
        category: MediaCategory.anime,
        entryType: MediaEntryType.season,
        seriesId: series.id,
        totalEpisodes: 1,
      ),
    );
    await repository.createEntry(
      MediaEntryDraft(
        title: '第二季',
        category: MediaCategory.anime,
        entryType: MediaEntryType.season,
        seriesId: series.id,
        totalEpisodes: 12,
      ),
    );
    await repository.setStatus(first.id, MediaWatchStatus.watching);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(database)],
        child: const MaterialApp(home: MediaHomePage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('看完第 1 集'));
    await tester.pumpAndSettle();

    expect(find.text('已完成《第一季》；下一项：第二季'), findsOneWidget);
  });

  testWidgets('new work uses the last saved category and type', (tester) async {
    SharedPreferences.setMockInitialValues({
      'media_last_category': MediaCategory.anime.dbValue,
      'media_last_entry_type': MediaEntryType.ova.dbValue,
    });
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(database)],
        child: const MaterialApp(home: MediaHomePage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '添加第一项'));
    await tester.pumpAndSettle();
    expect(find.text('新建系列 / 合集'), findsOneWidget);
    await tester.tap(find.text('添加单部作品'));
    await tester.pumpAndSettle();

    final category = tester.widget<DropdownButtonFormField<MediaCategory>>(
      find.byType(DropdownButtonFormField<MediaCategory>),
    );
    final type = tester.widget<DropdownButtonFormField<MediaEntryType>>(
      find.byType(DropdownButtonFormField<MediaEntryType>),
    );
    expect(category.initialValue, MediaCategory.anime);
    expect(type.initialValue, MediaEntryType.ova);
  });

  testWidgets('entry detail has one combined status and progress card', (
    tester,
  ) async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final entry = await MediaRepository(database).createEntry(
      const MediaEntryDraft(
        title: '一个详情',
        category: MediaCategory.tv,
        entryType: MediaEntryType.season,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(database)],
        child: MaterialApp(home: MediaEntryPage(entryId: entry.id)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('状态：想看'), findsOneWidget);
    expect(find.text('观看状态'), findsNothing);
    expect(find.text('修改进度'), findsOneWidget);
  });

  testWidgets('series reorder handles only appear in reorder mode', (
    tester,
  ) async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = MediaRepository(database);
    final series = await repository.createSeries(
      const MediaSeriesDraft(title: '两部曲', category: MediaCategory.anime),
    );
    for (final title in ['第一项', '第二项']) {
      await repository.createEntry(
        MediaEntryDraft(
          title: title,
          category: MediaCategory.anime,
          entryType: MediaEntryType.season,
          seriesId: series.id,
        ),
      );
    }

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(database)],
        child: MaterialApp(home: MediaSeriesPage(seriesId: series.id)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.drag_handle), findsNothing);

    await tester.tap(find.byTooltip('调整顺序'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.drag_handle), findsNWidgets(2));
  });

  testWidgets('series page adds multiple seasons in one dialog', (
    tester,
  ) async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = MediaRepository(database);
    final series = await repository.createSeries(
      const MediaSeriesDraft(title: '批量页面系列', category: MediaCategory.anime),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(database)],
        child: MaterialApp(home: MediaSeriesPage(seriesId: series.id)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('批量添加作品'));
    await tester.pumpAndSettle();
    expect(find.text('批量添加作品'), findsOneWidget);
    expect(find.byKey(const ValueKey('season-batch-title-0')), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, '添加作品'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('season-batch-title-1')), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('season-batch-title-0')),
      '第1季',
    );
    await tester.enterText(
      find.byKey(const ValueKey('season-batch-title-1')),
      '第2季',
    );
    await tester.enterText(
      find.byKey(const ValueKey('season-batch-total-0')),
      '12',
    );
    await tester.enterText(
      find.byKey(const ValueKey('season-batch-completed-0')),
      '12',
    );
    await tester.enterText(
      find.byKey(const ValueKey('season-batch-total-1')),
      '24',
    );
    await tester.enterText(
      find.byKey(const ValueKey('season-batch-completed-1')),
      '5',
    );

    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await tester.pumpAndSettle();

    final entries = await repository.listEntries(seriesId: series.id);
    expect(entries.map((entry) => entry.title), ['第1季', '第2季']);
    expect(entries.map((entry) => entry.completedEpisodes), [12, 5]);
    expect(entries.map((entry) => entry.watchStatus), [
      MediaWatchStatus.completed.dbValue,
      MediaWatchStatus.watching.dbValue,
    ]);
    expect(entries.map((entry) => entry.seasonNumber), [1, 2]);
  });

  testWidgets(
    'multiple seasons of one anime collapse into one compact continue row',
    (tester) async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final repository = MediaRepository(database);
      final series = await repository.createSeries(
        const MediaSeriesDraft(title: '进击的巨人', category: MediaCategory.anime),
      );
      final first = await repository.createEntry(
        MediaEntryDraft(
          title: '第1季',
          category: MediaCategory.anime,
          entryType: MediaEntryType.season,
          seriesId: series.id,
          totalEpisodes: 12,
        ),
      );
      await repository.updateEpisodeProgress(first.id, 12);
      final second = await repository.createEntry(
        MediaEntryDraft(
          title: '第2季',
          category: MediaCategory.anime,
          entryType: MediaEntryType.season,
          seriesId: series.id,
          totalEpisodes: 12,
        ),
      );
      await repository.updateEpisodeProgress(second.id, 7);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(database)],
          child: const MaterialApp(home: MediaHomePage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('进击的巨人'), findsOneWidget);
      expect(find.text('第2季 · 已看 7/12 集'), findsOneWidget);
      expect(find.text('看完第 8 集'), findsOneWidget);
      expect(find.text('第1季'), findsNothing);
      final card = tester.getSize(
        find.byKey(ValueKey('continue-card-${series.id}')),
      );
      expect(card.height, lessThan(90));
    },
  );

  testWidgets(
    'finished season keeps the series in continue watching with next plan season',
    (tester) async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final repository = MediaRepository(database);
      final series = await repository.createSeries(
        const MediaSeriesDraft(title: '两季番', category: MediaCategory.anime),
      );
      final first = await repository.createEntry(
        MediaEntryDraft(
          title: '第1季',
          category: MediaCategory.anime,
          entryType: MediaEntryType.season,
          seriesId: series.id,
          totalEpisodes: 1,
        ),
      );
      await repository.updateEpisodeProgress(first.id, 1);
      await repository.createEntry(
        MediaEntryDraft(
          title: '第2季',
          category: MediaCategory.anime,
          entryType: MediaEntryType.season,
          seriesId: series.id,
          totalEpisodes: 12,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(database)],
          child: const MaterialApp(home: MediaHomePage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('两季番'), findsOneWidget);
      expect(find.text('第2季 · 已看 0/12 集'), findsOneWidget);
      expect(find.text('看完第 1 集'), findsOneWidget);
    },
  );

  testWidgets(
    'movie continue row shows duration progress without episode data',
    (tester) async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final repository = MediaRepository(database);
      final movie = await repository.createEntry(
        const MediaEntryDraft(
          title: '两小时电影',
          category: MediaCategory.movie,
          entryType: MediaEntryType.movie,
          durationSeconds: 7200,
        ),
      );
      await repository.updateMoviePosition(movie.id, 3600);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(database)],
          child: const MaterialApp(home: MediaHomePage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('两小时电影'), findsOneWidget);
      expect(find.text('电影 · 播放进度 01:00 / 02:00'), findsOneWidget);
      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, closeTo(0.5, 0.001));
    },
  );

  testWidgets(
    'movie series uses movie batch editor and forbids seasonal works',
    (tester) async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final repository = MediaRepository(database);
      final series = await repository.createSeries(
        const MediaSeriesDraft(title: '影片合集', category: MediaCategory.movie),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(database)],
          child: MaterialApp(home: MediaSeriesPage(seriesId: series.id)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('批量添加影片'));
      await tester.pumpAndSettle();
      expect(find.text('批量添加影片'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('season-batch-duration-0')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('season-batch-total-0')), findsNothing);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();

      await expectLater(
        repository.createEntry(
          MediaEntryDraft(
            title: '错误季',
            category: MediaCategory.movie,
            entryType: MediaEntryType.season,
            seriesId: series.id,
            totalEpisodes: 12,
          ),
        ),
        throwsArgumentError,
      );
    },
  );

  testWidgets('new series flow creates series and opens its collection page', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = MediaRepository(database);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(database)],
        child: const MaterialApp(home: MediaHomePage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '添加第一项'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('新建系列 / 合集'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField).first, '新番合集');
    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await tester.pumpAndSettle();

    expect((await repository.listSeries()).single.title, '新番合集');
    expect(find.text('系列里还没有作品'), findsOneWidget);
    expect(find.byTooltip('批量添加作品'), findsOneWidget);
  });

  testWidgets(
    'entry form validates progress inline without closing or losing inputs',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final repository = MediaRepository(database);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(database)],
          child: const MaterialApp(home: MediaHomePage()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '添加第一项'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('添加单部作品'));
      await tester.pumpAndSettle();

      expect(find.text('选择本地封面'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('media-entry-title-field')),
        '表单不丢数据',
      );
      await tester.enterText(
        find.byKey(const ValueKey('media-entry-total-field')),
        '12',
      );
      await tester.enterText(
        find.byKey(const ValueKey('media-entry-completed-field')),
        '15',
      );

      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await tester.pumpAndSettle();

      expect(find.text('不能超过总集数'), findsOneWidget);
      expect(find.text('表单不丢数据'), findsOneWidget);
      expect(await repository.listEntries(), isEmpty);

      await tester.enterText(
        find.byKey(const ValueKey('media-entry-completed-field')),
        '6',
      );
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await tester.pumpAndSettle();

      final saved = (await repository.listEntries()).single;
      expect(saved.title, '表单不丢数据');
      expect(saved.completedEpisodes, 6);
    },
  );

  testWidgets(
    'series page shows metadata and supports direct +1 episode stepping',
    (tester) async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final repository = MediaRepository(database);
      final series = await repository.createSeries(
        const MediaSeriesDraft(
          title: '星际牛仔',
          category: MediaCategory.anime,
          releaseYear: 1998,
          rating: 9.6,
          description: '太空爵士经典神作',
          note: '蓝光重温',
        ),
      );
      final entry = await repository.createEntry(
        MediaEntryDraft(
          title: '第1季',
          category: MediaCategory.anime,
          entryType: MediaEntryType.season,
          seriesId: series.id,
          totalEpisodes: 26,
          completedEpisodes: 3,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(database)],
          child: MaterialApp(home: MediaSeriesPage(seriesId: series.id)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('1998年'), findsOneWidget);
      expect(find.text('评分：9.6 / 10'), findsOneWidget);
      expect(find.text('太空爵士经典神作'), findsOneWidget);
      expect(find.text('备注：蓝光重温'), findsOneWidget);

      await tester.tap(find.byKey(ValueKey('series-step-${entry.id}')));
      await tester.pumpAndSettle();

      final updated = await repository.getEntry(entry.id);
      expect(updated?.completedEpisodes, 4);
    },
  );

  testWidgets(
    'entry detail shows subtitle/year, clickable series link, and segmented picker for >50 eps',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final repository = MediaRepository(database);
      final series = await repository.createSeries(
        const MediaSeriesDraft(title: '长篇大作', category: MediaCategory.anime),
      );
      final entry = await repository.createEntry(
        MediaEntryDraft(
          title: '正篇',
          subtitle: '伟大航路篇',
          category: MediaCategory.anime,
          entryType: MediaEntryType.season,
          seriesId: series.id,
          releaseYear: 2024,
          totalEpisodes: 120,
          completedEpisodes: 65,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(database)],
          child: MaterialApp(home: MediaEntryPage(entryId: entry.id)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('伟大航路篇'), findsOneWidget);
      expect(find.text('2024年'), findsOneWidget);
      expect(find.text('51-100'), findsOneWidget);
      expect(find.text('101-120'), findsOneWidget);
      expect(find.text('70'), findsOneWidget);

      await tester.tap(find.text('70'));
      await tester.pumpAndSettle();
      expect((await repository.getEntry(entry.id))?.completedEpisodes, 70);

      await tester.tap(find.byKey(const ValueKey('entry-series-link')));
      await tester.pumpAndSettle();
      expect(find.text('长篇大作'), findsOneWidget);
    },
  );

  testWidgets(
    'movie detail displays progress bar and interactive duration dialog',
    (tester) async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final repository = MediaRepository(database);
      final movie = await repository.createEntry(
        const MediaEntryDraft(
          title: '星际穿越',
          category: MediaCategory.movie,
          entryType: MediaEntryType.movie,
          durationSeconds: 10140,
        ),
      );
      await repository.updateMoviePosition(movie.id, 3600);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(database)],
          child: MaterialApp(home: MediaEntryPage(entryId: movie.id)),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('movie-detail-progress-bar')),
        findsOneWidget,
      );
      await tester.tap(find.text('修改进度'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('movie-progress-slider')),
        findsOneWidget,
      );
      await tester.tap(find.text('+30分'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await tester.pumpAndSettle();

      final updated = await repository.getEntry(movie.id);
      expect(updated?.playbackPositionSeconds, 5400);
    },
  );

  testWidgets('category page supports sorting by rating and title', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = MediaRepository(database);
    await repository.createEntry(
      const MediaEntryDraft(
        title: '低分电影',
        category: MediaCategory.movie,
        entryType: MediaEntryType.movie,
        rating: 6.0,
      ),
    );
    await repository.createEntry(
      const MediaEntryDraft(
        title: '高分神片',
        category: MediaCategory.movie,
        entryType: MediaEntryType.movie,
        rating: 9.5,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(database)],
        child: const MaterialApp(home: MediaHomePage()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('电影'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('排序方式'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('评分最高'));
    await tester.pumpAndSettle();

    final highTop = tester.getTopLeft(find.text('高分神片')).dy;
    final lowTop = tester.getTopLeft(find.text('低分电影')).dy;
    expect(highTop, lessThan(lowTop));
  });

  testWidgets(
    'home search clear button resets query and dark mode renders cleanly',
    (tester) async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final repository = MediaRepository(database);
      final series = await repository.createSeries(
        const MediaSeriesDraft(title: '黑暗骑士三部曲', category: MediaCategory.movie),
      );
      final entry = await repository.createEntry(
        MediaEntryDraft(
          title: '侠影之谜',
          category: MediaCategory.movie,
          entryType: MediaEntryType.movie,
          seriesId: series.id,
          durationSeconds: 8400,
          watchStatus: MediaWatchStatus.completed,
        ),
      );
      await repository.setStatus(entry.id, MediaWatchStatus.completed);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(database)],
          child: MaterialApp(theme: ThemeData.dark(), home: const MediaHomePage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('黑暗骑士三部曲 · 侠影之谜'), findsOneWidget);

      await tester.enterText(find.byType(SearchBar), '侠影');
      await tester.pumpAndSettle();
      expect(find.text('模块内搜索结果'), findsOneWidget);
      expect(find.textContaining('系列：黑暗骑士三部曲'), findsOneWidget);

      await tester.tap(find.byTooltip('清空搜索'));
      await tester.pumpAndSettle();
      expect(find.text('模块内搜索结果'), findsNothing);
      expect(find.text('按状态查看'), findsOneWidget);
    },
  );

  testWidgets(
    'category cards show clean empty and standalone counts without awkward zeros',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final repository = MediaRepository(database);
      await repository.createSeries(
        const MediaSeriesDraft(title: '空动漫系列', category: MediaCategory.anime),
      );
      await repository.createEntry(
        const MediaEntryDraft(
          title: '独立电影',
          category: MediaCategory.movie,
          entryType: MediaEntryType.movie,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(database)],
          child: const MaterialApp(home: MediaHomePage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('暂无记录'), findsOneWidget); // 电视剧为空
      expect(find.text('1 个系列 · 0 项'), findsOneWidget); // 动漫有系列
      expect(find.text('共 1 项'), findsOneWidget); // 电影仅独立作品
      expect(find.text('0 个系列 · 0 项'), findsNothing);
    },
  );

  testWidgets(
    'long titles use MediaMarqueeText without ellipsis and animate smoothly on narrow screen',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final repository = MediaRepository(database);
      const longTitle = '死灵法师我即是天灾超长测试标题展示完整内容无省略号';
      final series = await repository.createSeries(
        const MediaSeriesDraft(title: longTitle, category: MediaCategory.anime),
      );
      final entry = await repository.createEntry(
        MediaEntryDraft(
          title: longTitle,
          category: MediaCategory.anime,
          entryType: MediaEntryType.season,
          seriesId: series.id,
          totalEpisodes: 24,
          completedEpisodes: 1,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(database)],
          child: MaterialApp(home: MediaSeriesPage(seriesId: series.id)),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final appBarMarquee = find.descendant(
        of: find.byType(AppBar),
        matching: find.byType(MediaMarqueeText),
      );
      expect(appBarMarquee, findsOneWidget);
      expect(find.text(longTitle), findsWidgets);

      // Verify marquee scrolls after startPause without exceptions.
      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);

      // Verify entry page also renders long title via MediaMarqueeText in AppBar.
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(database)],
          child: MaterialApp(home: MediaEntryPage(entryId: entry.id)),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byType(MediaMarqueeText),
        ),
        findsOneWidget,
      );
      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
    },
  );
}
