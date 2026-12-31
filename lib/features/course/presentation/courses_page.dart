import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/notifications/notification_actions.dart';
import 'package:lifehub/core/platform/course_shortcut_service.dart';
import 'package:lifehub/core/platform/widget_snapshot_service.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/core/time/date_keys.dart';
import 'package:lifehub/features/course/data/course_repository.dart';
import 'package:lifehub/features/course/domain/course_selection.dart';
import 'package:lifehub/features/course/presentation/academic_center_page.dart';
import 'package:lifehub/shared/ui/keyboard_safe_form_dialog.dart';

class CoursesPage extends ConsumerStatefulWidget {
  const CoursesPage({super.key});

  @override
  ConsumerState<CoursesPage> createState() => _CoursesPageState();
}

class _CoursesPageState extends ConsumerState<CoursesPage> {
  String? selectedSemesterId;
  DateTime? weekStart;
  bool editing = false;

  @override
  Widget build(BuildContext context) {
    ref.watch(refreshProvider);
    final repository = CourseRepository(ref.read(databaseProvider));
    return Scaffold(
      appBar: AppBar(
        title: const Text('课程表'),
        actions: [
          IconButton(
            tooltip: '学业中心',
            icon: const Icon(Icons.school_outlined),
            onPressed: () async {
              final semesters = await repository.semesters();
              if (!context.mounted) return;
              final current = _selectedSemester(semesters);
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => AcademicCenterPage(
                    semesterId: current?.id ?? selectedSemesterId,
                  ),
                ),
              );
              _refresh();
            },
          ),
          TextButton(
            onPressed: () => setState(() => editing = !editing),
            child: Text(editing ? '完成' : '编辑'),
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert),
            tooltip: '更多操作',
            onSelected: (val) async {
              if (val == 'settings') {
                final semesters = await repository.semesters();
                if (!context.mounted) return;
                final current = _selectedSemester(semesters);
                await _editSemesterSettings(context, repository, current);
              } else if (val == 'desktop') {
                _showDesktopActions(context);
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: 'settings',
                child: Row(
                  children: [
                    Icon(Icons.tune, size: 20),
                    SizedBox(width: 12),
                    Text('课程表设置'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'desktop',
                child: Row(
                  children: [
                    Icon(Icons.add_to_home_screen_outlined, size: 20),
                    SizedBox(width: 12),
                    Text('添加到手机桌面'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: FutureBuilder<_TimetableData>(
        future: _load(repository),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _LoadError(error: snapshot.error, retry: _refresh);
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final data = snapshot.data!;
          if (data.semester == null) {
            return _EmptyTimetable(
              onPressed: () => _editSemesterSettings(
                context,
                repository,
                null,
              ),
            );
          }
          final semester = data.semester!;
          final shownWeek = weekStart ?? _initialWeekStart(semester);
          final dates =
              List.generate(7, (index) => shownWeek.add(Duration(days: index)));
          final now = DateTime.now();
          final todayLocalDateKey = DateKeys.toLocalDateKey(now);
          final semStart = DateKeys.fromLocalDateKey(semester.startDate);
          final semEnd = DateKeys.fromLocalDateKey(semester.endDate);
          final currentWeek = DateKeys.semesterWeek(now, semStart, semEnd);
          _CellValue? upcomingClass;
          int? upcomingDiffMinutes;
          bool isHappeningNow = false;

          if (currentWeek != null) {
            final coursesMap = {for (final c in data.courses) c.id: c};
            final todaySchedules = data.schedules.where((s) {
              if (s.weekday != now.weekday) return false;
              final weeks = DateKeys.parseWeekSetClamped(
                s.weekSet,
                totalWeeks: semester.totalWeeks,
              );
              if (!weeks.contains(currentWeek)) return false;
              final excluded = (jsonDecode(s.excludedDates) as List<dynamic>)
                  .map((v) => v as int)
                  .toSet();
              return !excluded.contains(todayLocalDateKey);
            }).toList();

            final currentMinutes = now.hour * 60 + now.minute;
            for (final s in todaySchedules) {
              final course = coursesMap[s.courseId];
              if (course == null) continue;
              if (currentMinutes >= s.startMinutes &&
                  currentMinutes < s.endMinutes) {
                upcomingClass = _CellValue(course: course, schedule: s);
                upcomingDiffMinutes = s.endMinutes - currentMinutes;
                isHappeningNow = true;
                break;
              } else if (s.startMinutes > currentMinutes &&
                  s.startMinutes - currentMinutes <= 60) {
                if (upcomingClass == null ||
                    s.startMinutes - currentMinutes <
                        (upcomingDiffMinutes ?? 999)) {
                  upcomingClass = _CellValue(course: course, schedule: s);
                  upcomingDiffMinutes = s.startMinutes - currentMinutes;
                  isHappeningNow = false;
                }
              }
            }
          }

          final coursesById = {
            for (final course in data.courses) course.id: course,
          };
          final unmatchedCourses = <_CellValue>[
            for (final schedule in data.schedules)
              if (!_hasPeriodSpan(data.periods, schedule) &&
                  coursesById.containsKey(schedule.courseId))
                _CellValue(
                  course: coursesById[schedule.courseId]!,
                  schedule: schedule,
                ),
          ];

          final theme = Theme.of(context);
          final scheme = theme.colorScheme;
          final isDark = theme.brightness == Brightness.dark;
          final liveBg = isDark
              ? const Color(0xFF064E3B).withValues(alpha: 0.55)
              : const Color(0xFFECFDF5);
          final liveBorder =
              isDark ? const Color(0xFF34D399) : const Color(0xFF6EE7B7);
          final liveFg =
              isDark ? const Color(0xFF6EE7B7) : const Color(0xFF065F46);
          final upcomingRoom = upcomingClass == null
              ? null
              : _effectiveRoom(upcomingClass.course, upcomingClass.schedule);

          return Column(children: [
            _SemesterBar(
              semester: semester,
              semesters: data.semesters,
              dates: dates,
              onSemesterChanged: (id) => setState(() {
                selectedSemesterId = id;
                weekStart = null;
              }),
              previousWeek: () => setState(
                () => weekStart = shownWeek.subtract(const Duration(days: 7)),
              ),
              nextWeek: () => setState(
                () => weekStart = shownWeek.add(const Duration(days: 7)),
              ),
              today: () => setState(() => weekStart = null),
            ),
            if (upcomingClass != null)
              Container(
                margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: isHappeningNow
                      ? liveBg
                      : scheme.primaryContainer.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isHappeningNow
                        ? liveBorder.withValues(alpha: 0.6)
                        : scheme.primary.withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      isHappeningNow ? Icons.school_outlined : Icons.alarm,
                      color: isHappeningNow ? liveFg : scheme.primary,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        isHappeningNow
                            ? '正在上课：${upcomingClass.course.name}${upcomingRoom != null ? ' · $upcomingRoom' : ''}（还有 $upcomingDiffMinutes 分钟下课）'
                            : '即将上课：${upcomingClass.course.name}${upcomingRoom != null ? ' · $upcomingRoom' : ''}（$upcomingDiffMinutes 分钟后）',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                          color: isHappeningNow
                              ? liveFg
                              : scheme.onPrimaryContainer,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            if (editing)
              MaterialBanner(
                content: const Text('编辑模式：点空白格添加课程，点已有课程进行修改或删除。'),
                leading: const Icon(Icons.edit_calendar_outlined),
                actions: [
                  TextButton(
                    onPressed: () => setState(() => editing = false),
                    child: const Text('完成'),
                  ),
                ],
              ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(bottom: 24),
                child: Column(children: [
                  if (unmatchedCourses.isNotEmpty)
                    Card(
                      child: Column(children: [
                        const ListTile(
                          title: Text('未匹配节次的排课'),
                          subtitle: Text('原上课时间已保留，可在编辑模式调整节次。'),
                        ),
                        for (final value in unmatchedCourses)
                          ListTile(
                            title: Text(value.course.name),
                            subtitle: Text(
                              '周${_weekday(value.schedule.weekday)} · '
                              '${_minutes(value.schedule.startMinutes)}–'
                              '${_minutes(value.schedule.endMinutes)}',
                            ),
                            trailing: editing
                                ? const Icon(Icons.edit_outlined)
                                : null,
                            onTap: () {
                              if (editing) {
                                _editCourseCell(
                                  context,
                                  repository,
                                  data,
                                  value.schedule.weekday,
                                  data.periods.first,
                                  value,
                                );
                              } else {
                                _showCourseDetails(context, semester, value);
                              }
                            },
                          ),
                      ]),
                    ),
                  _Timetable(
                    data: data,
                    dates: dates,
                    editing: editing,
                    onCellTap: (weekday, period, value) {
                      if (editing) {
                        _editCourseCell(
                          context,
                          repository,
                          data,
                          weekday,
                          period,
                          value,
                        );
                      } else if (value != null) {
                        _showCourseDetails(context, semester, value);
                      }
                    },
                  ),
                ]),
              ),
            ),
          ]);
        },
      ),
    );
  }

  Future<_TimetableData> _load(CourseRepository repository) async {
    final semesters = await repository.semesters();
    final semester = _selectedSemester(semesters);
    if (semester == null) return _TimetableData(semesters: semesters);
    final courses = await repository.courses(semesterId: semester.id);
    final schedules = await repository.schedulesForSemester(semester.id);
    final configured = await repository.loadPeriods(semester.id);
    return _TimetableData(
      semesters: semesters,
      semester: semester,
      periods: configured,
      courses: courses,
      schedules: schedules,
    );
  }

  SemesterEntry? _selectedSemester(List<SemesterEntry> semesters) {
    if (semesters.isEmpty) return null;
    if (selectedSemesterId == null) return semesters.first;
    return semesters
            .where((semester) => semester.id == selectedSemesterId)
            .firstOrNull ??
        semesters.first;
  }

  void _refresh() => ref.read(refreshProvider.notifier).state++;

  Future<void> _showDesktopActions(BuildContext context) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const ListTile(
            title: Text('添加到手机桌面'),
            subtitle: Text('动态组件可直接显示下一节课程；快捷入口只负责打开课程表。'),
          ),
          ListTile(
            leading: const Icon(Icons.widgets_outlined),
            title: const Text('动态课程组件'),
            subtitle: const Text('推荐：显示课程、教师、教室和时间'),
            onTap: () => Navigator.pop(context, 'widget'),
          ),
          ListTile(
            leading: const Icon(Icons.launch_outlined),
            title: const Text('课程表快捷入口'),
            onTap: () => Navigator.pop(context, 'shortcut'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (!context.mounted || action == null) return;
    if (action == 'widget') {
      try {
        await WidgetSnapshotService(ref.read(databaseProvider)).refresh(
          preferences: ref.read(sharedPreferencesProvider),
        );
      } on Object {
        // The system pin dialog is still useful when snapshot refresh fails.
      }
    }
    final result = action == 'widget'
        ? await CourseShortcutService.requestCourseWidget()
        : await CourseShortcutService.requestCourseShortcut();
    if (!context.mounted) return;
    final message = switch (result) {
      CourseShortcutRequest.requested => '已向系统发送添加请求，请在桌面确认',
      CourseShortcutRequest.unsupported => action == 'widget'
          ? '当前桌面不支持自动固定组件，请长按桌面后手动添加 LifeHub 课程组件'
          : '当前桌面不支持固定快捷入口',
      CourseShortcutRequest.failed => '未能添加到桌面，请稍后重试',
    };
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _editSemesterSettings(
    BuildContext context,
    CourseRepository repository,
    SemesterEntry? current,
  ) async {
    final initialPeriods = current == null
        ? [...CourseRepository.defaultPeriods.take(6)]
        : [...await repository.loadPeriods(current.id)];
    if (!context.mounted) return;
    final draft = await showDialog<_SemesterSettingsDraft>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _SemesterSettingsDialog(
        current: current,
        initialPeriods: initialPeriods,
      ),
    );
    if (draft == null) return;
    final normalizedStart = nextMondayOnOrAfter(draft.start);
    final end = normalizedStart.add(Duration(days: draft.totalWeeks * 7 - 1));
    final semesterDraft = SemesterDraft(
      name: draft.name,
      start: normalizedStart,
      end: end,
      totalWeeks: draft.totalWeeks,
    );
    final semester = current == null
        ? await repository.createSemester(semesterDraft)
        : await repository.updateSemester(current.id, semesterDraft);
    await repository.savePeriods(semester.id, draft.periods);
    if (mounted) {
      setState(() {
        selectedSemesterId = semester.id;
        weekStart = null;
      });
      _refresh();
      await refreshReminders(ref);
    }
  }

  Future<void> _editCourseCell(
    BuildContext context,
    CourseRepository repository,
    _TimetableData data,
    int weekday,
    CoursePeriod period,
    _CellValue? existing,
  ) async {
    final semester = data.semester!;
    final result = await showDialog<_CourseEditResult>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CourseEditDialog(
        data: data,
        weekday: weekday,
        period: period,
        existing: existing,
      ),
    );
    if (result == null) return;
    if (!context.mounted) return;
    if (result.delete) {
      final scheme = Theme.of(context).colorScheme;
      final confirmed = await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (context) => AlertDialog(
              title: const Text('删除课程？'),
              content: Text('“${existing!.course.name}”及其全部上课时间都会删除。'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('取消'),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: scheme.error,
                    foregroundColor: scheme.onError,
                  ),
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('删除'),
                ),
              ],
            ),
          ) ??
          false;
      if (!confirmed) return;
      await repository.deleteCourse(existing!.course.id);
    } else {
      try {
        final draft = CourseDraft(
          name: result.name!,
          semesterId: semester.id,
          teacher: result.teacher,
          room: result.room,
          color: result.color!,
        );
        final scheduleDraft = CourseScheduleDraft(
          courseId: existing?.course.id ?? '',
          weekday: weekday,
          startMinutes: result.startMinutes!,
          endMinutes: result.endMinutes!,
          weekSet: result.weekSet!,
          excludedDateKeys: existing == null
              ? const {}
              : (jsonDecode(existing.schedule.excludedDates) as List<dynamic>)
                  .cast<int>()
                  .toSet(),
          roomOverride: existing?.schedule.roomOverride,
          reminderMinutes: existing?.schedule.reminderMinutes,
        );
        await repository.saveCourseWithSchedule(
          course: draft,
          schedule: scheduleDraft,
          courseId: existing?.course.id,
          scheduleId: existing?.schedule.id,
        );
      } on Object catch (error) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('课程保存失败：$error')),
          );
        }
        return;
      }
    }
    _refresh();
    await refreshReminders(ref);
  }

