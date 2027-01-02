import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/notifications/notification_actions.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/focus/data/focus_repository.dart';
import 'package:lifehub/features/focus/presentation/focus_page.dart';
import 'package:lifehub/features/relations/domain/related_entity.dart';
import 'package:lifehub/features/relations/presentation/relation_center_page.dart';
import 'package:lifehub/features/task/data/task_repository.dart';
import 'package:lifehub/features/task/presentation/task_form_dialog.dart';
import 'package:lifehub/shared/ui/actionable_empty_state.dart';
import 'package:lifehub/l10n/app_localizations.dart';

enum _TaskSortMode {
  manual('默认顺序'),
  dueSoon('按截止时间'),
  priorityHigh('按优先级');

  const _TaskSortMode(this._label);
  String get label => tr(_label);
  final String _label;
}

enum _TaskQuickFocus {
  all('全部'),
  today('今日'),
  overdue('逾期'),
  highPriority('高优');

  const _TaskQuickFocus(this._label);
  String get label => tr(_label);
  final String _label;
}

class TasksPage extends ConsumerStatefulWidget {
  const TasksPage({super.key, this.projectId, this.title = '任务'});
  final String? projectId;
  final String title;

  @override
  ConsumerState<TasksPage> createState() => _TasksPageState();
}

class _TasksPageState extends ConsumerState<TasksPage> {
  String? categoryFilter;
  int? priorityFilter;
  DateTimeRange? dueRangeFilter;
  bool _searching = false;
  final _searchController = TextEditingController();
  _TaskSortMode _sortMode = _TaskSortMode.manual;
  _TaskQuickFocus _quickFocus = _TaskQuickFocus.all;
  bool _completedExpanded = true;
  final selectedIds = <String>{};

  bool get selecting => selectedIds.isNotEmpty;
  bool get _hasActiveFilters =>
      categoryFilter != null ||
      priorityFilter != null ||
      dueRangeFilter != null ||
      _quickFocus != _TaskQuickFocus.all ||
      _searchController.text.trim().isNotEmpty;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _clearFilters() {
    setState(() {
      categoryFilter = null;
      priorityFilter = null;
      dueRangeFilter = null;
      _quickFocus = _TaskQuickFocus.all;
      _searchController.clear();
      _searching = false;
    });
  }

  bool _isDueToday(TaskEntry task, DateTime todayStart) {
    if (task.status == TaskStatus.done || task.dueAt == null) return false;
    final due = DateTime.fromMillisecondsSinceEpoch(task.dueAt!).toLocal();
    return due.year == todayStart.year &&
        due.month == todayStart.month &&
        due.day == todayStart.day;
  }

  bool _isHighPriority(TaskEntry task) =>
      task.status != TaskStatus.done &&
      (task.priority == 1 || task.priority == 2);

