import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/notifications/notification_actions.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/core/time/date_keys.dart';
import 'package:lifehub/features/habit/data/habit_repository.dart';
import 'package:lifehub/features/habit/domain/habit_rules.dart';
import 'package:lifehub/shared/ui/actionable_empty_state.dart';
import 'package:lifehub/shared/ui/keyboard_safe_form_dialog.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class HabitsPage extends ConsumerStatefulWidget {
  const HabitsPage({super.key});

  @override
  ConsumerState<HabitsPage> createState() => _HabitsPageState();
}

class _HabitsPageState extends ConsumerState<HabitsPage> {
  String _selectedPeriod = 'ALL'; // 'ALL', 'MORNING', 'AFTERNOON', 'EVENING'

  static List<String> get _weekdayLabels => [tr('一'), tr('二'), tr('三'), tr('四'), tr('五'), tr('六'), tr('日')];

  String _classifyPeriod(HabitEntry habit) {
    if (habit.reminderPolicy != null && habit.reminderPolicy!.contains(':')) {
      final parts = habit.reminderPolicy!.split(':');
      final hour = int.tryParse(parts.first) ?? -1;
      if (hour >= 0 && hour < 12) return 'MORNING';
      if (hour >= 12 && hour < 18) return 'AFTERNOON';
      if (hour >= 18 && hour < 24) return 'EVENING';
    }
    final name = habit.name.toLowerCase();
    if (name.contains('早') || name.contains('晨') || name.contains('醒')) {
      return 'MORNING';
    }
    if (name.contains('午')) {
      return 'AFTERNOON';
    }
    if (name.contains('晚') ||
        name.contains('夜') ||
        name.contains('睡') ||
        name.contains('复盘')) {
      return 'EVENING';
    }
    return 'ALL';
  }

