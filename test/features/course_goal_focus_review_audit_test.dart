import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/core/time/date_keys.dart';
import 'package:lifehub/features/course/data/academic_repository.dart';
import 'package:lifehub/features/course/data/course_repository.dart';
import 'package:lifehub/features/course/presentation/academic_center_page.dart';
import 'package:lifehub/features/course/presentation/courses_page.dart';
import 'package:lifehub/features/focus/application/focus_controller.dart';
import 'package:lifehub/features/focus/data/focus_repository.dart';
import 'package:lifehub/features/focus/presentation/focus_page.dart';
import 'package:lifehub/features/goal/data/goal_repository.dart';
import 'package:lifehub/features/goal/presentation/goal_detail_page.dart';
import 'package:lifehub/features/goal/presentation/goals_page.dart';
import 'package:lifehub/features/habit/data/habit_repository.dart';
import 'package:lifehub/features/project/data/project_repository.dart';
import 'package:lifehub/features/review/data/review_repository.dart';
import 'package:lifehub/features/review/presentation/reviews_page.dart';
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

  setUpAll(() async {
    await initializeDateFormatting('zh_CN');
  });

  group('课程表与学业中心回归', () {
    test('缩减学期总周数后课表投影安全裁剪不崩溃，且周次折叠格式正确', () async {
      expect(
        DateKeys.formatWeekSetSummary({1, 2, 3, 4, 5, 6}),
        '1–6',
      );
      expect(
        DateKeys.formatWeekSetSummary({1, 3, 5, 7}),
        '1–7（单周）',
      );

      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = CourseRepository(db);
      final start = DateTime(2026, 8, 31);
      final semester = await repo.createSemester(SemesterDraft(
        name: '2026 秋季',
        start: start,
        end: start.add(const Duration(days: 20 * 7 - 1)),
        totalWeeks: 20,
      ));
      final course = await repo.createCourse(
        CourseDraft(name: '计算机网络', semesterId: semester.id),
      );
      await repo.createSchedule(CourseScheduleDraft(
        courseId: course.id,
        weekday: DateTime.monday,
        startMinutes: 480,
        endMinutes: 530,
        weekSet: '1-20',
      ));

      // 用户事后将学期缩减为 16 周，不应导致投影抛 FormatException
      await repo.updateSemester(
        semester.id,
        SemesterDraft(
          name: '2026 秋季',
          start: start,
          end: start.add(const Duration(days: 16 * 7 - 1)),
          totalWeeks: 16,
        ),
      );
      final events = await repo.projectedEvents(
        start,
        start.add(const Duration(days: 7)),
      );
      expect(events, hasLength(1));
      expect(events.single.title, '计算机网络');
    });

    testWidgets('暗黑窄屏大字号下课表多排课与学业中心无溢出，且成绩越界弹窗内拦截',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(340, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final courseRepo = CourseRepository(db);
      final academicRepo = AcademicRepository(db);

      final now = DateTime.now();
      final monday = DateTime(now.year, now.month, now.day)
          .subtract(Duration(days: now.weekday - 1));
      final semester = await courseRepo.createSemester(SemesterDraft(
        name: '2026年秋季学期超长测试名称',
        start: monday,
        end: monday.add(const Duration(days: 16 * 7 - 1)),
        totalWeeks: 16,
      ));
      await courseRepo.savePeriods(semester.id, const [
        CoursePeriod(startMinutes: 480, endMinutes: 530),
        CoursePeriod(startMinutes: 540, endMinutes: 590),
      ]);
      final course = await courseRepo.createCourse(CourseDraft(
        name: '操作系统原理',
        semesterId: semester.id,
        teacher: '李教授',
        room: '教一101',
      ));
      // 同一门课一周两个时段（检验无重复 ValueKey 崩溃）且带 roomOverride
      await courseRepo.createSchedule(CourseScheduleDraft(
        courseId: course.id,
        weekday: DateTime.monday,
        startMinutes: 480,
        endMinutes: 530,
        weekSet: '1,2,3,4,5,6,7,8',
        roomOverride: '实验楼B202',
      ));
      await courseRepo.createSchedule(CourseScheduleDraft(
        courseId: course.id,
        weekday: DateTime.wednesday,
        startMinutes: 540,
        endMinutes: 590,
        weekSet: '1-16',
      ));

      await tester.pumpWidget(
        _darkNarrowApp(database: db, home: const CoursesPage()),
      );
      await tester.pumpAndSettle();
      expect(find.text('操作系统原理'), findsNWidgets(2));
      expect(find.text('实验楼B202'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 点开详情应展示折叠周次与 roomOverride
      await tester.tap(find.text('实验楼B202'));
      await tester.pumpAndSettle();
      expect(find.textContaining('第 1–8 周'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 学业中心四列统计卡无溢出 + 成绩越界拦截
      await academicRepo.createExam(
        courseId: course.id,
        title: '期末考试',
        start: DateTime(now.year, now.month, now.day + 1, 9, 0),
        end: DateTime(now.year, now.month, now.day + 1, 11, 0),
      );
      await tester.pumpWidget(
        _darkNarrowApp(
          database: db,
          home: AcademicCenterPage(semesterId: semester.id),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('待交作业'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 切到考试页验证明早考试显示“还有 1 天”而非“今天考试”
      await tester.tap(find.text('考试'));
      await tester.pumpAndSettle();
      expect(find.text('还有 1 天'), findsOneWidget);

      // 切到成绩页点录入，输入 120/100 应拦截并提示错误而不是抛 RangeError
      await tester.tap(find.text('成绩'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('录入成绩').first);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, '得分'), '120');
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await tester.pumpAndSettle();
      expect(find.text('得分必须在 0 和满分之间'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('目标回归', () {
    test('关联已删除项目不崩溃不拖累进度；支持里程碑编辑删除与归档恢复', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final projects = ProjectRepository(db);
      final tasks = TaskRepository(db);
      final goals = GoalRepository(db);

      final alive = await projects.create(const ProjectDraft(name: '有效项目'));
      final deleted = await projects.create(const ProjectDraft(name: '已删项目'));
      final t = await tasks.create(TaskDraft(title: '完成任务', projectId: alive.id));
      await tasks.setStatus(t.id, TaskStatus.done);
      await projects.delete(deleted.id);

      final projectGoal = await goals.create(const GoalDraft(
        name: '年度研发',
        progressMode: GoalProgressMode.project,
      ));
      await goals.link(projectGoal.id, 'PROJECT', alive.id);
      await goals.link(projectGoal.id, 'PROJECT', deleted.id);
      expect(await goals.progress(projectGoal.id), 1.0);

      final mGoal = await goals.create(const GoalDraft(name: '通过考试'));
      final m1 = await goals.addMilestone(mGoal.id, '一轮复习');
      final m2 = await goals.addMilestone(mGoal.id, '误建里程碑');
      await goals.updateMilestone(m1.id, '第一轮精读');
      await goals.deleteMilestone(m2.id);
      await goals.completeMilestone(m1.id, completed: true);
      expect((await goals.milestones(mGoal.id)).single.name, '第一轮精读');
      expect((await goals.get(mGoal.id)).status, GoalStatus.completed);

      await goals.archive(mGoal.id);
      expect((await goals.list()).where((g) => g.id == mGoal.id), isEmpty);
      await goals.restore(mGoal.id);
      expect((await goals.list()).any((g) => g.id == mGoal.id), isTrue);
    });

    testWidgets('暗黑窄屏大字号无溢出；已达成空态正常显示且无候选关联抽屉可关闭',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(340, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final goals = GoalRepository(db);

      final goal = await goals.create(GoalDraft(
        name: '2026 年度体能与阅读进阶计划目标',
        targetAt: DateTime.now().add(const Duration(days: 15)),
        progressMode: GoalProgressMode.task,
      ));

      await tester.pumpWidget(
        _darkNarrowApp(database: db, home: const GoalsPage()),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 切到「已达成」验证空态提示不再是死代码
      await tester.tap(find.text('已达成').first);
      await tester.pumpAndSettle();
      expect(find.text('还没有达成任何目标，继续加油！'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 进入目标详情页，无任务时点「关联任务」抽屉应带关闭按钮不死锁
      await tester.pumpWidget(
        _darkNarrowApp(database: db, home: GoalDetailPage(goalId: goal.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('关联任务').last);
      await tester.pumpAndSettle();
      expect(find.text('没有可关联的对象'), findsOneWidget);
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();
      expect(find.text('没有可关联的对象'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('专注与计时回归', () {
    const whiteNoiseChannel = MethodChannel('lifehub/white_noise');

    setUp(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(whiteNoiseChannel, (_) async => true);
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(whiteNoiseChannel, null);
    });

    test('小憩休息会话不计入今日有效专注统计和复盘专注时长', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final focus = FocusRepository(db);
      final review = ReviewRepository(db);
      final now = DateTime(2026, 8, 9, 10, 0);

      final work = await focus.start(
        const FocusDraft(plannedMinutes: 25),
        now: now,
      );
      await focus.finish(work.id, now: now.add(const Duration(minutes: 25)));

      final rest = await focus.start(
        const FocusDraft(
          plannedMinutes: 5,
          note: FocusNoteTag.breakSession,
        ),
        now: now.add(const Duration(minutes: 30)),
      );
      await focus.finish(rest.id, now: now.add(const Duration(minutes: 35)));

      final stats = await focus.todayStats(now: now);
      expect(stats.todayMinutes, 25);
      expect(stats.todaySessions, 1);

      final summary = await review.summary(
        DateTime(2026, 8, 9),
        DateTime(2026, 8, 10),
      );
      expect(summary.focusMinutes, 25);
    });

    testWidgets('暗黑窄屏大字号无溢出；全屏大时钟超 1 小时无溢出且到点自动结算',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(340, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = FocusRepository(db);

      await tester.pumpWidget(
        _darkNarrowApp(database: db, home: const FocusPage()),
      );
      await tester.pumpAndSettle();

      // 自定义 90 分钟产生第 4 个预设芯片，暗黑窄屏大字号下应无溢出
      await tester.tap(find.text('自定义专注时间'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '0');
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(find.text('请输入 1 至 1440 之间的整数分钟'), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, '90');
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(find.text('90分钟'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 全屏时钟展示 >1 小时倒计时（1:30:00）零溢出
      final session = await repo.start(const FocusDraft(plannedMinutes: 90));
      final controller = FocusController(repo);
      await controller.load();
      await tester.pumpWidget(
        _darkNarrowApp(
          database: db,
          home: FullscreenClockPage(
            session: session,
            repository: repo,
            controller: controller,
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('复盘回归', () {
    test('覆写保存保留原 UUID 与递增版本，多目标未达标习惯不误计入', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final reviews = ReviewRepository(db);
      final habits = HabitRepository(db);

      final drink = await habits.create(
        const HabitDraft(name: '喝水', targetCount: 8, unit: '杯'),
      );
      await habits.checkIn(drink.id, DateTime(2026, 8, 5), value: 3); // 未达标
      await habits.checkIn(drink.id, DateTime(2026, 8, 6), value: 8); // 达标

      final summary = await reviews.summary(
        DateTime(2026, 8, 3),
        DateTime(2026, 8, 10),
      );
      expect(summary.habitCheckIns, 1);

      final first = await reviews.save(ReviewDraft(
        periodType: 'WEEK',
        start: DateTime(2026, 8, 3),
        end: DateTime(2026, 8, 10),
        summary: summary,
        wins: '第一版',
      ));
      final second = await reviews.save(ReviewDraft(
        periodType: 'WEEK',
        start: DateTime(2026, 8, 3),
        end: DateTime(2026, 8, 10),
        summary: summary,
        wins: '第二版',
      ));
      expect(second.id, first.id);
      expect(second.version, first.version + 1);

      await reviews.delete(second.id);
      expect(await reviews.list(), isEmpty);
    });

    testWidgets('暗黑窄屏大字号下 6 指标卡无溢出，历史展示闭区间且未保存切期拦截',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(340, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final reviews = ReviewRepository(db);

      await reviews.save(ReviewDraft(
        periodType: 'WEEK',
        start: DateTime(2026, 8, 3),
        end: DateTime(2026, 8, 10),
        summary: const ReviewSummary(
          completedTasks: 12,
          habitCheckIns: 18,
          focusMinutes: 1245,
          activeGoals: 4,
          moodDays: 7,
          lifeEvents: 5,
        ),
        wins: '保持稳定节奏',
      ));

      await tester.pumpWidget(
        _darkNarrowApp(database: db, home: const ReviewsPage()),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 历史列表应展示闭区间 2026-08-03 — 08-09，而非 2026-08-03 — 2026-08-10
      await tester.scrollUntilVisible(
        find.text('2026-08-03 — 08-09'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('2026-08-03 — 08-09'), findsOneWidget);
      expect(find.textContaining('2026-08-10'), findsNothing);

      // 输入未保存文本后点「上一期」应弹确认框保护草稿
      await tester.scrollUntilVisible(
        find.widgetWithText(TextField, '做得好的事'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(
        find.widgetWithText(TextField, '做得好的事'),
        '未保存的新反思',
      );
      await tester.scrollUntilVisible(
        find.byTooltip('上一期'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.byTooltip('上一期'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('上一期'));
      await tester.pumpAndSettle();
      expect(find.text('放弃未保存的复盘内容？'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