  Future<void> _showCourseDetails(
    BuildContext context,
    SemesterEntry semester,
    _CellValue value,
  ) async {
    final weeks = DateKeys.parseWeekSetClamped(
      value.schedule.weekSet,
      totalWeeks: semester.totalWeeks,
    );
    final weekSummary = weeks.isEmpty
        ? value.schedule.weekSet
        : DateKeys.formatWeekSetSummary(weeks);
    final room = _effectiveRoom(value.course, value.schedule);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                backgroundColor: _parseColor(value.course.color),
              ),
              title: Text(value.course.name),
              subtitle: Text(
                [
                  if (value.course.teacher != null) value.course.teacher!,
                  ?room,
                  '第 $weekSummary 周',
                ].join(' · '),
              ),
              trailing: IconButton(
                tooltip: '关闭',
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context),
              ),
            ),
            FilledButton.icon(
              onPressed: () {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => AcademicCenterPage(
                      semesterId: semester.id,
                      initialCourseId: value.course.id,
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.school_outlined),
              label: const Text('打开学业中心'),
            ),
          ]),
        ),
      ),
    );
  }
}

class _SemesterSettingsDialog extends StatefulWidget {
  const _SemesterSettingsDialog({
    required this.current,
    required this.initialPeriods,
  });

  final SemesterEntry? current;
  final List<CoursePeriod> initialPeriods;