  @override
  Widget build(BuildContext context) {
    final globalRefresh = ref.watch(refreshProvider);
    final repository = HabitRepository(ref.read(databaseProvider));
    final today = DateTime.now();
    final todayKey = DateKeys.toLocalDateKey(today);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final doneColor =
        isDark ? const Color(0xFF34D399) : const Color(0xFF059669);

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('习惯')),
        actions: [
          IconButton(
            tooltip: tr('已归档习惯'),
            icon: const Icon(Icons.inventory_2_outlined),
            onPressed: () => _showArchivedHabits(context, repository, ref),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'habit_add',
        onPressed: () => _openHabitForm(context, ref, repository),
        icon: const Icon(Icons.add),
        label: Text(tr('新建习惯')),
      ),
      body: FutureBuilder<({List<HabitOverviewItem> items, int archivedCount})>(
        key: ValueKey(globalRefresh),
        future: repository.loadOverview(today),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(tr('习惯加载失败')),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => ref.read(refreshProvider.notifier).state++,
                    icon: const Icon(Icons.refresh),
                    label: Text(tr('重试')),
                  ),
                ],
              ),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final allItems = snapshot.data!.items;
          if (allItems.isEmpty) {
            return ActionableEmptyState(
              icon: Icons.spa_outlined,
              title: tr('还没有习惯'),
              message: tr('每天进步一点点，支持每日、每周次数与自定义星期打卡。'),
              actionLabel: tr('新建第一个习惯'),
              onAction: () => _openHabitForm(context, ref, repository),
            );
          }

          final morningCount =
              allItems.where((i) => _classifyPeriod(i.habit) == 'MORNING').length;
          final afternoonCount = allItems
              .where((i) => _classifyPeriod(i.habit) == 'AFTERNOON')
              .length;
          final eveningCount =
              allItems.where((i) => _classifyPeriod(i.habit) == 'EVENING').length;

          final visibleItems = allItems.where((item) {
            if (_selectedPeriod == 'ALL') return true;
            return _classifyPeriod(item.habit) == _selectedPeriod;
          }).toList();

          // 今日打卡总进度（仅统计今天应打卡或已完成打卡的习惯）
          final scheduledToday = allItems
              .where((i) => HabitRules.isScheduled(i.habit.scheduleRule, today))
              .toList();
          final todayDoneCount = scheduledToday
              .where(
                (i) => (i.recentLogs[todayKey]?.value ?? 0) >= i.habit.targetCount,
              )
              .length;
          final todayTotal = scheduledToday.length;
          final todayRatio =
              todayTotal == 0 ? 0.0 : todayDoneCount / todayTotal;
          final allTodayDone = todayTotal > 0 && todayDoneCount == todayTotal;

          final recentDays = List.generate(
            7,
            (i) => today.subtract(Duration(days: 6 - i)),
          );

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        ChoiceChip(
                          showCheckmark: false,
                          label: Text(tr('全部 {0}', [allItems.length])),
                          selected: _selectedPeriod == 'ALL',
                          onSelected: (_) =>
                              setState(() => _selectedPeriod = 'ALL'),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          showCheckmark: false,
                          avatar: const Icon(Icons.wb_sunny_outlined, size: 16),
                          label: Text(tr('晨间 {0}', [morningCount])),
                          selected: _selectedPeriod == 'MORNING',
                          onSelected: (_) =>
                              setState(() => _selectedPeriod = 'MORNING'),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          showCheckmark: false,
                          avatar:
                              const Icon(Icons.wb_twilight_outlined, size: 16),
                          label: Text(tr('午间 {0}', [afternoonCount])),
                          selected: _selectedPeriod == 'AFTERNOON',
                          onSelected: (_) =>
                              setState(() => _selectedPeriod = 'AFTERNOON'),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          showCheckmark: false,
                          avatar:
                              const Icon(Icons.nightlight_outlined, size: 16),
                          label: Text(tr('晚间 {0}', [eveningCount])),
                          selected: _selectedPeriod == 'EVENING',
                          onSelected: (_) =>
                              setState(() => _selectedPeriod = 'EVENING'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Expanded(
                child: visibleItems.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.spa_outlined,
                                size: 52,
                                color: scheme.outlineVariant,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                tr('当前时段暂无习惯'),
                                style: TextStyle(color: scheme.outline),
                              ),
                              const SizedBox(height: 14),
                              FilledButton.tonal(
                                onPressed: () =>
                                    setState(() => _selectedPeriod = 'ALL'),
                                child: Text(tr('查看全部习惯')),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(14, 6, 14, 96),
                        children: [
                          if (todayTotal > 0)
                            Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: (allTodayDone ? doneColor : scheme.primary)
                                    .withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color:
                                      (allTodayDone ? doneColor : scheme.primary)
                                          .withValues(alpha: 0.3),
                                  width: 0.9,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        allTodayDone
                                            ? tr('今日习惯已全部打卡')
                                            : tr('今日习惯打卡进度'),
                                        style: theme.textTheme.titleSmall
                                            ?.copyWith(
                                          fontWeight: FontWeight.bold,
                                          color: allTodayDone
                                              ? doneColor
                                              : scheme.primary,
                                        ),
                                      ),
                                      Text(
                                        tr('{0} / {1} 项', [todayDoneCount, todayTotal]),
                                        style: theme.textTheme.labelLarge
                                            ?.copyWith(
                                          fontWeight: FontWeight.bold,
                                          color: allTodayDone
                                              ? doneColor
                                              : scheme.primary,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(5),
                                    child: LinearProgressIndicator(
                                      value: todayRatio,
                                      minHeight: 6,
                                      backgroundColor: scheme.outlineVariant
                                          .withValues(alpha: 0.25),
                                      valueColor: AlwaysStoppedAnimation(
                                        allTodayDone
                                            ? doneColor
                                            : scheme.primary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ...visibleItems.map(
                            (overviewItem) => _buildHabitCard(
                              context: context,
                              repository: repository,
                              overviewItem: overviewItem,
                              today: today,
                              todayKey: todayKey,
                              recentDays: recentDays,
                            ),
                          ),
                        ],
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildHabitCard({
    required BuildContext context,
    required HabitRepository repository,
    required HabitOverviewItem overviewItem,
    required DateTime today,
    required int todayKey,
    required List<DateTime> recentDays,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final habit = overviewItem.habit;
    final habitLogs = overviewItem.recentLogs;
    final todayValue = habitLogs[todayKey]?.value ?? 0;
    final todayCompleted = todayValue >= habit.targetCount;
    final period = _classifyPeriod(habit);
    final weeklyPercent = (overviewItem.weeklyProgress * 100).round();
    final isMultiTarget = habit.targetCount > 1;

    final (Color? periodBg, Color? periodFg, String? periodLabel) =
        switch (period) {
      'MORNING' => (
          isDark ? const Color(0xFF451A03) : const Color(0xFFFEF3C7),
          isDark ? const Color(0xFFFCD34D) : const Color(0xFFB45309),
          tr('晨间'),
        ),
      'AFTERNOON' => (
          isDark ? const Color(0xFF172554) : const Color(0xFFDBEAFE),
          isDark ? const Color(0xFF93C5FD) : const Color(0xFF1D4ED8),
          tr('午间'),
        ),
      'EVENING' => (
          isDark ? const Color(0xFF3B0764) : const Color(0xFFF3E8FF),
          isDark ? const Color(0xFFD8B4FE) : const Color(0xFF7E22CE),
          tr('晚间'),
        ),
      _ => (null, null, null),
    };

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: todayCompleted
              ? scheme.primary.withValues(alpha: 0.4)
              : scheme.outlineVariant.withValues(alpha: 0.45),
          width: 0.9,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _showHabit30DaySheet(
                      context,
                      ref,
                      repository,
                      habit,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          habit.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (periodLabel != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: periodBg,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                periodLabel,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: periodFg,
                                ),
                              ),
                            ),
                          if (habit.reminderPolicy != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                habit.reminderPolicy!,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: scheme.onSurfaceVariant,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          if (isMultiTarget)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.primaryContainer
                                    .withValues(alpha: 0.6),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                tr('今日 {0}/{1} {2}', [todayValue, habit.targetCount, habit.unit]),
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: scheme.onPrimaryContainer,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        tr('{0} · 连续 {1} 天 · 本周 {2}%', [HabitRules.label(habit.scheduleRule), overviewItem.streak, weeklyPercent]),
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  ),
                ),
                if (isMultiTarget)
                  Container(
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest
                          .withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: tr('减少 1 {0}', [habit.unit]),
                          visualDensity: VisualDensity.compact,
                          constraints: const BoxConstraints(
                            minWidth: 34,
                            minHeight: 34,
                          ),
                          icon: const Icon(Icons.remove, size: 16),
                          onPressed: todayValue <= 0
                              ? null
                              : () async {
                                  HapticFeedback.lightImpact();
                                  await repository.checkIn(
                                    habit.id,
                                    today,
                                    value: todayValue - 1,
                                  );
                                  ref.read(refreshProvider.notifier).state++;
                                  await refreshReminders(ref);
                                },
                        ),
                        IconButton(
                          tooltip: tr('增加 1 {0}', [habit.unit]),
                          visualDensity: VisualDensity.compact,
                          constraints: const BoxConstraints(
                            minWidth: 34,
                            minHeight: 34,
                          ),
                          icon: Icon(
                            Icons.add,
                            size: 16,
                            color: scheme.primary,
                          ),
                          onPressed: () async {
                            HapticFeedback.lightImpact();
                            await repository.checkIn(
                              habit.id,
                              today,
                              value: todayValue + 1,
                            );
                            ref.read(refreshProvider.notifier).state++;
                            await refreshReminders(ref);
                          },
                        ),
                      ],
                    ),
                  )
                else
                  Checkbox(
                    value: todayCompleted,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(4),
                    ),
                    onChanged: (checked) async {
                      HapticFeedback.lightImpact();
                      await repository.checkIn(
                        habit.id,
                        today,
                        value: checked == true ? habit.targetCount : 0,
                      );
                      ref.read(refreshProvider.notifier).state++;
                      await refreshReminders(ref);
                    },
                  ),
                PopupMenuButton<String>(
                  tooltip: tr('习惯操作'),
                  padding: EdgeInsets.zero,
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: 'detail',
                      child: Text(tr('30天趋势与补卡')),
                    ),
                    PopupMenuItem(value: 'edit', child: Text(tr('编辑'))),
                    PopupMenuItem(value: 'archive', child: Text(tr('归档'))),
                    PopupMenuItem(
                      value: 'delete',
                      child: Text(
                        tr('删除'),
                        style: TextStyle(color: scheme.error),
                      ),
                    ),
                  ],
                  onSelected: (action) => _handleHabitAction(
                    context,
                    ref,
                    repository,
                    habit,
                    action,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            const Divider(height: 1),
            const SizedBox(height: 8),
            // 近 7 天打卡热力圆点矩阵与快速补卡（7 列 Expanded 均分，窄屏大字号不溢出）
            Row(
              children: recentDays.map((day) {
                final dateKey = DateKeys.toLocalDateKey(day);
                final dayValue = habitLogs[dateKey]?.value ?? 0;
                final isDone = dayValue >= habit.targetCount;
                final isPartial = !isDone && dayValue > 0;
                final isScheduled =
                    HabitRules.isScheduled(habit.scheduleRule, day);
                final isToday = day.year == today.year &&
                    day.month == today.month &&
                    day.day == today.day;
                final label = isToday ? tr('今') : _weekdayLabels[day.weekday - 1];

                return Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () async {
                      HapticFeedback.lightImpact();
                      final nextValue = isDone
                          ? 0
                          : (isMultiTarget
                              ? (dayValue + 1).clamp(1, habit.targetCount)
                              : habit.targetCount);
                      await repository.checkIn(
                        habit.id,
                        day,
                        value: nextValue,
                      );
                      ref.read(refreshProvider.notifier).state++;
                      await refreshReminders(ref);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context)
                          ..hideCurrentSnackBar()
                          ..showSnackBar(
                            SnackBar(
                              duration: const Duration(seconds: 1),
                              content: Text(
                                '${habit.name} (${day.month}/${day.day}): ${nextValue == 0 ? '已取消打卡' : (nextValue >= habit.targetCount ? '打卡成功' : '$nextValue/${habit.targetCount} ${habit.unit}')}',
                              ),
                            ),
                          );
                      }
                    },
                    child: Tooltip(
                      message:
                          tr('{0}月{1}日: {2}', [day.month, day.day, isDone ? tr('已达标') : (isPartial ? '$dayValue/${habit.targetCount} ${habit.unit}' : (isScheduled ? tr('未打卡') : tr('非计划日')))]),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              label,
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: isToday
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                                color: isToday
                                    ? scheme.primary
                                    : (isScheduled
                                        ? scheme.onSurfaceVariant
                                        : scheme.outline.withValues(alpha: 0.6)),
                              ),
                            ),
                            const SizedBox(height: 4),
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              width: 26,
                              height: 26,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: isDone
                                    ? scheme.primary
                                    : isPartial
                                        ? scheme.primary
                                            .withValues(alpha: 0.22)
                                        : (!isScheduled
                                            ? scheme.surfaceContainerHighest
                                                .withValues(alpha: 0.45)
                                            : Colors.transparent),
                                border: Border.all(
                                  color: isDone || isPartial
                                      ? scheme.primary
                                      : isToday
                                          ? scheme.primary
                                          : scheme.outlineVariant.withValues(
                                              alpha: isScheduled ? 0.85 : 0.4,
                                            ),
                                  width: isToday ? 1.8 : 1,
                                ),
                              ),
                              child: isDone
                                  ? Icon(
                                      Icons.check,
                                      size: 16,
                                      color: scheme.onPrimary,
                                    )
                                  : isPartial
                                      ? Text(
                                          '$dayValue',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color: scheme.primary,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        )
                                      : isToday
                                          ? Icon(
                                              Icons.add,
                                              size: 14,
                                              color: scheme.primary,
                                            )
                                          : (!isScheduled
                                              ? Container(
                                                  width: 4,
                                                  height: 4,
                                                  decoration: BoxDecoration(
                                                    color: scheme.outline
                                                        .withValues(alpha: 0.4),
                                                    shape: BoxShape.circle,
                                                  ),
                                                )
                                              : null),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${day.day}',
                              style: TextStyle(
                                fontSize: 9.5,
                                color: scheme.outline,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _handleHabitAction(
    BuildContext context,
    WidgetRef ref,
    HabitRepository repository,
    HabitEntry habit,
    String action,
  ) async {
    if (action == 'detail') {
      await _showHabit30DaySheet(context, ref, repository, habit);
      return;
    }
    if (action == 'edit') {
      await _openHabitForm(context, ref, repository, current: habit);
      return;
    }
    if (action == 'archive') {
      final confirmed = await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (context) => AlertDialog(
              title: Text(tr('归档习惯？')),
              content: Text(tr('将「{0}」移入已归档习惯，可随时在右上角恢复。', [habit.name])),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: Text(tr('取消')),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(tr('归档')),
                ),
              ],
            ),
          ) ??
          false;
      if (confirmed) {
        await repository.archive(habit.id);
        ref.read(refreshProvider.notifier).state++;
        await refreshReminders(ref);
      }
      return;
    }
    final scheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            title: Text(tr('删除习惯？')),
            content: Text(tr('确定删除「{0}」吗？删除后不会出现在搜索或归档中。', [habit.name])),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr('取消')),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: scheme.error,
                  foregroundColor: scheme.onError,
                ),
                onPressed: () => Navigator.pop(context, true),
                child: Text(tr('删除')),
              ),
            ],
          ),
        ) ??
        false;
    if (confirmed) {
      await repository.delete(habit.id);
      ref.read(refreshProvider.notifier).state++;
      await refreshReminders(ref);
    }
  }

  Future<void> _showHabit30DaySheet(
    BuildContext context,
    WidgetRef ref,
    HabitRepository repository,
    HabitEntry habit,
  ) async {
    final today = DateTime.now();
    final days = List.generate(
      30,
      (i) => DateTime(today.year, today.month, today.day)
          .subtract(Duration(days: 29 - i)),
    );
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        var revision = 0;
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final theme = Theme.of(context);
            final scheme = theme.colorScheme;
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: FutureBuilder<HabitDetailStats>(
                  key: ValueKey('habit_30d_${habit.id}_$revision'),
                  future: repository.load30DayDetail(habit.id, today),
                  builder: (context, snap) {
                    if (!snap.hasData) {
                      return const SizedBox(
                        height: 220,
                        child: Center(child: CircularProgressIndicator()),
                      );
                    }
                    final stats = snap.data!;
                    final pct = (stats.last30CompletionRate * 100).round();
                    return SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      stats.habit.name,
                                      style: theme.textTheme.titleMedium
                                          ?.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      tr('近 30 天热力图 · 点击任意日期可补卡/撤销'),
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: tr('关闭'),
                                icon: const Icon(Icons.close),
                                onPressed: () => Navigator.pop(sheetContext),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: _HabitStatTile(
                                  label: tr('当前连续'),
                                  value: tr('{0} 天', [stats.currentStreak]),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _HabitStatTile(
                                  label: tr('30天达标率'),
                                  value: '$pct%',
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _HabitStatTile(
                                  label: tr('历史最长'),
                                  value: tr('{0} 天', [stats.bestStreak]),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          GridView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: days.length,
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 6,
                              mainAxisSpacing: 6,
                              crossAxisSpacing: 6,
                              childAspectRatio: 1.15,
                            ),
                            itemBuilder: (context, index) {
                              final day = days[index];
                              final key = DateKeys.toLocalDateKey(day);
                              final val = stats.logsByDate[key]?.value ?? 0;
                              final done = val >= stats.habit.targetCount;
                              final partial = !done && val > 0;
                              final isToday = day.year == today.year &&
                                  day.month == today.month &&
                                  day.day == today.day;
                              return InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () async {
                                  HapticFeedback.lightImpact();
                                  final nextVal = done
                                      ? 0
                                      : (stats.habit.targetCount > 1
                                          ? (val + 1)
                                              .clamp(1, stats.habit.targetCount)
                                          : stats.habit.targetCount);
                                  await repository.checkIn(
                                    stats.habit.id,
                                    day,
                                    value: nextVal,
                                  );
                                  ref.read(refreshProvider.notifier).state++;
                                  await refreshReminders(ref);
                                  setSheetState(() => revision++);
                                },
                                child: Tooltip(
                                  message:
                                      tr('{0}月{1}日：{2}', [day.month, day.day, done ? tr('已达标') : (partial ? '$val/${stats.habit.targetCount}${stats.habit.unit}' : tr('未打卡'))]),
                                  child: Container(
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: done
                                          ? scheme.primary
                                          : partial
                                              ? scheme.primary
                                                  .withValues(alpha: 0.25)
                                              : scheme.surfaceContainerHighest
                                                  .withValues(alpha: 0.55),
                                      borderRadius: BorderRadius.circular(10),
                                      border: isToday
                                          ? Border.all(
                                              color: scheme.primary,
                                              width: 1.6,
                                            )
                                          : null,
                                    ),
                                    child: Text(
                                      '${day.month}/${day.day}',
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                        fontSize: 10.5,
                                        fontWeight: done || isToday
                                            ? FontWeight.w700
                                            : FontWeight.normal,
                                        color: done
                                            ? scheme.onPrimary
                                            : scheme.onSurfaceVariant,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                          const SizedBox(height: 10),
                          Text(
                            tr('累计达标 {0} 天 · 近 30 天完成 {1} 天', [stats.totalDoneDays, stats.last30DoneDays]),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _showArchivedHabits(
    BuildContext context,
    HabitRepository repository,
    WidgetRef ref,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => SafeArea(
          child: FutureBuilder<List<HabitEntry>>(
            future: repository.list(activeOnly: false).then(
                  (all) => all.where((h) => !h.active).toList(),
                ),
            builder: (sheetContext, snap) {
              final archived = snap.data ?? const <HabitEntry>[];
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                    child: Text(
                      tr('已归档习惯 ({0})', [archived.length]),
                      style: Theme.of(sheetContext)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                  ),
                  if (!snap.hasData)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (archived.isEmpty)
                    Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: Text(tr('暂无已归档的习惯'))),
                    )
                  else
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: archived.length,
                        itemBuilder: (context, index) {
                          final item = archived[index];
                          return ListTile(
                            leading: const Icon(Icons.archive_outlined),
                            title: Text(
                              item.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${HabitRules.label(item.scheduleRule)} · ${item.targetCount} ${item.unit}',
                            ),
                            trailing: FilledButton.tonal(
                              child: Text(tr('恢复')),
                              onPressed: () async {
                                await repository.restore(item.id);
                                ref.read(refreshProvider.notifier).state++;
                                await refreshReminders(ref);
                                setSheetState(() {});
                              },
                            ),
                          );
                        },
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Future<void> _openHabitForm(
    BuildContext context,
    WidgetRef ref,
    HabitRepository repository, {
    HabitEntry? current,
  }) async {
    final draft = await showDialog<HabitDraft>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _HabitFormDialog(current: current),
    );
    if (draft == null) return;
    if (current == null) {
      await repository.create(draft);
    } else {
      await repository.update(current.id, draft);
    }
    ref.read(refreshProvider.notifier).state++;
    await refreshReminders(ref);
  }
}

enum _HabitScheduleMode { daily, weekdays, weeklyCount, customWeekdays }

class _HabitFormDialog extends StatefulWidget {
  const _HabitFormDialog({this.current});

  final HabitEntry? current;

  @override
  State<_HabitFormDialog> createState() => _HabitFormDialogState();
}

class _HabitFormDialogState extends State<_HabitFormDialog> {
  late final TextEditingController _name;
  late final TextEditingController _target;
  late final TextEditingController _unit;
  late final TextEditingController _reminder;

  late _HabitScheduleMode _mode;
  int _weeklyCount = 3;
  final Set<int> _selectedWeekdays = {1, 3, 5};
  String? _error;

  static List<(int, String)> get _weekdayNames => [
    (1, tr('一')),
    (2, tr('二')),
    (3, tr('三')),
    (4, tr('四')),
    (5, tr('五')),
    (6, tr('六')),
    (7, tr('日')),
  ];

  @override
  void initState() {
    super.initState();
    final current = widget.current;
    _name = TextEditingController(text: current?.name ?? '');
    _target = TextEditingController(text: '${current?.targetCount ?? 1}');
    _unit = TextEditingController(text: current?.unit ?? '次');
    _reminder = TextEditingController(text: current?.reminderPolicy ?? '');

    final rule = current?.scheduleRule ?? 'DAILY';
    if (rule == 'DAILY') {
      _mode = _HabitScheduleMode.daily;
    } else if (rule == 'WEEKDAYS') {
      _mode = _HabitScheduleMode.weekdays;
    } else if (rule.startsWith('WEEKLY_X:')) {
      _mode = _HabitScheduleMode.weeklyCount;
      _weeklyCount =
          (int.tryParse(rule.substring('WEEKLY_X:'.length)) ?? 3).clamp(1, 7);
    } else if (rule.startsWith('WEEKDAY_SET:')) {
      _mode = _HabitScheduleMode.customWeekdays;
      final parsed = rule
          .substring('WEEKDAY_SET:'.length)
          .split(',')
          .map((s) => int.tryParse(s.trim()))
          .whereType<int>()
          .where((d) => d >= 1 && d <= 7)
          .toSet();
      _selectedWeekdays
        ..clear()
        ..addAll(parsed.isEmpty ? {1, 3, 5} : parsed);
    } else {
      _mode = _HabitScheduleMode.daily;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _target.dispose();
    _unit.dispose();
    _reminder.dispose();
    super.dispose();
  }

  String? _normalizeReminder(String raw) {
    final trimmed = raw.trim().replaceAll('：', ':');
    if (trimmed.isEmpty) return null;
    final parts = trimmed.split(':');
    if (parts.length != 2) return '';
    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null ||
        minute == null ||
        hour < 0 ||
        hour > 23 ||
        minute < 0 ||
        minute > 59) {
      return '';
    }
    return '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
  }

  String _buildRule() {
    return switch (_mode) {
      _HabitScheduleMode.daily => 'DAILY',
      _HabitScheduleMode.weekdays => 'WEEKDAYS',
      _HabitScheduleMode.weeklyCount => 'WEEKLY_X:$_weeklyCount',
      _HabitScheduleMode.customWeekdays =>
        'WEEKDAY_SET:${(_selectedWeekdays.toList()..sort()).join(',')}',
    };
  }

  Future<void> _pickReminderTime() async {
    final normalized = _normalizeReminder(_reminder.text);
    var initial = const TimeOfDay(hour: 21, minute: 0);
    if (normalized != null && normalized.isNotEmpty) {
      final parts = normalized.split(':');
      initial = TimeOfDay(
        hour: int.parse(parts[0]),
        minute: int.parse(parts[1]),
      );
    }
    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
    );
    if (picked == null) return;
    setState(() {
      _reminder.text =
          '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
      _error = null;
    });
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = tr('请输入习惯名称'));
      return;
    }
    final count = int.tryParse(_target.text.trim());
    if (count == null || count < 1) {
      setState(() => _error = tr('每次目标数量必须是大于 0 的整数'));
      return;
    }
    if (_mode == _HabitScheduleMode.customWeekdays &&
        _selectedWeekdays.isEmpty) {
      setState(() => _error = tr('请至少选择一天作为打卡计划日'));
      return;
    }
    final normalizedReminder = _normalizeReminder(_reminder.text);
    if (normalizedReminder == '') {
      setState(() => _error = tr('提醒时间格式无效，请使用 HH:mm（如 21:00）'));
      return;
    }

    Navigator.pop(
      context,
      HabitDraft(
        name: name,
        scheduleRule: _buildRule(),
        targetCount: count,
        unit: _unit.text.trim().isEmpty ? tr('次') : _unit.text.trim(),
        reminderPolicy: normalizedReminder,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return KeyboardSafeFormDialog(
      title: Text(widget.current == null ? tr('新建习惯') : tr('编辑习惯')),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _name,
            autofocus: widget.current == null,
            decoration: InputDecoration(labelText: tr('习惯名称 *')),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<_HabitScheduleMode>(
            isExpanded: true,
            initialValue: _mode,
            decoration: InputDecoration(labelText: tr('打卡频率')),
            items: [
              DropdownMenuItem(
                value: _HabitScheduleMode.daily,
                child: Text(tr('每天')),
              ),
              DropdownMenuItem(
                value: _HabitScheduleMode.weekdays,
                child: Text(tr('工作日（周一至周五）')),
              ),
              DropdownMenuItem(
                value: _HabitScheduleMode.weeklyCount,
                child: Text(tr('每周固定次数')),
              ),
              DropdownMenuItem(
                value: _HabitScheduleMode.customWeekdays,
                child: Text(tr('自定义星期')),
              ),
            ],
            onChanged: (value) {
              if (value != null) {
                setState(() {
                  _mode = value;
                  _error = null;
                });
              }
            },
          ),
          if (_mode == _HabitScheduleMode.weeklyCount) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var n = 1; n <= 7; n++)
                  ChoiceChip(
                    showCheckmark: false,
                    label: Text(tr('每周 {0} 次', [n])),
                    selected: _weeklyCount == n,
                    onSelected: (_) => setState(() => _weeklyCount = n),
                  ),
              ],
            ),
          ] else if (_mode == _HabitScheduleMode.customWeekdays) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _weekdayNames.map((entry) {
                final selected = _selectedWeekdays.contains(entry.$1);
                return FilterChip(
                  showCheckmark: false,
                  label: Text(tr('周{0}', [entry.$2])),
                  selected: selected,
                  onSelected: (checked) {
                    setState(() {
                      if (checked) {
                        _selectedWeekdays.add(entry.$1);
                      } else {
                        _selectedWeekdays.remove(entry.$1);
                      }
                      _error = null;
                    });
                  },
                );
              }).toList(),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _target,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: tr('每日目标数量')),
                  onChanged: (_) {
                    if (_error != null) setState(() => _error = null);
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: TextField(
                  controller: _unit,
                  decoration: InputDecoration(
                    labelText: tr('单位'),
                    hintText: tr('次/杯/页'),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _reminder,
            keyboardType: TextInputType.datetime,
            decoration: InputDecoration(
              labelText: tr('提醒时间（可选）'),
              hintText: tr('例如 21:00'),
              suffixIcon: IconButton(
                tooltip: tr('选择时间'),
                icon: const Icon(Icons.access_time_rounded, size: 20),
                onPressed: _pickReminderTime,
              ),
            ),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ActionChip(
                label: Text(tr('晨间 08:00')),
                onPressed: () => setState(() {
                  _reminder.text = '08:00';
                  _error = null;
                }),
              ),
              ActionChip(
                label: Text(tr('午间 13:00')),
                onPressed: () => setState(() {
                  _reminder.text = '13:00';
                  _error = null;
                }),
              ),
              ActionChip(
                label: Text(tr('晚间 21:00')),
                onPressed: () => setState(() {
                  _reminder.text = '21:00';
                  _error = null;
                }),
              ),
              if (_reminder.text.isNotEmpty)
                ActionChip(
                  label: Text(tr('清空')),
                  onPressed: () => setState(() {
                    _reminder.clear();
                    _error = null;
                  }),
                ),
            ],
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                _error!,
                style: TextStyle(
                  color: theme.colorScheme.error,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('取消')),
        ),
        FilledButton(
          onPressed: _save,
          child: Text(tr('保存')),
        ),
      ],
    );
  }
}

class _HabitStatTile extends StatelessWidget {
  const _HabitStatTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