  @override
  Widget build(BuildContext context) {
    ref.watch(refreshProvider);
    final repository = TaskRepository(ref.read(databaseProvider));
    final queryText = _searchController.text.trim().toLowerCase();

    return FutureBuilder<List<TaskEntry>>(
      future: repository.list(
        projectId: widget.projectId,
        category: categoryFilter,
        priority: priorityFilter,
        dueFrom: dueRangeFilter?.start,
        dueBefore: dueRangeFilter?.end.add(const Duration(days: 1)),
      ),
      builder: (context, snapshot) {
        final rawTasks = snapshot.data ?? const <TaskEntry>[];
        final nowForFilter = DateTime.now();
        final todayStartForFilter = DateTime(
          nowForFilter.year,
          nowForFilter.month,
          nowForFilter.day,
        );
        final searchedTasks = queryText.isEmpty
            ? rawTasks
            : rawTasks.where((task) {
                final titleMatch = task.title.toLowerCase().contains(queryText);
                final descMatch =
                    task.description?.toLowerCase().contains(queryText) ??
                    false;
                return titleMatch || descMatch;
              }).toList();
        final quickTodayCount = searchedTasks
            .where((t) => _isDueToday(t, todayStartForFilter))
            .length;
        final quickOverdueCount = searchedTasks
            .where((t) => _isDateOverdue(t, todayStartForFilter))
            .length;
        final quickHighCount = searchedTasks.where(_isHighPriority).length;
        final visibleTasks = switch (_quickFocus) {
          _TaskQuickFocus.all => searchedTasks,
          _TaskQuickFocus.today => searchedTasks
              .where((t) => _isDueToday(t, todayStartForFilter))
              .toList(),
          _TaskQuickFocus.overdue => searchedTasks
              .where((t) => _isDateOverdue(t, todayStartForFilter))
              .toList(),
          _TaskQuickFocus.highPriority =>
            searchedTasks.where(_isHighPriority).toList(),
        };
        final isAllSelected =
            visibleTasks.isNotEmpty &&
            visibleTasks.every((task) => selectedIds.contains(task.id));

        return Scaffold(
          appBar: AppBar(
            leading: selecting
                ? IconButton(
                    tooltip: tr('退出多选'),
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(selectedIds.clear),
                  )
                : null,
            title: Text(
              selecting ? tr('已选择 {0} 项', [selectedIds.length]) : widget.title,
            ),
            actions: selecting
                ? [
                    IconButton(
                      tooltip: isAllSelected ? tr('取消全选') : tr('全选'),
                      icon: Icon(
                        isAllSelected ? Icons.deselect : Icons.select_all,
                      ),
                      onPressed: () {
                        setState(() {
                          if (isAllSelected) {
                            selectedIds.clear();
                          } else {
                            selectedIds.addAll(visibleTasks.map((t) => t.id));
                          }
                        });
                      },
                    ),
                    IconButton(
                      tooltip: tr('删除所选任务'),
                      color: Theme.of(context).colorScheme.error,
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () =>
                          _deleteSelected(context, ref, repository),
                    ),
                    IconButton(
                      tooltip: tr('归档所选任务'),
                      icon: const Icon(Icons.archive_outlined),
                      onPressed: () =>
                          _archiveSelected(context, ref, repository),
                    ),
                  ]
                : [
                    IconButton(
                      tooltip: _searching ? tr('关闭搜索') : tr('搜索任务'),
                      icon: Icon(_searching ? Icons.search_off : Icons.search),
                      onPressed: () {
                        setState(() {
                          _searching = !_searching;
                          if (!_searching) _searchController.clear();
                        });
                      },
                    ),
                    PopupMenuButton<_TaskSortMode>(
                      tooltip: tr('排序方式'),
                      icon: const Icon(Icons.sort_rounded),
                      initialValue: _sortMode,
                      onSelected: (mode) => setState(() => _sortMode = mode),
                      itemBuilder: (_) => _TaskSortMode.values
                          .map(
                            (mode) => PopupMenuItem<_TaskSortMode>(
                              value: mode,
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 22,
                                    child: mode == _sortMode
                                        ? Icon(
                                            Icons.check,
                                            size: 18,
                                            color: Theme.of(
                                              context,
                                            ).colorScheme.primary,
                                          )
                                        : null,
                                  ),
                                  Text(mode.label),
                                ],
                              ),
                            ),
                          )
                          .toList(),
                    ),
                    IconButton(
                      tooltip: tr('筛选任务'),
                      icon: Badge(
                        isLabelVisible:
                            categoryFilter != null ||
                            priorityFilter != null ||
                            dueRangeFilter != null,
                        child: const Icon(Icons.filter_list),
                      ),
                      onPressed: () => _showFilters(context),
                    ),
                  ],
          ),
          floatingActionButton: FloatingActionButton(
            heroTag: 'task_page_add_${widget.projectId}',
            onPressed: () => _editTask(context, ref, repository),
            child: const Icon(Icons.add),
          ),
          body: Builder(
            builder: (context) {
              if (snapshot.hasError) {
                return Center(child: Text(tr('任务加载失败')));
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }

              final now = DateTime.now();
              final todayStart = DateTime(now.year, now.month, now.day);
              final overdueIds = visibleTasks
                  .where((t) => _isDateOverdue(t, todayStart))
                  .map((task) => task.id)
                  .toList();
              final overdueCount = overdueIds.length;

              final partitioned = _partitionAndBuildRows(
                visibleTasks,
                _sortMode,
              );
              final activeRows = partitioned.active;
              final completedRows = partitioned.completed;

              final listItems = <_TaskListEntry>[
                for (var i = 0; i < activeRows.length; i++)
                  _TaskListEntry.row(
                    row: activeRows[i],
                    lastInGroup:
                        i == activeRows.length - 1 ||
                        activeRows[i + 1].depth == 0,
                  ),
                if (completedRows.isNotEmpty)
                  _TaskListEntry.completedHeader(completedRows.length),
                if (completedRows.isNotEmpty && _completedExpanded)
                  for (var i = 0; i < completedRows.length; i++)
                    _TaskListEntry.row(
                      row: completedRows[i],
                      lastInGroup:
                          i == completedRows.length - 1 ||
                          completedRows[i + 1].depth == 0,
                    ),
              ];

              return Column(
                children: [
                  if (_searching)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 6, 14, 4),
                      child: SearchBar(
                        controller: _searchController,
                        hintText: tr('搜索任务标题或备注...'),
                        leading: const Icon(Icons.search, size: 20),
                        trailing: [
                          if (_searchController.text.isNotEmpty)
                            IconButton(
                              tooltip: tr('清空搜索'),
                              icon: const Icon(Icons.clear, size: 18),
                              onPressed: () =>
                                  setState(() => _searchController.clear()),
                            ),
                        ],
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  if (searchedTasks.isNotEmpty)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
                        child: Row(
                          children: [
                            for (final mode in _TaskQuickFocus.values) ...[
                              ChoiceChip(
                                showCheckmark: false,
                                visualDensity: VisualDensity.compact,
                                label: Text(switch (mode) {
                                  _TaskQuickFocus.all =>
                                    tr('全部 {0}', [searchedTasks.length]),
                                  _TaskQuickFocus.today => quickTodayCount > 0
                                      ? tr('今日 {0}', [quickTodayCount])
                                      : tr('今日'),
                                  _TaskQuickFocus.overdue =>
                                    quickOverdueCount > 0
                                        ? tr('逾期 {0}', [quickOverdueCount])
                                        : tr('逾期'),
                                  _TaskQuickFocus.highPriority =>
                                    quickHighCount > 0
                                        ? tr('高优 {0}', [quickHighCount])
                                        : tr('高优'),
                                }),
                                selected: _quickFocus == mode,
                                onSelected: (_) =>
                                    setState(() => _quickFocus = mode),
                              ),
                              const SizedBox(width: 8),
                            ],
                          ],
                        ),
                      ),
                    ),
                  if (categoryFilter != null ||
                      priorityFilter != null ||
                      dueRangeFilter != null)
                    _ActiveFilterBar(
                      category: categoryFilter,
                      priority: priorityFilter,
                      dueRange: dueRangeFilter,
                      onClearCategory: () =>
                          setState(() => categoryFilter = null),
                      onClearPriority: () =>
                          setState(() => priorityFilter = null),
                      onClearDueRange: () =>
                          setState(() => dueRangeFilter = null),
                      onClearAll: _clearFilters,
                    ),
                  if (visibleTasks.isEmpty)
                    Expanded(
                      child: _hasActiveFilters
                          ? ActionableEmptyState(
                              icon: Icons.filter_alt_off_outlined,
                              title: tr('没有符合条件的任务'),
                              message: tr('试试调整筛选条件或搜索关键词。'),
                              actionLabel: tr('清空筛选'),
                              onAction: _clearFilters,
                            )
                          : ActionableEmptyState(
                              icon: Icons.task_alt,
                              title: tr('还没有任务'),
                              message: tr('任务适合需要主动完成的事情；设置日期和时间段后，会在首页按时间展示。'),
                              actionLabel: tr('创建第一个任务'),
                              onAction: () =>
                                  _editTask(context, ref, repository),
                            ),
                    )
                  else ...[
                    if (overdueCount > 0)
                      Container(
                        margin: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: Theme.of(
                            context,
                          ).colorScheme.errorContainer.withValues(alpha: 0.75),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.warning_amber_rounded,
                              color: Theme.of(context).colorScheme.error,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                tr('{0} 项任务已逾期', [overdueCount]),
                                style: TextStyle(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onErrorContainer,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            FilledButton.tonal(
                              style: FilledButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                              ),
                              onPressed: () async {
                                final count = await repository
                                    .postponeOverdueTasks(
                                      DateTime.now(),
                                      taskIds: overdueIds,
                                    );
                                ref.read(refreshProvider.notifier).state++;
                                await refreshReminders(ref);
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(tr('已将 {0} 项逾期任务顺延到今天', [count])),
                                    ),
                                  );
                                }
                              },
                              child: Text(tr('一键顺延到今天')),
                            ),
                          ],
                        ),
                      ),
                    Expanded(
                      child: ListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 6, 12, 96),
                        itemCount: listItems.length,
                        itemBuilder: (context, index) {
                          final entry = listItems[index];
                          if (entry.isCompletedHeader) {
                            return _CompletedSectionHeader(
                              count: entry.completedCount!,
                              expanded: _completedExpanded,
                              onTap: () => setState(
                                () => _completedExpanded = !_completedExpanded,
                              ),
                            );
                          }

                          final row = entry.row!;
                          final task = row.task;
                          final done = task.status == TaskStatus.done;
                          final lastInGroup = entry.lastInGroup;
                          final borderRadius = BorderRadius.vertical(
                            top: row.depth == 0
                                ? const Radius.circular(16)
                                : Radius.zero,
                            bottom: lastInGroup
                                ? const Radius.circular(16)
                                : Radius.zero,
                          );
                          return _SwipeableTaskCard(
                            key: ValueKey(task.id),
                            borderRadius: borderRadius,
                            padding: EdgeInsets.fromLTRB(
                              4,
                              row.depth == 0 ? 4 : 0,
                              4,
                              lastInGroup ? 4 : 0,
                            ),
                            enabled: !selecting,
                            isDone: done,
                            onComplete: () async {
                              await repository.setStatus(
                                task.id,
                                done ? TaskStatus.todo : TaskStatus.done,
                              );
                              ref.read(refreshProvider.notifier).state++;
                              await refreshReminders(ref);
                            },
                            onPostpone: () async {
                              final newDue = _tomorrowDueFor(task, now);
                              await repository.postponeTask(task.id, newDue);
                              ref.read(refreshProvider.notifier).state++;
                              await refreshReminders(ref);
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(tr('已顺延到明天'))),
                                );
                              }
                            },
                            child: _TaskListItem(
                              task: task,
                              depth: row.depth,
                              isFirstInGroup: row.depth == 0,
                              borderRadius: borderRadius,
                              selecting: selecting,
                              selected: selectedIds.contains(task.id),
                              todayStart: todayStart,
                              now: now,
                              onLongPress: () => _toggleSelection(task.id),
                              onTap: () => selecting
                                  ? _toggleSelection(task.id)
                                  : _editTask(
                                      context,
                                      ref,
                                      repository,
                                      current: task,
                                    ),
                              onOptions: () => _showTaskOptionsSheet(
                                context,
                                ref,
                                repository,
                                task,
                                row.depth,
                              ),
                              onToggle: (value) async {
                                if (selecting) {
                                  _toggleSelection(task.id);
                                  return;
                                }
                                await repository.setStatus(
                                  task.id,
                                  value == true
                                      ? TaskStatus.done
                                      : TaskStatus.todo,
                                );
                                ref.read(refreshProvider.notifier).state++;
                                await refreshReminders(ref);
                              },
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        );
      },
    );
  }

  DateTime _tomorrowDueFor(TaskEntry task, DateTime now) {
    final tomorrow = DateTime(
      now.year,
      now.month,
      now.day,
    ).add(const Duration(days: 1));
    final currentDue = task.dueAt == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(
            task.dueAt!,
            isUtc: true,
          ).toLocal();
    return currentDue == null
        ? DateTime(tomorrow.year, tomorrow.month, tomorrow.day, 23, 59)
        : DateTime(
            tomorrow.year,
            tomorrow.month,
            tomorrow.day,
            currentDue.hour,
            currentDue.minute,
          );
  }

  void _showTaskOptionsSheet(
    BuildContext context,
    WidgetRef ref,
    TaskRepository repository,
    TaskEntry task,
    int depth,
  ) {
    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              margin: const EdgeInsets.only(top: 10, bottom: 4),
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Row(
                children: [
                  _priorityBadge(context, task.priority),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      task.title,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: Text(tr('修改任务')),
              onTap: () {
                Navigator.pop(sheetContext);
                _editTask(context, ref, repository, current: task);
              },
            ),
            if (depth < 4)
              ListTile(
                leading: const Icon(Icons.add_task_outlined),
                title: Text(tr('添加子任务')),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _editTask(context, ref, repository, parentTaskId: task.id);
                },
              ),
            if (task.status != TaskStatus.done)
              ListTile(
                leading: const Icon(Icons.timer_outlined),
                title: Text(tr('开始专注 (25 分钟)')),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  final focusRepo = FocusRepository(ref.read(databaseProvider));
                  final existingActive = await focusRepo.active();
                  if (existingActive == null) {
                    await focusRepo.start(
                      FocusDraft(
                        plannedMinutes: 25,
                        entityType: 'TASK',
                        entityId: task.id,
                      ),
                    );
                    ref.read(refreshProvider.notifier).state++;
                  } else if (context.mounted) {
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(
                          content: Text(tr('已有进行中的专注，已为你跳转至当前计时')),
                        ),
                      );
                  }
                  if (context.mounted) {
                    await Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const FocusPage()),
                    );
                  }
                },
              ),
            ListTile(
              leading: const Icon(Icons.schedule_send_outlined),
              title: Text(tr('顺延到明天')),
              onTap: () async {
                Navigator.pop(sheetContext);
                final newDue = _tomorrowDueFor(task, DateTime.now());
                await repository.postponeTask(task.id, newDue);
                ref.read(refreshProvider.notifier).state++;
                await refreshReminders(ref);
                if (context.mounted) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text(tr('已顺延到明天'))));
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.hub_outlined),
              title: Text(tr('关联关系')),
              onTap: () {
                Navigator.pop(sheetContext);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => RelationCenterPage(
                      initialEntity: EntityReference(type: 'TASK', id: task.id),
                    ),
                  ),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.archive_outlined),
              title: Text(tr('归档任务')),
              onTap: () async {
                Navigator.pop(sheetContext);
                await repository.archive(task.id);
                ref.read(refreshProvider.notifier).state++;
                await refreshReminders(ref);
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: Colors.red),
              title: Text(tr('删除任务'), style: TextStyle(color: Colors.red)),
              onTap: () async {
                Navigator.pop(sheetContext);
                if (await _confirmDelete(context, task.title)) {
                  await repository.delete(task.id);
                  ref.read(refreshProvider.notifier).state++;
                  await refreshReminders(ref);
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  void _toggleSelection(String id) {
    setState(() {
      selectedIds.contains(id) ? selectedIds.remove(id) : selectedIds.add(id);
    });
  }

  Future<void> _archiveSelected(
    BuildContext context,
    WidgetRef ref,
    TaskRepository repository,
  ) async {
    final count = selectedIds.length;
    final confirmed =
        await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            title: Text(tr('归档 {0} 个任务？', [count])),
            content: Text(tr('子任务会按原有规则提升层级，归档内容可在归档中恢复。')),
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
    if (!confirmed) return;
    await repository.archiveMany(selectedIds);
    if (!mounted) return;
    setState(selectedIds.clear);
    ref.read(refreshProvider.notifier).state++;
    await refreshReminders(ref);
  }

  Future<void> _deleteSelected(
    BuildContext context,
    WidgetRef ref,
    TaskRepository repository,
  ) async {
    final count = selectedIds.length;
    final confirmed =
        await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            title: Text(tr('删除 {0} 个任务？', [count])),
            content: Text(tr('删除后不会出现在任务、搜索或归档中；未选择的子任务会自动提升层级。')),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr('取消')),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.error,
                ),
                onPressed: () => Navigator.pop(context, true),
                child: Text(tr('删除')),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed) return;
    await repository.deleteMany(selectedIds);
    if (!mounted) return;
    setState(selectedIds.clear);
    ref.read(refreshProvider.notifier).state++;
    await refreshReminders(ref);
  }

  Future<void> _editTask(
    BuildContext context,
    WidgetRef ref,
    TaskRepository repository, {
    TaskEntry? current,
    String? parentTaskId,
  }) async {
    final draft = await showTaskFormDialog(
      context,
      current: current,
      projectId: widget.projectId,
      parentTaskId: parentTaskId,
    );
    if (draft == null) return;
    if (current == null) {
      await repository.create(draft);
    } else {
      await repository.update(current.id, draft);
    }
    if (!mounted) return;
    ref.read(refreshProvider.notifier).state++;
    await refreshReminders(ref);
  }

  Future<void> _showFilters(BuildContext context) async {
    var category = categoryFilter;
    var priority = priorityFilter;
    var dueRange = dueRangeFilter;

    final catOptions = <(String?, String, IconData?)>[
      (null, tr('全部分类'), null),
      (TaskCategory.study, tr('学习'), Icons.school_outlined),
      (TaskCategory.work, tr('工作'), Icons.work_outline),
      (TaskCategory.life, tr('生活'), Icons.eco_outlined),
      (TaskCategory.outdoor, tr('户外'), Icons.landscape_outlined),
    ];

    final priorityOptions = <(int?, String)>[
      (null, tr('全部')),
      (1, tr('P1 紧急')),
      (2, tr('P2 重要')),
      (3, tr('P3 普通')),
      (0, tr('P4 低优')),
    ];

    final applied = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Text(
                    tr('筛选任务'),
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  tr('分类'),
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: catOptions.map((opt) {
                    final selected = category == opt.$1;
                    return ChoiceChip(
                      label: Text(opt.$2),
                      avatar: opt.$3 == null ? null : Icon(opt.$3, size: 15),
                      showCheckmark: false,
                      selected: selected,
                      onSelected: (val) {
                        if (val) setSheetState(() => category = opt.$1);
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                Text(
                  tr('优先级'),
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: priorityOptions.map((opt) {
                    final selected = priority == opt.$1;
                    return ChoiceChip(
                      label: Text(opt.$2),
                      showCheckmark: false,
                      selected: selected,
                      onSelected: (val) {
                        if (val) setSheetState(() => priority = opt.$1);
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                Text(
                  tr('截止日期范围'),
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                InkWell(
                  onTap: () async {
                    final selected = await showDateRangePicker(
                      context: context,
                      initialDateRange: dueRange,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2100),
                    );
                    if (selected != null) {
                      setSheetState(() => dueRange = selected);
                    }
                  },
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: Theme.of(
                          context,
                        ).colorScheme.outlineVariant.withValues(alpha: 0.6),
                      ),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.calendar_today_outlined,
                          size: 18,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            dueRange == null
                                ? tr('全部日期范围')
                                : tr('{0}-{1}-{2} 至 {3}-{4}-{5}', [dueRange!.start.year, dueRange!.start.month, dueRange!.start.day, dueRange!.end.year, dueRange!.end.month, dueRange!.end.day]),
                            style: TextStyle(
                              fontSize: 13,
                              color: dueRange == null
                                  ? Theme.of(context).colorScheme.outline
                                  : null,
                              fontWeight: dueRange == null
                                  ? FontWeight.normal
                                  : FontWeight.bold,
                            ),
                          ),
                        ),
                        if (dueRange != null)
                          GestureDetector(
                            onTap: () => setSheetState(() => dueRange = null),
                            child: const Icon(Icons.close, size: 18),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    TextButton(
                      onPressed: () {
                        category = null;
                        priority = null;
                        dueRange = null;
                        Navigator.pop(context, true);
                      },
                      child: Text(tr('重置条件')),
                    ),
                    const Spacer(),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 10,
                        ),
                      ),
                      onPressed: () => Navigator.pop(context, true),
                      child: Text(tr('应用筛选')),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (applied == true && mounted) {
      setState(() {
        categoryFilter = category;
        priorityFilter = priority;
        dueRangeFilter = dueRange;
      });
    }
  }
}

class _ActiveFilterBar extends StatelessWidget {
  const _ActiveFilterBar({
    required this.category,
    required this.priority,
    required this.dueRange,
    required this.onClearCategory,
    required this.onClearPriority,
    required this.onClearDueRange,
    required this.onClearAll,
  });

  final String? category;
  final int? priority;
  final DateTimeRange? dueRange;
  final VoidCallback onClearCategory;
  final VoidCallback onClearPriority;
  final VoidCallback onClearDueRange;
  final VoidCallback onClearAll;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
        children: [
          if (category != null)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: InputChip(
                visualDensity: VisualDensity.compact,
                label: Text(tr('分类：{0}', [_taskCategoryLabel(category!)])),
                onDeleted: onClearCategory,
              ),
            ),
          if (priority != null)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: InputChip(
                visualDensity: VisualDensity.compact,
                label: Text(tr('优先级：{0}', [_priorityLabel(priority!)])),
                onDeleted: onClearPriority,
              ),
            ),
          if (dueRange != null)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: InputChip(
                visualDensity: VisualDensity.compact,
                label: Text(
                  '${dueRange!.start.month}/${dueRange!.start.day}–${dueRange!.end.month}/${dueRange!.end.day}',
                ),
                onDeleted: onClearDueRange,
              ),
            ),
          TextButton(
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            onPressed: onClearAll,
            child: Text(tr('清空')),
          ),
        ],
      ),
    );
  }
}