  @override
  State<_SemesterSettingsDialog> createState() =>
      _SemesterSettingsDialogState();
}

class _SemesterSettingsDialogState extends State<_SemesterSettingsDialog> {
  late final TextEditingController _name;
  late final TextEditingController _weeks;
  late final TextEditingController _startDate;
  late DateTime _start;
  late List<CoursePeriod> _periods;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final current = widget.current;
    _name = TextEditingController(
      text: current?.name ?? '${now.year} 学年课程表',
    );
    _weeks = TextEditingController(
      text: current == null ? '' : '${current.totalWeeks}',
    );
    _start = current == null
        ? nextMondayOnOrAfter(DateTime(now.year, now.month, now.day))
        : DateKeys.fromLocalDateKey(current.startDate);
    _startDate = TextEditingController(text: _date(_start));
    _periods = [...widget.initialPeriods];
  }

  @override
  void dispose() {
    _name.dispose();
    _weeks.dispose();
    _startDate.dispose();
    super.dispose();
  }

  Future<CoursePeriod?> _pickPeriod(CoursePeriod current) async {
    final start = await showTimePicker(
      context: context,
      helpText: '开始时间',
      initialTime: TimeOfDay(
        hour: current.startMinutes ~/ 60,
        minute: current.startMinutes % 60,
      ),
      barrierDismissible: false,
    );
    if (start == null || !mounted) return null;
    final end = await showTimePicker(
      context: context,
      helpText: '结束时间',
      initialTime: TimeOfDay(
        hour: current.endMinutes ~/ 60,
        minute: current.endMinutes % 60,
      ),
      barrierDismissible: false,
    );
    if (end == null) return null;
    final value = CoursePeriod(
      startMinutes: start.hour * 60 + start.minute,
      endMinutes: end.hour * 60 + end.minute,
    );
    if (value.endMinutes <= value.startMinutes && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('结束时间必须晚于开始时间')),
      );
      return null;
    }
    return value;
  }

  @override
  Widget build(BuildContext context) {
    final canAddPeriod =
        _periods.length < 15 && (_periods.last.endMinutes + 60) <= 1440;
    return KeyboardSafeFormDialog(
      title: Text(widget.current == null ? '设置课程表' : '课程表设置'),
      body: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(
          controller: _name,
          decoration: const InputDecoration(labelText: '学期名称'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _startDate,
          readOnly: true,
          decoration: InputDecoration(
            labelText: '学期开始日期',
            suffixIcon: IconButton(
              tooltip: '选择日期',
              icon: const Icon(Icons.calendar_month_outlined),
              onPressed: () async {
                final value = await showDatePicker(
                  context: context,
                  initialDate: _start,
                  firstDate: DateTime(2020),
                  lastDate: DateTime(2100),
                  barrierDismissible: false,
                );
                if (value != null) {
                  setState(() {
                    _start = value;
                    _startDate.text = _date(value);
                  });
                }
              },
            ),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _weeks,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: '学期总周数',
            hintText: '例如 16、18 或 20 周',
          ),
        ),
        const SizedBox(height: 16),
        Row(children: [
          Text('每天节数', style: Theme.of(context).textTheme.titleMedium),
          const Spacer(),
          IconButton(
            tooltip: '减少一节',
            onPressed: _periods.length <= 1
                ? null
                : () => setState(() => _periods.removeLast()),
            icon: const Icon(Icons.remove_circle_outline),
          ),
          Text(
            '${_periods.length}',
            style: const TextStyle(
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          IconButton(
            tooltip: '增加一节',
            onPressed: !canAddPeriod
                ? null
                : () {
                    final previous = _periods.last;
                    final startMinutes = previous.endMinutes + 10;
                    setState(
                      () => _periods.add(
                        CoursePeriod(
                          startMinutes: startMinutes,
                          endMinutes: startMinutes + 50,
                        ),
                      ),
                    );
                  },
            icon: const Icon(Icons.add_circle_outline),
          ),
        ]),
        ..._periods.indexed.map((entry) {
          final index = entry.$1;
          final period = entry.$2;
          return Card(
            child: ListTile(
              title: Text('第 ${index + 1} 节'),
              subtitle: Text(
                '${_minutes(period.startMinutes)}–${_minutes(period.endMinutes)}',
                style: const TextStyle(
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              trailing: const Icon(Icons.schedule),
              onTap: () async {
                final changed = await _pickPeriod(period);
                if (changed != null) {
                  setState(() => _periods[index] = changed);
                }
              },
            ),
          );
        }),
      ]),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            final totalWeeks = int.tryParse(_weeks.text.trim());
            if (_name.text.trim().isEmpty ||
                totalWeeks == null ||
                totalWeeks < 1 ||
                totalWeeks > 52 ||
                !_periodsValid(_periods)) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('请检查学期周数和每节课时间')),
              );
              return;
            }
            Navigator.pop(
              context,
              _SemesterSettingsDraft(
                name: _name.text.trim(),
                start: _start,
                totalWeeks: totalWeeks,
                periods: _periods,
              ),
            );
          },
          child: const Text('保存'),
        ),
      ],
    );
  }
}

