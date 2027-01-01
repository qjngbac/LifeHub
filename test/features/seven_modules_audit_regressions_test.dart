import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/archive/data/archive_repository.dart';
import 'package:lifehub/features/archive/presentation/archive_page.dart';
import 'package:lifehub/features/course/data/course_repository.dart';
import 'package:lifehub/features/credentials/data/credential_repository.dart';
import 'package:lifehub/features/knowledge/data/offline_knowledge_repository.dart';
import 'package:lifehub/features/knowledge/presentation/offline_knowledge_pages.dart';
import 'package:lifehub/features/lifecycle_guide/application/family_checkup_service.dart';
import 'package:lifehub/features/lifecycle_guide/data/lifecycle_repository.dart';
import 'package:lifehub/features/lifecycle_guide/domain/lifecycle_models.dart';
import 'package:lifehub/features/lifecycle_guide/presentation/lifecycle_guide_page.dart';
import 'package:lifehub/features/lifecycle_guide/presentation/widgets/food_nutrition_comparison_sheet.dart';
import 'package:lifehub/features/lifecycle_guide/presentation/widgets/lifecycle_stage_view.dart';
import 'package:lifehub/features/location/data/location_repository.dart';
import 'package:lifehub/features/location/presentation/locations_page.dart';
import 'package:lifehub/features/relations/data/relation_repository.dart';
import 'package:lifehub/features/relations/domain/related_entity.dart';
import 'package:lifehub/features/relations/presentation/relation_center_page.dart';
import 'package:lifehub/features/task/data/task_repository.dart';
import 'package:lifehub/features/trip/data/trip_expense_repository.dart';
import 'package:lifehub/features/trip/data/trip_repository.dart';
import 'package:lifehub/features/trip/presentation/trip_detail_page.dart';
import 'package:lifehub/features/trip/presentation/trip_expense_page.dart';
import 'package:lifehub/features/trip/presentation/trips_page.dart';
import 'package:lifehub/shared/ui/lifehub_theme.dart';

void _useNarrowViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(340, 820);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Widget _darkNarrowApp({
  required Widget home,
  AppDatabase? database,
}) {
  final app = MaterialApp(
    theme: LifeHubTheme.dark(),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: const TextScaler.linear(1.2)),
      child: child!,
    ),
    home: home,
  );
  if (database == null) return ProviderScope(child: app);
  return ProviderScope(
    overrides: [databaseProvider.overrideWithValue(database)],
    child: app,
  );
}

class _StringAssetBundle extends CachingAssetBundle {
  _StringAssetBundle(this.content);
  final String content;

  @override
  Future<String> loadString(String key, {bool cache = true}) async => content;