class _CompletedSectionHeader extends StatelessWidget {
  const _CompletedSectionHeader({
    required this.count,
    required this.expanded,
    required this.onTap,
  });

  final int count;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 12, 6, 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          child: Row(
            children: [
              Icon(
                expanded ? Icons.expand_more : Icons.chevron_right,
                size: 18,
                color: colors.outline,
              ),
              const SizedBox(width: 4),
              Text(
                tr('已完成 ({0})', [count]),
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: colors.outline,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TaskListEntry {
  const _TaskListEntry.row({required this.row, required this.lastInGroup})
    : completedCount = null;

  const _TaskListEntry.completedHeader(this.completedCount)
    : row = null,
      lastInGroup = false;

  final _TaskRow? row;
  final bool lastInGroup;
  final int? completedCount;

  bool get isCompletedHeader => completedCount != null;
}

class _TaskListItem extends StatefulWidget {
  const _TaskListItem({
    required this.task,
    required this.depth,
    required this.isFirstInGroup,
    required this.borderRadius,
    required this.selecting,
    required this.selected,
    required this.todayStart,
    required this.now,
    required this.onTap,
    required this.onLongPress,
    required this.onOptions,
    required this.onToggle,
  });

  final TaskEntry task;
  final int depth;
  final bool isFirstInGroup;
  final BorderRadius borderRadius;
  final bool selecting;
  final bool selected;
  final DateTime todayStart;
  final DateTime now;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onOptions;
  final ValueChanged<bool?> onToggle;

  @override
  State<_TaskListItem> createState() => _TaskListItemState();
}

class _TaskListItemState extends State<_TaskListItem> {
  bool titleExpanded = false;

  @override
  void didUpdateWidget(covariant _TaskListItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.task.title != widget.task.title) titleExpanded = false;
  }

  @override
  Widget build(BuildContext context) {
    final task = widget.task;
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final done = task.status == TaskStatus.done;
    final titleStyle = Theme.of(context).textTheme.bodyLarge!.copyWith(
      fontSize: 15.5,
      height: 1.32,
      fontWeight: FontWeight.w600,
      color: done ? colors.outline : colors.onSurface,
      decoration: done ? TextDecoration.lineThrough : null,
    );
    final metadataStyle = TextStyle(
      fontSize: 12,
      color: done ? colors.outline : colors.onSurfaceVariant,
    );
    final due = _taskDueLabel(task);
    final dateOverdue = _isDateOverdue(task, widget.todayStart);
    final timedPastToday =
        !dateOverdue &&
        task.dueAt != null &&
        TaskStatus.isActionable(task.status) &&
        task.dueAt! < widget.now.millisecondsSinceEpoch;
    final repeatText = task.repeatRule == null
        ? null
        : taskRepeatLabel(task.repeatRule);
    final description = task.description?.trim();
    final hasDescription = description != null && description.isNotEmpty;
    final indent = (widget.depth * 10).clamp(0, 32).toDouble();

    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: widget.borderRadius,
        side: BorderSide(
          color: colors.outlineVariant.withValues(
            alpha: widget.isFirstInGroup ? 0.45 : 0.25,
          ),
          width: 0.7,
        ),
      ),
      color: widget.selected
          ? colors.secondaryContainer
          : done
          ? colors.surfaceContainerLowest.withValues(alpha: 0.85)
          : colors.surface,
      child: InkWell(
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        child: Container(
          decoration: widget.isFirstInGroup
              ? null
              : BoxDecoration(
                  border: Border(
                    top: BorderSide(
                      color: colors.outlineVariant.withValues(alpha: 0.28),
                      width: 0.5,
                    ),
                  ),
                ),
          padding: EdgeInsets.fromLTRB(
            8 + indent,
            widget.depth == 0 ? 7 : 5,
            10,
            widget.depth == 0 ? 9 : 7,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.depth > 0)
                Container(
                  width: 2.5,
                  height: 32,
                  margin: const EdgeInsets.only(top: 4, right: 4),
                  decoration: BoxDecoration(
                    color: colors.primary.withValues(alpha: done ? 0.18 : 0.35),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              SizedBox.square(
                dimension: kMinInteractiveDimension,
                child: Checkbox(
                  visualDensity: VisualDensity.compact,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(5),
                  ),
                  value: widget.selecting ? widget.selected : done,
                  onChanged: widget.onToggle,
                ),
              ),
              const SizedBox(width: 2),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              final painter = TextPainter(
                                text: TextSpan(
                                  text: task.title,
                                  style: titleStyle,
                                ),
                                maxLines: 1,
                                textDirection: Directionality.of(context),
                                textScaler: MediaQuery.textScalerOf(context),
                              )..layout(maxWidth: constraints.maxWidth);
                              final canExpand = painter.didExceedMaxLines;
                              painter.dispose();
                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsets.only(
                                        top: 8,
                                        bottom: 4,
                                      ),
                                      child: Text(
                                        task.title,
                                        style: titleStyle,
                                        maxLines: titleExpanded ? null : 1,
                                        overflow: titleExpanded
                                            ? TextOverflow.visible
                                            : TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ),
                                  if (canExpand && !widget.selecting)
                                    SizedBox(
                                      width: 28,
                                      height: 36,
                                      child: IconButton(
                                        tooltip: titleExpanded
                                            ? tr('收起任务标题')
                                            : tr('展开任务标题'),
                                        padding: EdgeInsets.zero,
                                        iconSize: 18,
                                        color: colors.outline,
                                        onPressed: () => setState(
                                          () => titleExpanded = !titleExpanded,
                                        ),
                                        icon: Icon(
                                          titleExpanded
                                              ? Icons.expand_less
                                              : Icons.expand_more,
                                        ),
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
                        ),
                        if (!widget.selecting)
                          SizedBox(
                            width: 32,
                            height: 36,
                            child: IconButton(
                              tooltip: tr('任务操作'),
                              padding: EdgeInsets.zero,
                              icon: const Icon(
                                Icons.more_horiz_rounded,
                                size: 20,
                              ),
                              color: colors.outline,
                              onPressed: widget.onOptions,
                            ),
                          ),
                      ],
                    ),
                    if (hasDescription)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4, right: 8),
                        child: Text(
                          description,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.outline,
                          ),
                        ),
                      ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _priorityBadge(context, task.priority),
                        Text(
                          _taskCategoryLabel(task.category),
                          style: metadataStyle,
                        ),
                        if (due.isNotEmpty)
                          Tooltip(
                            message: _taskFullDueLabel(task),
                            child: Text(
                              '${dateOverdue
                                  ? '逾期 · '
                                  : timedPastToday
                                  ? '已超时 · '
                                  : ''}$due',
                              style: dateOverdue
                                  ? metadataStyle.copyWith(
                                      color: colors.error,
                                      fontWeight: FontWeight.w600,
                                    )
                                  : timedPastToday
                                  ? metadataStyle.copyWith(
                                      color: isDark
                                          ? const Color(0xFFFBBF24)
                                          : const Color(0xFFD97706),
                                      fontWeight: FontWeight.w600,
                                    )
                                  : metadataStyle,
                            ),
                          ),
                        if (repeatText != null)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.repeat_rounded,
                                size: 12,
                                color: colors.outline,
                              ),
                              const SizedBox(width: 2),
                              Text(repeatText, style: metadataStyle),
                            ],
                          ),
                      ],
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
}