class _CourseEditDialog extends StatefulWidget {
  const _CourseEditDialog({
    required this.data,
    required this.weekday,
    required this.period,
    required this.existing,
  });

  final _TimetableData data;
  final int weekday;
  final CoursePeriod period;
  final _CellValue? existing;

  @override
  State<_CourseEditDialog> createState() => _CourseEditDialogState();
}

class _CourseEditDialogState extends State<_CourseEditDialog> {
  late final TextEditingController _name;
  late final TextEditingController _teacher;
  late final TextEditingController _room;
  late int _startWeek;
  late int _endWeek;
  late WeekParity _parity;
  bool _weeksChanged = false;
  late int _startPeriodIndex;
  late int _endPeriodIndex;
  late bool _useExistingTime;
  late String _color;
  String? _nameError;

  @override
  void initState() {
    super.initState();
    final semester = widget.data.semester!;
    final existing = widget.existing;
    _name = TextEditingController(text: existing?.course.name ?? '');
    _teacher = TextEditingController(text: existing?.course.teacher ?? '');
    _room = TextEditingController(text: existing?.course.room ?? '');
    final parsedWeeks = existing == null
        ? {for (var week = 1; week <= semester.totalWeeks; week++) week}
        : DateKeys.parseWeekSetClamped(
            existing.schedule.weekSet,
            totalWeeks: semester.totalWeeks,
          );
    final selectedWeeks = parsedWeeks.isEmpty ? {1} : parsedWeeks;
    _startWeek = selectedWeeks.reduce((a, b) => a < b ? a : b);
    _endWeek = selectedWeeks.reduce((a, b) => a > b ? a : b);
    _parity = selectedWeeks.every((week) => week.isOdd)
        ? WeekParity.odd
        : selectedWeeks.every((week) => week.isEven)
            ? WeekParity.even
            : WeekParity.all;
    _startPeriodIndex = existing == null
        ? widget.data.periods.indexOf(widget.period)
        : widget.data.periods.indexWhere(
            (value) => value.startMinutes == existing.schedule.startMinutes,
          );
    _endPeriodIndex = existing == null
        ? _startPeriodIndex
        : widget.data.periods.indexWhere(
            (value) => value.endMinutes == existing.schedule.endMinutes,
          );
    if (_startPeriodIndex < 0) _startPeriodIndex = 0;
    if (_endPeriodIndex < _startPeriodIndex) _endPeriodIndex = _startPeriodIndex;
    _useExistingTime = existing != null &&
        !_hasPeriodSpan(widget.data.periods, existing.schedule);
    final rawColor = existing?.course.color ?? _courseColors.first;
    _color = _courseColors.contains(rawColor) ? rawColor : _courseColors.first;
  }

