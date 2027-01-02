import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lifehub/core/notifications/notification_actions.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/archive/data/archive_repository.dart';
import 'package:lifehub/features/search/presentation/search_page.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class ArchivePage extends ConsumerStatefulWidget {
  const ArchivePage({super.key});

  @override
  ConsumerState<ArchivePage> createState() => _ArchivePageState();
}

class _ArchivePageState extends ConsumerState<ArchivePage> {
  final queryController = TextEditingController();
  bool showDeleted = false;
  String selectedType = 'ALL';
  bool isSelecting = false;
  final selectedItems = <String, ArchivedItem>{};
  List<ArchivedItem> _lastDisplayed = const [];
  Future<List<ArchivedItem>>? _itemsFuture;
  int _loadedKey = -1;

  @override
  void dispose() {
    queryController.dispose();
    super.dispose();
  }

  Future<void> _afterMutation(ArchiveRepository repository) async {
    ref.read(refreshProvider.notifier).state++;
    await refreshReminders(ref);
  }

  @override
  Widget build(BuildContext context) {
    final globalRefresh = ref.watch(refreshProvider);
    final repository = ArchiveRepository(ref.read(databaseProvider));
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final query = queryController.text;
    final loadKey = Object.hash(globalRefresh, showDeleted, query);
    if (_itemsFuture == null || _loadedKey != loadKey) {
      _loadedKey = loadKey;
      _itemsFuture = showDeleted
          ? repository.deletedItems(query: query)
          : repository.list(query: query);
    }

    return Scaffold(
      appBar: isSelecting
          ? AppBar(
              leading: IconButton(
                tooltip: tr('退出选择'),
                icon: const Icon(Icons.close),
                onPressed: () => setState(() {
                  isSelecting = false;
                  selectedItems.clear();
                }),
              ),
              title: Text(tr('已选择 {0} 项', [selectedItems.length])),
              actions: [
                TextButton(
                  onPressed: () {
                    setState(() {
                      if (selectedItems.length == _lastDisplayed.length &&
                          _lastDisplayed.isNotEmpty) {
                        selectedItems.clear();
                        isSelecting = false;
                      } else {
                        for (final item in _lastDisplayed) {
                          selectedItems['${item.type}:${item.id}'] = item;
                        }
                      }
                    });
                  },
                  child: Text(
                    selectedItems.length == _lastDisplayed.length &&
                            _lastDisplayed.isNotEmpty
                        ? tr('取消全选')
                        : tr('全选'),
                  ),
                ),
              ],
            )
          : AppBar(
              title: Text(tr('归档')),
              actions: [
                if (showDeleted)
                  IconButton(
                    tooltip: tr('清空回收站'),
                    icon: const Icon(Icons.delete_sweep_outlined),
                    onPressed: () => _emptyTrash(repository),
                  ),
                IconButton(
                  tooltip: tr('搜索当前数据'),
                  icon: const Icon(Icons.travel_explore),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const SearchPage()),
                  ),
                ),
              ],
            ),
      bottomNavigationBar:
          isSelecting ? _buildSelectionBottomBar(repository) : null,
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: SearchBar(
            controller: queryController,
            elevation: const WidgetStatePropertyAll(0),
            backgroundColor: WidgetStatePropertyAll(
              scheme.surfaceContainerHighest.withValues(alpha: 0.5),
            ),
            hintText: showDeleted ? tr('搜索最近删除...') : tr('搜索归档内容...'),
            leading: const Icon(Icons.search, size: 20),
            trailing: queryController.text.isEmpty
                ? null
                : [
                    IconButton(
                      tooltip: tr('清除'),
                      icon: const Icon(Icons.clear, size: 18),
                      onPressed: () {
                        queryController.clear();
                        setState(() {});
                      },
                    ),
                  ],
            onChanged: (_) => setState(() {}),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: false,
                  icon: Icon(Icons.archive_outlined, size: 18),
                  label: Text(tr('归档')),
                ),
                ButtonSegment(
                  value: true,
                  icon: Icon(Icons.delete_outline_rounded, size: 18),
                  label: Text(tr('最近删除')),
                ),
              ],
              selected: {showDeleted},
              onSelectionChanged: (values) => setState(() {
                showDeleted = values.single;
                selectedType = 'ALL';
                isSelecting = false;
                selectedItems.clear();
              }),
            ),
          ),
        ),
        Expanded(
          child: FutureBuilder<List<ArchivedItem>>(
            future: _itemsFuture,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(tr('归档内容加载失败')),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: () =>
                            ref.read(refreshProvider.notifier).state++,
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
              final items = snapshot.data!;
              if (items.isEmpty) {
                _lastDisplayed = const [];
                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        showDeleted
                            ? Icons.delete_outline_rounded
                            : Icons.archive_outlined,
                        size: 56,
                        color: scheme.outlineVariant,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        queryController.text.trim().isEmpty
                            ? (showDeleted ? tr('最近没有删除内容') : tr('还没有归档内容'))
                            : (showDeleted ? tr('没有匹配的删除内容') : tr('没有匹配的归档内容')),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                );
              }
              final availableTypes =
                  items.map((e) => e.typeLabel).toSet().toList()..sort();
              final effectiveType =
                  selectedType == 'ALL' || availableTypes.contains(selectedType)
                      ? selectedType
                      : 'ALL';
              final displayed = effectiveType == 'ALL'
                  ? items
                  : items.where((e) => e.typeLabel == effectiveType).toList();
              _lastDisplayed = displayed;

              return Column(
                children: [
                  if (availableTypes.length > 1)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
                      child: Row(
                        children: [
                          ChoiceChip(
                            showCheckmark: false,
                            label: Text(tr('全部')),
                            selected: effectiveType == 'ALL',
                            onSelected: (selected) {
                              if (selected) {
                                setState(() => selectedType = 'ALL');
                              }
                            },
                          ),
                          const SizedBox(width: 8),
                          for (final t in availableTypes) ...[
                            ChoiceChip(
                              showCheckmark: false,
                              label: Text(t),
                              selected: effectiveType == t,
                              onSelected: (selected) {
                                if (selected) setState(() => selectedType = t);
                              },
                            ),
                            const SizedBox(width: 8),
                          ],
                        ],
                      ),
                    ),
                  Expanded(
                    child: displayed.isEmpty
                        ? Center(child: Text(tr('该分类下暂无内容')))
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                            itemCount: displayed.length,
                            itemBuilder: (context, index) => _buildItemCard(
                              context: context,
                              repository: repository,
                              item: displayed[index],
                            ),
                          ),
                  ),
                ],
              );
            },
          ),
        ),
      ]),
    );
  }

  Widget _buildItemCard({
    required BuildContext context,
    required ArchiveRepository repository,
    required ArchivedItem item,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final itemKey = '${item.type}:${item.id}';
    final isSelected = selectedItems.containsKey(itemKey);
    final updated =
        DateTime.fromMillisecondsSinceEpoch(item.updatedAt, isUtc: true)
            .toLocal();

    void toggleSelection() {
      setState(() {
        if (isSelected) {
          selectedItems.remove(itemKey);
          if (selectedItems.isEmpty) isSelecting = false;
        } else {
          isSelecting = true;
          selectedItems[itemKey] = item;
        }
      });
    }

    return Card(
      elevation: isSelected ? 1 : 0,
      margin: const EdgeInsets.symmetric(vertical: 4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isSelected
              ? scheme.primary
              : scheme.outlineVariant.withValues(alpha: 0.5),
          width: isSelected ? 1.5 : 0.8,
        ),
      ),
      color: isSelected
          ? scheme.primaryContainer.withValues(alpha: 0.25)
          : null,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onLongPress: () {
          HapticFeedback.mediumImpact();
          toggleSelection();
        },
        onTap: isSelecting ? toggleSelection : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (isSelecting)
                    SizedBox(
                      width: 40,
                      height: 40,
                      child: Checkbox(
                        value: isSelected,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(4),
                        ),
                        onChanged: (_) => toggleSelection(),
                      ),
                    )
                  else
                    _typeIcon(item.type, context),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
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
                                item.typeLabel,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.access_time_rounded,
                                  size: 13,
                                  color: scheme.outline,
                                ),
                                const SizedBox(width: 3),
                                Flexible(
                                  child: Text(
                                    DateFormat('yyyy-MM-dd HH:mm')
                                        .format(updated),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: scheme.outline,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (!isSelecting && !showDeleted) ...[
                    IconButton(
                      tooltip: tr('恢复此项'),
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.unarchive_outlined, size: 20),
                      onPressed: () async {
                        await repository.restore(item);
                        await _afterMutation(repository);
                      },
                    ),
                    IconButton(
                      tooltip: tr('移入回收站'),
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        Icons.delete_outline,
                        size: 20,
                        color: scheme.error,
                      ),
                      onPressed: () async {
                        if (await _confirmDelete(context, item)) {
                          await repository.delete(item);
                          await _afterMutation(repository);
                        }
                      },
                    ),
                  ],
                ],
              ),
              if (!isSelecting && showDeleted) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        icon: const Icon(
                          Icons.restore_from_trash_outlined,
                          size: 16,
                        ),
                        label: Text(tr('恢复')),
                        onPressed: () async {
                          await repository.restoreDeleted(item);
                          await _afterMutation(repository);
                        },
                      ),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          foregroundColor: scheme.error,
                        ),
                        icon: const Icon(
                          Icons.delete_forever_outlined,
                          size: 16,
                        ),
                        label: Text(tr('永久删除')),
                        onPressed: () async {
                          if (await _confirmPurge(context, item)) {
                            try {
                              await repository.purgeDeleted(item);
                              await _afterMutation(repository);
                            } on StateError catch (e) {
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(e.message)),
                              );
                            }
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSelectionBottomBar(ArchiveRepository repository) {
    final scheme = Theme.of(context).colorScheme;
    final count = selectedItems.length;
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: scheme.surface,
          border: Border(
            top: BorderSide(
              color: scheme.outlineVariant.withValues(alpha: 0.5),
              width: 0.8,
            ),
          ),
        ),
        child: Row(
          children: showDeleted
              ? [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(
                        Icons.restore_from_trash_outlined,
                        size: 18,
                      ),
                      label: Text(tr('批量恢复 ({0})', [count])),
                      onPressed: count == 0
                          ? null
                          : () => _batchRestoreDeleted(repository),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: scheme.error,
                        foregroundColor: scheme.onError,
                      ),
                      icon: const Icon(Icons.delete_forever_outlined, size: 18),
                      label: Text(tr('彻底删除 ({0})', [count])),
                      onPressed: count == 0
                          ? null
                          : () => _batchPurgeDeleted(repository),
                    ),
                  ),
                ]
              : [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.unarchive_outlined, size: 18),
                      label: Text(tr('批量恢复 ({0})', [count])),
                      onPressed:
                          count == 0 ? null : () => _batchRestore(repository),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: scheme.error,
                        foregroundColor: scheme.onError,
                      ),
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: Text(tr('批量删除 ({0})', [count])),
                      onPressed:
                          count == 0 ? null : () => _batchDelete(repository),
                    ),
                  ),
                ],
        ),
      ),
    );
  }

  Future<void> _batchRestore(ArchiveRepository repository) async {
    final items = selectedItems.values.toList();
    for (final item in items) {
      await repository.restore(item);
    }
    await _finishBatch(tr('已恢复 {0} 项内容', [items.length]));
  }

  Future<void> _batchDelete(ArchiveRepository repository) async {
    final items = selectedItems.values.toList();
    final scheme = Theme.of(context).colorScheme;
    final confirm = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            title: Text(tr('批量删除 {0} 项？', [items.length])),
            content: Text(tr('选中的内容将移入最近删除，可在 30 天内恢复。')),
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
    if (confirm && mounted) {
      for (final item in items) {
        await repository.delete(item);
      }
      await _finishBatch(tr('已移入最近删除 {0} 项', [items.length]));
    }
  }

  Future<void> _batchRestoreDeleted(ArchiveRepository repository) async {
    final items = selectedItems.values.toList();
    for (final item in items) {
      await repository.restoreDeleted(item);
    }
    await _finishBatch(tr('已恢复 {0} 项内容', [items.length]));
  }

  Future<void> _batchPurgeDeleted(ArchiveRepository repository) async {
    final items = selectedItems.values.toList();
    final scheme = Theme.of(context).colorScheme;
    final confirm = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            title: Text(tr('彻底永久删除 {0} 项？', [items.length])),
            content: Text(tr('永久删除后无法恢复，确定彻底删除吗？')),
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
                child: Text(tr('永久删除')),
              ),
            ],
          ),
        ) ??
        false;
    if (confirm && mounted) {
      var deleted = 0;
      var skipped = 0;
      try {
        for (final item in items) {
          try {
            await repository.purgeDeleted(item);
            deleted++;
          } on StateError {
            skipped++;
          }
        }
      } finally {
        final msg = skipped == 0
            ? tr('已彻底删除 {0} 项', [deleted])
            : tr('已彻底删除 {0} 项，{1} 项因存在关联活动行程未删除', [deleted, skipped]);
        await _finishBatch(msg);
      }
    }
  }

  Future<void> _finishBatch(String message) async {
    if (!mounted) return;
    setState(() {
      isSelecting = false;
      selectedItems.clear();
    });
    ref.read(refreshProvider.notifier).state++;
    await refreshReminders(ref);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<bool> _confirmDelete(BuildContext context, ArchivedItem item) async {
    final scheme = Theme.of(context).colorScheme;
    return await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            title: Text(tr('删除{0}？', [item.typeLabel])),
            content: Text(tr('“{0}”会移入最近删除，可在 30 天内恢复。', [item.title])),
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
  }

  Future<bool> _confirmPurge(BuildContext context, ArchivedItem item) async {
    final scheme = Theme.of(context).colorScheme;
    return await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            title: Text(tr('永久删除{0}？', [item.typeLabel])),
            content: Text(tr('“{0}”永久删除后无法恢复。', [item.title])),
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
                child: Text(tr('永久删除')),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _emptyTrash(ArchiveRepository repository) async {
    final items = await repository.deletedItems();
    if (items.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('回收站为空，无需清空'))),
      );
      return;
    }
    if (!mounted) return;
    final scheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            title: Text(tr('清空回收站？')),
            content: Text(tr('将彻底永久删除回收站内的全部 {0} 项内容，此操作无法撤销。', [items.length])),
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
                child: Text(tr('确认清空')),
              ),
            ],
          ),
        ) ??
        false;
    if (confirmed && mounted) {
      var deleted = 0;
      var skipped = 0;
      try {
        for (final item in items) {
          try {
            await repository.purgeDeleted(item);
            deleted++;
          } on StateError {
            skipped++;
          }
        }
      } finally {
        if (mounted) {
          ref.read(refreshProvider.notifier).state++;
        }
        await refreshReminders(ref);
      }
      if (!mounted) return;
      final msg = skipped == 0
          ? tr('回收站已清空')
          : tr('已清空 {0} 项，{1} 项因存在关联活动行程未删除', [deleted, skipped]);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg)),
      );
    }
  }

  Widget _typeIcon(String type, BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final (IconData icon, Color color) = switch (type) {
      'TASK' => (
          Icons.check_circle_outline_rounded,
          isDark ? const Color(0xFF818CF8) : const Color(0xFF3F51B5),
        ),
      'GOAL' => (
          Icons.flag_outlined,
          isDark ? const Color(0xFFF472B6) : const Color(0xFFE91E63),
        ),
      'PROJECT' => (
          Icons.folder_outlined,
          isDark ? const Color(0xFFFB923C) : const Color(0xFFEA580C),
        ),
      'SAVED_ITEM' => (
          Icons.description_outlined,
          isDark ? const Color(0xFF2DD4BF) : const Color(0xFF0D9488),
        ),
      'EVENT' => (
          Icons.event_outlined,
          isDark ? const Color(0xFFC084FC) : const Color(0xFF9333EA),
        ),
      'LIST' => (
          Icons.checklist_outlined,
          isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7),
        ),
      'HABIT' => (
          Icons.repeat_rounded,
          isDark ? const Color(0xFF34D399) : const Color(0xFF059669),
        ),
      'COURSE' || 'COURSE_SCHEDULE' => (
          Icons.school_outlined,
          isDark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB),
        ),
      'RELATIONSHIP' => (
          Icons.favorite_outline,
          isDark ? const Color(0xFFFB7185) : const Color(0xFFE11D48),
        ),
      'ANNIVERSARY' => (
          Icons.cake_outlined,
          isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706),
        ),
      'LOCATION' => (
          Icons.place_outlined,
          isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626),
        ),
      'TRIP' => (
          Icons.luggage_outlined,
          isDark ? const Color(0xFF2DD4BF) : const Color(0xFF0F766E),
        ),
      _ => (
          Icons.archive_outlined,
          isDark ? const Color(0xFF94A3B8) : const Color(0xFF607D8B),
        ),
    };
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, color: color, size: 21),
    );
  }
}
