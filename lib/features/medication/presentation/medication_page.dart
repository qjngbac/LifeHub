import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/notifications/notification_service.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/core/time/date_keys.dart';
import 'package:lifehub/features/medication/data/medication_repository.dart';
import 'package:lifehub/features/medication/presentation/emergency_card_page.dart';
import 'package:lifehub/features/medication/presentation/medication_form_style.dart';
import 'package:lifehub/shared/ui/keyboard_safe_form_dialog.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class MedicationPage extends ConsumerStatefulWidget {
  const MedicationPage({super.key});
  @override
  ConsumerState<MedicationPage> createState() => _MedicationPageState();
}

/// 计划 + 今天打卡记录的聚合结果。
typedef _PlansView = ({
  List<MedicationPlanEntry> plans,
  Map<String, Set<int>> logs,
});

class _MedicationPageState extends ConsumerState<MedicationPage> {
  int revision = 0;

  @override
  Widget build(BuildContext context) {
    ref.watch(refreshProvider);
    final database = ref.watch(databaseProvider);
    final repository = MedicationRepository(database);
    final today = DateTime.now();
    final todayKey = DateKeys.toLocalDateKey(today);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('用药提醒与急救卡')),
        actions: [
          IconButton(
            tooltip: tr('急救卡'),
            icon: const Icon(Icons.contact_emergency_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const EmergencyCardPage()),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(repository),
        icon: const Icon(Icons.add_alert_outlined),
        label: Text(tr('提醒')),
      ),
      body: FutureBuilder<_PlansView>(
        key: ValueKey(revision),
        future: _load(repository, today),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.error_outline,
                      size: 40,
                      color: colorScheme.error,
                    ),
                    const SizedBox(height: 10),
                    Text(tr('用药计划加载失败，请稍后重试')),
                    const SizedBox(height: 12),
                    FilledButton.tonal(
                      onPressed: () => setState(() => revision++),
                      child: Text(tr('重试')),
                    ),
                  ],
                ),
              ),
            );
          }
          final view = snapshot.data;
          if (view == null) {
            return const Center(child: CircularProgressIndicator());
          }

          var totalSlotsToday = 0;
          var doneSlotsToday = 0;
          for (final plan in view.plans) {
            if (!repository.isActiveOn(plan, today)) continue;
            final (:times, hasInvalidTimes: _) =
                repository.readReminderTimes(plan);
            final checked = view.logs[plan.id] ?? const <int>{};
            totalSlotsToday += times.length;
            doneSlotsToday += times
                .where((t) => checked.contains(parseReminderTime(t) ?? -1))
                .length;
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 92),
            children: [
              const _NoticeCard(),
              if (totalSlotsToday > 0)
                _TodayProgressCard(
                  done: doneSlotsToday,
                  total: totalSlotsToday,
                ),
              if (view.plans.isEmpty)
                _EmptyPlans(onAdd: () => _edit(repository))
              else
                for (final plan in view.plans)
                  _buildPlanCard(
                    repository,
                    plan,
                    today,
                    todayKey,
                    view.logs[plan.id] ?? const <int>{},
                  ),
            ],
          );
        },
      ),
    );
  }

  Future<_PlansView> _load(
    MedicationRepository repository,
    DateTime today,
  ) async {
    final plans = await repository.plans(activeOnly: false);
    final logs = await repository.checkedInMinutesByPlan(today);
    return (plans: plans, logs: logs);
  }

  Widget _buildPlanCard(
    MedicationRepository repository,
    MedicationPlanEntry plan,
    DateTime today,
    int todayKey,
    Set<int> checkedMinutes,
  ) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final doneColor =
        isDark ? const Color(0xFF34D399) : const Color(0xFF059669);

    final (:times, :hasInvalidTimes) = repository.readReminderTimes(plan);
    final activeToday = repository.isActiveOn(plan, today);
    final completedTimes = times
        .where((time) => checkedMinutes.contains(parseReminderTime(time)))
        .length;
    final allDoneToday =
        activeToday && times.isNotEmpty && completedTimes >= times.length;

    final (String statusText, int statusTone) = !plan.active
        ? (tr('已停用'), 2)
        : todayKey < plan.startDate
            ? (tr('尚未开始'), 0)
            : (plan.endDate != null && todayKey > plan.endDate!)
                ? (tr('已结束'), 2)
                : (tr('进行中'), 0);

    final schedule = plan.endDate == null
        ? tr('从 {0} 起', [_shortDate(plan.startDate)])
        : '${_shortDate(plan.startDate)} ~ ${_shortDate(plan.endDate!)}';

    final iconAccent = allDoneToday
        ? doneColor
        : (plan.active ? colorScheme.primary : colorScheme.outline);

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: allDoneToday
              ? doneColor.withValues(alpha: isDark ? 0.42 : 0.45)
              : colorScheme.outlineVariant.withValues(
                  alpha: isDark ? 0.42 : 0.58,
                ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: iconAccent.withValues(alpha: isDark ? 0.18 : 0.12),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    allDoneToday
                        ? Icons.check_circle_outline_rounded
                        : Icons.medication_outlined,
                    color: iconAccent,
                    size: 21,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              plan.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: plan.active
                                    ? colorScheme.onSurface
                                    : colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          MedicationStatusBadge(
                            text: statusText,
                            tone: statusTone,
                          ),
                        ],
                      ),
                      if ((plan.instructions ?? '').trim().isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          plan.instructions!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      const SizedBox(height: 7),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (!activeToday)
                            for (final time in times)
                              MedicationMiniTag(
                                text: time,
                                icon: checkedMinutes.contains(
                                        parseReminderTime(time) ?? -1)
                                    ? Icons.check_circle
                                    : Icons.schedule,
                              ),
                          MedicationMiniTag(
                            text: schedule,
                            icon: Icons.date_range_outlined,
                          ),
                          if (activeToday && times.isNotEmpty)
                            MedicationMiniTag(
                              text: tr('今日 {0}/{1}', [completedTimes, times.length]),
                              icon: Icons.task_alt,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  onSelected: (value) => _action(repository, plan, value),
                  itemBuilder: (_) => [
                    PopupMenuItem(value: 'edit', child: Text(tr('编辑'))),
                    PopupMenuItem(
                      value: 'toggle',
                      child: Text(plan.active ? tr('停用提醒') : tr('启用提醒')),
                    ),
                    PopupMenuItem(
                      value: 'delete',
                      child: Text(
                        tr('删除'),
                        style: TextStyle(color: colorScheme.error),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            if (hasInvalidTimes)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  times.isEmpty ? tr('提醒时间有误，请重新设置') : tr('部分提醒时间有误，请编辑确认'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.error,
                  ),
                ),
              ),
            if (activeToday && times.isNotEmpty) ...[
              const SizedBox(height: 10),
              Divider(
                height: 1,
                color: colorScheme.outlineVariant.withValues(alpha: 0.4),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final time in times)
                    _CheckInChip(
                      time: time,
                      done: checkedMinutes.contains(
                        parseReminderTime(time) ?? -1,
                      ),
                      onPressed: () async {
                        final minutes = parseReminderTime(time);
                        if (minutes == null) return;
                        await repository.checkIn(
                          plan.id,
                          DateTime.now(),
                          minutes,
                        );
                        if (!mounted || !context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(tr('{0} 已记录', [time]))),
                        );
                        setState(() => revision++);
                      },
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _action(
    MedicationRepository repository,
    MedicationPlanEntry plan,
    String value,
  ) async {
    if (value == 'edit') {
      await _edit(repository, current: plan);
      return;
    }
    if (value == 'toggle') {
      await repository.setPlanActive(plan.id, !plan.active);
    } else {
      final colorScheme = Theme.of(context).colorScheme;
      final yes = await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (context) => AlertDialog(
              title: Text(tr('删除这个用药提醒？')),
              content: Text(tr('数据和已安排的未来系统通知都会取消。')),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: Text(tr('取消')),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: colorScheme.error,
                    foregroundColor: colorScheme.onError,
                  ),
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(tr('删除')),
                ),
              ],
            ),
          ) ??
          false;
      if (!yes) return;
      await repository.deletePlan(plan.id);
    }
    await _rebuildNotifications();
    if (mounted) setState(() => revision++);
  }

  Future<void> _edit(
    MedicationRepository repository, {
    MedicationPlanEntry? current,
  }) async {
    final formKey = GlobalKey<FormState>();
    final name = TextEditingController(text: current?.name);
    final instructions = TextEditingController(text: current?.instructions);
    final storedTimes =
        current == null ? null : repository.readReminderTimes(current);
    final times = TextEditingController(
      text: storedTimes?.times.join(',') ?? '08:00',
    );
    final notes = TextEditingController(text: current?.notes);
    DateTime start = current == null
        ? DateTime.now()
        : DateKeys.fromLocalDateKey(current.startDate);
    DateTime? end = current?.endDate == null
        ? null
        : DateKeys.fromLocalDateKey(current!.endDate!);
    bool active = current?.active ?? true;
    var rangeError = '';

    final route = DialogRoute<MedicationPlanDraft>(
      context: context,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => KeyboardSafeFormDialog(
          title: Text(current == null ? tr('添加提醒计划') : tr('编辑提醒计划')),
          body: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  controller: name,
                  autofocus: true,
                  textInputAction: TextInputAction.next,
                  decoration: medicationFieldDecoration(context, label: tr('名称')),
                  validator: (value) =>
                      (value ?? '').trim().isEmpty ? tr('请输入名称') : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: instructions,
                  minLines: 1,
                  maxLines: null,
                  decoration: medicationFieldDecoration(
                    context,
                    label: tr('你的说明'),
                    hint: tr('选填，例如"饭后半小时"'),
                  ),
                ),
                MedicationSectionLabel(tr('提醒时间')),
                if (storedTimes?.hasInvalidTimes == true)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      storedTimes!.times.isEmpty
                          ? tr('请重新输入提醒时间。')
                          : tr('请核对保留下来的提醒时间后保存。'),
                    ),
                  ),
                TextFormField(
                  controller: times,
                  decoration: medicationFieldDecoration(
                    context,
                    label: tr('时间，用逗号分隔'),
                    hint: tr('例如 08:00,20:30'),
                    suffixIcon: IconButton(
                      tooltip: tr('用时间选择器添加一个时间'),
                      icon: const Icon(Icons.schedule_outlined),
                      onPressed: () async {
                        final picked = await showTimePicker(
                          context: context,
                          initialTime: const TimeOfDay(hour: 8, minute: 0),
                        );
                        if (picked == null) return;
                        final value =
                            formatMinutes(picked.hour * 60 + picked.minute);
                        final existing = times.text
                            .split(RegExp('[,，]'))
                            .map((item) => item.trim())
                            .where((item) => item.isNotEmpty)
                            .toList();
                        if (existing.contains(value)) return;
                        final next = [...existing, value]..sort();
                        setDialogState(() => times.text = next.join(','));
                      },
                    ),
                  ),
                  validator: (_) {
                    final raw = times.text
                        .split(RegExp('[,，]'))
                        .map((item) => item.trim())
                        .where((item) => item.isNotEmpty);
                    if (raw.isEmpty) return tr('至少填写一个提醒时间');
                    for (final item in raw) {
                      if (parseReminderTime(item) == null) {
                        return tr('「{0}」格式不对，应为 08:00 这样的 HH:mm', [item]);
                      }
                    }
                    return null;
                  },
                ),
                MedicationSectionLabel(tr('生效时间')),
                Row(
                  children: [
                    Expanded(
                      child: MedicationDateField(
                        label: tr('开始日期'),
                        value: start,
                        onChanged: (value) {
                          if (value == null) return;
                          setDialogState(() {
                            start = value;
                            rangeError = '';
                          });
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: MedicationDateField(
                        label: tr('结束日期'),
                        value: end,
                        allowClear: true,
                        onChanged: (value) => setDialogState(() {
                          end = value;
                          rangeError = '';
                        }),
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    tr('不填结束日期表示长期服用'),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.outline,
                        ),
                  ),
                ),
                if (rangeError.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      rangeError,
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                MedicationSectionLabel(tr('备注')),
                TextFormField(
                  controller: notes,
                  minLines: 1,
                  maxLines: null,
                  decoration: medicationFieldDecoration(
                    context,
                    label: tr('备注'),
                    hint: tr('选填'),
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('启用系统通知')),
                  subtitle: Text(tr('关闭后计划仍会保留，只是不再提醒')),
                  value: active,
                  onChanged: (value) => setDialogState(() => active = value),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('取消')),
            ),
            FilledButton(
              onPressed: () {
                if (formKey.currentState?.validate() != true) return;
                if (end != null && end!.isBefore(start)) {
                  setDialogState(() => rangeError = tr('结束日期不能早于开始日期'));
                  return;
                }
                Navigator.pop(
                  context,
                  MedicationPlanDraft(
                    name: name.text,
                    instructions: instructions.text,
                    startDate: start,
                    endDate: end,
                    reminderTimes: times.text
                        .split(RegExp('[,，]'))
                        .map((value) => value.trim())
                        .where((value) => value.isNotEmpty)
                        .toList(),
                    notes: notes.text,
                    active: active,
                  ),
                );
              },
              child: Text(tr('保存')),
            ),
          ],
        ),
      ),
    );
    final draft = await Navigator.of(context, rootNavigator: true).push(route);
    await route.completed;
    name.dispose();
    instructions.dispose();
    times.dispose();
    notes.dispose();
    if (draft == null) return;
    if (current == null) {
      await repository.createPlan(draft);
    } else {
      await repository.updatePlan(current.id, draft);
    }
    await _rebuildNotifications();
    if (mounted) setState(() => revision++);
  }

  Future<void> _rebuildNotifications() =>
      NotificationService.instance.rebuildFuture(ref.read(databaseProvider));
}