  @override
  void dispose() {
    _name.dispose();
    _teacher.dispose();
    _room.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final semester = widget.data.semester!;
    final existing = widget.existing;
    return KeyboardSafeFormDialog(
      title: Text(
        existing == null ? '添加课程 · 周${_weekday(widget.weekday)}' : '修改课程',
      ),
      body: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(
          controller: _name,
          maxLength: 200,
          decoration: InputDecoration(
            labelText: '课程名称',
            counterText: '',
            errorText: _nameError,
          ),
          onChanged: (_) {
            if (_nameError != null) setState(() => _nameError = null);
          },
        ),
        TextField(
          controller: _teacher,
          decoration: const InputDecoration(labelText: '老师（可选）'),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _room,
          decoration: const InputDecoration(labelText: '教室（可选）'),
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: _color,
          decoration: const InputDecoration(labelText: '课程颜色'),
          items: _courseColors
              .map(
                (value) => DropdownMenuItem(
                  value: value,
                  child: Row(children: [
                    CircleAvatar(
                      radius: 8,
                      backgroundColor: _parseColor(value),
                    ),
                    const SizedBox(width: 10),
                    Text(_colorName(value)),
                  ]),
                ),
              )
              .toList(),
          onChanged: (value) => setState(() => _color = value ?? _color),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            ActionChip(
              label: const Text('全学期'),
              visualDensity: VisualDensity.compact,
              onPressed: () => setState(() {
                _weeksChanged = true;
                _startWeek = 1;
                _endWeek = semester.totalWeeks;
                _parity = WeekParity.all;
              }),
            ),
            ActionChip(
              label: const Text('前半学期'),
              visualDensity: VisualDensity.compact,
              onPressed: () => setState(() {
                _weeksChanged = true;
                _startWeek = 1;
                _endWeek = (semester.totalWeeks / 2).ceil();
                _parity = WeekParity.all;
              }),
            ),
            ActionChip(
              label: const Text('后半学期'),
              visualDensity: VisualDensity.compact,
              onPressed: () => setState(() {
                _weeksChanged = true;
                _startWeek = ((semester.totalWeeks / 2).ceil() + 1)
                    .clamp(1, semester.totalWeeks);
                _endWeek = semester.totalWeeks;
                _parity = WeekParity.all;
              }),
            ),
            ActionChip(
              label: const Text('单周'),
              visualDensity: VisualDensity.compact,
              onPressed: () => setState(() {
                _weeksChanged = true;
                _parity = WeekParity.odd;
              }),
            ),
            ActionChip(
              label: const Text('双周'),
              visualDensity: VisualDensity.compact,
              onPressed: () => setState(() {
                _weeksChanged = true;
                _parity = WeekParity.even;
              }),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: DropdownButtonFormField<int>(
              isExpanded: true,
              key: ValueKey('start_week_$_startWeek'),
              initialValue: _startWeek,
              decoration: const InputDecoration(labelText: '开始周'),
              items: [
                for (var week = 1; week <= semester.totalWeeks; week++)
                  DropdownMenuItem(value: week, child: Text('$week 周')),
              ],
              onChanged: (value) => setState(() {
                _weeksChanged = true;
                _startWeek = value ?? _startWeek;
                if (_endWeek < _startWeek) _endWeek = _startWeek;
              }),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: DropdownButtonFormField<int>(
              isExpanded: true,
              key: ValueKey('end_week_$_endWeek'),
              initialValue: _endWeek,
              decoration: const InputDecoration(labelText: '结束周'),
              items: [
                for (var week = 1; week <= semester.totalWeeks; week++)
                  DropdownMenuItem(value: week, child: Text('$week 周')),
              ],
              onChanged: (value) => setState(() {
                _weeksChanged = true;
                _endWeek = value ?? _endWeek;
                if (_startWeek > _endWeek) _startWeek = _endWeek;
              }),
            ),
          ),
        ]),
        const SizedBox(height: 10),
        SegmentedButton<WeekParity>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: WeekParity.all, label: Text('全部')),
            ButtonSegment(value: WeekParity.odd, label: Text('单周')),
            ButtonSegment(value: WeekParity.even, label: Text('双周')),
          ],
          selected: {_parity},
          onSelectionChanged: (value) => setState(() {
            _weeksChanged = true;
            _parity = value.single;
          }),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: DropdownButtonFormField<int>(
              isExpanded: true,
              key: ValueKey(
                'start_period_${_useExistingTime ? 'custom' : _startPeriodIndex}',
              ),
              initialValue: _useExistingTime ? null : _startPeriodIndex,
              decoration: const InputDecoration(labelText: '开始节次'),
              items: [
                for (var index = 0; index < widget.data.periods.length; index++)
                  DropdownMenuItem(
                    value: index,
                    child: Text('第 ${index + 1} 节'),
                  ),
              ],
              onChanged: (value) => setState(() {
                _useExistingTime = false;
                _startPeriodIndex = value ?? _startPeriodIndex;
                if (_endPeriodIndex < _startPeriodIndex) {
                  _endPeriodIndex = _startPeriodIndex;
                }
              }),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: DropdownButtonFormField<int>(
              isExpanded: true,
              key: ValueKey(
                'end_period_${_useExistingTime ? 'custom' : _endPeriodIndex}',
              ),
              initialValue: _useExistingTime ? null : _endPeriodIndex,
              decoration: const InputDecoration(labelText: '结束节次'),
              items: [
                for (var index = 0; index < widget.data.periods.length; index++)
                  DropdownMenuItem(
                    value: index,
                    child: Text('第 ${index + 1} 节'),
                  ),
              ],
              onChanged: (value) => setState(() {
                _useExistingTime = false;
                _endPeriodIndex = value ?? _endPeriodIndex;
                if (_startPeriodIndex > _endPeriodIndex) {
                  _startPeriodIndex = _endPeriodIndex;
                }
              }),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: Text(
            '周${_weekday(widget.weekday)} · '
            '${_minutes(_useExistingTime ? existing!.schedule.startMinutes : widget.data.periods[_startPeriodIndex].startMinutes)}–'
            '${_minutes(_useExistingTime ? existing!.schedule.endMinutes : widget.data.periods[_endPeriodIndex].endMinutes)}',
            style: const TextStyle(
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ]),
      actions: [
        if (existing != null)
          TextButton(
            onPressed: () =>
                Navigator.pop(context, const _CourseEditResult.delete()),
            child: Text(
              '删除课程',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            if (_name.text.trim().isEmpty) {
              setState(() => _nameError = '请输入课程名称');
              return;
            }
            final weeks = weeksForRange(
              startWeek: _startWeek,
              endWeek: _endWeek,
              parity: _parity,
            );
            if (weeks.isEmpty) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('所选范围内没有对应单双周')),
              );
              return;
            }
            Navigator.pop(
              context,
              _CourseEditResult.save(
                name: _name.text.trim(),
                teacher: _teacher.text.trim(),
                room: _room.text.trim(),
                color: _color,
                weekSet: existing != null && !_weeksChanged
                    ? existing.schedule.weekSet
                    : formatWeekSet(weeks),
                startMinutes: _useExistingTime
                    ? existing!.schedule.startMinutes
                    : widget.data.periods[_startPeriodIndex].startMinutes,
                endMinutes: _useExistingTime
                    ? existing!.schedule.endMinutes
                    : widget.data.periods[_endPeriodIndex].endMinutes,
              ),
            );
          },
          child: const Text('保存'),
        ),
      ],
    );
  }
}