class _TaskRow {
  const _TaskRow(this.task, this.depth);
  final TaskEntry task;
  final int depth;
}

bool _isDateOverdue(TaskEntry task, DateTime todayStart) {
  if (!TaskStatus.isActionable(task.status)) return false;
  if (task.dueAt == null) return false;
  final d = DateTime.fromMillisecondsSinceEpoch(
    task.dueAt!,
    isUtc: true,
  ).toLocal();
  return d.isBefore(todayStart);
}

int _priorityRank(int priority) => switch (priority) {
  1 => 0,
  2 => 1,
  3 => 2,
  _ => 3,
};

int _compareTasks(TaskEntry a, TaskEntry b, _TaskSortMode mode) {
  switch (mode) {
    case _TaskSortMode.manual:
      return 0;
    case _TaskSortMode.dueSoon:
      if (a.dueAt == null && b.dueAt == null) {
        return a.createdAt.compareTo(b.createdAt);
      }
      if (a.dueAt == null) return 1;
      if (b.dueAt == null) return -1;
      return a.dueAt!.compareTo(b.dueAt!);
    case _TaskSortMode.priorityHigh:
      final diff = _priorityRank(a.priority).compareTo(_priorityRank(b.priority));
      if (diff != 0) return diff;
      if (a.dueAt != null && b.dueAt != null) {
        return a.dueAt!.compareTo(b.dueAt!);
      }
      return a.createdAt.compareTo(b.createdAt);
  }
}

