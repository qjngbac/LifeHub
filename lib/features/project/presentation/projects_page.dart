import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/notifications/notification_actions.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/event/data/event_repository.dart';
import 'package:lifehub/features/event/presentation/event_form.dart';
import 'package:lifehub/features/list/presentation/lists_page.dart';
import 'package:lifehub/features/project/data/project_repository.dart';
import 'package:lifehub/features/project/presentation/project_form.dart';
import 'package:lifehub/features/relations/domain/related_entity.dart';
import 'package:lifehub/features/relations/presentation/entity_relations_panel.dart';
import 'package:lifehub/features/task/data/task_repository.dart';
import 'package:lifehub/features/task/presentation/tasks_page.dart';
import 'package:lifehub/shared/ui/actionable_empty_state.dart';
import 'package:lifehub/shared/ui/create_dialogs.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class ProjectsPage extends ConsumerWidget {
  const ProjectsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final globalRefresh = ref.watch(refreshProvider);
    final repository = ProjectRepository(ref.read(databaseProvider));
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('项目')),
        actions: [
          IconButton(
            tooltip: tr('已归档项目'),
            icon: const Icon(Icons.inventory_2_outlined),
            onPressed: () => _showArchivedProjects(context, repository, ref),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'project_add',
        onPressed: () => createProjectDialog(context, ref),
        icon: const Icon(Icons.add_rounded),
        label: Text(tr('新建项目')),
      ),
      body: FutureBuilder<
          ({
            List<ProjectEntry> activeProjects,
            Map<String, ProjectTaskStats> statsByProject,
            int totalCompletedTasks,
            int totalActiveTasks,
            int archivedCount,
          })>(
        key: ValueKey(globalRefresh),
        future: repository.loadOverview(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(tr('项目加载失败')),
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
          final overview = snapshot.data!;
          final projects = overview.activeProjects;
          if (projects.isEmpty) {
            return ActionableEmptyState(
              icon: Icons.account_tree_outlined,
              title: tr('还没有项目'),
              message: tr('创建一个目标，将复杂的计划分解为任务、清单与日程。'),
              actionLabel: tr('立即创建项目'),
              onAction: () => createProjectDialog(context, ref),
            );
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              // 顶部真实数据概览横幅
              _ProjectsOverviewBanner(
                activeProjectCount: projects.length,
                completedTaskCount: overview.totalCompletedTasks,
                totalTaskCount: overview.totalActiveTasks,
                archivedCount: overview.archivedCount,
                onTapArchived: overview.archivedCount > 0
                    ? () => _showArchivedProjects(context, repository, ref)
                    : null,
              ),
              const SizedBox(height: 12),
              // 项目列表
              ...projects.map((project) {
                final rawColor = parseProjectColor(project.color);
                final color = adaptiveProjectColor(rawColor, theme.brightness);
                final stats = overview.statsByProject[project.id] ??
                    const ProjectTaskStats(
                      total: 0,
                      completed: 0,
                      progress: 0.0,
                    );
                final percent = (stats.progress * 100).round();

                return Card(
                  elevation: 0,
                  margin: const EdgeInsets.only(bottom: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                      color: colorScheme.outlineVariant.withValues(alpha: 0.45),
                      width: 0.8,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ProjectDetailPage(project: project),
                      ),
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border(
                          left: BorderSide(color: rawColor, width: 4.5),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 38,
                                  height: 38,
                                  decoration: BoxDecoration(
                                    color: color.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Icon(
                                    Icons.folder_rounded,
                                    color: color,
                                    size: 20,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        project.name,
                                        style: theme.textTheme.titleMedium
                                            ?.copyWith(
                                          fontWeight: FontWeight.w600,
                                          height: 1.3,
                                        ),
                                      ),
                                      if (project.description?.isNotEmpty ==
                                          true) ...[
                                        const SizedBox(height: 4),
                                        Text(
                                          project.description!,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                            color: colorScheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                PopupMenuButton<String>(
                                  tooltip: tr('项目操作'),
                                  icon: const Icon(
                                    Icons.more_vert_rounded,
                                    size: 20,
                                  ),
                                  onSelected: (action) => _handleProjectAction(
                                    context,
                                    ref,
                                    repository,
                                    project,
                                    action,
                                  ),
                                  itemBuilder: (context) => [
                                    PopupMenuItem(
                                      value: 'edit',
                                      child: Row(
                                        children: [
                                          Icon(Icons.edit_outlined, size: 18),
                                          SizedBox(width: 8),
                                          Text(tr('编辑项目')),
                                        ],
                                      ),
                                    ),
                                    PopupMenuItem(
                                      value: 'archive',
                                      child: Row(
                                        children: [
                                          Icon(
                                            Icons.archive_outlined,
                                            size: 18,
                                          ),
                                          SizedBox(width: 8),
                                          Text(tr('归档项目')),
                                        ],
                                      ),
                                    ),
                                    const PopupMenuDivider(),
                                    PopupMenuItem(
                                      value: 'delete',
                                      child: Row(
                                        children: [
                                          Icon(
                                            Icons.delete_outline,
                                            size: 18,
                                            color: colorScheme.error,
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            tr('删除项目'),
                                            style: TextStyle(
                                              color: colorScheme.error,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            if (stats.total == 0 &&
                                project.progressMode != 'MANUAL')
                              Text(
                                tr('暂无关联任务'),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.outline,
                                ),
                              )
                            else
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(6),
                                    child: LinearProgressIndicator(
                                      value: stats.progress,
                                      minHeight: 6,
                                      color: color,
                                      backgroundColor: colorScheme
                                          .outlineVariant
                                          .withValues(alpha: 0.25),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          stats.total > 0
                                              ? tr('任务：{0} / {1} 完成', [stats.completed, stats.total])
                                              : tr('手动进度模式'),
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                            color: colorScheme.onSurfaceVariant,
                                            fontWeight: FontWeight.w500,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        '$percent%',
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                          color: color,
                                          fontWeight: FontWeight.bold,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ],
          );
        },
      ),
    );
  }

  Future<void> _handleProjectAction(
    BuildContext context,
    WidgetRef ref,
    ProjectRepository repository,
    ProjectEntry project,
    String action,
  ) async {
    if (action == 'edit') {
      final draft = await showProjectForm(context, current: project);
      if (draft != null) {
        await repository.update(project.id, draft);
        ref.read(refreshProvider.notifier).state++;
      }
      return;
    }
    if (action == 'archive') {
      final confirmed = await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (context) => AlertDialog(
              title: Text(tr('归档项目？')),
              content: Text(tr('项目将从普通列表隐藏，关联任务、日程和清单都会保留。')),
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
        await repository.archive(project.id);
        ref.read(refreshProvider.notifier).state++;
      }
      return;
    }
    final scheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            title: Text(tr('删除项目？')),
            content: Text(
              tr('确定删除项目《{0}》吗？项目删除后不会出现在搜索或归档中，关联内容仍会保留。', [project.name]),
            ),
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
      await repository.delete(project.id);
      ref.read(refreshProvider.notifier).state++;
    }
  }

  Future<void> _showArchivedProjects(
    BuildContext context,
    ProjectRepository repository,
    WidgetRef ref,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => SafeArea(
          child: FutureBuilder<List<ProjectEntry>>(
            future: repository.list(includeArchived: true).then(
                  (all) => all.where((p) => p.status == 'ARCHIVED').toList(),
                ),
            builder: (sheetContext, snap) {
              final onlyArchived = snap.data ?? const <ProjectEntry>[];
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                    child: Text(
                      tr('已归档项目 ({0})', [onlyArchived.length]),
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
                  else if (onlyArchived.isEmpty)
                    Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: Text(tr('暂无已归档的项目'))),
                    )
                  else
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: onlyArchived.length,
                        itemBuilder: (context, index) {
                          final item = onlyArchived[index];
                          return ListTile(
                            leading: const Icon(Icons.archive_outlined),
                            title: Text(
                              item.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: FilledButton.tonal(
                              child: Text(tr('恢复')),
                              onPressed: () async {
                                await repository.unarchive(item.id);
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

class _ProjectsOverviewBanner extends StatelessWidget {
  const _ProjectsOverviewBanner({
    required this.activeProjectCount,
    required this.completedTaskCount,
    required this.totalTaskCount,
    required this.archivedCount,
    this.onTapArchived,
  });

  final int activeProjectCount;
  final int completedTaskCount;
  final int totalTaskCount;
  final int archivedCount;
  final VoidCallback? onTapArchived;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.45),
          width: 0.8,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: _StatColumn(
              label: tr('进行中项目'),
              value: '$activeProjectCount',
              color: colorScheme.primary,
            ),
          ),
          Container(
            height: 28,
            width: 1,
            color: colorScheme.outlineVariant.withValues(alpha: 0.45),
          ),
          Expanded(
            child: _StatColumn(
              label: tr('关联任务'),
              value: '$completedTaskCount/$totalTaskCount',
              color: colorScheme.secondary,
            ),
          ),
          Container(
            height: 28,
            width: 1,
            color: colorScheme.outlineVariant.withValues(alpha: 0.45),
          ),
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: onTapArchived,
              child: _StatColumn(
                label: tr('已归档'),
                value: '$archivedCount',
                color: colorScheme.tertiary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatColumn extends StatelessWidget {
  const _StatColumn({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: color,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11,
            color: Theme.of(context).colorScheme.outline,
          ),
        ),
      ],
    );
  }
}

class ProjectDetailPage extends ConsumerWidget {
  const ProjectDetailPage({super.key, required this.project});
  final ProjectEntry project;

  Future<({
    ProjectEntry liveProject,
    ({int total, int completed, double progress}) stats,
    List<TaskEntry> tasks,
    List<EventEntry> events,
    List<ListEntry> lists,
  })> _loadDetail(AppDatabase database, ProjectRepository repository) async {
    final liveProject = await repository.get(project.id);
    final tasks = await TaskRepository(database).list(projectId: project.id);
    final eligible =
        tasks.where((task) => task.status != TaskStatus.canceled).toList();
    final done =
        eligible.where((task) => task.status == TaskStatus.done).length;
    final ratio = liveProject.progressMode == 'MANUAL'
        ? (liveProject.manualProgress ?? 0).clamp(0.0, 1.0)
        : (eligible.isEmpty ? 0.0 : done / eligible.length);
    final events = await (database.select(database.events)
          ..where((row) =>
              row.projectId.equals(project.id) & row.deletedAt.isNull())
          ..orderBy([(row) => OrderingTerm(expression: row.startAt)]))
        .get();
    final lists = await (database.select(database.lists)
          ..where((row) =>
              row.projectId.equals(project.id) &
              row.deletedAt.isNull() &
              row.archived.equals(false))
          ..orderBy([(row) => OrderingTerm.desc(row.updatedAt)]))
        .get();
    return (
      liveProject: liveProject,
      stats: (total: eligible.length, completed: done, progress: ratio),
      tasks: tasks,
      events: events,
      lists: lists,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final globalRefresh = ref.watch(refreshProvider);
    final database = ref.read(databaseProvider);
    final repository = ProjectRepository(database);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return FutureBuilder<
        ({
          ProjectEntry liveProject,
          ({int total, int completed, double progress}) stats,
          List<TaskEntry> tasks,
          List<EventEntry> events,
          List<ListEntry> lists,
        })>(
      key: ValueKey('${project.id}-$globalRefresh'),
      future: _loadDetail(database, repository),
      builder: (context, snapshot) {
        if (snapshot.hasError ||
            (snapshot.connectionState == ConnectionState.done &&
                (snapshot.data == null ||
                    snapshot.data!.liveProject.deletedAt != null))) {
          return Scaffold(
            appBar: AppBar(title: Text(tr('项目详情'))),
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    snapshot.hasError ? tr('项目加载失败或已删除') : tr('项目不存在或已删除'),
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
            appBar: AppBar(title: Text(project.name)),
            body: const Center(child: CircularProgressIndicator()),
          );
        }

        final data = snapshot.data!;
        final liveProject = data.liveProject;
        final stats = data.stats;
        final tasks = data.tasks;
        final events = data.events;
        final lists = data.lists;
        final color = adaptiveProjectColor(
          parseProjectColor(liveProject.color),
          theme.brightness,
        );
        final allPendingTasks = tasks
            .where((t) => t.status != 'DONE' && t.status != 'CANCELED')
            .toList();
        final visiblePending = allPendingTasks.take(5).toList();
        final remainingPending = allPendingTasks.length - visiblePending.length;
        final percent = (stats.progress * 100).round();

        return Scaffold(
          appBar: AppBar(
            title: Text(liveProject.name),
            actions: [
              IconButton(
                tooltip: tr('编辑项目'),
                icon: const Icon(Icons.edit_outlined),
                onPressed: () async {
                  final draft =
                      await showProjectForm(context, current: liveProject);
                  if (draft != null) {
                    await repository.update(liveProject.id, draft);
                    ref.read(refreshProvider.notifier).state++;
                  }
                },
              ),
              PopupMenuButton<String>(
                tooltip: tr('更多操作'),
                onSelected: (action) =>
                    _handleDetailAction(context, ref, repository, liveProject, action),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: liveProject.status == 'ARCHIVED'
                        ? 'unarchive'
                        : 'archive',
                    child: Row(
                      children: [
                        Icon(
                          liveProject.status == 'ARCHIVED'
                              ? Icons.unarchive_outlined
                              : Icons.archive_outlined,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          liveProject.status == 'ARCHIVED' ? tr('恢复项目') : tr('归档项目'),
                        ),
                      ],
                    ),
                  ),
                  const PopupMenuDivider(),
                  PopupMenuItem(
                    value: 'delete',
                    child: Row(
                      children: [
                        Icon(
                          Icons.delete_outline,
                          size: 18,
                          color: colorScheme.error,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          tr('删除项目'),
                          style: TextStyle(color: colorScheme.error),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              // 头部主题 Banner
              Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(
                    color: color.withValues(alpha: 0.38),
                    width: 1,
                  ),
                ),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        color.withValues(alpha: 0.14),
                        color.withValues(alpha: 0.04),
                      ],
                    ),
                  ),
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: color.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              Icons.folder_rounded,
                              color: color,
                              size: 24,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  liveProject.name,
                                  style: theme.textTheme.titleLarge?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                if (liveProject.description?.isNotEmpty ==
                                    true) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    liveProject.description!,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      if (stats.total == 0 &&
                          liveProject.progressMode != 'MANUAL')
                        Text(
                          tr('暂未添加关联任务'),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.outline,
                          ),
                        )
                      else
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  tr('任务整体完成度'),
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: color,
                                  ),
                                ),
                                Text(
                                  '${stats.completed}/${stats.total} ($percent%)',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    color: color,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: LinearProgressIndicator(
                                value: stats.progress,
                                minHeight: 8,
                                color: color,
                                backgroundColor: colorScheme.outlineVariant
                                    .withValues(alpha: 0.25),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // 关联任务板块
              Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(
                    color: colorScheme.outlineVariant.withValues(alpha: 0.45),
                    width: 0.8,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    children: [
                      ListTile(
                        leading: Icon(
                          Icons.check_circle_outline_rounded,
                          color: color,
                        ),
                        title: Text(tr('项目任务')),
                        subtitle: Text(tr('查看全部关联任务与完成度')),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.add_rounded),
                              tooltip: tr('新建任务'),
                              onPressed: () async {
                                await createTaskDialog(
                                  context,
                                  ref,
                                  projectId: liveProject.id,
                                );
                              },
                            ),
                            const Icon(Icons.chevron_right_rounded),
                          ],
                        ),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => TasksPage(
                              projectId: liveProject.id,
                              title: liveProject.name,
                            ),
                          ),
                        ),
                      ),
                      if (visiblePending.isEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                          child: Text(
                            tr('暂无待办任务，所有任务均已完成或尚未添加'),
                            style: TextStyle(
                              fontSize: 13,
                              color: colorScheme.outline,
                            ),
                          ),
                        )
                      else ...[
                        const Divider(height: 1),
                        for (final task in visiblePending)
                          CheckboxListTile(
                            dense: true,
                            value: false,
                            title: Text(
                              task.title,
                              style: const TextStyle(fontSize: 14),
                            ),
                            onChanged: (val) async {
                              if (val == true) {
                                HapticFeedback.lightImpact();
                                await TaskRepository(database)
                                    .setStatus(task.id, TaskStatus.done);
                                ref.read(refreshProvider.notifier).state++;
                                await refreshReminders(ref);
                              }
                            },
                          ),
                        if (remainingPending > 0)
                          TextButton(
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => TasksPage(
                                  projectId: liveProject.id,
                                  title: liveProject.name,
                                ),
                              ),
                            ),
                            child: Text(tr('还有 {0} 项待办，查看全部', [remainingPending])),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              _ProjectSection(
                title: tr('关联日程'),
                icon: Icons.event_outlined,
                onAdd: () =>
                    createEventDialog(context, ref, projectId: liveProject.id),
                children: events.map((event) {
                  final start = DateTime.fromMillisecondsSinceEpoch(
                    event.startAt,
                    isUtc: true,
                  ).toLocal();
                  final timeLabel = event.allDay
                      ? '${DateFormat('yyyy-MM-dd').format(start)} · ${tr('全天')}'
                      : DateFormat('yyyy-MM-dd HH:mm').format(start);
                  return ListTile(
                    leading: const Icon(Icons.event_note_rounded),
                    title: Text(event.title),
                    subtitle: Text(
                      timeLabel,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.outline,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    trailing: const Icon(Icons.edit_outlined, size: 18),
                    onTap: () async {
                      final draft = await showEventForm(
                        context,
                        current: event,
                        projectId: liveProject.id,
                      );
                      if (draft == null) return;
                      await EventRepository(database).update(event.id, draft);
                      ref.read(refreshProvider.notifier).state++;
                      await refreshReminders(ref);
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),

              _ProjectSection(
                title: tr('关联清单'),
                icon: Icons.checklist_rounded,
                onAdd: () =>
                    createListDialog(context, ref, projectId: liveProject.id),
                children: lists
                    .map(
                      (list) => ListTile(
                        leading: const Icon(Icons.checklist_rounded),
                        title: Text(list.title),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => ListDetailPage(list: list),
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 12),

              EntityRelationsPanel(
                entity: EntityReference(type: 'PROJECT', id: liveProject.id),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _handleDetailAction(
    BuildContext context,
    WidgetRef ref,
    ProjectRepository repository,
    ProjectEntry liveProject,
    String action,
  ) async {
    if (action == 'archive') {
      final confirmed = await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (context) => AlertDialog(
              title: Text(tr('归档项目？')),
              content: Text(tr('项目将从普通列表隐藏，关联任务、日程和清单都会保留。')),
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
      await repository.archive(liveProject.id);
      ref.read(refreshProvider.notifier).state++;
      if (context.mounted) Navigator.pop(context);
      return;
    }
    if (action == 'unarchive') {
      await repository.unarchive(liveProject.id);
      ref.read(refreshProvider.notifier).state++;
      return;
    }
    final scheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            title: Text(tr('删除项目？')),
            content: Text(
              tr('确定删除项目《{0}》吗？项目删除后不会出现在搜索或归档中，关联内容仍会保留。', [liveProject.name]),
            ),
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
    if (!confirmed) return;
    await repository.delete(liveProject.id);
    ref.read(refreshProvider.notifier).state++;
    if (context.mounted) Navigator.pop(context);
  }
}

class _ProjectSection extends StatelessWidget {
  const _ProjectSection({
    required this.title,
    required this.icon,
    required this.onAdd,
    required this.children,
  });

  final String title;
  final IconData icon;
  final VoidCallback onAdd;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.45),
          width: 0.8,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
        child: Column(
          children: [
            ListTile(
              leading: Icon(icon, color: colorScheme.primary),
              title: Text(title, style: theme.textTheme.titleMedium),
              trailing: IconButton(
                tooltip: tr('添加'),
                onPressed: onAdd,
                icon: const Icon(Icons.add_rounded),
              ),
            ),
            if (children.isEmpty)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  tr('暂无关联内容'),
                  style: TextStyle(fontSize: 13, color: colorScheme.outline),
                ),
              )
            else
              ...children,
          ],
        ),
      ),
    );
  }
}