class _TimetableData {
  const _TimetableData({
    required this.semesters,
    this.semester,
    this.periods = const [],
    this.courses = const [],
    this.schedules = const [],
  });

  final List<SemesterEntry> semesters;
  final SemesterEntry? semester;
  final List<CoursePeriod> periods;
  final List<CourseEntry> courses;
  final List<CourseScheduleEntry> schedules;
}

class _SemesterBar extends StatelessWidget {
  const _SemesterBar({
    required this.semester,
    required this.semesters,
    required this.dates,
    required this.onSemesterChanged,
    required this.previousWeek,
    required this.nextWeek,
    required this.today,
  });

  final SemesterEntry semester;
  final List<SemesterEntry> semesters;
  final List<DateTime> dates;
  final ValueChanged<String> onSemesterChanged;
  final VoidCallback previousWeek;
  final VoidCallback nextWeek;
  final VoidCallback today;

  @override
  Widget build(BuildContext context) {
    final start = DateKeys.fromLocalDateKey(semester.startDate);
    final end = DateKeys.fromLocalDateKey(semester.endDate);
    final week = DateKeys.semesterWeek(dates.first, start, end) ??
        DateKeys.semesterWeek(dates.last, start, end);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 8, 6),
      child: Row(children: [
        Expanded(
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: semester.id,
              isExpanded: true,
              items: semesters
                  .map(
                    (value) => DropdownMenuItem(
                      value: value.id,
                      child: Text(
                        value.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (value) {
                if (value != null) onSemesterChanged(value);
              },
            ),
          ),
        ),
        if (week != null)
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Chip(
              visualDensity: VisualDensity.compact,
              labelPadding: const EdgeInsets.symmetric(horizontal: 4),
              label: Text(
                '第 $week 周',
                style: const TextStyle(
                  fontSize: 12,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        IconButton(
          tooltip: '上一周',
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints(minWidth: 34, minHeight: 36),
          onPressed: previousWeek,
          icon: const Icon(Icons.chevron_left),
        ),
        IconButton(
          tooltip: '下一周',
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints(minWidth: 34, minHeight: 36),
          onPressed: nextWeek,
          icon: const Icon(Icons.chevron_right),
        ),
        TextButton(
          style: TextButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            minimumSize: const Size(36, 36),
          ),
          onPressed: today,
          child: const Text('本周'),
        ),
      ]),
    );
  }
}

class _Timetable extends StatelessWidget {
  const _Timetable({
    required this.data,
    required this.dates,
    required this.editing,
    required this.onCellTap,
  });

  final _TimetableData data;
  final List<DateTime> dates;
  final bool editing;
  final void Function(int weekday, CoursePeriod period, _CellValue? value)
      onCellTap;

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    const labelWidth = 58.0;
    const headerHeight = 54.0;
    const rowHeight = 68.0;
    final values = _activeValues(data, dates);
    final coveredCells = <(int, int)>{};
    for (final value in values) {
      final span = CoursePeriodSpan.fromMinutes(
        periods: data.periods,
        startMinutes: value.schedule.startMinutes,
        endMinutes: value.schedule.endMinutes,
      );
      for (var index = span.startIndex; index <= span.endIndex; index++) {
        coveredCells.add((value.schedule.weekday, index));
      }
    }

    final activeDayIndex = dates.indexWhere((d) => _sameDay(d, today));

    // 计算被跨节课程覆盖的节次水平分界线（避免多节课程中间露出横线）
    final coveredDividers = <(int col, int periodIndex)>{};
    for (final value in values) {
      final span = CoursePeriodSpan.fromMinutes(
        periods: data.periods,
        startMinutes: value.schedule.startMinutes,
        endMinutes: value.schedule.endMinutes,
      );
      if (span.length > 1) {
        final col = value.schedule.weekday - 1;
        for (var i = span.startIndex + 1; i <= span.endIndex; i++) {
          coveredDividers.add((col, i));
        }
      }
    }

    // 同一门课若一周有多节排课，首个排课保持兼容 Key，其余追加 schedule.id 避免 Stack 重复 Key 崩溃
    final seenCourseIds = <String>{};