({List<_TaskRow> active, List<_TaskRow> completed}) _partitionAndBuildRows(
  List<TaskEntry> tasks,
  _TaskSortMode sortMode,
) {
  final ids = tasks.map((task) => task.id).toSet();
  final children = <String, List<TaskEntry>>{};
  final roots = <TaskEntry>[];
  for (final task in tasks) {
    if (task.parentTaskId == null || !ids.contains(task.parentTaskId)) {
      roots.add(task);
    } else {
      children.putIfAbsent(task.parentTaskId!, () => []).add(task);
    }
  }

  if (sortMode != _TaskSortMode.manual) {
    roots.sort((a, b) => _compareTasks(a, b, sortMode));
    for (final list in children.values) {
      list.sort((a, b) => _compareTasks(a, b, sortMode));
    }
  }

  bool isTreeCompleted(TaskEntry node, Set<String> path) {
    if (!path.add(node.id)) return true;
    if (node.status != TaskStatus.done) return false;
    for (final child in children[node.id] ?? const <TaskEntry>[]) {
      if (!isTreeCompleted(child, {...path})) return false;
    }
    return true;
  }

  final activeRows = <_TaskRow>[];
  final completedRows = <_TaskRow>[];

  void append(TaskEntry task, int depth, Set<String> path, List<_TaskRow> out) {
    if (!path.add(task.id)) return;
    out.add(_TaskRow(task, depth));
    for (final child in children[task.id] ?? const <TaskEntry>[]) {
      append(child, depth + 1, {...path}, out);
    }
  }

  for (final root in roots) {
    final target = isTreeCompleted(root, <String>{})
        ? completedRows
        : activeRows;
    append(root, 0, <String>{}, target);
  }

  return (active: activeRows, completed: completedRows);
}

