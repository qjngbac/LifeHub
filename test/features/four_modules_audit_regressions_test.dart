import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/first_aid/data/first_aid_repository.dart';
import 'package:lifehub/features/first_aid/presentation/first_aid_page.dart';
import 'package:lifehub/features/life_records/data/anniversary_repository.dart';
import 'package:lifehub/features/life_records/data/lunar_date_helper.dart';
import 'package:lifehub/features/life_records/presentation/anniversaries_page.dart';
import 'package:lifehub/features/life_records/presentation/anniversary_form_page.dart';
import 'package:lifehub/features/parcel/data/parcel_repository.dart';
import 'package:lifehub/features/parcel/domain/parcel_text_parser.dart';
import 'package:lifehub/features/parcel/presentation/parcel_detail_page.dart';
import 'package:lifehub/features/parcel/presentation/parcel_form_style.dart';
import 'package:lifehub/features/parcel/presentation/parcels_page.dart';
import 'package:lifehub/features/reading/data/reading_repository.dart';
import 'package:lifehub/features/reading/domain/reading_models.dart';
import 'package:lifehub/features/reading/presentation/reading_detail_page.dart';
import 'package:lifehub/features/reading/presentation/reading_page.dart';
import 'package:lifehub/shared/ui/lifehub_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _darkNarrowApp({
  required Widget home,
  AppDatabase? database,
  SharedPreferences? prefs,
}) {
  final app = MaterialApp(
    theme: LifeHubTheme.dark(),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: const TextScaler.linear(1.2)),
      child: child!,
    ),
    home: home,
  );
  if (database == null && prefs == null) return app;
  return ProviderScope(
    overrides: [
      if (database != null) databaseProvider.overrideWithValue(database),
      if (prefs != null) sharedPreferencesProvider.overrideWithValue(prefs),
    ],
    child: app,
  );
}