    return LayoutBuilder(builder: (context, constraints) {
      final columnWidth = (constraints.maxWidth - labelWidth) / 7;
      final bodyHeight = data.periods.length * rowHeight;
      final totalHeight = headerHeight + bodyHeight;
      final colorScheme = Theme.of(context).colorScheme;

      return CustomPaint(
        painter: _TimetableGridPainter(
          labelWidth: labelWidth,
          columnWidth: columnWidth,
          headerHeight: headerHeight,
          rowHeight: rowHeight,
          periodCount: data.periods.length,
          activeDayIndex: activeDayIndex,
          coveredDividers: coveredDividers,
          lineColor: colorScheme.outlineVariant,
          headerBgColor:
              colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
          activeDayBgColor: colorScheme.primaryContainer.withValues(alpha: 0.22),
          activeHeaderBgColor:
              colorScheme.primaryContainer.withValues(alpha: 0.65),
        ),
        child: SizedBox(
          width: constraints.maxWidth,
          height: totalHeight,
          child: Stack(children: [
            // 表头左上角：节次/时间
            const Positioned(
              left: 0,
              top: 0,
              width: labelWidth,
              height: headerHeight,
              child: Center(
                child: Padding(
                  padding: EdgeInsets.all(2),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '节次\n时间',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11),
                    ),
                  ),
                ),
              ),
            ),
            // 表头星期与日期
            for (final (index, date) in dates.indexed)
              Positioned(
                left: labelWidth + index * columnWidth,
                top: 0,
                width: columnWidth,
                height: headerHeight,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '周${_weekday(date.weekday)}\n${date.month}/${date.day}',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: _sameDay(date, today)
                              ? FontWeight.bold
                              : FontWeight.normal,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            // 节次侧边栏（左侧第1节、第2节...）
            for (final entry in data.periods.indexed)
              Positioned(
                left: 0,
                top: headerHeight + entry.$1 * rowHeight,
                width: labelWidth,
                height: rowHeight,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '第${entry.$1 + 1}节\n'
                        '${_minutes(entry.$2.startMinutes)}\n'
                        '${_minutes(entry.$2.endMinutes)}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 10,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            // 空空格子点击响应与编辑模式加号
            for (final entry in data.periods.indexed)
              for (final date in dates)
                if (!coveredCells.contains((date.weekday, entry.$1)))
                  Positioned(
                    left: labelWidth + (date.weekday - 1) * columnWidth,
                    top: headerHeight + entry.$1 * rowHeight,
                    width: columnWidth,
                    height: rowHeight,
                    child: InkWell(
                      onTap: editing
                          ? () => onCellTap(date.weekday, entry.$2, null)
                          : null,
                      child: Center(
                        child: editing
                            ? Icon(
                                Icons.add,
                                size: 16,
                                color: colorScheme.outline,
                              )
                            : null,
                      ),
                    ),
                  ),
            // 课程卡片渲染
            for (final value in values)
              Builder(builder: (context) {
                final span = CoursePeriodSpan.fromMinutes(
                  periods: data.periods,
                  startMinutes: value.schedule.startMinutes,
                  endMinutes: value.schedule.endMinutes,
                );
                final column = value.schedule.weekday - 1;
                final isFirstForCourse = seenCourseIds.add(value.course.id);
                final blockKey = isFirstForCourse
                    ? ValueKey('course-block-${value.course.id}')
                    : ValueKey(
                        'course-block-${value.course.id}-${value.schedule.id}',
                      );
                final room = _effectiveRoom(value.course, value.schedule);
                return Positioned(
                  left: labelWidth + column * columnWidth + 2,
                  top: headerHeight + span.startIndex * rowHeight + 2,
                  width: columnWidth - 4,
                  height: span.length * rowHeight - 4,
                  child: Material(
                    key: blockKey,
                    color: Color.alphaBlend(
                      _parseColor(value.course.color).withValues(alpha: .30),
                      colorScheme.surface,
                    ),
                    borderRadius: BorderRadius.circular(8),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => onCellTap(
                        value.schedule.weekday,
                        data.periods[span.startIndex],
                        value,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.center,
                          child: ConstrainedBox(
                            constraints:
                                BoxConstraints(maxWidth: columnWidth - 8),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  value.course.name,
                                  maxLines: 4,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (value.course.teacher != null)
                                  Text(
                                    value.course.teacher!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 8),
                                  ),
                                if (room != null)
                                  Text(
                                    room,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 8),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }),
          ]),
        ),
      );
    });
  }
}

class _TimetableGridPainter extends CustomPainter {
  const _TimetableGridPainter({
    required this.labelWidth,
    required this.columnWidth,
    required this.headerHeight,
    required this.rowHeight,
    required this.periodCount,
    required this.activeDayIndex,
    required this.coveredDividers,
    required this.lineColor,
    required this.headerBgColor,
    required this.activeDayBgColor,
    required this.activeHeaderBgColor,
  });

  final double labelWidth;
  final double columnWidth;
  final double headerHeight;
  final double rowHeight;
  final int periodCount;
  final int activeDayIndex;
  final Set<(int col, int periodIndex)> coveredDividers;
  final Color lineColor;
  final Color headerBgColor;
  final Color activeDayBgColor;
  final Color activeHeaderBgColor;

