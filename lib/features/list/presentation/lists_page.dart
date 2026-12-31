import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/notifications/notification_actions.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/list/data/list_repository.dart';
import 'package:lifehub/shared/ui/actionable_empty_state.dart';
import 'package:lifehub/shared/ui/create_dialogs.dart';

class ListsPage extends ConsumerStatefulWidget {
  const ListsPage({super.key});

  @override
  ConsumerState<ListsPage> createState() => _ListsPageState();
}

class _ListsPageState extends ConsumerState<ListsPage> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  String _statusFilter = 'ALL'; // 'ALL', 'ACTIVE', 'DONE'

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final globalRefresh = ref.watch(refreshProvider);
    final repository = ListRepository(ref.read(databaseProvider));
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final doneColor =
        isDark ? const Color(0xFF34D399) : const Color(0xFF059669);

    return Scaffold(
      appBar: AppBar(
        title: const Text('清单'),
        actions: [
          IconButton(
            tooltip: '已归档清单',
            icon: const Icon(Icons.inventory_2_outlined),
            onPressed: () => _showArchivedLists(context, repository, ref),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'list_add',
        onPressed: () => createListDialog(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('新建清单'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: SearchBar(
              controller: _searchController,
              elevation: const WidgetStatePropertyAll(0),
              backgroundColor: WidgetStatePropertyAll(
                scheme.surfaceContainerHighest.withValues(alpha: 0.45),
              ),
              side: WidgetStatePropertyAll(
                BorderSide(
                  color: scheme.outlineVariant.withValues(alpha: 0.55),
                  width: 0.8,
                ),
              ),
              hintText: '搜索清单名称',
              leading: const Icon(Icons.search),
              trailing: [
                if (_query.isNotEmpty)
                  IconButton(
                    tooltip: '清空搜索',
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () {
                      _searchController.clear();
                      setState(() => _query = '');
                    },
                  ),
              ],
              onChanged: (value) => setState(() => _query = value),
            ),
          ),
          _buildTemplateChips(context, ref, repository),
          const SizedBox(height: 4),
          Expanded(
            child: FutureBuilder<List<ListWithStats>>(
              key: ValueKey(globalRefresh),
              future: repository.listsWithStats(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('清单加载失败'),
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
                final allItems = snapshot.data!;
                if (allItems.isEmpty) {
                  return ActionableEmptyState(
                    icon: Icons.checklist_rtl_outlined,
                    title: '还没有清单',
                    message: '点击上方快捷模板一键生成，或新建一个自定义清单。',
                    actionLabel: '新建清单',
                    onAction: () => createListDialog(context, ref),
                  );
                }

                final term = _query.trim().toLowerCase();
                final searched = term.isEmpty
                    ? allItems
                    : allItems
                        .where(
                          (item) =>
                              item.list.title.toLowerCase().contains(term),
                        )
                        .toList();
                final activeCount =
                    searched.where((i) => !i.isCompleted).length;
                final doneCount = searched.where((i) => i.isCompleted).length;
                final visible = switch (_statusFilter) {
                  'ACTIVE' => searched.where((i) => !i.isCompleted).toList(),
                  'DONE' => searched.where((i) => i.isCompleted).toList(),
                  _ => searched,
                };

                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              ChoiceChip(
                                showCheckmark: false,
                                label: Text('全部 ${searched.length}'),
                                selected: _statusFilter == 'ALL',
                                onSelected: (_) =>
                                    setState(() => _statusFilter = 'ALL'),
                              ),
                              const SizedBox(width: 8),
                              ChoiceChip(
                                showCheckmark: false,
                                label: Text('进行中 $activeCount'),
                                selected: _statusFilter == 'ACTIVE',
                                onSelected: (_) =>
                                    setState(() => _statusFilter = 'ACTIVE'),
                              ),
                              const SizedBox(width: 8),
                              ChoiceChip(
                                showCheckmark: false,
                                label: Text('已完成 $doneCount'),
                                selected: _statusFilter == 'DONE',
                                onSelected: (_) =>
                                    setState(() => _statusFilter = 'DONE'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: visible.isEmpty
                          ? Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.filter_alt_off_outlined,
                                    size: 48,
                                    color: scheme.outlineVariant,
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    '当前筛选下暂无清单',
                                    style: TextStyle(color: scheme.outline),
                                  ),
                                  const SizedBox(height: 12),
                                  FilledButton.tonal(
                                    onPressed: () {
                                      _searchController.clear();
                                      setState(() {
                                        _query = '';
                                        _statusFilter = 'ALL';
                                      });
                                    },
                                    child: const Text('查看全部'),
                                  ),
                                ],
                              ),
                            )
                          : ListView.builder(
                              padding:
                                  const EdgeInsets.fromLTRB(16, 4, 16, 96),
                              itemCount: visible.length,
                              itemBuilder: (context, index) {
                                final item = visible[index];
                                final list = item.list;
                                final isDone = item.isCompleted;

                                return Card(
                                  elevation: 0,
                                  margin:
                                      const EdgeInsets.symmetric(vertical: 5),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    side: BorderSide(
                                      color: isDone
                                          ? doneColor.withValues(alpha: 0.4)
                                          : scheme.outlineVariant
                                              .withValues(alpha: 0.45),
                                      width: 0.9,
                                    ),
                                  ),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(14),
                                    onTap: () => Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) =>
                                            ListDetailPage(list: list),
                                      ),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        14,
                                        12,
                                        8,
                                        12,
                                      ),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.center,
                                        children: [
                                          Container(
                                            width: 40,
                                            height: 40,
                                            decoration: BoxDecoration(
                                              color: isDone
                                                  ? doneColor.withValues(
                                                      alpha: 0.16,
                                                    )
                                                  : scheme.primary
                                                      .withValues(alpha: 0.12),
                                              borderRadius:
                                                  BorderRadius.circular(11),
                                            ),
                                            child: Icon(
                                              isDone
                                                  ? Icons.check_circle_outline
                                                  : Icons.checklist_rounded,
                                              size: 20,
                                              color: isDone
                                                  ? doneColor
                                                  : scheme.primary,
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  list.title,
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: theme
                                                      .textTheme.titleMedium
                                                      ?.copyWith(
                                                    fontSize: 15,
                                                    fontWeight: FontWeight.w600,
                                                    height: 1.25,
                                                  ),
                                                ),
                                                const SizedBox(height: 4),
                                                Wrap(
                                                  spacing: 6,
                                                  runSpacing: 2,
                                                  children: [
                                                    Text(
                                                      item.total == 0
                                                          ? '空清单'
                                                          : isDone
                                                              ? '已全部完成 (${item.total}项)'
                                                              : '已完成 ${item.checked}/${item.total} 项',
                                                      style: TextStyle(
                                                        fontSize: 12,
                                                        fontWeight: isDone
                                                            ? FontWeight.w600
                                                            : FontWeight.normal,
                                                        color: isDone
                                                            ? doneColor
                                                            : scheme.outline,
                                                        fontFeatures: const [
                                                          FontFeature
                                                              .tabularFigures(),
                                                        ],
                                                      ),
                                                    ),
                                                    if (item.total > 0 &&
                                                        !isDone)
                                                      Text(
                                                        '· ${(item.progress * 100).round()}%',
                                                        style: TextStyle(
                                                          fontSize: 12,
                                                          color: scheme.outline,
                                                          fontFeatures: const [
                                                            FontFeature
                                                                .tabularFigures(),
                                                          ],
                                                        ),
                                                      ),
                                                  ],
                                                ),
                                                if (item.total > 0) ...[
                                                  const SizedBox(height: 6),
                                                  ClipRRect(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                      3,
                                                    ),
                                                    child:
                                                        LinearProgressIndicator(
                                                      value: item.progress,
                                                      minHeight: 5,
                                                      backgroundColor: scheme
                                                          .surfaceContainerHighest,
                                                      valueColor:
                                                          AlwaysStoppedAnimation(
                                                        isDone
                                                            ? doneColor
                                                            : scheme.primary,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ),
                                          PopupMenuButton<String>(
                                            tooltip: '清单操作',
                                            itemBuilder: (context) => [
                                              const PopupMenuItem(
                                                value: 'rename',
                                                child: Text('重命名'),
                                              ),
                                              const PopupMenuItem(
                                                value: 'archive',
                                                child: Text('归档'),
                                              ),
                                              PopupMenuItem(
                                                value: 'delete',
                                                child: Text(
                                                  '删除',
                                                  style: TextStyle(
                                                    color: scheme.error,
                                                  ),
                                                ),
                                              ),
                                            ],
                                            onSelected: (action) =>
                                                _handleListAction(
                                              context,
                                              ref,
                                              repository,
                                              list,
                                              action,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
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
        ],
      ),
    );
  }

  Future<void> _handleListAction(
    BuildContext context,
    WidgetRef ref,
    ListRepository repository,
    ListEntry list,
    String action,
  ) async {
    if (action == 'rename') {
      final title = await promptText(
        context,
        title: '重命名清单',
        label: '清单名称',
        initial: list.title,
      );
      if (title != null) {
        await repository.renameList(list.id, title);
        ref.read(refreshProvider.notifier).state++;
      }
      return;
    }
    if (action == 'archive') {
      final confirmed = await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (context) => AlertDialog(
              title: const Text('归档清单？'),
              content: Text('将「${list.title}」移入已归档清单，可随时在右上角恢复。'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('归档'),
                ),
              ],
            ),
          ) ??
          false;
      if (confirmed) {
        await repository.archiveList(list.id);
        ref.read(refreshProvider.notifier).state++;
      }
      return;
    }
    final scheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            title: const Text('删除清单？'),
            content: Text('确定删除「${list.title}」吗？清单删除后不会出现在搜索或归档中。'),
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
    if (confirmed) {
      await repository.deleteList(list.id);
      ref.read(refreshProvider.notifier).state++;
    }
  }

  Future<void> _showArchivedLists(
    BuildContext context,
    ListRepository repository,
    WidgetRef ref,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => SafeArea(
          child: FutureBuilder<List<ListEntry>>(
            future: repository.lists(includeArchived: true).then(
                  (all) => all.where((l) => l.archived).toList(),
                ),
            builder: (sheetContext, snap) {
              final archived = snap.data ?? const <ListEntry>[];
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                    child: Text(
                      '已归档清单 (${archived.length})',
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
                      child: Center(child: Text('暂无已归档的清单')),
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
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: FilledButton.tonal(
                              child: const Text('恢复'),
                              onPressed: () async {
                                await repository.restoreList(item.id);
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

  Widget _buildTemplateChips(
    BuildContext context,
    WidgetRef ref,
    ListRepository repository,
  ) {
    const templates = [
      (name: '购物', icon: Icons.shopping_cart_outlined),
      (name: '逛街', icon: Icons.storefront_outlined),
      (name: '每周采购', icon: Icons.local_grocery_store_outlined),
      (name: '旅行', icon: Icons.flight_takeoff_outlined),
      (name: '健身包', icon: Icons.fitness_center_outlined),
      (name: '面试准备', icon: Icons.work_outline),
      (name: '新生开学', icon: Icons.school_outlined),
      (name: '看病准备', icon: Icons.local_hospital_outlined),
      (name: '露营装备', icon: Icons.terrain_outlined),
      (name: '搬家', icon: Icons.inventory_2_outlined),
    ];
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome, size: 13, color: scheme.primary),
              const SizedBox(width: 4),
              Text(
                '快捷模板建单',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: scheme.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: templates
                  .map(
                    (t) => Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ActionChip(
                        avatar: Icon(t.icon, size: 14),
                        label: Text(t.name),
                        visualDensity: VisualDensity.compact,
                        onPressed: () async {
                          await repository.createFromTemplate(t.name);
                          ref.read(refreshProvider.notifier).state++;
                          if (context.mounted) {
                            ScaffoldMessenger.of(context)
                              ..hideCurrentSnackBar()
                              ..showSnackBar(
                                SnackBar(
                                  content: Text('已从「${t.name}」模板创建清单'),
                                  duration: const Duration(milliseconds: 1600),
                                ),
                              );
                          }
                        },
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
        ],
      ),
    );
  }
}

class ListDetailPage extends ConsumerStatefulWidget {
  const ListDetailPage({super.key, required this.list});
  final ListEntry list;

  @override
  ConsumerState<ListDetailPage> createState() => _ListDetailPageState();
}

class _ListDetailPageState extends ConsumerState<ListDetailPage> {
  final TextEditingController _quickAddController = TextEditingController();

  @override
  void dispose() {
    _quickAddController.dispose();
    super.dispose();
  }

  Future<({ListEntry list, List<ListItemEntry> items})> _load(
    ListRepository repository,
  ) async {
    final liveList = await repository.getList(widget.list.id);
    final items = await repository.items(widget.list.id);
    return (list: liveList, items: items);
  }

  Future<void> _submitQuickAdd(ListRepository repository) async {
    final text = _quickAddController.text.trim();
    if (text.isEmpty) return;
    _quickAddController.clear();
    HapticFeedback.lightImpact();
    await repository.addItem(widget.list.id, text);
    ref.read(refreshProvider.notifier).state++;
  }

  Future<void> _batchAdd(BuildContext context, ListRepository repository) async {
    final text = await promptText(
      context,
      title: '批量添加项目',
      label: '内容',
      hintText: '支持多行粘贴，将自动拆分为多项',
      maxLines: 5,
    );
    if (text == null) return;
    final lines = text
        .split(RegExp(r'[\r\n]+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (lines.length > 1) {
      await repository.addItems(widget.list.id, lines);
      if (context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text('已批量添加 ${lines.length} 个清单项')));
      }
    } else if (lines.length == 1) {
      await repository.addItem(widget.list.id, lines.first);
    }
    ref.read(refreshProvider.notifier).state++;
  }

  @override
  Widget build(BuildContext context) {
    final globalRefresh = ref.watch(refreshProvider);
    final repository = ListRepository(ref.read(databaseProvider));
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final doneColor =
        isDark ? const Color(0xFF34D399) : const Color(0xFF059669);

    return FutureBuilder<({ListEntry list, List<ListItemEntry> items})>(
      key: ValueKey('${widget.list.id}-$globalRefresh'),
      future: _load(repository),
      builder: (context, snapshot) {
        if (snapshot.hasError ||
            (snapshot.connectionState == ConnectionState.done &&
                (snapshot.data == null ||
                    snapshot.data!.list.deletedAt != null))) {
          return Scaffold(
            appBar: AppBar(title: const Text('清单详情')),
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(snapshot.hasError ? '清单加载失败或已删除' : '清单不存在或已删除'),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => ref.read(refreshProvider.notifier).state++,
                    icon: const Icon(Icons.refresh),
                    label: const Text('重试'),
                  ),
                ],
              ),
            ),
          );
        }
        if (!snapshot.hasData) {
          return Scaffold(
            appBar: AppBar(title: Text(widget.list.title)),
            body: const Center(child: CircularProgressIndicator()),
          );
        }

        final liveList = snapshot.data!.list;
        final items = snapshot.data!.items;
        final checkedCount = items.where((i) => i.checked).length;
        final progress = items.isEmpty ? 0.0 : checkedCount / items.length;
        final isAllDone = items.isNotEmpty && checkedCount == items.length;

        return Scaffold(
          appBar: AppBar(
            title: Text(liveList.title),
            actions: [
              IconButton(
                tooltip: '批量添加项目',
                icon: const Icon(Icons.playlist_add_rounded),
                onPressed: () => _batchAdd(context, repository),
              ),
              IconButton(
                tooltip: '全部重置为未勾选',
                icon: const Icon(Icons.restart_alt),
                onPressed: () => _confirmReset(context, repository, checkedCount),
              ),
              PopupMenuButton<String>(
                tooltip: '更多操作',
                itemBuilder: (context) => [
                  const PopupMenuItem(value: 'rename', child: Text('重命名清单')),
                  const PopupMenuItem(
                    value: 'clear_checked',
                    child: Text('清除已勾选项'),
                  ),
                  const PopupMenuItem(value: 'archive', child: Text('归档清单')),
                  const PopupMenuDivider(),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text('删除清单', style: TextStyle(color: scheme.error)),
                  ),
                ],
                onSelected: (action) => _handleDetailAction(
                  context,
                  repository,
                  liveList,
                  action,
                  checkedCount,
                ),
              ),
            ],
          ),
          bottomNavigationBar: SafeArea(
            top: false,
            child: Container(
              padding: EdgeInsets.fromLTRB(
                16,
                8,
                16,
                8 + MediaQuery.of(context).viewInsets.bottom,
              ),
              decoration: BoxDecoration(
                color: scheme.surface,
                border: Border(
                  top: BorderSide(
                    color: scheme.outlineVariant.withValues(alpha: 0.45),
                    width: 0.8,
                  ),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _quickAddController,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _submitQuickAdd(repository),
                      decoration: InputDecoration(
                        hintText: '快捷添加清单项…',
                        hintStyle: TextStyle(
                          fontSize: 14,
                          color: scheme.outline,
                        ),
                        isDense: true,
                        filled: true,
                        fillColor: scheme.surfaceContainerHighest
                            .withValues(alpha: 0.5),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    tooltip: '添加清单项',
                    icon: const Icon(Icons.add_rounded, size: 20),
                    onPressed: () => _submitQuickAdd(repository),
                  ),
                ],
              ),
            ),
          ),
          body: Column(
            children: [
              if (items.isNotEmpty)
                Container(
                  margin: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: (isAllDone ? doneColor : scheme.primary)
                        .withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: (isAllDone ? doneColor : scheme.primary)
                          .withValues(alpha: 0.28),
                      width: 0.8,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            isAllDone
                                ? '全部完成'
                                : '已完成 $checkedCount / ${items.length} 项',
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: isAllDone ? doneColor : scheme.primary,
                              fontWeight: FontWeight.bold,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          Text(
                            '${(progress * 100).round()}%',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: isAllDone ? doneColor : scheme.primary,
                              fontWeight: FontWeight.bold,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 5,
                          backgroundColor:
                              scheme.outlineVariant.withValues(alpha: 0.25),
                          valueColor: AlwaysStoppedAnimation(
                            isAllDone ? doneColor : scheme.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: items.isEmpty
                    ? ActionableEmptyState(
                        icon: Icons.playlist_add_check_rounded,
                        title: '清单还是空的',
                        message: '在下方输入框随手添加条目，或点击右上角批量粘贴多项。',
                        actionLabel: '批量添加项目',
                        onAction: () => _batchAdd(context, repository),
                      )
                    : ReorderableListView.builder(
                        padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
                        itemCount: items.length,
                        onReorderItem: (oldIndex, newIndex) async {
                          final reordered = [...items];
                          final moved = reordered.removeAt(oldIndex);
                          reordered.insert(newIndex, moved);
                          await repository.reorderItems(
                            liveList.id,
                            reordered.map((item) => item.id).toList(),
                          );
                          ref.read(refreshProvider.notifier).state++;
                        },
                        itemBuilder: (context, index) {
                          final item = items[index];
                          return Card(
                            key: ValueKey(item.id),
                            elevation: 0,
                            margin: const EdgeInsets.symmetric(vertical: 4),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: BorderSide(
                                color: scheme.outlineVariant
                                    .withValues(alpha: 0.45),
                                width: 0.8,
                              ),
                            ),
                            child: ListTile(
                              contentPadding: const EdgeInsets.only(
                                left: 6,
                                right: 4,
                              ),
                              leading: Checkbox(
                                value: item.checked,
                                onChanged: (checked) async {
                                  HapticFeedback.lightImpact();
                                  await repository.toggleItem(
                                    item.id,
                                    checked: checked == true,
                                  );
                                  ref.read(refreshProvider.notifier).state++;
                                },
                              ),
                              title: Text(
                                item.textValue,
                                style: item.checked
                                    ? TextStyle(
                                        decoration: TextDecoration.lineThrough,
                                        color: scheme.outline,
                                      )
                                    : null,
                              ),
                              onTap: () =>
                                  _editItemText(context, repository, item),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  PopupMenuButton<String>(
                                    tooltip: '条目操作',
                                    icon: const Icon(
                                      Icons.more_vert_rounded,
                                      size: 20,
                                    ),
                                    itemBuilder: (_) => [
                                      const PopupMenuItem(
                                        value: 'edit',
                                        child: Text('编辑文案'),
                                      ),
                                      if (!item.checked)
                                        const PopupMenuItem(
                                          value: 'to_task',
                                          child: Text('转为任务'),
                                        ),
                                      PopupMenuItem(
                                        value: 'delete',
                                        child: Text(
                                          '删除该项',
                                          style: TextStyle(color: scheme.error),
                                        ),
                                      ),
                                    ],
                                    onSelected: (action) async {
                                      if (action == 'edit') {
                                        await _editItemText(
                                          context,
                                          repository,
                                          item,
                                        );
                                      } else if (action == 'to_task') {
                                        await repository
                                            .convertItemToTask(item.id);
                                        ref
                                            .read(refreshProvider.notifier)
                                            .state++;
                                        await refreshReminders(ref);
                                        if (context.mounted) {
                                          ScaffoldMessenger.of(context)
                                            ..hideCurrentSnackBar()
                                            ..showSnackBar(
                                              const SnackBar(
                                                content: Text('已转为任务'),
                                              ),
                                            );
                                        }
                                      } else if (action == 'delete') {
                                        await repository.deleteItem(item.id);
                                        ref
                                            .read(refreshProvider.notifier)
                                            .state++;
                                      }
                                    },
                                  ),
                                  ReorderableDragStartListener(
                                    index: index,
                                    child: Padding(
                                      padding: const EdgeInsets.only(right: 8),
                                      child: Icon(
                                        Icons.drag_handle_rounded,
                                        size: 20,
                                        color: scheme.outline,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _editItemText(
    BuildContext context,
    ListRepository repository,
    ListItemEntry item,
  ) async {
    final next = await promptText(
      context,
      title: '编辑清单项',
      label: '条目内容',
      initial: item.textValue,
    );
    if (next == null) return;
    await repository.updateItemText(item.id, next);
    ref.read(refreshProvider.notifier).state++;
  }

  Future<void> _confirmReset(
    BuildContext context,
    ListRepository repository,
    int checkedCount,
  ) async {
    if (checkedCount == 0) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('当前没有已勾选项')));
      return;
    }
    final confirmed = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            title: const Text('重置清单？'),
            content: const Text('将所有项目重置为未勾选状态，方便再次循环使用。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('重置'),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed) return;
    await repository.resetAllItems(widget.list.id);
    ref.read(refreshProvider.notifier).state++;
    if (context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('已重置所有项目为未勾选')));
    }
  }

  Future<void> _handleDetailAction(
    BuildContext context,
    ListRepository repository,
    ListEntry liveList,
    String action,
    int checkedCount,
  ) async {
    if (action == 'rename') {
      final title = await promptText(
        context,
        title: '重命名清单',
        label: '清单名称',
        initial: liveList.title,
      );
      if (title != null) {
        await repository.renameList(liveList.id, title);
        ref.read(refreshProvider.notifier).state++;
      }
      return;
    }
    if (action == 'clear_checked') {
      if (checkedCount == 0) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(content: Text('当前没有已勾选项')));
        return;
      }
      final confirmed = await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (context) => AlertDialog(
              title: const Text('清空已勾选项？'),
              content: Text('将从当前清单移除 $checkedCount 个已勾选项目。'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('清空'),
                ),
              ],
            ),
          ) ??
          false;
      if (!confirmed) return;
      await repository.clearChecked(liveList.id);
      ref.read(refreshProvider.notifier).state++;
      return;
    }
    if (action == 'archive') {
      await repository.archiveList(liveList.id);
      ref.read(refreshProvider.notifier).state++;
      if (context.mounted) Navigator.pop(context);
      return;
    }
    final scheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            title: const Text('删除清单？'),
            content: Text('确定删除「${liveList.title}」吗？清单删除后不会出现在搜索或归档中。'),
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
    await repository.deleteList(liveList.id);
    ref.read(refreshProvider.notifier).state++;
    if (context.mounted) Navigator.pop(context);
  }
}
