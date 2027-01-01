import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/goal/data/goal_repository.dart';
import 'package:lifehub/features/goal/presentation/goals_page.dart';
import 'package:lifehub/features/project/presentation/projects_page.dart';
import 'package:lifehub/features/relations/domain/related_entity.dart';
import 'package:lifehub/features/relations/presentation/entity_relations_panel.dart';
import 'package:lifehub/shared/ui/keyboard_safe_form_dialog.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class GoalDetailPage extends ConsumerWidget {
  const GoalDetailPage({super.key, required this.goalId});
  final String goalId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final globalRefresh = ref.watch(refreshProvider);
    final repository = GoalRepository(ref.read(databaseProvider));
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final achievedColor =
        isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706);

    return FutureBuilder<List<Object?>>(
      key: ValueKey('$goalId-$globalRefresh'),
      future: Future.wait<Object?>([
        repository.get(goalId),
        repository.milestones(goalId),
        repository.progress(goalId),
        repository.links(goalId),
      ]),
      builder: (context, snapshot) {
        if (snapshot.hasError ||
            (snapshot.connectionState == ConnectionState.done &&
                (!snapshot.hasData ||
                    (snapshot.data![0] as GoalEntry).deletedAt != null))) {
          return Scaffold(
            appBar: AppBar(title: Text(tr('目标详情'))),
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    snapshot.hasError ? tr('加载失败，记录可能不存在或已删除') : tr('记录不存在或已删除'),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => ref.read(refreshProvider.notifier).state++,
                    icon: const Icon(Icons.refresh),
                    label: Text(tr('重试')),
                  ),
                ],
              ),
            ),
          );
        }
        if (!snapshot.hasData) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(child: CircularProgressIndicator()),
          );
        }
        final goal = snapshot.data![0] as GoalEntry;
        final milestones = snapshot.data![1] as List<MilestoneEntry>;
        final progress = snapshot.data![2] as double;
        final allLinks = snapshot.data![3] as List<EntityLinkEntry>;
        final expectedType =
            goal.progressMode == GoalProgressMode.task ? 'TASK' : 'PROJECT';
        final links = allLinks
            .where((link) => link.targetType == expectedType)
            .toList();
        final isDone = progress >= 1.0 || goal.status == GoalStatus.completed;
        final accent = isDone ? achievedColor : scheme.primary;

        return Scaffold(
          appBar: AppBar(
            title: Text(goal.name),
            actions: [
              IconButton(
                tooltip: tr('编辑目标'),
                icon: const Icon(Icons.edit_outlined),
                onPressed: () async {
                  final draft = await showGoalFormDialog(context, current: goal);
                  if (draft == null) return;
                  await repository.update(goal.id, draft);
                  ref.read(refreshProvider.notifier).state++;
                },
              ),
              PopupMenuButton<String>(
                tooltip: tr('更多操作'),
                onSelected: (action) =>
                    _handleAction(context, ref, repository, goal, action),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: goal.status == GoalStatus.archived
                        ? 'restore'
                        : 'archive',
                    child: Text(
                      goal.status == GoalStatus.archived ? tr('恢复目标') : tr('归档目标'),
                    ),
                  ),
                  const PopupMenuDivider(),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text(tr('删除目标'), style: TextStyle(color: scheme.error)),
                  ),
                ],
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => switch (goal.progressMode) {
              GoalProgressMode.manual =>
                _setManualProgress(context, ref, repository, goal),
              GoalProgressMode.task =>
                _addLink(context, ref, repository, goal, 'TASK'),
              GoalProgressMode.project =>
                _addLink(context, ref, repository, goal, 'PROJECT'),
              _ => _openMilestoneDialog(context, ref, repository),
            },
            icon: Icon(
              goal.progressMode == GoalProgressMode.manual
                  ? Icons.tune
                  : Icons.add,
            ),
            label: Text(switch (goal.progressMode) {
              GoalProgressMode.manual => tr('调整进度'),
              GoalProgressMode.task => tr('关联任务'),
              GoalProgressMode.project => tr('关联项目'),
              _ => tr('里程碑'),
            }),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
            children: [
              Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(
                    color: accent.withValues(alpha: 0.35),
                    width: 0.9,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            tr('总体进度 · {0}', [_modeLabel(goal.progressMode)]),
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            '${(progress * 100).round()}%',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: accent,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(5),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 7,
                          color: accent,
                          backgroundColor:
                              scheme.outlineVariant.withValues(alpha: 0.25),
                        ),
                      ),
                      if (goal.targetAt != null) ...[
                        const SizedBox(height: 10),
                        _buildTargetRow(context, goal.targetAt!, isDone, achievedColor),
                      ],
                      if (goal.description?.isNotEmpty == true) ...[
                        const SizedBox(height: 12),
                        Text(
                          goal.description!,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                            height: 1.45,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              EntityRelationsPanel(
                entity: EntityReference(type: 'GOAL', id: goal.id),
              ),
              const SizedBox(height: 12),
              if (goal.progressMode == GoalProgressMode.milestone) ...[
                Text(
                  tr('里程碑 ({0}/{1})', [milestones.where((m) => m.completedAt != null).length, milestones.length]),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 8),
                if (milestones.isEmpty)
                  Card(
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                        color: scheme.outlineVariant.withValues(alpha: 0.45),
                      ),
                    ),
                    child: ListTile(title: Text(tr('还没有里程碑'))),
                  )
                else
                  ...milestones.map((milestone) {
                    final checked = milestone.completedAt != null;
                    return Card(
                      elevation: 0,
                      margin: const EdgeInsets.only(bottom: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(
                          color: scheme.outlineVariant.withValues(alpha: 0.45),
                          width: 0.8,
                        ),
                      ),
                      child: ListTile(
                        contentPadding: const EdgeInsets.only(left: 6, right: 4),
                        leading: Checkbox(
                          value: checked,
                          onChanged: (value) async {
                            HapticFeedback.lightImpact();
                            await repository.completeMilestone(
                              milestone.id,
                              completed: value == true,
                            );
                            ref.read(refreshProvider.notifier).state++;
                          },
                        ),
                        title: Text(
                          milestone.name,
                          style: checked
                              ? TextStyle(
                                  decoration: TextDecoration.lineThrough,
                                  color: scheme.outline,
                                )
                              : null,
                        ),
                        onTap: () => _openMilestoneDialog(
                          context,
                          ref,
                          repository,
                          current: milestone,
                        ),
                        trailing: PopupMenuButton<String>(
                          tooltip: tr('里程碑操作'),
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              value: 'edit',
                              child: Text(tr('编辑名称')),
                            ),
                            PopupMenuItem(
                              value: 'delete',
                              child: Text(
                                tr('删除'),
                                style: TextStyle(color: scheme.error),
                              ),
                            ),
                          ],
                          onSelected: (action) async {
                            if (action == 'edit') {
                              await _openMilestoneDialog(
                                context,
                                ref,
                                repository,
                                current: milestone,
                              );
                            } else {
                              await repository.deleteMilestone(milestone.id);
                              ref.read(refreshProvider.notifier).state++;
                            }
                          },
                        ),
                      ),
                    );
                  }),
              ] else if (goal.progressMode == GoalProgressMode.manual) ...[
                Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(
                      color: scheme.outlineVariant.withValues(alpha: 0.45),
                    ),
                  ),
                  child: ListTile(
                    leading: Icon(Icons.touch_app_outlined),
                    title: Text(tr('手工进度')),
                    subtitle: Text(tr('进度由你直接调整，不需要创建里程碑。')),
                  ),
                ),
              ] else ...[
                Text(
                  goal.progressMode == GoalProgressMode.task ? tr('关联任务') : tr('关联项目'),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                if (links.isEmpty)
                  Card(
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                        color: scheme.outlineVariant.withValues(alpha: 0.45),
                      ),
                    ),
                    child: ListTile(title: Text(tr('还没有关联对象'))),
                  )
                else
                  ...links.map(
                    (link) => Card(
                      elevation: 0,
                      margin: const EdgeInsets.only(bottom: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(
                          color: scheme.outlineVariant.withValues(alpha: 0.45),
                          width: 0.8,
                        ),
                      ),
                      child: FutureBuilder<({String title, ProjectEntry? project})>(
                        future: _linkDetail(ref, link),
                        builder: (context, value) {
                          final data = value.data;
                          return ListTile(
                            leading: Icon(
                              link.targetType == 'TASK'
                                  ? Icons.task_alt_outlined
                                  : Icons.folder_outlined,
                            ),
                            title: Text(data?.title ?? tr('加载中…')),
                            onTap: data?.project == null
                                ? null
                                : () async {
                                    await Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => ProjectDetailPage(
                                          project: data!.project!,
                                        ),
                                      ),
                                    );
                                    ref.read(refreshProvider.notifier).state++;
                                  },
                            trailing: IconButton(
                              tooltip: tr('取消关联'),
                              icon: const Icon(Icons.link_off),
                              onPressed: () async {
                                await repository.unlink(
                                  goal.id,
                                  link.targetType,
                                  link.targetId,
                                );
                                ref.read(refreshProvider.notifier).state++;
                              },
                            ),
                          );
                        },
                      ),
                    ),
                  ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildTargetRow(
    BuildContext context,
    int targetAtMs,
    bool isDone,
    Color achievedColor,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final targetDate =
        DateTime.fromMillisecondsSinceEpoch(targetAtMs, isUtc: true).toLocal();
    final now = DateTime.now();
    final diffDays = DateTime(targetDate.year, targetDate.month, targetDate.day)
        .difference(DateTime(now.year, now.month, now.day))
        .inDays;
    final statusText = isDone
        ? tr('已达成')
        : diffDays < 0
            ? tr('已逾期 {0} 天', [-diffDays])
            : diffDays == 0
                ? tr('今天截止')
                : tr('剩余 {0} 天', [diffDays]);
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Icon(Icons.event_outlined, size: 15, color: scheme.outline),
        Text(
          tr('目标日期：{0}', [DateFormat('yyyy-MM-dd').format(targetDate)]),
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        Text(
          '· $statusText',
          style: theme.textTheme.bodySmall?.copyWith(
            fontWeight: FontWeight.bold,
            color: isDone
                ? achievedColor
                : (diffDays < 0 ? scheme.error : scheme.primary),
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  Future<void> _handleAction(
    BuildContext context,
    WidgetRef ref,
    GoalRepository repository,
    GoalEntry goal,
    String action,
  ) async {
    if (action == 'archive') {
      await repository.archive(goal.id);
      ref.read(refreshProvider.notifier).state++;
      if (context.mounted) Navigator.pop(context);
      return;
    }
    if (action == 'restore') {
      await repository.restore(goal.id);
      ref.read(refreshProvider.notifier).state++;
      return;
    }
    final scheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            title: Text(tr('删除目标？')),
            content: Text(tr('确定删除「{0}」吗？关联的任务与项目本体会被保留。', [goal.name])),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(tr('取消')),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: scheme.error,
                  foregroundColor: scheme.onError,
                ),
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(tr('删除')),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed) return;
    await repository.delete(goal.id);
    ref.read(refreshProvider.notifier).state++;
    if (context.mounted) Navigator.pop(context);
  }

  Future<void> _setManualProgress(
    BuildContext context,
    WidgetRef ref,
    GoalRepository repository,
    GoalEntry goal,
  ) async {
    var value = (goal.manualProgress ?? 0).clamp(0.0, 1.0);
    final changed = await showDialog<double>(
      context: context,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: Text(tr('调整手工进度')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${(value * 100).round()}%',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
              ),
              Slider(
                value: value,
                divisions: 100,
                onChanged: (next) => setLocal(() => value = next),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('取消')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, value),
              child: Text(tr('保存')),
            ),
          ],
        ),
      ),
    );
    if (changed == null) return;
    await repository.updateManualProgress(goal.id, changed);
    ref.read(refreshProvider.notifier).state++;
  }

  Future<void> _addLink(
    BuildContext context,
    WidgetRef ref,
    GoalRepository repository,
    GoalEntry goal,
    String targetType,
  ) async {
    final database = ref.read(databaseProvider);
    final existing = (await repository.links(goal.id))
        .where((link) => link.targetType == targetType)
        .map((link) => link.targetId)
        .toSet();
    final candidates = targetType == 'TASK'
        ? (await (database.select(database.tasks)
                  ..where((row) => row.deletedAt.isNull()))
                .get())
            .where((row) => !existing.contains(row.id))
            .map((row) => (row.id, row.title))
            .toList()
        : (await (database.select(database.projects)
                  ..where((row) => row.deletedAt.isNull()))
                .get())
            .where((row) => !existing.contains(row.id))
            .map((row) => (row.id, row.name))
            .toList();
    if (!context.mounted) return;
    final selected = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(targetType == 'TASK' ? tr('选择任务') : tr('选择项目')),
              trailing: IconButton(
                tooltip: tr('关闭'),
                onPressed: () => Navigator.pop(sheetContext),
                icon: const Icon(Icons.close),
              ),
            ),
            if (candidates.isEmpty)
              Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, 24),
                child: Text(tr('没有可关联的对象')),
              )
            else
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final candidate in candidates)
                      ListTile(
                        title: Text(candidate.$2),
                        onTap: () => Navigator.pop(sheetContext, candidate.$1),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
    if (selected == null) return;
    await repository.link(goal.id, targetType, selected);
    ref.read(refreshProvider.notifier).state++;
  }

  Future<({String title, ProjectEntry? project})> _linkDetail(
    WidgetRef ref,
    EntityLinkEntry link,
  ) async {
    final database = ref.read(databaseProvider);
    if (link.targetType == 'TASK') {
      final row = await (database.select(database.tasks)
            ..where((value) => value.id.equals(link.targetId)))
          .getSingleOrNull();
      return (title: row?.title ?? tr('任务已不存在'), project: null);
    }
    final row = await (database.select(database.projects)
          ..where((value) => value.id.equals(link.targetId)))
        .getSingleOrNull();
    return (title: row?.name ?? tr('项目已不存在'), project: row);
  }

  Future<void> _openMilestoneDialog(
    BuildContext context,
    WidgetRef ref,
    GoalRepository repository, {
    MilestoneEntry? current,
  }) async {
    final value = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _MilestoneDialog(initialName: current?.name),
    );
    if (value == null || value.trim().isEmpty) return;
    if (current == null) {
      await repository.addMilestone(goalId, value);
    } else {
      await repository.updateMilestone(current.id, value);
    }
    ref.read(refreshProvider.notifier).state++;
  }
}

class _MilestoneDialog extends StatefulWidget {
  const _MilestoneDialog({this.initialName});
  final String? initialName;

  @override
  State<_MilestoneDialog> createState() => _MilestoneDialogState();
}

class _MilestoneDialogState extends State<_MilestoneDialog> {
  late final TextEditingController _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName ?? '');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _controller.text.trim();
    if (trimmed.isEmpty) {
      setState(() => _error = tr('请输入里程碑名称'));
      return;
    }
    Navigator.pop(context, trimmed);
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.initialName != null;
    return KeyboardSafeFormDialog(
      title: Text(isEdit ? tr('编辑里程碑') : tr('添加里程碑')),
      body: TextField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(
          labelText: tr('里程碑名称 *'),
          errorText: _error,
        ),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('取消')),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(isEdit ? tr('保存') : tr('添加')),
        ),
      ],
    );
  }
}

String _modeLabel(String mode) => switch (mode) {
      GoalProgressMode.manual => tr('手工进度'),
      GoalProgressMode.task => tr('按关联任务'),
      GoalProgressMode.project => tr('按关联项目'),
      _ => tr('按里程碑'),
    };
