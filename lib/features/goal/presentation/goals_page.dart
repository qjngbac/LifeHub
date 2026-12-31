import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/goal/data/goal_repository.dart';
import 'package:lifehub/features/goal/presentation/goal_detail_page.dart';
import 'package:lifehub/shared/ui/actionable_empty_state.dart';
import 'package:lifehub/shared/ui/keyboard_safe_form_dialog.dart';

class GoalsPage extends ConsumerStatefulWidget {
  const GoalsPage({super.key});

  @override
  ConsumerState<GoalsPage> createState() => _GoalsPageState();
}

class _GoalsPageState extends ConsumerState<GoalsPage> {
  int _filterIndex = 0;

  @override
  Widget build(BuildContext context) {
    final globalRefresh = ref.watch(refreshProvider);
    final repository = GoalRepository(ref.read(databaseProvider));
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final achievedColor =
        isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706);
    final progressGreen =
        isDark ? const Color(0xFF34D399) : const Color(0xFF059669);

    return Scaffold(
      appBar: AppBar(
        title: const Text('目标'),
        actions: [
          IconButton(
            tooltip: '已归档目标',
            icon: const Icon(Icons.inventory_2_outlined),
            onPressed: () => _showArchivedGoals(context, repository),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        heroTag: 'goal_add',
        tooltip: '新建目标',
        onPressed: () => _openGoalForm(context, repository),
        child: const Icon(Icons.add),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<int>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 0, label: Text('进行中')),
                  ButtonSegment(value: 1, label: Text('已达成')),
                  ButtonSegment(value: 2, label: Text('全部')),
                ],
                selected: {_filterIndex},
                onSelectionChanged: (val) =>
                    setState(() => _filterIndex = val.first),
              ),
            ),
          ),
          Expanded(
            child: FutureBuilder<
                ({List<GoalOverviewItem> items, int archivedCount})>(
              key: ValueKey(globalRefresh),
              future: repository.loadOverview(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('目标加载失败'),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: () =>
                              ref.read(refreshProvider.notifier).state++,
                          icon: const Icon(Icons.refresh),
                          label: const Text('重试'),
                        ),
                      ],
                    ),
                  );
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final allWithProgress = snapshot.data!.items;
                if (allWithProgress.isEmpty) {
                  return ActionableEmptyState(
                    icon: Icons.flag_outlined,
                    title: '还没有目标',
                    message: '目标用于连接长期方向、项目、任务与习惯。',
                    actionLabel: '新建目标',
                    onAction: () => _openGoalForm(context, repository),
                  );
                }

                final totalGoals = allWithProgress.length;
                final completedGoals =
                    allWithProgress.where((i) => i.isCompleted).length;
                final activeGoals = totalGoals - completedGoals;
                final avgProgress = totalGoals == 0
                    ? 0
                    : ((allWithProgress.fold<double>(
                                0.0,
                                (acc, item) => acc + item.progress,
                              ) /
                            totalGoals) *
                        100)
                        .round();

                final goalList = allWithProgress.where((item) {
                  if (_filterIndex == 0) return !item.isCompleted;
                  if (_filterIndex == 1) return item.isCompleted;
                  return true;
                }).toList();

                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                  children: [
                    _buildGoalOverviewDashboard(
                      activeGoals: activeGoals,
                      completedGoals: completedGoals,
                      avgProgress: avgProgress,
                      achievedColor: achievedColor,
                      progressGreen: progressGreen,
                    ),
                    if (goalList.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 36),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _filterIndex == 1
                                  ? Icons.emoji_events_outlined
                                  : Icons.flag_outlined,
                              size: 48,
                              color: scheme.outlineVariant,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              _filterIndex == 1
                                  ? '还没有达成任何目标，继续加油！'
                                  : '暂无进行中的目标',
                              style: TextStyle(
                                fontSize: 13,
                                color: scheme.outline,
                              ),
                            ),
                            const SizedBox(height: 12),
                            FilledButton.tonal(
                              onPressed: () =>
                                  setState(() => _filterIndex = 2),
                              child: const Text('查看全部目标'),
                            ),
                          ],
                        ),
                      )
                    else
                      for (final item in goalList)
                        _GoalCard(
                          goal: item.goal,
                          progress: item.progress,
                          achievedColor: achievedColor,
                          onOpen: () async {
                            await Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) =>
                                    GoalDetailPage(goalId: item.goal.id),
                              ),
                            );
                            ref.read(refreshProvider.notifier).state++;
                          },
                          onEdit: () => _openGoalForm(
                            context,
                            repository,
                            current: item.goal,
                          ),
                          onArchive: () => _confirmArchive(
                            context,
                            repository,
                            item.goal,
                          ),
                          onDelete: () => _confirmDelete(
                            context,
                            repository,
                            item.goal,
                          ),
                        ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGoalOverviewDashboard({
    required int activeGoals,
    required int completedGoals,
    required int avgProgress,
    required Color achievedColor,
    required Color progressGreen,
  }) {
    final colorScheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: colorScheme.outlineVariant.withValues(alpha: 0.5),
            width: 0.8,
          ),
        ),
        child: Row(
          children: [
            _buildGoalStatItem(
              label: '进行中',
              count: '$activeGoals',
              color: colorScheme.primary,
              icon: Icons.flag_outlined,
              isSelected: _filterIndex == 0,
              onTap: () => setState(() => _filterIndex = 0),
            ),
            Container(
              width: 0.8,
              height: 28,
              color: colorScheme.outlineVariant.withValues(alpha: 0.5),
            ),
            _buildGoalStatItem(
              label: '已达成',
              count: '$completedGoals',
              color: achievedColor,
              icon: Icons.emoji_events_outlined,
              isSelected: _filterIndex == 1,
              onTap: () => setState(() => _filterIndex = 1),
            ),
            Container(
              width: 0.8,
              height: 28,
              color: colorScheme.outlineVariant.withValues(alpha: 0.5),
            ),
            _buildGoalStatItem(
              label: '平均进度',
              count: '$avgProgress%',
              color: progressGreen,
              icon: Icons.pie_chart_outline,
              isSelected: _filterIndex == 2,
              onTap: () => setState(() => _filterIndex = 2),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGoalStatItem({
    required String label,
    required String count,
    required Color color,
    required IconData icon,
    required bool isSelected,
    required VoidCallback? onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  count,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: color,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      icon,
                      size: 11,
                      color: isSelected ? scheme.primary : scheme.outline,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight:
                            isSelected ? FontWeight.w600 : FontWeight.normal,
                        color: isSelected ? scheme.primary : scheme.outline,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openGoalForm(
    BuildContext context,
    GoalRepository repository, {
    GoalEntry? current,
  }) async {
    final draft = await showGoalFormDialog(context, current: current);
    if (draft == null) return;
    if (current == null) {
      final goal = await repository.create(draft);
      ref.read(refreshProvider.notifier).state++;
      if (context.mounted) {
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => GoalDetailPage(goalId: goal.id)),
        );
        ref.read(refreshProvider.notifier).state++;
      }
    } else {
      await repository.update(current.id, draft);
      ref.read(refreshProvider.notifier).state++;
    }
  }

  Future<void> _confirmArchive(
    BuildContext context,
    GoalRepository repository,
    GoalEntry goal,
  ) async {
    final confirmed = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            title: const Text('归档目标？'),
            content: Text('将「${goal.name}」移入已归档目标，可随时在右上角恢复。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('归档'),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed) return;
    await repository.archive(goal.id);
    ref.read(refreshProvider.notifier).state++;
  }

  Future<void> _confirmDelete(
    BuildContext context,
    GoalRepository repository,
    GoalEntry goal,
  ) async {
    final scheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            title: const Text('删除目标？'),
            content: Text('确定删除「${goal.name}」吗？关联的任务与项目本体会被保留。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('取消'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: scheme.error,
                  foregroundColor: scheme.onError,
                ),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('删除'),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed) return;
    await repository.delete(goal.id);
    ref.read(refreshProvider.notifier).state++;
  }

  Future<void> _showArchivedGoals(
    BuildContext context,
    GoalRepository repository,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => SafeArea(
          child: FutureBuilder<List<GoalEntry>>(
            future: repository.list(includeArchived: true).then(
                  (all) =>
                      all.where((g) => g.status == GoalStatus.archived).toList(),
                ),
            builder: (sheetContext, snap) {
              final archived = snap.data ?? const <GoalEntry>[];
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                    child: Text(
                      '已归档目标 (${archived.length})',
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
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: Text('暂无已归档的目标')),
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
                            trailing: FilledButton.tonal(
                              child: const Text('恢复'),
                              onPressed: () async {
                                await repository.restore(item.id);
                                ref.read(refreshProvider.notifier).state++;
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
}

Future<GoalDraft?> showGoalFormDialog(
  BuildContext context, {
  GoalEntry? current,
}) {
  return showDialog<GoalDraft>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _GoalFormDialog(current: current),
  );
}

class _GoalFormDialog extends StatefulWidget {
  const _GoalFormDialog({this.current});
  final GoalEntry? current;

  @override
  State<_GoalFormDialog> createState() => _GoalFormDialogState();
}

class _GoalFormDialogState extends State<_GoalFormDialog> {
  late final TextEditingController _name;
  late final TextEditingController _description;
  late String _mode;
  DateTime? _targetDate;
  String? _error;

  @override
  void initState() {
    super.initState();
    final current = widget.current;
    _name = TextEditingController(text: current?.name ?? '');
    _description = TextEditingController(text: current?.description ?? '');
    _mode = current?.progressMode ?? GoalProgressMode.milestone;
    if (current?.targetAt != null) {
      _targetDate = DateTime.fromMillisecondsSinceEpoch(
        current!.targetAt!,
        isUtc: true,
      ).toLocal();
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _name.text.trim();
    if (trimmed.isEmpty) {
      setState(() => _error = '请输入目标名称');
      return;
    }
    final existing = widget.current;
    Navigator.pop(
      context,
      GoalDraft(
        name: trimmed,
        description: _description.text.trim().isEmpty
            ? null
            : _description.text.trim(),
        category: existing?.category ?? 'LIFE',
        color: existing?.color ?? '#8B79C6',
        status: existing?.status ?? GoalStatus.active,
        startAt: existing?.startAt == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(
                existing!.startAt!,
                isUtc: true,
              ).toLocal(),
        targetAt: _targetDate,
        progressMode: _mode,
        manualProgress: _mode == GoalProgressMode.manual
            ? (existing?.manualProgress ?? 0)
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.current != null;
    final theme = Theme.of(context);
    return KeyboardSafeFormDialog(
      title: Text(isEdit ? '编辑目标' : '创建目标'),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _name,
            autofocus: !isEdit,
            decoration: const InputDecoration(labelText: '目标名称 *'),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _description,
            decoration: const InputDecoration(labelText: '说明（可选）'),
            maxLines: 3,
          ),
          const SizedBox(height: 12),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.calendar_today_outlined),
            title: const Text('目标达成日期（可选）'),
            subtitle: Text(
              _targetDate == null
                  ? '未设置'
                  : DateFormat('yyyy-MM-dd').format(_targetDate!),
            ),
            trailing: _targetDate != null
                ? IconButton(
                    tooltip: '清除日期',
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () => setState(() => _targetDate = null),
                  )
                : null,
            onTap: () async {
              final now = DateTime.now();
              final initial = _targetDate ?? now.add(const Duration(days: 30));
              final firstDate = initial.isBefore(DateTime(2020))
                  ? initial
                  : DateTime(2020);
              final picked = await showDatePicker(
                context: context,
                initialDate: initial,
                firstDate: firstDate,
                lastDate: DateTime(2100),
              );
              if (picked != null) {
                setState(() => _targetDate = picked);
              }
            },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _mode,
            decoration: const InputDecoration(labelText: '进度方式'),
            items: const [
              DropdownMenuItem(
                value: GoalProgressMode.milestone,
                child: Text('按里程碑'),
              ),
              DropdownMenuItem(
                value: GoalProgressMode.task,
                child: Text('按关联任务'),
              ),
              DropdownMenuItem(
                value: GoalProgressMode.project,
                child: Text('按关联项目'),
              ),
              DropdownMenuItem(
                value: GoalProgressMode.manual,
                child: Text('手工进度'),
              ),
            ],
            onChanged: (value) => setState(() => _mode = value ?? _mode),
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
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(isEdit ? '保存' : '创建'),
        ),
      ],
    );
  }
}

class _GoalCard extends StatelessWidget {
  const _GoalCard({
    required this.goal,
    required this.progress,
    required this.achievedColor,
    required this.onOpen,
    required this.onEdit,
    required this.onArchive,
    required this.onDelete,
  });

  final GoalEntry goal;
  final double progress;
  final Color achievedColor;
  final VoidCallback onOpen;
  final VoidCallback onEdit;
  final VoidCallback onArchive;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final isDone = progress >= 1.0 || goal.status == GoalStatus.completed;
    final accent = isDone ? achievedColor : scheme.primary;

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isDone
              ? achievedColor.withValues(alpha: 0.42)
              : scheme.outlineVariant.withValues(alpha: 0.45),
          width: 0.9,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: isDark ? 0.2 : 0.14),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: isDone
                    ? Icon(Icons.emoji_events_rounded, color: accent, size: 22)
                    : FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '${(progress * 100).round()}%',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: accent,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            goal.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              height: 1.25,
                            ),
                          ),
                        ),
                        if (isDone) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: achievedColor.withValues(
                                alpha: isDark ? 0.22 : 0.16,
                              ),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              '已达成',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: achievedColor,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (goal.targetAt != null) ...[
                      const SizedBox(height: 5),
                      _buildCountdown(
                        context,
                        goal.targetAt!,
                        progress,
                        achievedColor,
                      ),
                    ],
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 5,
                        backgroundColor:
                            scheme.outlineVariant.withValues(alpha: 0.25),
                        color: accent,
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                tooltip: '目标操作',
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'edit', child: Text('编辑目标')),
                  const PopupMenuItem(value: 'archive', child: Text('归档目标')),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text('删除', style: TextStyle(color: scheme.error)),
                  ),
                ],
                onSelected: (action) {
                  switch (action) {
                    case 'edit':
                      onEdit();
                    case 'archive':
                      onArchive();
                    case 'delete':
                      onDelete();
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCountdown(
    BuildContext context,
    int targetAtMs,
    double progress,
    Color achievedColor,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final targetDate =
        DateTime.fromMillisecondsSinceEpoch(targetAtMs, isUtc: true).toLocal();
    final today = DateTime.now();
    final startOfToday = DateTime(today.year, today.month, today.day);
    final startOfTarget =
        DateTime(targetDate.year, targetDate.month, targetDate.day);
    final diffDays = startOfTarget.difference(startOfToday).inDays;

    final String countdownText;
    final Color countdownColor;
    if (progress >= 1.0) {
      countdownText = '已达成';
      countdownColor = achievedColor;
    } else if (diffDays < 0) {
      countdownText = '已逾期 ${-diffDays} 天';
      countdownColor = scheme.error;
    } else if (diffDays == 0) {
      countdownText = '今天截止';
      countdownColor =
          isDark ? const Color(0xFFFB923C) : const Color(0xFFEA580C);
    } else {
      countdownText = '倒计时 $diffDays 天';
      countdownColor = scheme.primary;
    }

    return Wrap(
      spacing: 4,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Icon(Icons.flag_circle_outlined, size: 13, color: scheme.outline),
        Text(
          '目标 ${DateFormat('yyyy-MM-dd').format(targetDate)}',
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.outline,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        Text(
          '· $countdownText',
          style: theme.textTheme.bodySmall?.copyWith(
            color: countdownColor,
            fontWeight: FontWeight.bold,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
