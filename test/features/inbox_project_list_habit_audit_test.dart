import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/habit/data/habit_repository.dart';
import 'package:lifehub/features/habit/presentation/habits_page.dart';
import 'package:lifehub/features/inbox/data/inbox_repository.dart';
import 'package:lifehub/features/inbox/presentation/inbox_page.dart';
import 'package:lifehub/features/library/data/saved_item_repository.dart';
import 'package:lifehub/features/list/data/list_repository.dart';
import 'package:lifehub/features/list/presentation/lists_page.dart';
import 'package:lifehub/features/project/data/project_repository.dart';
import 'package:lifehub/features/project/presentation/project_form.dart';
import 'package:lifehub/features/project/presentation/projects_page.dart';
import 'package:lifehub/features/task/data/task_repository.dart';
import 'package:lifehub/shared/ui/lifehub_theme.dart';

Widget _darkNarrowApp({
  required Widget home,
  required AppDatabase database,
}) {
  return ProviderScope(
    overrides: [databaseProvider.overrideWithValue(database)],
    child: MaterialApp(
      key: ValueKey(home.runtimeType),
      theme: LifeHubTheme.dark(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: const TextScaler.linear(1.2)),
        child: child!,
      ),
      home: home,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('灵感库回归', () {
    test('已整理恢复未处理后可再次整理，且非 http 冒号文本不误判为链接', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = InboxRepository(db);

      final item = await repo.capture('todo:周末去买菜');
      final saved = await repo.convertToSavedItem(item.id);
      expect(saved.itemType, SavedItemType.note);

      // 恢复未处理后清空转换标记，再次整理为任务不应抛 StateError
      await repo.setState(item.id, InboxState.newItem);
      final restored = await repo.get(item.id);
      expect(restored.convertedType, isNull);
      expect(restored.convertedId, isNull);

      final task = await repo.convertToTask(item.id);
      expect(task.title, 'todo:周末去买菜');
      expect((await repo.get(item.id)).convertedType, 'TASK');
    });

    testWidgets('暗黑窄屏大字号下无溢出，且在非未处理页录入会自动切回未处理', (tester) async {
      await tester.binding.setSurfaceSize(const Size(340, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = InboxRepository(db);

      final processed = await repo.capture(
        '一段较长的微信支付账单测试文本但没有有效流水行',
        sourceType: 'ANDROID_SHARE',
      );
      await repo.convertToDailyEvent(processed.id, DateTime(2026, 12, 17));
      await repo.capture('微信支付账单无效样本');

      await tester.pumpWidget(_darkNarrowApp(database: db, home: const InboxPage()));
      await tester.pumpAndSettle();
      expect(find.text('未处理 1'), findsOneWidget);
      expect(find.text('已整理 1'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 切到「已整理」验证长来源与转换徽章不溢出
      await tester.tap(find.text('已整理 1'));
      await tester.pumpAndSettle();
      expect(find.text('已转为每日事件'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 在「已整理」页通过底部输入框录入，应切回「未处理」
      await tester.enterText(
        find.widgetWithText(TextField, '记录随时闪现的灵感火花（回车即存）…'),
        '新捕捉的火花',
      );
      await tester.tap(find.byTooltip('存入灵感'));
      await tester.pumpAndSettle();
      expect(find.text('新捕捉的火花'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 测试无效账单解析不误报“已整理”
      await tester.tap(find.text('整理为…').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('财务流水（检测到账单数据，推荐）'));
      await tester.pumpAndSettle();
      expect(find.text('未能在内容中解析到有效账单流水'), findsOneWidget);
      expect(find.text('已整理，原文保留在已整理分类'), findsNothing);
    });
  });

  group('项目回归', () {
    test('非法色值安全兜底，loadOverview 准确汇总任务与归档数', () async {
      expect(parseProjectColor('not-a-hex'), const Color(0xFF4F46E5));

      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final projects = ProjectRepository(db);
      final tasks = TaskRepository(db);

      final p1 = await projects.create(const ProjectDraft(name: '毕业论文冲刺'));
      final p2 = await projects.create(const ProjectDraft(name: '已归档旧计划'));
      await projects.archive(p2.id);

      final t1 = await tasks.create(TaskDraft(title: '实验一', projectId: p1.id));
      await tasks.create(TaskDraft(title: '实验二', projectId: p1.id));
      await tasks.setStatus(t1.id, TaskStatus.done);

      final overview = await projects.loadOverview();
      expect(overview.activeProjects, hasLength(1));
      expect(overview.archivedCount, 1);
      expect(overview.totalCompletedTasks, 1);
      expect(overview.totalActiveTasks, 2);
      expect(overview.statsByProject[p1.id]?.progress, 0.5);
    });

    testWidgets('暗黑窄屏大字号无溢出；详情页编辑后实时刷新，且新建任务正确绑定 projectId',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(340, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final projects = ProjectRepository(db);
      final tasks = TaskRepository(db);

      final p = await projects.create(
        const ProjectDraft(
          name: '2026 年度核心研发与健身重构项目',
          description: '包含任务、清单和日程的跨模块协同计划',
          color: '#4F46E5',
        ),
      );

      await tester.pumpWidget(
        _darkNarrowApp(database: db, home: const ProjectsPage()),
      );
      await tester.pumpAndSettle();
      expect(find.text('进行中项目'), findsOneWidget);
      expect(find.text('关联任务'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        _darkNarrowApp(database: db, home: ProjectDetailPage(project: p)),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 编辑项目名称后详情页标题应实时刷新
      await tester.tap(find.byTooltip('编辑项目'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '重构后的新项目名');
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await tester.pumpAndSettle();
      expect(find.text('重构后的新项目名'), findsWidgets);
      expect(tester.takeException(), isNull);

      // 在项目详情页点「新建任务」并保存，任务必须绑定当前 projectId
      await tester.tap(find.byTooltip('新建任务'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '项目专属子任务');
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await tester.pumpAndSettle();

      final linkedTasks = await tasks.list(projectId: p.id);
      expect(linkedTasks.map((t) => t.title), contains('项目专属子任务'));
    });
  });

  group('清单回归', () {
    test('支持编辑与删除单项，且转任务继承父清单 projectId', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final projects = ProjectRepository(db);
      final lists = ListRepository(db);

      final project = await projects.create(const ProjectDraft(name: '出差项目'));
      final list = await lists.createList('行李清单', projectId: project.id);
      final item1 = await lists.addItem(list.id, '充点器');
      final item2 = await lists.addItem(list.id, '多余项');

      final edited = await lists.updateItemText(item1.id, '充电器');
      expect(edited.textValue, '充电器');

      await lists.deleteItem(item2.id);
      expect(await lists.items(list.id), hasLength(1));

      final task = await lists.convertItemToTask(item1.id);
      expect(task.projectId, project.id);
    });

    testWidgets('暗黑窄屏大字号无溢出；已归档清单可查看恢复；详情页可编辑与单项删除',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(340, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final lists = ListRepository(db);

      final active = await lists.createList('周末大采购与家庭日用品补货清单');
      final i1 = await lists.addItem(active.id, '牛奶两盒');
      await lists.toggleItem(i1.id, checked: true);
      final archived = await lists.createList('去年搬家清单');
      await lists.archiveList(archived.id);

      await tester.pumpWidget(
        _darkNarrowApp(database: db, home: const ListsPage()),
      );
      await tester.pumpAndSettle();
      expect(find.text('已全部完成 (1项)'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 打开「已归档清单」抽屉并恢复
      await tester.tap(find.byTooltip('已归档清单'));
      await tester.pumpAndSettle();
      expect(find.text('去年搬家清单'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, '恢复'));
      await tester.pumpAndSettle();
      expect(
        (await lists.lists()).map((l) => l.title),
        contains('去年搬家清单'),
      );

      // 打开详情页验证快捷添加与无溢出
      await tester.pumpWidget(
        _darkNarrowApp(database: db, home: ListDetailPage(list: active)),
      );
      await tester.pumpAndSettle();
      expect(find.text('牛奶两盒'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.enterText(
        find.widgetWithText(TextField, '快捷添加清单项…'),
        '鸡蛋一盒',
      );
      await tester.tap(find.byTooltip('添加清单项'));
      await tester.pumpAndSettle();
      expect(find.text('鸡蛋一盒'), findsOneWidget);
    });
  });

  group('习惯回归', () {
    test('今晨未打卡不误清零进行中连击，且 WEEKLY_X 休息日不断连击', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = HabitRepository(db);

      final daily = await repo.create(const HabitDraft(name: '晨读'));
      await repo.checkIn(daily.id, DateTime(2026, 8, 6));
      await repo.checkIn(daily.id, DateTime(2026, 8, 7));
      // 8 月 8 日尚未打卡，应保持 2 天连击而不是 0
      expect(await repo.streak(daily.id, DateTime(2026, 8, 8)), 2);

      // WEEKLY_X:3：8月3日(周一)、8月5日(周三)、8月7日(周五) 达标，周六休息日不断连击
      final weekly = await repo.create(
        const HabitDraft(name: '健身', scheduleRule: 'WEEKLY_X:3'),
      );
      await repo.checkIn(weekly.id, DateTime(2026, 8, 3));
      await repo.checkIn(weekly.id, DateTime(2026, 8, 5));
      await repo.checkIn(weekly.id, DateTime(2026, 8, 7));
      expect(await repo.streak(weekly.id, DateTime(2026, 8, 8)), 3);
    });

    testWidgets(
      '暗黑窄屏大字号无溢出；多目标步进打卡、编辑非预设规则不崩溃且保留单位并校验提醒时间',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(340, 820));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final repo = HabitRepository(db);

        final drink = await repo.create(
          const HabitDraft(
            name: '每日规律喝温水打卡计划',
            scheduleRule: 'WEEKLY_X:4',
            targetCount: 8,
            unit: '杯',
            reminderPolicy: '09:00',
          ),
        );
        final archived = await repo.create(const HabitDraft(name: '旧跑步习惯'));
        await repo.archive(archived.id);

        await tester.pumpWidget(
          _darkNarrowApp(database: db, home: const HabitsPage()),
        );
        await tester.pumpAndSettle();

        expect(find.text('今日习惯打卡进度'), findsOneWidget);
        expect(find.text('今日 0/8 杯'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 步进 +1 打卡
        await tester.tap(find.byTooltip('增加 1 杯'));
        await tester.pumpAndSettle();
        expect(find.text('今日 1/8 杯'), findsOneWidget);

        // 打开编辑弹窗（非预设 WEEKLY_X:4 不应崩溃，且单位“杯”应保留）
        await tester.tap(find.byTooltip('习惯操作'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('编辑'));
        await tester.pumpAndSettle();
        expect(find.text('编辑习惯'), findsOneWidget);
        expect(find.text('杯'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 输入非法提醒时间应拦截并展示行内错误，而不是崩溃
        await tester.enterText(
          find.widgetWithText(TextField, '提醒时间（可选）'),
          '25:99',
        );
        await tester.tap(find.widgetWithText(FilledButton, '保存'));
        await tester.pumpAndSettle();
        expect(find.textContaining('提醒时间格式无效'), findsOneWidget);

        // 修正提醒时间并保存，验证 unit 未丢失
        await tester.enterText(
          find.widgetWithText(TextField, '提醒时间（可选）'),
          '08:30',
        );
        await tester.tap(find.widgetWithText(FilledButton, '保存'));
        await tester.pumpAndSettle();
        final updated = await repo.get(drink.id);
        expect(updated.unit, '杯');
        expect(updated.scheduleRule, 'WEEKLY_X:4');
        expect(updated.reminderPolicy, '08:30');

        // 已归档习惯抽屉可恢复
        await tester.tap(find.byTooltip('已归档习惯'));
        await tester.pumpAndSettle();
        expect(find.text('旧跑步习惯'), findsOneWidget);
        await tester.tap(find.widgetWithText(FilledButton, '恢复'));
        await tester.pumpAndSettle();
        expect((await repo.list()).map((h) => h.name), contains('旧跑步习惯'));
      },
    );
  });
}