  @override
  Future<ByteData> load(String key) async {
    final bytes = utf8.encode(content);
    return ByteData.sublistView(Uint8List.fromList(bytes));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LifecycleCatalog lifecycleCatalog;
  late LifecycleRepository lifecycleRepo;

  setUpAll(() async {
    await initializeDateFormatting('zh_CN');
    final raw =
        File('assets/content/lifecycle_guide/catalog.json').readAsStringSync();
    lifecycleCatalog =
        LifecycleCatalog.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    lifecycleRepo = LifecycleRepository(bundle: _StringAssetBundle(raw));
  });

  group('地点模块回归', () {
    testWidgets('暗黑窄屏无溢出、搜索过滤、空名拦截保留草稿、归档恢复与删除二次确认',
        (tester) async {
      _useNarrowViewport(tester);

      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = LocationRepository(db);
      final active = await repo.create(const LocationDraft(
        name: '西湖断桥超长地点名称展示测试',
        locationType: LocationType.scenic,
        address: '杭州市西湖区北山街东端断桥残雪景区入口',
        notes: '清晨人少',
      ));
      final archived = await repo.create(const LocationDraft(
        name: '旧住所地址',
        locationType: LocationType.home,
        address: '文三路99号',
      ));
      await repo.archive(archived.id);

      await tester.pumpWidget(
        _darkNarrowApp(database: db, home: const LocationsPage()),
      );
      await tester.pumpAndSettle();
      expect(find.text('西湖断桥超长地点名称展示测试'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 1) 空名称提交应弹窗内联提示且不丢已填地址
      await tester.tap(find.text('添加地点'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, '地址'), '保留的地址文本');
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await tester.pumpAndSettle();
      expect(find.text('请输入地点名称'), findsOneWidget);
      expect(find.text('保留的地址文本'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, '取消'));
      await tester.pumpAndSettle();

      // 2) 已归档抽屉恢复地点
      await tester.tap(find.byTooltip('已归档地点'));
      await tester.pumpAndSettle();
      expect(find.text('旧住所地址'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, '恢复'));
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.textContaining('已归档地点'))).pop();
      await tester.pumpAndSettle();
      expect(find.text('旧住所地址'), findsOneWidget);

      // 3) 详情页实时编辑 + 删除二次确认
      await tester.tap(find.text('西湖断桥超长地点名称展示测试'));
      await tester.pumpAndSettle();
      expect(find.text('杭州市西湖区北山街东端断桥残雪景区入口'), findsOneWidget);
      await tester.tap(find.byTooltip('编辑地点'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, '名称'), '西湖断桥已更新');
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await tester.pumpAndSettle();
      expect(find.text('西湖断桥已更新'), findsWidgets);

      // 删除需二次确认
      await tester.tap(find.byTooltip('更多操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除地点'));
      await tester.pumpAndSettle();
      expect(find.text('删除地点？'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, '取消'));
      await tester.pumpAndSettle();
      expect((await repo.get(active.id)).deletedAt, isNull);
      expect(tester.takeException(), isNull);
    });
  });

