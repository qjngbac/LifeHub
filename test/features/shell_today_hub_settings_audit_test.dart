import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lifehub/app/home_screen.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/attachment/presentation/attachment_panel.dart';
import 'package:lifehub/features/automation/data/automation_repository.dart';
import 'package:lifehub/features/automation/presentation/automation_page.dart';
import 'package:lifehub/features/data_health/presentation/data_health_page.dart';
import 'package:lifehub/features/data_hub/application/data_hub_preferences.dart';
import 'package:lifehub/features/data_hub/presentation/data_hub_page.dart';
import 'package:lifehub/features/habit/data/habit_repository.dart';
import 'package:lifehub/features/life_records/data/anniversary_repository.dart';
import 'package:lifehub/features/life_records/data/life_event_repository.dart';
import 'package:lifehub/features/life_records/data/relationship_repository.dart';
import 'package:lifehub/features/medication/data/medication_repository.dart';
import 'package:lifehub/features/reminder/presentation/reminder_center_page.dart';
import 'package:lifehub/features/search/data/search_repository.dart';
import 'package:lifehub/features/search/presentation/entity_detail_page.dart';
import 'package:lifehub/features/search/presentation/search_page.dart';
import 'package:lifehub/features/settings/presentation/app_lock_page.dart';
import 'package:lifehub/features/settings/presentation/my_page.dart';
import 'package:lifehub/features/task/data/task_repository.dart';
import 'package:lifehub/features/today/presentation/today_page.dart';
import 'package:lifehub/features/trip/data/trip_repository.dart';
import 'package:lifehub/shared/ui/keyboard_safe_form_dialog.dart';
import 'package:lifehub/shared/ui/lifehub_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  SharedPreferences? preferences,
}) {
  final overrides = <Override>[
    if (database != null) databaseProvider.overrideWithValue(database),
    if (preferences != null)
      sharedPreferencesProvider.overrideWithValue(preferences),
  ];
  return ProviderScope(
    key: UniqueKey(),
    overrides: overrides,
    child: MaterialApp(
      theme: LifeHubTheme.dark(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(1.2)),
        child: child!,
      ),
      home: home,
    ),
  );
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await initializeDateFormatting('zh_CN');
  });

  group('数据中心外壳暗黑视觉与管理抽屉回归', () {
    testWidgets('暗黑 340px 1.2x 下背景与图标深色自适应，恢复默认后点取消不污染磁盘',
        (tester) async {
      _useNarrowViewport(tester);
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final prefs = DataHubPreferences(preferences);
      await prefs.saveLayout(
        const DataHubLayout(
          order: ['tasks', 'evening', 'finance'],
          pinned: {'tasks'},
          hidden: {'finance'},
        ),
      );

      await tester.pumpWidget(_darkNarrowApp(home: const DataHubPage()));
      await tester.pumpAndSettle();

      // 验证外层背景为深色渐变而非硬编码白底
      final decoratedBoxes =
          tester.widgetList<DecoratedBox>(find.byType(DecoratedBox));
      final hubBg = decoratedBoxes.firstWhere(
        (box) =>
            box.decoration is BoxDecoration &&
            (box.decoration as BoxDecoration).gradient is LinearGradient,
      );
      final gradient = (hubBg.decoration as BoxDecoration).gradient!
          as LinearGradient;
      for (final color in gradient.colors) {
        expect(
          color.computeLuminance(),
          lessThan(0.15),
          reason: '暗黑模式下数据中心背景应为深色渐变',
        );
      }

      // 验证图标 CircleAvatar 在暗黑模式下低亮度底色 + 高亮前景色
      final avatars =
          tester.widgetList<CircleAvatar>(find.byType(CircleAvatar)).toList();
      expect(avatars, isNotEmpty);
      for (final avatar in avatars) {
        expect(avatar.backgroundColor!.computeLuminance(), lessThan(0.25));
        expect(avatar.foregroundColor!.computeLuminance(), greaterThan(0.45));
      }
      expect(tester.takeException(), isNull);

      // 打开管理抽屉 -> 点击“恢复默认” -> 再点击“取消”，磁盘配置不应被清除
      await tester.tap(find.byTooltip('管理模块'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('恢复默认'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();

      final savedAfterCancel = prefs.loadLayout(['tasks', 'evening', 'finance']);
      expect(savedAfterCancel.pinned, contains('tasks'));
      expect(savedAfterCancel.hidden, contains('finance'));
      expect(tester.takeException(), isNull);
    });
  });

  group('今天页暗黑对比度与多目标习惯步进回归', () {
    testWidgets('暗黑 340px 1.2x 无溢出；旅行/纪念日图标深色可见；多目标习惯步进不抹除中间进度',
        (tester) async {
      _useNarrowViewport(tester);
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      await TaskRepository(db).create(
        TaskDraft(
          title: '整理周报',
          dueAt: today.add(const Duration(hours: 18)),
        ),
      );
      final drinkHabit = await HabitRepository(db).create(
        const HabitDraft(
          name: '喝水',
          scheduleRule: 'DAILY',
          targetCount: 8,
          unit: '杯',
        ),
      );
      await HabitRepository(db).checkIn(drinkHabit.id, today, value: 3);
      await TripRepository(db).create(
        TripDraft(
          name: '京都赏枫',
          startDate: today.add(const Duration(days: 2)),
          endDate: today.add(const Duration(days: 5)),
        ),
      );
      await AnniversaryRepository(db).create(
        AnniversaryDraft(
          title: '毕业纪念日',
          date: today.add(const Duration(days: 3)),
          showInToday: true,
        ),
      );

      await tester.pumpWidget(
        _darkNarrowApp(
          database: db,
          preferences: preferences,
          home: const TodayPage(),
        ),
      );
      await tester.pumpAndSettle();

      // 验证多目标习惯显示真实进度并支持 +1 / -1 步进
      expect(find.text('今日 3/8杯'), findsOneWidget);
      await tester.tap(find.byTooltip('增加打卡'));
      await tester.pumpAndSettle();
      expect(find.text('今日 4/8杯'), findsOneWidget);

      await tester.tap(find.byTooltip('减少打卡'));
      await tester.pumpAndSettle();
      expect(find.text('今日 3/8杯'), findsOneWidget);

      // 滚动到旅行与纪念日，验证暗黑模式 CircleAvatar 具备清晰前景色与深底色
      await tester.scrollUntilVisible(
        find.text('京都赏枫'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      final tripAvatar = tester.widget<CircleAvatar>(
        find.ancestor(
          of: find.byIcon(Icons.luggage_outlined),
          matching: find.byType(CircleAvatar),
        ),
      );
      expect(tripAvatar.backgroundColor!.computeLuminance(), lessThan(0.2));
      expect(tripAvatar.foregroundColor!.computeLuminance(), greaterThan(0.45));

      await tester.scrollUntilVisible(
        find.text('毕业纪念日'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      final annivAvatar = tester.widget<CircleAvatar>(
        find.ancestor(
          of: find.byIcon(Icons.celebration_outlined),
          matching: find.byType(CircleAvatar),
        ),
      );
      expect(annivAvatar.backgroundColor!.computeLuminance(), lessThan(0.2));
      expect(annivAvatar.foregroundColor!.computeLuminance(), greaterThan(0.45));
      expect(tester.takeException(), isNull);
    });
  });

  group('主壳、快速创建与公共组件窄屏无溢出回归', () {
    testWidgets('快速创建弹窗 6 宫格、退出提示 SnackBar、公共表单弹窗与附件面板在 340px 1.2x 下无溢出',
        (tester) async {
      _useNarrowViewport(tester);
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      await tester.pumpWidget(
        _darkNarrowApp(
          database: db,
          preferences: preferences,
          home: const HomeScreen(),
        ),
      );
      await tester.pumpAndSettle();

      // 1) 点击底部“＋”打开快速创建弹窗，验证 6 宫格无垂直溢出
      await tester.tap(find.text('＋'));
      await tester.pumpAndSettle();
      expect(find.text('快速创建'), findsOneWidget);
      expect(find.text('任务'), findsOneWidget);
      expect(find.text('收藏'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('取消'));
      await tester.pumpAndSettle();

      // 2) 触发一次返回，验证浮动退出 SnackBar 在 340px 1.2x 下不溢出
      final popScope = tester.widget<PopScope<dynamic>>(
        find.byWidgetPredicate((widget) => widget is PopScope).first,
      );
      popScope.onPopInvokedWithResult?.call(false, null);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('再按一次退出 LifeHub'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 3) 公共 KeyboardSafeFormDialog 多按钮与 AttachmentPanel 暗黑窄屏无溢出
      await tester.pumpWidget(
        _darkNarrowApp(
          database: db,
          home: Scaffold(
            body: ListView(
              children: [
                const AttachmentPanel(
                  entityType: 'TASK',
                  entityId: 't1',
                  sensitive: true,
                ),
                KeyboardSafeFormDialog(
                  title: const Text('测试多按钮弹窗'),
                  body: const Text('正文内容'),
                  actions: [
                    TextButton(onPressed: () {}, child: const Text('取消操作')),
                    OutlinedButton(onPressed: () {}, child: const Text('保存草稿')),
                    FilledButton(onPressed: () {}, child: const Text('确认提交')),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('敏感内容：仅保存在本机应用目录'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('全局搜索与实体详情页中文映射回归', () {
    testWidgets('搜索页显示中文类型标签与清空按钮，实体详情页不暴露英文枚举与原始 JSON',
        (tester) async {
      _useNarrowViewport(tester);
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      await RelationshipRepository(db).create(
        const RelationshipDraft(name: '星辰伴侣', nickname: '阿星'),
      );
      await LifeEventRepository(db).create(
        LifeEventDraft(title: '星辰露营', date: DateTime(2026, 12, 18)),
      );
      await AnniversaryRepository(db).create(
        AnniversaryDraft(title: '星辰周年', date: DateTime(2026, 12, 20)),
      );

      await tester.pumpWidget(
        _darkNarrowApp(database: db, home: const SearchPage()),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.descendant(
          of: find.byType(SearchBar),
          matching: find.byType(TextField),
        ),
        '星辰',
      );
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump(const Duration(milliseconds: 100));
      for (var attempt = 0; attempt < 40; attempt++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 50));
        if (find.text('关系空间').evaluate().isNotEmpty) break;
      }

      expect(find.text('关系空间'), findsOneWidget);
      expect(find.text('生活事件'), findsOneWidget);
      expect(find.text('纪念日'), findsOneWidget);
      expect(find.text('RELATIONSHIP'), findsNothing);
      expect(find.text('LIFE_EVENT'), findsNothing);
      expect(find.text('ANNIVERSARY'), findsNothing);

      // 点击清空搜索按钮，返回历史记录视图
      await tester.tap(find.byTooltip('清空搜索'));
      await tester.pumpAndSettle();
      expect(find.text('最近搜索'), findsOneWidget);
      expect(find.text('星辰'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 验证 EntityDetailPage 翻译 TASK 与 MEDICATION
      final task = await TaskRepository(db).create(
        const TaskDraft(
          title: '算法作业',
          category: TaskCategory.study,
          priority: 3,
        ),
      );
      await tester.pumpWidget(
        _darkNarrowApp(
          database: db,
          home: EntityDetailPage(
            result: SearchResult(type: 'TASK', id: task.id, title: task.title),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('待办'), findsOneWidget);
      expect(find.text('学习'), findsOneWidget);
      expect(find.text('TODO'), findsNothing);
      expect(find.text('STUDY'), findsNothing);

      final med = await MedicationRepository(db).createPlan(
        MedicationPlanDraft(
          name: '维生素D',
          startDate: DateTime(2026, 12, 18),
          reminderTimes: const ['08:00', '20:00'],
        ),
      );
      await tester.pumpWidget(
        _darkNarrowApp(
          database: db,
          home: EntityDetailPage(
            result: SearchResult(type: 'MEDICATION', id: med.id, title: med.name),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('08:00、20:00'), findsOneWidget);
      expect(find.text('["08:00","20:00"]'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('我的页与系统二级页回归', () {
    testWidgets('我的页版本号已同步、密码弹窗安全释放、自动备份设置保存后即时刷新',
        (tester) async {
      _useNarrowViewport(tester);
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      await tester.pumpWidget(
        _darkNarrowApp(
          database: db,
          preferences: preferences,
          home: const MyPage(),
        ),
      );
      await tester.pumpAndSettle();

      // 滚动到底部确认版本号为 V1.10.40
      await tester.scrollUntilVisible(
        find.textContaining('V1.10.40'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('V1.10.40'), findsOneWidget);
      expect(find.textContaining('V1.10.30'), findsNothing);

      // 验证自动本地备份修改后即时刷新副标题
      await tester.scrollUntilVisible(
        find.text('自动本地备份'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('自动本地备份'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('每天（应用启动时检查）'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await tester.pumpAndSettle();
      expect(find.textContaining('每天（应用启动时检查）'), findsOneWidget);

      // 验证密码弹窗校验与安全退出（无 use-after-dispose）
      final encryptedBackupTile = find.widgetWithText(ListTile, '导出密码加密备份');
      await tester.scrollUntilVisible(
        encryptedBackupTile,
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(encryptedBackupTile);
      await tester.pumpAndSettle();
      await tester.tap(encryptedBackupTile);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '123');
      await tester.tap(find.widgetWithText(FilledButton, '继续导出'));
      await tester.pumpAndSettle();
      expect(find.text('密码至少需要 8 个字符'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('自动化规则空值拦截与删除、数据健康中文问题类别、提醒中心与二级密码空提交提示',
        (tester) async {
      _useNarrowViewport(tester);
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      // 1) 自动化页：新建每周规则空标题拦截 -> 正常创建 -> 删除规则 -> 立即检查反馈
      final autoRepo = AutomationRepository(db);
      final seeded = await autoRepo.create(
        AutomationRuleDraft(
          name: '每周复盘测试',
          triggerType: 'WEEKLY',
          triggerJson: jsonEncode({'weekday': 7}),
          actionType: 'CREATE_TASK',
          actionJson: jsonEncode({'title': '做周复盘'}),
        ),
      );
      await tester.pumpWidget(
        _darkNarrowApp(database: db, home: const AutomationPage()),
      );
      await tester.pumpAndSettle();
      expect(find.text('每周复盘测试'), findsOneWidget);

      // 立即检查规则弹出提示
      await tester.tap(find.byTooltip('立即检查规则'));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsOneWidget);

      // 点进规则预览并删除
      await tester.tap(find.text('每周复盘测试'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除规则'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '删除'));
      await tester.pumpAndSettle();
      expect(find.text('每周复盘测试'), findsNothing);
      expect(await autoRepo.list(), isEmpty);
      expect(seeded.id, isNotEmpty);

      // 新建每周规则空名称拦截保留表单
      await tester.tap(find.text('新建规则'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('每周创建任务'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '');
      await tester.tap(find.widgetWithText(FilledButton, '创建'));
      await tester.pumpAndSettle();
      expect(find.text('请输入规则名称'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 2) 数据健康页：孤立任务项目显示中文类别而非英文机器码
      await db.into(db.tasks).insert(
            TasksCompanion.insert(
              title: '孤立任务',
              projectId: const Value('missing-project-id'),
            ),
          );
      await tester.pumpWidget(
        _darkNarrowApp(database: db, home: const DataHealthPage()),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('重新检查'), findsOneWidget);
      expect(find.text('任务关联项目缺失'), findsOneWidget);
      expect(find.text('ORPHAN_TASK_PROJECT'), findsNothing);
      expect(tester.takeException(), isNull);

      // 3) 提醒中心暗黑窄屏无溢出
      await tester.pumpWidget(
        _darkNarrowApp(database: db, home: const ReminderCenterPage()),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 4) 二级密码弹窗空提交给出行内错误提示
      await tester.pumpWidget(
        _darkNarrowApp(
          preferences: preferences,
          home: const AppLockPage(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('开启二级密码'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '确定'));
      await tester.pumpAndSettle();
      expect(find.textContaining('请输入'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