Future<void> _pumpAssetLoad(WidgetTester tester) async {
  for (var attempt = 0; attempt < 40; attempt++) {
    await tester.pump(const Duration(milliseconds: 25));
    if (find.byType(CircularProgressIndicator).evaluate().isEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('纪念日与倒数日回归', () {
    test('跨公历年的农历腊月每年重复不跳年', () {
      // 2026年1月10日处于农历2025年冬月，2025年腊月廿五对应2026年2月12日
      final next = LunarDateHelper.nextLunarOccurrence(
        month: 12,
        day: 25,
        from: DateTime(2026, 1, 10),
        repeatYearly: true,
      );
      expect(next.year, 2026);
      expect(next.month, 2);
      expect(next.isAfter(DateTime(2026, 1, 10)), isTrue);
    });

    testWidgets('暗黑窄屏大字号下无重复“农历 农历”且无溢出', (tester) async {
      await tester.binding.setSurfaceSize(const Size(340, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      final repo = AnniversaryRepository(db);
      final now = DateTime.now();
      await repo.create(
        AnniversaryDraft(
          title: '非常长的毕业论文答辩与学位授予纪念日',
          date: now.add(const Duration(days: 15)),
          category: 'EXAM',
          repeatYearly: true,
        ),
      );
      await repo.create(
        AnniversaryDraft(
          title: '外婆农历生日聚会',
          date: now.add(const Duration(days: 30)),
          category: 'BIRTHDAY',
          repeatYearly: true,
          isLunar: true,
          lunarMonth: 8,
          lunarDay: 15,
        ),
      );

      await tester.pumpWidget(
        _darkNarrowApp(
          database: db,
          prefs: prefs,
          home: const AnniversariesPage(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('农历 农历'), findsNothing);
      expect(find.textContaining('非常长的毕业论文答辩'), findsWidgets);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        _darkNarrowApp(home: const AnniversaryFormPage()),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('农历：农历'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('急救知识回归', () {
    test('filter 按紧急等级优先排序', () async {
      final knowledge = await FirstAidRepository().load();
      final hits = FirstAidRepository.filter(knowledge, query: '止血');
      expect(hits, isNotEmpty);
      for (var i = 1; i < hits.length; i++) {
        expect(hits[i - 1].risk.index <= hits[i].risk.index, isTrue);
      }
    });

    testWidgets('暗黑窄屏大字号下首页黄金直达与场景网格无溢出，且详情不重复显示紧急等级',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(340, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_darkNarrowApp(home: const FirstAidPage()));
      await _pumpAssetLoad(tester);

      expect(find.text('黄金急救直达'), findsOneWidget);
      expect(find.text('心肺复苏 CPR'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('心肺复苏 CPR'));
      await tester.pumpAndSettle();
      await _pumpAssetLoad(tester);
      expect(find.text('处置要点'), findsOneWidget);
      expect(find.textContaining('紧急等级：'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('阅读进度回归', () {
    test('编辑有进度的读物可保留搁置/弃读/无总数已读完状态，且百分比自动约束 0-100', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = ReadingRepository(db);

      final book = await repo.create(
        const ReadingDraft(
          title: '重构：改善既有代码的设计',
          currentProgress: 120,
          totalProgress: 400,
          status: ReadingStatus.reading,
        ),
      );
      final paused = await repo.update(
        book.id,
        const ReadingDraft(
          title: '重构：改善既有代码的设计',
          currentProgress: 120,
          totalProgress: 400,
          status: ReadingStatus.paused,
        ),
      );
      expect(paused.status, ReadingStatus.paused.dbValue);

      final dropped = await repo.update(
        book.id,
        const ReadingDraft(
          title: '重构：改善既有代码的设计',
          currentProgress: 120,
          totalProgress: 400,
          status: ReadingStatus.dropped,
        ),
      );
      expect(dropped.status, ReadingStatus.dropped.dbValue);

      final noTotal = await repo.create(
        const ReadingDraft(
          title: '短篇随笔集',
          currentProgress: 5,
          status: ReadingStatus.reading,
        ),
      );
      final done = await repo.markCompleted(noTotal.id);
      expect(done.status, ReadingStatus.completed.dbValue);
      expect(done.completedAt, isNotNull);

      final pct = await repo.create(
        const ReadingDraft(
          title: '百分比读物',
          progressUnit: ReadingUnit.percent,
          currentProgress: 45,
        ),
      );
      expect(pct.totalProgress, 100);
      expect(
        () => repo.create(
          const ReadingDraft(
            title: '超百百分比',
            progressUnit: ReadingUnit.percent,
            currentProgress: 120,
          ),
        ),
        throwsRangeError,
      );
    });

    testWidgets('暗黑窄屏大字号下分类网格与弃读筛选无溢出，详情页支持无总数读完', (tester) async {
      await tester.binding.setSurfaceSize(const Size(340, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = ReadingRepository(db);

      final book = await repo.create(
        const ReadingDraft(
          title: '深入理解计算机系统（原书第3版）',
          author: 'Randal E. Bryant',
          readingType: ReadingType.book,
          progressUnit: ReadingUnit.page,
          currentProgress: 80,
          status: ReadingStatus.reading,
          rating: 9.5,
          notes: '第三章汇编与栈帧讲得非常透彻',
        ),
      );
      await repo.create(
        const ReadingDraft(
          title: '弃读样本书',
          currentProgress: 10,
          totalProgress: 100,
          status: ReadingStatus.dropped,
        ),
      );

      await tester.pumpWidget(
        _darkNarrowApp(database: db, home: const ReadingPage()),
      );
      await tester.pumpAndSettle();

      expect(find.text('弃读 1'), findsOneWidget);
      expect(find.text('深入理解计算机系统（原书第3版）'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        _darkNarrowApp(
          database: db,
          home: ReadingDetailPage(itemId: book.id),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('读完此书'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('读完此书'));
      await tester.pumpAndSettle();
      expect((await repo.get(book.id)).status, ReadingStatus.completed.dbValue);
      expect(find.text('+1'), findsNothing);
    });
  });

  group('快递取件回归', () {
    test('编辑保留到达时间、search 排除已归档、短信解析不误识温馨提示', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = ParcelRepository(db);

      final arrival = DateTime(2026, 12, 16, 10, 0);
      final parcel = await repo.create(
        ParcelDraft(
          title: '机械键盘',
          status: ParcelStatus.ready,
          arrivedAt: arrival,
          pickupDeadline: DateTime(2026, 12, 18, 18, 0),
        ),
      );
      final updated = await repo.update(
        parcel.id,
        ParcelDraft(
          title: '机械键盘（已改备注）',
          status: ParcelStatus.ready,
          pickupDeadline: DateTime(2026, 12, 18, 18, 0),
        ),
      );
      expect(updated.arrivedAt, arrival.millisecondsSinceEpoch);

      final archived = await repo.create(
        const ParcelDraft(title: '归档测试包裹'),
      );
      await repo.archive(archived.id);
      expect(await repo.search('归档测试包裹'), isEmpty);

      final parsed = ParcelTextParser.parse(
        '【温馨提示】您的快递已到，取件码 8-2-109，请及时取件。',
      );
      expect(parsed.carrier, isNull);
      expect(parsed.pickupCode, '8-2-109');
    });

    testWidgets('已超时截止日期选择器不崩溃，且暗黑窄屏大字号列表与详情无溢出', (tester) async {
      await tester.binding.setSurfaceSize(const Size(340, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = ParcelRepository(db);

      final now = DateTime.now();
      final overdue = await repo.create(
        ParcelDraft(
          title: '超长名称的蓝牙降噪头戴式耳机礼盒装',
          carrier: '顺丰速运',
          trackingNumber: 'SF1234567890123',
          pickupCode: 'A12-3456-7890',
          status: ParcelStatus.ready,
          arrivedAt: now.subtract(const Duration(days: 4)),
          pickupDeadline: now.subtract(const Duration(hours: 5)),
          notes: '西门菜鸟驿站三号货架最上层',
        ),
      );

      await tester.pumpWidget(
        _darkNarrowApp(database: db, home: const ParcelsPage()),
      );
      await tester.pumpAndSettle();
      expect(find.text('已取件 0'), findsOneWidget);
      expect(find.textContaining('超长名称的蓝牙降噪'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        _darkNarrowApp(
          database: db,
          home: ParcelDetailPage(parcelId: overdue.id),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('取件信息'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 打开含历史超时截止日期的日期选择器不应触发 firstDate > initialDate 断言崩溃
      await tester.binding.setSurfaceSize(const Size(412, 915));
      await tester.pumpWidget(
        MaterialApp(
          theme: LifeHubTheme.dark(),
          home: Scaffold(
            body: Center(
              child: ParcelDeadlineField(
                label: '取件截止（可选）',
                value: now.subtract(const Duration(days: 3)),
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('取件截止（可选）'));
      await tester.pumpAndSettle();
      expect(find.byType(DatePickerDialog), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