Future<bool> _confirmDelete(BuildContext context, String title) async {
  return await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: Text(tr('删除任务？')),
          content: Text(tr('“{0}”删除后不会出现在搜索或归档中。', [title])),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('取消')),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
              ),
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr('删除')),
            ),
          ],
        ),
      ) ??
      false;
}

String _statusLabel(String status) => switch (status) {
  TaskStatus.todo => tr('待办'),
  TaskStatus.inProgress => tr('进行中'),
  TaskStatus.done => tr('已完成'),
  TaskStatus.canceled => tr('已取消'),
  _ => status,
};

String _taskCategoryLabel(String category) => switch (category) {
  TaskCategory.study => tr('学习'),
  TaskCategory.work => tr('工作'),
  TaskCategory.outdoor => tr('户外'),
  _ => tr('生活'),
};

String _priorityLabel(int priority) => switch (priority) {
  1 => tr('P1 紧急'),
  2 => tr('P2 重要'),
  3 => tr('P3 普通'),
  _ => tr('P4 低优'),
};

String _taskDueLabel(TaskEntry task) {
  if (task.dueAt != null) {
    final due = DateTime.fromMillisecondsSinceEpoch(
      task.dueAt!,
      isUtc: true,
    ).toLocal();
    final start = task.startAt == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(
            task.startAt!,
            isUtc: true,
          ).toLocal();
    if (start == null) {
      return due.hour == 23 && due.minute == 59
          ? _taskDateLabel(due)
          : '${_taskDateLabel(due)} ${_clock(due)}';
    }
    final sameDay =
        start.year == due.year &&
        start.month == due.month &&
        start.day == due.day;
    return sameDay
        ? '${_taskDateLabel(due)} ${_clock(start)}–${_clock(due)}'
        : '${_taskDateLabel(start)} ${_clock(start)}–${_taskDateLabel(due)} ${_clock(due)}';
  }
  return task.status == TaskStatus.done ? '' : _statusLabel(task.status);
}