String _shortDate(int key) {
  final value = DateKeys.fromLocalDateKey(key);
  return tr('{0}月{1}日', [value.month, value.day]);
}

class _TodayProgressCard extends StatelessWidget {
  const _TodayProgressCard({required this.done, required this.total});

  final int done;
  final int total;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final completed = done >= total && total > 0;
    final accent = completed
        ? (isDark ? const Color(0xFF34D399) : const Color(0xFF059669))
        : scheme.primary;
    final ratio = total > 0 ? (done / total).clamp(0.0, 1.0) : 0.0;

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      color: accent.withValues(alpha: isDark ? 0.14 : 0.08),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: accent.withValues(alpha: isDark ? 0.35 : 0.25),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  completed
                      ? Icons.verified_rounded
                      : Icons.medication_liquid_outlined,
                  size: 18,
                  color: accent,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    completed ? tr('今日用药已全部打卡') : tr('今日用药打卡进度'),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: completed ? accent : scheme.onSurface,
                    ),
                  ),
                ),
                Text(
                  tr('{0} / {1} 次', [done, total]),
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: accent,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 6,
                color: accent,
                backgroundColor: scheme.surfaceContainerHighest.withValues(
                  alpha: 0.7,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 打卡按钮：未打卡是主色柔底行动片，已打卡变成柔和翡翠绿完成态。
class _CheckInChip extends StatelessWidget {
  const _CheckInChip({
    required this.time,
    required this.done,
    required this.onPressed,
  });
  final String time;
  final bool done;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final doneColor =
        isDark ? const Color(0xFF34D399) : const Color(0xFF059669);

    if (done) {
      return ActionChip(
        visualDensity: VisualDensity.compact,
        backgroundColor: doneColor.withValues(alpha: isDark ? 0.18 : 0.12),
        side: BorderSide(color: doneColor.withValues(alpha: 0.45)),
        avatar: Icon(Icons.check_circle_rounded, size: 16, color: doneColor),
        label: Text(
          tr('{0} 已打卡', [time]),
          style: TextStyle(
            color: doneColor,
            fontWeight: FontWeight.w700,
            fontSize: 12,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        onPressed: onPressed,
      );
    }
    return ActionChip(
      visualDensity: VisualDensity.compact,
      backgroundColor: scheme.primaryContainer.withValues(
        alpha: isDark ? 0.45 : 0.65,
      ),
      side: BorderSide(color: scheme.primary.withValues(alpha: 0.35)),
      avatar: Icon(Icons.schedule_outlined, size: 16, color: scheme.primary),
      label: Text(
        tr('{0} 打卡', [time]),
        style: TextStyle(
          color: scheme.onPrimaryContainer,
          fontWeight: FontWeight.w600,
          fontSize: 12,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      onPressed: onPressed,
    );
  }
}

/// 顶部说明：中性色可展开提示。
class _NoticeCard extends StatefulWidget {
  const _NoticeCard();

  @override
  State<_NoticeCard> createState() => _NoticeCardState();
}

class _NoticeCardState extends State<_NoticeCard> {
  static String get _text =>
      tr('这里使用 Android 系统本地通知：App 不停留在此页时也可提醒，重启 App 后会恢复未来计划。') +
      tr('它不是系统闹钟，能否响铃取决于通知、精确提醒和电池权限。') +
      tr('模块不诊断、不推荐药物，也不生成剂量。');

  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: scheme.outlineVariant.withValues(alpha: isDark ? 0.42 : 0.55),
        ),
      ),
      child: InkWell(
        onTap: () => setState(() => _expanded = !_expanded),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 11, 10, 11),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(
                  Icons.info_outline,
                  size: 17,
                  color: scheme.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _text,
                  maxLines: _expanded ? null : 2,
                  overflow: _expanded ? null : TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.48,
                  ),
                ),
              ),
              Icon(
                _expanded ? Icons.expand_less : Icons.expand_more,
                size: 20,
                color: scheme.outline,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyPlans extends StatelessWidget {
  const _EmptyPlans({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 44, horizontal: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                color: scheme.primaryContainer.withValues(
                  alpha: isDark ? 0.35 : 0.6,
                ),
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Icon(
                Icons.alarm_add_outlined,
                size: 32,
                color: scheme.primary,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              tr('还没有提醒计划'),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              tr('例如「消炎药 08:00、20:30」，\n到点会用系统通知提醒你。'),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.tonalIcon(
              onPressed: onAdd,
              icon: const Icon(Icons.add_alert_outlined, size: 18),
              label: Text(tr('新建第一条提醒')),
            ),
          ],
        ),
      ),
    );
  }
}