  @override
  void paint(Canvas canvas, Size size) {
    final bodyHeight = periodCount * rowHeight;
    final totalHeight = headerHeight + bodyHeight;
    final totalWidth = size.width;

    // 1. 填充表头背景
    final headerPaint = Paint()
      ..color = headerBgColor
      ..style = PaintingStyle.fill;
    canvas.drawRect(Rect.fromLTWH(0, 0, totalWidth, headerHeight), headerPaint);

    // 2. 高亮今天所在列（温和半透明）
    if (activeDayIndex >= 0 && activeDayIndex < 7) {
      final left = labelWidth + activeDayIndex * columnWidth;
      final activeHeaderPaint = Paint()
        ..color = activeHeaderBgColor
        ..style = PaintingStyle.fill;
      canvas.drawRect(
        Rect.fromLTWH(left, 0, columnWidth, headerHeight),
        activeHeaderPaint,
      );

      final activeBodyPaint = Paint()
        ..color = activeDayBgColor
        ..style = PaintingStyle.fill;
      canvas.drawRect(
        Rect.fromLTWH(left, headerHeight, columnWidth, bodyHeight),
        activeBodyPaint,
      );
    }

    // 3. 统一绘制等宽分割网格线（无重叠，严格 0.8px）
    final linePaint = Paint()
      ..color = lineColor
      ..strokeWidth = 0.8
      ..style = PaintingStyle.stroke;

    // 外框矩形
    canvas.drawRect(Rect.fromLTWH(0, 0, totalWidth, totalHeight), linePaint);

    // 表头横向分割线
    canvas.drawLine(
      Offset(0, headerHeight),
      Offset(totalWidth, headerHeight),
      linePaint,
    );

    // 各节次横向分割线（自动跳过被跨节课程覆盖的列区间，彻底消除内部多余横线）
    for (var i = 1; i < periodCount; i++) {
      final y = headerHeight + i * rowHeight;
      canvas.drawLine(Offset(0, y), Offset(labelWidth, y), linePaint);
      for (var col = 0; col < 7; col++) {
        if (!coveredDividers.contains((col, i))) {
          final startX = labelWidth + col * columnWidth;
          final endX = startX + columnWidth;
          canvas.drawLine(Offset(startX, y), Offset(endX, y), linePaint);
        }
      }
    }

    // 纵向节次栏分割线
    canvas.drawLine(
      Offset(labelWidth, 0),
      Offset(labelWidth, totalHeight),
      linePaint,
    );

    // 纵向各星期列分割线
    for (var c = 1; c < 7; c++) {
      final x = labelWidth + c * columnWidth;
      canvas.drawLine(Offset(x, 0), Offset(x, totalHeight), linePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _TimetableGridPainter oldDelegate) {
    return oldDelegate.labelWidth != labelWidth ||
        oldDelegate.columnWidth != columnWidth ||
        oldDelegate.headerHeight != headerHeight ||
        oldDelegate.rowHeight != rowHeight ||
        oldDelegate.periodCount != periodCount ||
        oldDelegate.activeDayIndex != activeDayIndex ||
        oldDelegate.coveredDividers != coveredDividers ||
        oldDelegate.lineColor != lineColor ||
        oldDelegate.headerBgColor != headerBgColor ||
        oldDelegate.activeDayBgColor != activeDayBgColor ||
        oldDelegate.activeHeaderBgColor != activeHeaderBgColor;
  }
}

class _CellValue {
  const _CellValue({required this.course, required this.schedule});
  final CourseEntry course;
  final CourseScheduleEntry schedule;
}

List<_CellValue> _activeValues(_TimetableData data, List<DateTime> dates) {
  final semester = data.semester!;
  final start = DateKeys.fromLocalDateKey(semester.startDate);
  final end = DateKeys.fromLocalDateKey(semester.endDate);
  final courses = {for (final course in data.courses) course.id: course};
  final result = <_CellValue>[];
  for (final schedule in data.schedules) {
    final course = courses[schedule.courseId];
    if (course == null) continue;
    final date = dates[schedule.weekday - 1];
    final week = DateKeys.semesterWeek(date, start, end);
    if (week == null ||
        !DateKeys.parseWeekSetClamped(
          schedule.weekSet,
          totalWeeks: semester.totalWeeks,
        ).contains(week)) {
      continue;
    }
    final excluded = (jsonDecode(schedule.excludedDates) as List<dynamic>)
        .map((value) => value as int)
        .toSet();
    if (excluded.contains(DateKeys.toLocalDateKey(date))) continue;
    if (!_hasPeriodSpan(data.periods, schedule)) continue;
    result.add(_CellValue(course: course, schedule: schedule));
  }
  return result;
}

bool _hasPeriodSpan(List<CoursePeriod> periods, CourseScheduleEntry schedule) {
  try {
    CoursePeriodSpan.fromMinutes(
      periods: periods,
      startMinutes: schedule.startMinutes,
      endMinutes: schedule.endMinutes,
    );
    return true;
  } on ArgumentError {
    return false;
  }
}

String? _effectiveRoom(CourseEntry course, CourseScheduleEntry schedule) {
  final override = schedule.roomOverride?.trim();
  if (override != null && override.isNotEmpty) return override;
  final base = course.room?.trim();
  return base == null || base.isEmpty ? null : base;
}

class _SemesterSettingsDraft {
  const _SemesterSettingsDraft({
    required this.name,
    required this.start,
    required this.totalWeeks,
    required this.periods,
  });
  final String name;
  final DateTime start;
  final int totalWeeks;
  final List<CoursePeriod> periods;
}

class _CourseEditResult {
  const _CourseEditResult.delete()
      : delete = true,
        name = null,
        teacher = null,
        room = null,
        color = null,
        weekSet = null,
        startMinutes = null,
        endMinutes = null;

  const _CourseEditResult.save({
    required this.name,
    required this.teacher,
    required this.room,
    required this.color,
    required this.weekSet,
    required this.startMinutes,
    required this.endMinutes,
  }) : delete = false;

  final bool delete;
  final String? name;
  final String? teacher;
  final String? room;
  final String? color;
  final String? weekSet;
  final int? startMinutes;
  final int? endMinutes;
}

class _EmptyTimetable extends StatelessWidget {
  const _EmptyTimetable({required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.calendar_view_week_outlined, size: 64),
            const SizedBox(height: 16),
            Text(
              '先设置学期、周数和每天的节次时间',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onPressed,
              icon: const Icon(Icons.tune),
              label: const Text('课程表设置'),
            ),
          ]),
        ),
      );
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.error, required this.retry});
  final Object? error;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.error_outline, size: 56),
            const SizedBox(height: 12),
            const Text('课程表加载失败'),
            const SizedBox(height: 4),
            Text('$error', textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton.tonal(onPressed: retry, child: const Text('重试')),
          ]),
        ),
      );
}

bool _periodsValid(List<CoursePeriod> periods) {
  if (periods.isEmpty) return false;
  var previousEnd = -1;
  for (final period in periods) {
    if (period.startMinutes < 0 ||
        period.endMinutes > 1440 ||
        period.endMinutes <= period.startMinutes ||
        period.startMinutes < previousEnd) {
      return false;
    }
    previousEnd = period.endMinutes;
  }
  return true;
}

DateTime _initialWeekStart(SemesterEntry semester) {
  final start = DateKeys.fromLocalDateKey(semester.startDate);
  final end = DateKeys.fromLocalDateKey(semester.endDate);
  final now = DateTime.now();
  final base = now.isBefore(start) || now.isAfter(end) ? start : now;
  final day = DateTime(base.year, base.month, base.day);
  return day.subtract(Duration(days: day.weekday - 1));
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

String _weekday(int value) =>
    const ['一', '二', '三', '四', '五', '六', '日'][value - 1];

String _minutes(int value) =>
    '${(value ~/ 60).toString().padLeft(2, '0')}:${(value % 60).toString().padLeft(2, '0')}';

String _date(DateTime value) => '${value.year.toString().padLeft(4, '0')}-'
    '${value.month.toString().padLeft(2, '0')}-'
    '${value.day.toString().padLeft(2, '0')}';

const _courseColors = <String>[
  '#4F46E5',
  '#EF4444',
  '#F97316',
  '#EAB308',
  '#22C55E',
  '#14B8A6',
  '#3B82F6',
  '#8B5CF6',
  '#EC4899',
];

Color _parseColor(String source) {
  final hex = source.trim().replaceFirst('#', '');
  if (hex.length == 6) {
    final parsed = int.tryParse('FF$hex', radix: 16);
    if (parsed != null) return Color(parsed);
  } else if (hex.length == 8) {
    final parsed = int.tryParse(hex, radix: 16);
    if (parsed != null) return Color(parsed);
  }
  return const Color(0xFF4F46E5);
}

String _colorName(String value) => switch (value) {
      '#4F46E5' => '靛蓝',
      '#EF4444' => '红色',
      '#F97316' => '橙色',
      '#EAB308' => '黄色',
      '#22C55E' => '绿色',
      '#14B8A6' => '青色',
      '#3B82F6' => '蓝色',
      '#8B5CF6' => '紫色',
      '#EC4899' => '粉色',
      _ => '自定义',
    };
