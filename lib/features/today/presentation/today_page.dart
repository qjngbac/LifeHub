import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/core/notifications/notification_actions.dart';
import 'package:lifehub/core/settings/app_settings.dart';
import 'package:lifehub/core/time/date_keys.dart';
import 'package:lifehub/features/habit/data/habit_repository.dart';
import 'package:lifehub/features/task/data/task_repository.dart';
import 'package:lifehub/features/today/application/today_service.dart';
import 'package:lifehub/features/today/application/today_mode.dart';
import 'package:lifehub/features/today/application/today_preferences.dart';
import 'package:lifehub/features/course/presentation/courses_page.dart';
import 'package:lifehub/features/focus/application/focus_clock.dart';
import 'package:lifehub/features/focus/presentation/focus_page.dart';
import 'package:lifehub/features/goal/presentation/goals_page.dart';
import 'package:lifehub/features/life_records/presentation/anniversaries_page.dart';
import 'package:lifehub/features/trip/presentation/trips_page.dart';
import 'package:lifehub/shared/ui/create_dialogs.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class TodayPage extends ConsumerStatefulWidget {
  const TodayPage({super.key});

  @override
  ConsumerState<TodayPage> createState() => _TodayPageState();
}

class _TodayPageState extends ConsumerState<TodayPage>
    with WidgetsBindingObserver {
  Timer? _midnightTimer;
  late int _dateKey;
  int? _cachedRefresh;
  int? _cachedDateKey;
  Future<TodaySnapshot>? _snapshotFuture;

  Future<TodaySnapshot> _ensureFuture(int refresh, DateTime now) {
    if (_snapshotFuture == null ||
        _cachedRefresh != refresh ||
        _cachedDateKey != _dateKey) {
      _cachedRefresh = refresh;
      _cachedDateKey = _dateKey;
      _snapshotFuture = TodayService(ref.read(databaseProvider)).load(now);
    }
    return _snapshotFuture!;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _dateKey = DateKeys.toLocalDateKey(DateTime.now());
    _scheduleMidnight();
  }

  @override
  void dispose() {
    _midnightTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshForDateChange();
  }

  void _scheduleMidnight() {
    _midnightTimer?.cancel();
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    _midnightTimer =
        Timer(tomorrow.difference(now) + const Duration(seconds: 1), () {
      _refreshForDateChange();
      _scheduleMidnight();
    });
  }

  void _refreshForDateChange() {
    final key = DateKeys.toLocalDateKey(DateTime.now());
    if (key != _dateKey && mounted) {
      _dateKey = key;
      ref.read(refreshProvider.notifier).state++;
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final refresh = ref.watch(refreshProvider);
    final settings = ref.watch(appSettingsProvider);
    final preferenceStore = ref.watch(sharedPreferencesProvider);
    final todayPreferences =
        preferenceStore == null ? null : TodayPreferences(preferenceStore);
    final moduleOrder =
        todayPreferences?.loadOrder() ?? TodayPreferences.defaultOrder;
    final collapsed = todayPreferences?.loadCollapsed() ?? const <String>{};
    final motto = todayPreferences?.loadMotto();
    final now = DateTime.now();
    return Scaffold(
      appBar: AppBar(
        title: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('今天')),
                Text(
                  DateFormat(tr('M月d日 E'), AppLocalizations.dateLocale).format(now),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
            if (motto != null) ...[
              const SizedBox(width: 8),
              Expanded(
                child: _MottoTicker(
                  text: motto,
                  onTap: () => _editMotto(context, todayPreferences!),
                ),
              ),
            ],
          ],
        ),
        actions: [
          if (todayPreferences != null && motto == null)
            IconButton(
              tooltip: tr('添加首页标语'),
              icon: const Icon(Icons.campaign_outlined),
              onPressed: () => _editMotto(context, todayPreferences),
            ),
          IconButton(
            tooltip: tr('自定义今天'),
            icon: const Icon(Icons.tune),
            onPressed: todayPreferences == null
                ? null
                : () => _customizeToday(context, todayPreferences),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.small(
        heroTag: 'today_add',
        onPressed: () => createTaskDialog(context, ref, dueOn: now),
        tooltip: tr('新建任务'),
        child: const Icon(Icons.add_task),
      ),
      body: Column(
        children: [
          Expanded(
            child: FutureBuilder<TodaySnapshot>(
              future: _ensureFuture(refresh, now),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return _Message(
                    icon: Icons.error_outline,
                    text: tr('今天的数据暂时无法加载'),
                    action: () => ref.read(refreshProvider.notifier).state++,
                  );
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final data = snapshot.data!;
                final rankedTasks =
                    TodayModeRanking.tasks(data.tasks, settings.modes);
                final rankedEvents =
                    TodayModeRanking.events(data.events, settings.modes);
                if (data.tasks.isEmpty &&
                    data.events.isEmpty &&
                    data.habits.isEmpty &&
                    data.anniversaries.isEmpty &&
                    data.trips.isEmpty &&
                    data.goals.isEmpty &&
                    data.focus == null) {
                  return _Message(
                    icon: Icons.wb_sunny_outlined,
                    text: tr('今天还没有安排\n从一个简单任务开始吧'),
                    action: () => createTaskDialog(context, ref, dueOn: now),
                    actionText: tr('添加任务'),
                  );
                }
                return RefreshIndicator(
                  onRefresh: () async {
                    final next = ref.read(refreshProvider) + 1;
                    ref.read(refreshProvider.notifier).state = next;
                    final fresh = _ensureFuture(next, DateTime.now());
                    if (mounted) setState(() {});
                    await fresh;
                  },
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                    children: [
                      _SummaryCard(data: data),
                      _ModeHint(modes: settings.modes),
                      for (final moduleId in moduleOrder)
                        ..._moduleWidgets(
                          context,
                          moduleId,
                          data,
                          rankedTasks,
                          rankedEvents,
                          settings,
                          now,
                          todayPreferences,
                          collapsed.contains(moduleId),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _editMotto(
    BuildContext context,
    TodayPreferences preferences,
  ) async {
    final current = preferences.loadMotto();
    final value = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _MottoDialog(initialValue: current),
    );
    if (value == null) return;
    await preferences.saveMotto(value);
    if (mounted) setState(() {});
  }

  Future<void> _openPage(BuildContext context, Widget page) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => page),
    );
    if (mounted) {
      ref.read(refreshProvider.notifier).state++;
    }
  }

  String _formatDuration(Duration duration) {
    final total = duration.isNegative ? 0 : duration.inSeconds;
    final hours = total ~/ 3600;
    final minutes = (total % 3600) ~/ 60;
    final seconds = total % 60;
    final mm = minutes.toString().padLeft(2, '0');
    final ss = seconds.toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$mm:$ss' : '$mm:$ss';
  }

  String _focusLiveLabel(FocusSessionEntry focus, DateTime now) {
    final elapsed = FocusClock.elapsed(focus, now);
    if (focus.mode == 'STOPWATCH') {
      return tr('已计时 {0}', [_formatDuration(elapsed)]);
    }
    final remaining = Duration(minutes: focus.plannedMinutes) - elapsed;
    return tr('计划 {0} 分钟 · 剩余 {1}', [focus.plannedMinutes, _formatDuration(remaining)]);
  }

  List<Widget> _moduleWidgets(
    BuildContext context,
    String id,
    TodaySnapshot data,
    List<TaskEntry> tasks,
    List<TodayEvent> events,
    AppSettings settings,
    DateTime now,
    TodayPreferences? preferences,
    bool collapsed,
  ) {
    final content = <Widget>[];
    var title = '';
    switch (id) {
      case 'focus':
        title = tr('当前专注与计时');
        final focus = data.focus;
        if (focus != null) {
          content.add(Card(
            color: Theme.of(context).colorScheme.tertiaryContainer,
            child: ListTile(
              leading: const CircleAvatar(child: Icon(Icons.timer_outlined)),
              title: Text(focus.mode == 'STOPWATCH'
                  ? (focus.status == 'PAUSED' ? tr('计时已暂停') : tr('正向计时中'))
                  : (focus.status == 'PAUSED' ? tr('专注已暂停') : tr('专注进行中'))),
              subtitle: Text(_focusLiveLabel(focus, now)),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(focus.status == 'PAUSED' ? tr('暂停') : tr('进行中')),
                  const SizedBox(width: 2),
                  const Icon(Icons.chevron_right, size: 18),
                ],
              ),
              onTap: () => _openPage(context, const FocusPage()),
            ),
          ));
        }
      case 'goals':
        title = tr('当前目标');
        content.addAll(data.goals.map((value) => Card(
              child: ListTile(
                leading: const CircleAvatar(child: Icon(Icons.flag_outlined)),
                title: Text(value.goal.name),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: LinearProgressIndicator(value: value.progress),
                ),
                trailing: Text('${(value.progress * 100).round()}%'),
                onTap: () => _openPage(context, const GoalsPage()),
              ),
            )));
      case 'trips':
        title = tr('即将出发');
        final isDarkTrips = Theme.of(context).brightness == Brightness.dark;
        content.addAll(data.trips.map((value) => Card(
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: isDarkTrips
                      ? const Color(0xFF4A2535)
                      : const Color(0xFFFFE0E8),
                  foregroundColor: isDarkTrips
                      ? const Color(0xFFFFB5C9)
                      : const Color(0xFF7D2E46),
                  child: const Icon(Icons.luggage_outlined),
                ),
                title: Text(value.project.name),
                onTap: () => _openPage(context, const TripsPage()),
                subtitle: Text(
                  tr('{0} 出发', [DateFormat(tr('M月d日')).format(DateKeys.fromLocalDateKey(value.trip.startDate))]),
                ),
                trailing: Text(
                  value.daysUntil == 0 ? tr('今天出发') : tr('还有 {0} 天', [value.daysUntil]),
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            )));
      case 'anniversaries':
        title = tr('即将到来的日子');
        final isDarkAnniv = Theme.of(context).brightness == Brightness.dark;
        content.addAll(data.anniversaries.map((value) => Card(
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: isDarkAnniv
                      ? const Color(0xFF4A3B16)
                      : const Color(0xFFFFEDBF),
                  foregroundColor: isDarkAnniv
                      ? const Color(0xFFFFDF8E)
                      : const Color(0xFF7A5500),
                  child: const Icon(Icons.celebration_outlined),
                ),
                title: Text(value.entry.title),
                onTap: () => _openPage(context, const AnniversariesPage()),
                subtitle: Text(value.entry.repeatYearly ? tr('每年重复') : tr('重要日期')),
                trailing: Text(
                  value.daysUntil == 0 ? tr('就是今天') : tr('还有 {0} 天', [value.daysUntil]),
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            )));
      case 'events':
      case 'courses':
        final courses = id == 'courses';
        title = courses ? tr('今日课程') : tr('时间安排');
        content.addAll(events.where((event) => event.isCourse == courses).map(
              (event) => Card(
                color: TodayModeRanking.eventScore(event, settings.modes) > 0
                    ? Theme.of(context).colorScheme.secondaryContainer
                    : null,
                child: ListTile(
                  leading: Icon(
                      courses ? Icons.school_outlined : Icons.event_outlined),
                  onTap: courses ? () => _openPage(context, const CoursesPage()) : null,
                  title: Text(event.title),
                  subtitle: Text(
                    '${event.allDay ? '00:00–23:59' : '${DateFormat.Hm().format(event.start)}–${DateFormat.Hm().format(event.end)}'}${event.location == null ? '' : ' · ${event.location}'}',
                  ),
                ),
              ),
            ));
      case 'tasks':
        title = tr('待办任务');
        content.addAll(tasks.map((task) => Card(
              color: TodayModeRanking.taskScore(task, settings.modes) > 0
                  ? Theme.of(context).colorScheme.secondaryContainer
                  : null,
              child: ListTile(
                title: Text(task.title),
                subtitle: Text(_taskTimeText(task)),
                onTap: () => editTaskDialog(context, ref, task),
                trailing: Checkbox(
                  value: task.status == TaskStatus.done,
                  onChanged: (checked) async {
                    await TaskRepository(ref.read(databaseProvider)).setStatus(
                      task.id,
                      checked == true ? TaskStatus.done : TaskStatus.todo,
                    );
                    ref.read(refreshProvider.notifier).state++;
                    await refreshReminders(ref);
                  },
                ),
              ),
            )));
      case 'habits':
        title = tr('今日习惯');
        final scheme = Theme.of(context).colorScheme;
        content.addAll(data.habits.map((entry) {
          if (entry.habit.targetCount <= 1) {
            return Card(
              child: CheckboxListTile(
                value: entry.completed,
                title: Text(entry.habit.name),
                subtitle:
                    Text(tr('目标 {0}{1}', [entry.habit.targetCount, entry.habit.unit])),
                onChanged: (checked) async {
                  await HabitRepository(ref.read(databaseProvider)).checkIn(
                    entry.habit.id,
                    now,
                    value: checked == true ? entry.habit.targetCount : 0,
                  );
                  ref.read(refreshProvider.notifier).state++;
                  await refreshReminders(ref);
                },
              ),
            );
          }
          return Card(
            child: ListTile(
              leading: Icon(
                entry.completed
                    ? Icons.check_circle
                    : Icons.radio_button_unchecked,
                color: entry.completed ? scheme.primary : scheme.outline,
              ),
              title: Text(entry.habit.name),
              subtitle: Text(
                tr('今日 {0}/{1}{2}', [entry.value, entry.habit.targetCount, entry.habit.unit]),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: tr('减少打卡'),
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 36,
                      minHeight: 36,
                    ),
                    icon: const Icon(Icons.remove_circle_outline, size: 20),
                    onPressed: entry.value <= 0
                        ? null
                        : () async {
                            await HabitRepository(ref.read(databaseProvider))
                                .checkIn(
                              entry.habit.id,
                              now,
                              value: entry.value - 1,
                            );
                            ref.read(refreshProvider.notifier).state++;
                            await refreshReminders(ref);
                          },
                  ),
                  IconButton(
                    tooltip: tr('增加打卡'),
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 36,
                      minHeight: 36,
                    ),
                    icon: Icon(
                      Icons.add_circle_outline,
                      size: 20,
                      color: scheme.primary,
                    ),
                    onPressed: () async {
                      await HabitRepository(ref.read(databaseProvider)).checkIn(
                        entry.habit.id,
                        now,
                        value: entry.value + 1,
                      );
                      ref.read(refreshProvider.notifier).state++;
                      await refreshReminders(ref);
                    },
                  ),
                ],
              ),
            ),
          );
        }));
    }
    if (content.isEmpty) return const [];
    return [
      _SectionTitle(
        title,
        collapsed: collapsed,
        onTap: preferences == null
            ? null
            : () async {
                await preferences.setCollapsed(id, !collapsed);
                if (mounted) setState(() {});
              },
      ),
      if (!collapsed) ...content,
    ];
  }

  Future<void> _customizeToday(
    BuildContext context,
    TodayPreferences preferences,
  ) async {
    final order = preferences.loadOrder();
    final collapsed = preferences.loadCollapsed();
    await showModalBottomSheet<void>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * .72,
            child: Column(children: [
              ListTile(
                title: Text(tr('自定义今天')),
                subtitle: Text(tr('拖动排序，开关控制默认展开')),
                trailing: IconButton(
                  tooltip: tr('完成'),
                  icon: const Icon(Icons.close),
                  onPressed: () async {
                    await preferences.saveOrder(order);
                    if (context.mounted) Navigator.pop(context);
                  },
                ),
              ),
              Expanded(
                child: ReorderableListView.builder(
                  itemCount: order.length,
                  onReorderItem: (oldIndex, newIndex) {
                    setLocal(() {
                      final value = order.removeAt(oldIndex);
                      order.insert(newIndex, value);
                    });
                  },
                  itemBuilder: (context, index) {
                    final id = order[index];
                    return SwitchListTile(
                      key: ValueKey(id),
                      secondary: const Icon(Icons.drag_handle),
                      title: Text(_todayModuleLabel(id)),
                      value: !collapsed.contains(id),
                      onChanged: (value) async {
                        await preferences.setCollapsed(id, !value);
                        setLocal(() {
                          value ? collapsed.remove(id) : collapsed.add(id);
                        });
                      },
                    );
                  },
                ),
              ),
            ]),
          ),
        ),
      ),
    );
    if (mounted) setState(() {});
  }
}