String _taskDateLabel(DateTime date) => date.year == DateTime.now().year
    ? tr('{0}月{1}日', [date.month, date.day])
    : '${date.year}/${date.month}/${date.day}';

String _taskFullDueLabel(TaskEntry task) {
  if (task.dueAt == null) return _taskDueLabel(task);
  String fullDate(int timestamp) {
    final value = DateTime.fromMillisecondsSinceEpoch(
      timestamp,
      isUtc: true,
    ).toLocal();
    return '${value.year}/${value.month}/${value.day} ${_clock(value)}';
  }

  return task.startAt == null
      ? tr('截止 {0}', [fullDate(task.dueAt!)])
      : '${fullDate(task.startAt!)}–${fullDate(task.dueAt!)}';
}

String _clock(DateTime value) =>
    '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

Widget _priorityBadge(BuildContext context, int priority) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final (lightColor, lightBg, lightBorder, darkColor, text) = switch (priority) {
    1 => (
      const Color(0xFFDC2626),
      const Color(0xFFFEE2E2),
      const Color(0xFFFCA5A5),
      const Color(0xFFFCA5A5),
      'P1',
    ),
    2 => (
      const Color(0xFFEA580C),
      const Color(0xFFFFEDD5),
      const Color(0xFFFDBA74),
      const Color(0xFFFDBA74),
      'P2',
    ),
    3 => (
      const Color(0xFF2563EB),
      const Color(0xFFDBEAFE),
      const Color(0xFF93C5FD),
      const Color(0xFF93C5FD),
      'P3',
    ),
    _ => (
      const Color(0xFF64748B),
      const Color(0xFFF1F5F9),
      const Color(0xFFCBD5E1),
      const Color(0xFFCBD5E1),
      'P4',
    ),
  };
  final color = isDark ? darkColor : lightColor;
  final bg = isDark ? darkColor.withValues(alpha: 0.16) : lightBg;
  final border = isDark
      ? darkColor.withValues(alpha: 0.42)
      : lightBorder.withValues(alpha: 0.8);

  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 2),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: border, width: 0.8),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: color,
        fontSize: 10.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.2,
      ),
    ),
  );
}