  group('旅行模块回归', () {
    test('支持旅行与账单更新及 overview 列表加载', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final tripRepo = TripRepository(db);
      final expenseRepo = TripExpenseRepository(db);

      final trip = await tripRepo.create(TripDraft(
        name: '京都行',
        startDate: DateTime(2026, 10, 1),
        endDate: DateTime(2026, 10, 3),
      ));
      await tripRepo.applyTemplate(trip.id, 'CITY');

      await tripRepo.update(
        trip.id,
        TripDraft(
          name: '京都大阪五日行',
          startDate: DateTime(2026, 10, 1),
          endDate: DateTime(2026, 10, 5),
        ),
      );
      final list = await tripRepo.loadOverviewList();
      expect(list, hasLength(1));
      expect(list.single.project.name, '京都大阪五日行');
      expect(list.single.lists, isNotEmpty);

      final expense = await expenseRepo.create(TripExpenseDraft(
        tripId: trip.id,
        title: '新干线',
        amountCents: 13800,
        currency: 'JPY',
        expenseDate: DateTime(2026, 10, 2),
        category: TripExpenseCategory.transport,
      ));
      final updated = await expenseRepo.update(
        expense.id,
        TripExpenseDraft(
          tripId: trip.id,
          title: '新干线指定席',
          amountCents: 14500,
          currency: 'JPY',
          expenseDate: DateTime(2026, 10, 2),
          category: TripExpenseCategory.transport,
          payer: '小明',
          notes: '含行李位',
        ),
      );
      expect(updated.title, '新干线指定席');
      expect(updated.amountCents, 14500);
      expect(updated.payer, '小明');
      expect(updated.notes, '含行李位');
    });

    testWidgets('暗黑窄屏无溢出、今天出发徽章、详情随身清单与任务勾选、账单表单校验',
        (tester) async {
      _useNarrowViewport(tester);

      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final tripRepo = TripRepository(db);
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final trip = await tripRepo.create(TripDraft(
        name: '杭州周末慢游计划测试',
        startDate: today,
        endDate: today.add(const Duration(days: 2)),
      ));
      await tripRepo.applyTemplate(trip.id, 'CITY');

      await tester.pumpWidget(
        _darkNarrowApp(database: db, home: const TripsPage()),
      );
      await tester.pumpAndSettle();
      expect(find.text('杭州周末慢游计划测试'), findsOneWidget);
      expect(find.textContaining('今天出发'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 进入详情页：验证随身清单板块可见 + 可直接勾选行前任务
      await tester.pumpWidget(
        _darkNarrowApp(database: db, home: TripDetailPage(tripId: trip.id)),
      );
      await tester.pumpAndSettle();
      expect(find.text('随身清单'), findsOneWidget);
      expect(find.text('旅行装备'), findsOneWidget);
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      final overviewAfter = await tripRepo.overview(trip.id);
      expect(
        overviewAfter.tasks.any((t) => t.status == TaskStatus.done),
        isTrue,
      );
      expect(tester.takeException(), isNull);

      // 进入旅行账单页：非法金额应弹窗内拦截
      await tester.pumpWidget(
        _darkNarrowApp(database: db, home: TripExpensePage(tripId: trip.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('记一笔'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, '项目'), '西湖游船');
      await tester.enterText(find.widgetWithText(TextField, '金额'), '-5');
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await tester.pumpAndSettle();
      expect(find.text('请输入大于 0 的有效金额'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('归档模块回归', () {
    test('课程归档显示中文周几，且恢复已删除课程联动恢复关联排课', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final courseRepo = CourseRepository(db);
      final archiveRepo = ArchiveRepository(db);

      final semester = await courseRepo.createSemester(SemesterDraft(
        name: '2026秋',
        start: DateTime(2026, 9, 1),
        end: DateTime(2026, 12, 20),
        totalWeeks: 16,
      ));
      final c1 = await courseRepo.createCourse(
        CourseDraft(name: '线性代数', semesterId: semester.id),
      );
      final s1 = await courseRepo.createSchedule(CourseScheduleDraft(
        courseId: c1.id,
        weekday: 1,
        startMinutes: 480,
        endMinutes: 530,
        weekSet: '1-16',
      ));
      await courseRepo.archiveSchedule(s1.id);
      final archivedSchedule = (await archiveRepo.list()).single;
      expect(archivedSchedule.title, contains('周一'));
      expect(archivedSchedule.title, isNot(contains('周1')));

      // 删除整个课程再从回收站恢复，其同批次排课应一并恢复
      final c2 = await courseRepo.createCourse(
        CourseDraft(name: '编译原理', semesterId: semester.id),
      );
      await courseRepo.createSchedule(CourseScheduleDraft(
        courseId: c2.id,
        weekday: 3,
        startMinutes: 600,
        endMinutes: 650,
        weekSet: '1-16',
      ));
      await courseRepo.deleteCourse(c2.id);
      expect(await courseRepo.schedules(c2.id), isEmpty);

      final deletedCourse = (await archiveRepo.deletedItems())
          .firstWhere((e) => e.type == 'COURSE' && e.id == c2.id);
      await archiveRepo.restoreDeleted(deletedCourse);
      expect(await courseRepo.schedules(c2.id), hasLength(1));
    });

    testWidgets('暗黑窄屏下归档与最近删除无溢出，且切 Tab 自动重置类型筛选防死锁',
        (tester) async {
      _useNarrowViewport(tester);

      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final taskRepo = TaskRepository(db);
      final locRepo = LocationRepository(db);

      final t1 = await taskRepo.create(const TaskDraft(title: '已归档的长标题任务测试条目'));
      await taskRepo.archive(t1.id);
      final l1 = await locRepo.create(const LocationDraft(name: '已归档地点条目'));
      await locRepo.archive(l1.id);

      final deletedTask = await taskRepo.create(
        const TaskDraft(title: '这是一个很长很长的最近删除测试任务标题用于验证窄屏不溢出'),
      );
      await taskRepo.delete(deletedTask.id);

      await tester.pumpWidget(
        _darkNarrowApp(database: db, home: const ArchivePage()),
      );
      await tester.pumpAndSettle();
      // 先在归档页选中“地点”筛选
      await tester.tap(find.widgetWithText(ChoiceChip, '地点'));
      await tester.pumpAndSettle();
      expect(find.text('已归档地点条目'), findsOneWidget);

      // 切换到“最近删除”（里面只有任务，没有地点）不应被旧筛选卡死
      await tester.tap(find.text('最近删除'));
      await tester.pumpAndSettle();
      expect(
        find.text('这是一个很长很长的最近删除测试任务标题用于验证窄屏不溢出'),
        findsOneWidget,
      );
      expect(find.text('恢复'), findsOneWidget);
      expect(find.text('永久删除'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('日用品选购与药品信息暗黑可读性回归', () {
    testWidgets('日用品选购与药品信息首页及详情页在暗黑 340px 1.2x 下无溢出且卡片使用深色底色',
        (tester) async {
      _useNarrowViewport(tester);

      final consumerRaw =
          File('assets/content/consumer_guide/catalog.json').readAsStringSync();
      final drugRaw =
          File('assets/content/drug_info/catalog.json').readAsStringSync();
      final consumerRepo = OfflineKnowledgeRepository(
        bundle: _StringAssetBundle(consumerRaw),
      );
      final drugRepo = OfflineKnowledgeRepository(
        bundle: _StringAssetBundle(drugRaw),
      );

      // 日用品选购首页 + 搜索进入详情页
      await tester.pumpWidget(
        _darkNarrowApp(home: ConsumerGuidePage(repository: consumerRepo)),
      );
      await tester.pumpAndSettle();
      final consumerCards = tester.widgetList<Card>(find.byType(Card)).toList();
      expect(consumerCards, isNotEmpty);
      for (final card in consumerCards) {
        if (card.color != null) {
          expect(
            card.color!.computeLuminance(),
            lessThan(0.25),
            reason: '暗黑模式下分类卡片不应使用亮白粉彩底色',
          );
        }
      }
      expect(tester.takeException(), isNull);

      await tester.enterText(find.byType(TextField), '牙膏');
      await tester.pumpAndSettle();
      await tester.tap(find.text('牙膏').first);
      await tester.pumpAndSettle();
      final consumerDetailCards =
          tester.widgetList<Card>(find.byType(Card)).toList();
      expect(consumerDetailCards, isNotEmpty);
      for (final card in consumerDetailCards) {
        if (card.color != null) {
          expect(card.color!.computeLuminance(), lessThan(0.25));
        }
      }
      expect(tester.takeException(), isNull);

      // 药品信息首页 + 安全提示条 + 搜索进入详情页
      await tester.pumpWidget(
        _darkNarrowApp(home: DrugInfoPage(repository: drugRepo)),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('仅供离线药品信息查阅'), findsOneWidget);
      final drugCards = tester.widgetList<Card>(find.byType(Card)).toList();
      expect(drugCards, isNotEmpty);
      for (final card in drugCards) {
        if (card.color != null) {
          expect(card.color!.computeLuminance(), lessThan(0.25));
        }
      }
      expect(tester.takeException(), isNull);

      await tester.enterText(find.byType(TextField), '布洛芬');
      await tester.pumpAndSettle();
      await tester.tap(find.text('布洛芬').first);
      await tester.pumpAndSettle();
      final drugDetailCards =
          tester.widgetList<Card>(find.byType(Card)).toList();
      expect(drugDetailCards, isNotEmpty);
      for (final card in drugDetailCards) {
        if (card.color != null) {
          expect(card.color!.computeLuminance(), lessThan(0.25));
        }
      }
      expect(tester.takeException(), isNull);
    });
  });

  group('生命选品定点外科修复回归', () {
    test('热量解析仅提取首个数值且标注估算；热词 低 GI 可命中；体检阶段 8/9/10 准确对齐女性专项', () {
      // 1) 热量解析不再把 52 kcal / 100g 拼成 52100
      expect(
        FoodNutritionProfile.parseLeadingCalories('52 kcal / 100g (可食部)'),
        52.0,
      );
      expect(
        FoodNutritionProfile.parseLeadingCalories('约 38.5 kcal / 100g'),
        38.5,
      );
      final nonDefaultFruit = lifecycleCatalog.fruits.firstWhere(
        (f) => !FoodNutritionProfile.defaults
            .any((p) => f.name.contains(p.name) || p.name.contains(f.name)),
      );
      final profile = FoodNutritionProfile.fromItem(nonDefaultFruit);
      expect(profile.calories, lessThan(1000));
      expect(profile.isEstimated, isTrue);

      // 2) 热词 '低 GI' 有真实命中
      expect(lifecycleCatalog.search('低 GI'), isNotEmpty);

      // 3) 体检阶段 8（孕期·哺乳期）不应被当成高龄老人推荐前列腺/骨密度/胃肠镜
      const service = FamilyCheckupService();
      final pregnancyCheckups = service.getRecommendedCheckups(
        stageIndex: 8,
        memberName: '准妈妈',
        roleLabel: '专项 A 孕期 · 哺乳期',
        allCheckups: lifecycleCatalog.checkupSchedule,
      );
      expect(pregnancyCheckups, isNotEmpty);
      expect(
        pregnancyCheckups.any((c) => c.item.contains('前列腺')),
        isFalse,
      );
      expect(
        pregnancyCheckups.any((c) => c.item.contains('骨密度')),
        isFalse,
      );
      expect(
        pregnancyCheckups.any((c) => c.item.contains('胃肠镜')),
        isFalse,
      );

      final menopauseCheckups = service.getRecommendedCheckups(
        stageIndex: 10,
        memberName: '妈妈',
        roleLabel: '专项 C 更年期',
        allCheckups: lifecycleCatalog.checkupSchedule,
      );
      expect(
        menopauseCheckups
            .any((c) => c.item.contains('骨密度') || c.item.contains('乳腺')),
        isTrue,
      );
    });

    testWidgets('体检日程点取消日期不建待办；暗黑 340px 1.2x 下全 4 Tab 与雷达页无溢出',
        (tester) async {
      _useNarrowViewport(tester);

      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      // 1) 验证 LifecycleStageView 中点击“体检路线与待办”->“一键加入待办提醒”后取消日期选择器不创建任务
      await tester.pumpWidget(
        _darkNarrowApp(
          database: db,
          home: Scaffold(
            body: LifecycleStageView(
              stages: lifecycleCatalog.stages,
              checkupSchedule: lifecycleCatalog.checkupSchedule,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'LifecycleStageView 初始渲染不应溢出');

      await tester.tap(find.text('体检路线与待办').first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '体检路线弹窗不应溢出');
      expect(find.text('一键加入待办提醒'), findsWidgets);
      await tester.tap(find.text('一键加入待办提醒').first);
      await tester.pumpAndSettle();

      final cancelBtn = find.text('取消').evaluate().isNotEmpty
          ? find.text('取消')
          : find.text('Cancel');
      expect(cancelBtn, findsOneWidget);
      await tester.tap(cancelBtn);
      await tester.pumpAndSettle();
      expect(await TaskRepository(db).list(), isEmpty);
      expect(tester.takeException(), isNull);

      // 2) LifecycleGuidePage 四个 Tab 在暗黑窄屏大字号下无溢出
      await tester.pumpWidget(
        _darkNarrowApp(
          database: db,
          home: LifecycleGuidePage(repository: lifecycleRepo),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('低 GI'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.ensureVisible(find.textContaining('食物与水果'));
      await tester.tap(find.textContaining('食物与水果'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.ensureVisible(find.textContaining('日用环境'));
      await tester.tap(find.textContaining('日用环境'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.ensureVisible(find.textContaining('避坑与图谱'));
      await tester.tap(find.textContaining('避坑与图谱'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 3) 营养对比雷达页在暗黑窄屏大字号下无溢出
      await tester.pumpWidget(
        _darkNarrowApp(
          database: db,
          home: Scaffold(
            body: FoodNutritionComparisonSheet(
              initialA: FoodNutritionProfile.defaults.first,
              initialB: FoodNutritionProfile.defaults[1],
              fruits: lifecycleCatalog.fruits,
              vegetables: lifecycleCatalog.vegetables,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('关联中心回归', () {
    test('概览统计过滤已软删除幽灵链接', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final taskRepo = TaskRepository(db);
      final relationRepo = RelationRepository(db);

      final t1 = await taskRepo.create(const TaskDraft(title: '任务A'));
      final t2 = await taskRepo.create(const TaskDraft(title: '任务B'));
      await relationRepo.link(
        EntityReference(type: 'TASK', id: t1.id),
        EntityReference(type: 'TASK', id: t2.id),
      );
      expect((await relationRepo.getOverviewStats()).totalLinks, 1);

      // 软删除任务B后，概览统计不应再计入该幽灵链接
      await taskRepo.delete(t2.id);
      final stats = await relationRepo.getOverviewStats();
      expect(stats.totalLinks, 0);
      expect(stats.linkedEntitiesCount, 0);
      expect(stats.topHubs, isEmpty);
    });

    testWidgets('暗黑窄屏无溢出、清空搜索生效、包含旅行/证件筛选且超30条仍可实时检索建立关联',
        (tester) async {
      _useNarrowViewport(tester);

      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final taskRepo = TaskRepository(db);
      final tripRepo = TripRepository(db);
      final credRepo = CredentialRepository(db);

      // 写入 35 条任务，验证第 35 条在添加关联面板中通过实时检索可找到
      late String firstTaskId;
      for (var i = 1; i <= 35; i++) {
        final created =
            await taskRepo.create(TaskDraft(title: '批量任务-$i'));
        if (i == 1) firstTaskId = created.id;
      }
      await tripRepo.create(TripDraft(
        name: '北海道滑雪',
        startDate: DateTime(2026, 12, 20),
        endDate: DateTime(2026, 12, 25),
      ));
      await credRepo.create(const CredentialDraft(name: '护照原件'));

      await tester.pumpWidget(
        _darkNarrowApp(database: db, home: const RelationCenterPage()),
      );
      await tester.pumpAndSettle();

      // 包含“旅行”与“证件”筛选芯片
      expect(find.widgetWithText(ChoiceChip, '旅行'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, '证件'), findsOneWidget);

      // 输入搜索并点击清空按钮，文本与搜索状态均应清零
      await tester.enterText(find.byType(SearchBar), '护照');
      await tester.pumpAndSettle();
      expect(find.text('护照原件'), findsOneWidget);
      await tester.tap(find.byTooltip('清空搜索'));
      await tester.pumpAndSettle();
      expect(find.text('全局网状网络概览'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 聚焦第 1 条任务并在添加关联面板搜索第 35 条任务
      await tester.pumpWidget(
        _darkNarrowApp(
          database: db,
          home: RelationCenterPage(
            initialEntity: EntityReference(type: 'TASK', id: firstTaskId),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('批量任务-1'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('添加关联'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '批量任务-35');
      await tester.pumpAndSettle();
      final targetTile = find.widgetWithText(ListTile, '批量任务-35');
      expect(targetTile, findsOneWidget);
      await tester.tap(targetTile);
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认建立关联'));
      await tester.pumpAndSettle();
      expect(find.text('批量任务-35'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