class _MottoDialog extends StatefulWidget {
  const _MottoDialog({required this.initialValue});

  final String? initialValue;

  @override
  State<_MottoDialog> createState() => _MottoDialogState();
}

class _MottoDialogState extends State<_MottoDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue ?? '');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(
          widget.initialValue == null ? tr('设置首页标语') : tr('编辑首页标语'),
        ),
        content: TextField(
          controller: _controller,
          autofocus: true,
          maxLength: 80,
          decoration: InputDecoration(
            labelText: tr('标语'),
            hintText: tr('例如：今天也要稳稳向前'),
          ),
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('取消')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, _controller.text),
            child: Text(tr('保存')),
          ),
        ],
      );
}

class _MottoTicker extends StatefulWidget {
  const _MottoTicker({required this.text, required this.onTap});

  final String text;
  final VoidCallback onTap;

  @override
  State<_MottoTicker> createState() => _MottoTickerState();
}

class _MottoTickerState extends State<_MottoTicker>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration:
          Duration(seconds: (widget.text.runes.length / 3).ceil().clamp(8, 24)),
    )..repeat();
  }

  @override
  void didUpdateWidget(covariant _MottoTicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      _controller.duration =
          Duration(seconds: (widget.text.runes.length / 3).ceil().clamp(8, 24));
      _controller.forward(from: 0);
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: Theme.of(context).colorScheme.onSurface,
        );
    return InkWell(
      key: const Key('today_motto'),
      onTap: widget.onTap,
      child: SizedBox(
        height: 48,
        width: double.infinity,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final painter = TextPainter(
              text: TextSpan(text: widget.text, style: style),
              textScaler: MediaQuery.textScalerOf(context),
              maxLines: 1,
              textDirection: Directionality.of(context),
            )..layout();
            final distance = constraints.maxWidth + painter.width + 32;
            return ClipRect(
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, child) => Transform.translate(
                  offset: Offset(
                    constraints.maxWidth + 16 - distance * _controller.value,
                    0,
                  ),
                  child: child,
                ),
                child: OverflowBox(
                  alignment: Alignment.centerLeft,
                  minWidth: 0,
                  maxWidth: double.infinity,
                  minHeight: constraints.maxHeight,
                  maxHeight: constraints.maxHeight,
                  child: SizedBox(
                    width: painter.width,
                    height: constraints.maxHeight,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        widget.text,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.visible,
                        style: style,
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

String _todayModuleLabel(String id) => switch (id) {
      'focus' => tr('专注'),
      'goals' => tr('目标'),
      'tasks' => tr('任务'),
      'events' => tr('日程'),
      'courses' => tr('课程'),
      'habits' => tr('习惯'),
      'anniversaries' => tr('纪念日'),
      'trips' => tr('旅行'),
      _ => id,
    };

String _taskTimeText(TaskEntry task) {
  if (task.dueAt == null) return tr('今天');
  final end =
      DateTime.fromMillisecondsSinceEpoch(task.dueAt!, isUtc: true).toLocal();
  if (task.startAt == null) return tr('今天截止 {0}', [DateFormat.Hm().format(end)]);
  final start =
      DateTime.fromMillisecondsSinceEpoch(task.startAt!, isUtc: true).toLocal();
  return '${DateFormat.Hm().format(start)}–${DateFormat.Hm().format(end)}';
}

class _ModeHint extends StatelessWidget {
  const _ModeHint({required this.modes});
  final Set<LifeMode> modes;

  @override
  Widget build(BuildContext context) {
    final messages = <(String, String)>[
      if (modes.contains(LifeMode.student)) (tr('学生模式'), tr('课程与学习任务优先')),
      if (modes.contains(LifeMode.work)) (tr('工作模式'), tr('项目与会议优先')),
      if (modes.contains(LifeMode.daily)) (tr('日常模式'), tr('生活任务与习惯优先')),
      if (modes.contains(LifeMode.outdoor)) (tr('户外模式'), tr('行程与装备清单优先')),
    ];
    if (messages.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: messages
            .map((value) => Tooltip(message: value.$2, child: Chip(
                  avatar: const Icon(Icons.tune, size: 18),
                  visualDensity: VisualDensity.compact,
                  label: Text(value.$1),
                )))
            .toList(),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.data});
  final TodaySnapshot data;
  @override
  Widget build(BuildContext context) => Card(
        color: Theme.of(context).colorScheme.primaryContainer,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(child: _Count(value: data.events.length, label: tr('安排'))),
              Expanded(child: _Count(value: data.tasks.length, label: tr('任务'))),
              Expanded(
                child: _Count(
                  value: data.habits.where((value) => value.completed).length,
                  total: data.habits.length,
                  label: tr('已打卡'),
                ),
              ),
            ],
          ),
        ),
      );
}

class _Count extends StatelessWidget {
  const _Count({required this.value, required this.label, this.total});
  final int value;
  final int? total;
  final String label;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            total != null && total! > 0 ? '$value/$total' : '$value',
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  color: scheme.onPrimaryContainer,
                  fontWeight: FontWeight.w600,
                ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: scheme.onPrimaryContainer.withValues(alpha: 0.85),
              ),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text, {this.collapsed = false, this.onTap});
  final String text;
  final bool collapsed;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
          child: Row(children: [
            Expanded(
              child: Text(text, style: Theme.of(context).textTheme.titleMedium),
            ),
            if (onTap != null)
              Icon(collapsed ? Icons.expand_more : Icons.expand_less),
          ]),
        ),
      );
}

class _Message extends StatelessWidget {
  const _Message(
      {required this.icon,
      required this.text,
      required this.action,
      this.actionText = '重试'});
  final IconData icon;
  final String text;
  final VoidCallback action;
  final String actionText;
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 56, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 16),
            Text(text, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton.tonal(onPressed: action, child: Text(actionText)),
          ]),
        ),
      );
}