class _SwipeableTaskCard extends StatefulWidget {
  const _SwipeableTaskCard({
    super.key,
    required this.enabled,
    required this.onComplete,
    required this.onPostpone,
    required this.isDone,
    required this.child,
    required this.borderRadius,
    this.padding = const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
  });

  final bool enabled;
  final Future<void> Function() onComplete;
  final Future<void> Function() onPostpone;
  final bool isDone;
  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry padding;

  @override
  State<_SwipeableTaskCard> createState() => _SwipeableTaskCardState();
}

class _SwipeableTaskCardState extends State<_SwipeableTaskCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animController;
  Animation<double>? _anim;
  double _dragOffset = 0.0;
  bool _hapticFired = false;

  static const double _rightTriggerThreshold = 72.0;
  static const double _leftTriggerThreshold = 80.0;
  static const double _rightNaturalLimit = 135.0;
  static const double _leftNaturalLimit = 165.0;
  static const double _rightMaxLimit = 175.0;
  static const double _leftMaxLimit = 215.0;

  @override
  void initState() {
    super.initState();
    _animController =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 240),
        )..addListener(() {
          if (_anim != null) {
            setState(() => _dragOffset = _anim!.value);
          }
        });
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  void _animateBack() {
    _anim = Tween<double>(begin: _dragOffset, end: 0.0).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeOutCubic),
    );
    _animController.forward(from: 0.0);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      return Padding(padding: widget.padding, child: widget.child);
    }

    final isSwipeRight = _dragOffset > 0;
    final isSwipeLeft = _dragOffset < 0;
    final progress = (_dragOffset.abs() / 45.0).clamp(0.0, 1.0);

    return Padding(
      padding: widget.padding,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: (details) {
          setState(() {
            final delta = details.primaryDelta ?? 0;
            var next = _dragOffset + delta;

            final naturalLimit = next > 0
                ? _rightNaturalLimit
                : _leftNaturalLimit;
            final maxLimit = next > 0 ? _rightMaxLimit : _leftMaxLimit;

            if (next.abs() > naturalLimit) {
              final excess = next.abs() - naturalLimit;
              final damped = naturalLimit + excess * 0.35;
              final capped = damped.clamp(0.0, maxLimit);
              next = next > 0 ? capped : -capped;
            }
            _dragOffset = next;

            final triggerThreshold = _dragOffset > 0
                ? _rightTriggerThreshold
                : _leftTriggerThreshold;
            if (_dragOffset.abs() >= triggerThreshold && !_hapticFired) {
              HapticFeedback.lightImpact();
              _hapticFired = true;
            } else if (_dragOffset.abs() < triggerThreshold) {
              _hapticFired = false;
            }
          });
        },
        onHorizontalDragEnd: (details) async {
          final velocity = details.primaryVelocity ?? 0;
          final triggeredRight =
              _dragOffset >= _rightTriggerThreshold ||
              (velocity > 350 && _dragOffset > 25);
          final triggeredLeft =
              _dragOffset <= -_leftTriggerThreshold ||
              (velocity < -350 && _dragOffset < -25);

          if (triggeredRight) {
            HapticFeedback.mediumImpact();
            _animateBack();
            await widget.onComplete();
          } else if (triggeredLeft) {
            HapticFeedback.mediumImpact();
            _animateBack();
            await widget.onPostpone();
          } else {
            _animateBack();
          }
        },
        onHorizontalDragCancel: _animateBack,
        child: Stack(
          children: [
            if (_dragOffset != 0)
              Positioned.fill(
                child: Container(
                  decoration: BoxDecoration(
                    color: isSwipeRight
                        ? const Color(0xFF10B981)
                        : const Color(0xFFF97316),
                    borderRadius: widget.borderRadius,
                  ),
                  alignment: isSwipeRight
                      ? Alignment.centerLeft
                      : Alignment.centerRight,
                  padding: EdgeInsets.only(
                    left: isSwipeRight ? 18 : 0,
                    right: isSwipeLeft ? 18 : 0,
                  ),
                  child: Opacity(
                    opacity: (progress * 1.2).clamp(0.0, 1.0),
                    child: isSwipeRight
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                widget.isDone
                                    ? Icons.restart_alt_rounded
                                    : Icons.check_circle_outline,
                                color: Colors.white,
                                size: 22,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                widget.isDone ? tr('重置') : tr('完成'),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              ),
                            ],
                          )
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                tr('顺延到明天'),
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              ),
                              SizedBox(width: 8),
                              Icon(
                                Icons.schedule_send_outlined,
                                color: Colors.white,
                                size: 22,
                              ),
                            ],
                          ),
                  ),
                ),
              ),
            Transform.translate(
              offset: Offset(_dragOffset, 0),
              child: widget.child,
            ),
          ],
        ),
      ),
    );
  }
}
