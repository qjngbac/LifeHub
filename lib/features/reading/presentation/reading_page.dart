import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/reading/data/reading_repository.dart';
import 'package:lifehub/features/reading/domain/reading_models.dart';
import 'package:lifehub/features/reading/presentation/reading_detail_page.dart';
import 'package:lifehub/features/reading/presentation/reading_form.dart';
import 'package:lifehub/shared/ui/actionable_empty_state.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class ReadingPage extends ConsumerStatefulWidget {
  const ReadingPage({super.key});

  @override
  ConsumerState<ReadingPage> createState() => _ReadingPageState();
}

class _ReadingPageState extends ConsumerState<ReadingPage> {
  final TextEditingController _searchController = TextEditingController();
  var query = '';
  ReadingType? selectedType;
  var statusFilter = 'ALL';
  var revision = 0;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _notifyRefresh() {
    ref.read(refreshProvider.notifier).state++;
    if (mounted) setState(() => revision++);
  }

  @override
  Widget build(BuildContext context) {
    final globalRefresh = ref.watch(refreshProvider);
    final repository = ReadingRepository(ref.read(databaseProvider));
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('阅读进度')),
        actions: [
          if (selectedType != null || statusFilter != 'ALL')
            TextButton(
              onPressed: () {
                setState(() {
                  selectedType = null;
                  statusFilter = 'ALL';
                });
              },
              child: Text(tr('重置筛选')),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _add(repository),
        icon: const Icon(Icons.add),
        label: Text(tr('添加读物')),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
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
              hintText: tr('搜索书名、作者或备注'),
              leading: const Icon(Icons.search),
              trailing: [
                if (query.isNotEmpty)
                  IconButton(
                    tooltip: tr('清空搜索'),
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () {
                      _searchController.clear();
                      setState(() => query = '');
                    },
                  ),
              ],
              onChanged: (value) => setState(() => query = value),
            ),
          ),
          Expanded(
            child: query.trim().isNotEmpty
                ? _buildSearchResults(repository, globalRefresh)
                : _buildHomeContent(repository, globalRefresh),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchResults(ReadingRepository repository, int globalRefresh) {
    return FutureBuilder<List<ReadingItemEntry>>(
      key: ValueKey('$revision-$globalRefresh-$query'),
      future: repository.search(query),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(tr('搜索失败，请重试')),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => setState(() => revision++),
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
        final rows = snapshot.data!;
        if (rows.isEmpty) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.search_off_rounded,
                  size: 56,
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
                const SizedBox(height: 12),
                Text(
                  tr('未找到与 "{0}" 相关的读物', [query]),
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.outline,
                  ),
                ),
              ],
            ),
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
          itemCount: rows.length,
          itemBuilder: (context, index) =>
              _buildBookItemCard(repository, rows[index]),
        );
      },
    );
  }

  Widget _buildHomeContent(ReadingRepository repository, int globalRefresh) {
    return FutureBuilder<List<ReadingItemEntry>>(
      key: ValueKey('$revision-$globalRefresh'),
      future: repository.list(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(tr('加载阅读记录失败')),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => setState(() => revision++),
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
        final allRows = snapshot.data!;
        if (allRows.isEmpty) {
          return ActionableEmptyState(
            icon: Icons.menu_book_rounded,
            title: tr('还没有阅读记录'),
            message: tr('记录正在阅读的小说、图书或论文，\n随手打卡不再遗忘进度。'),
            actionLabel: tr('添加第一本读物'),
            onAction: () => _add(repository),
          );
        }

        final scopeRows = selectedType == null
            ? allRows
            : allRows
                .where((r) => _parseType(r.readingType) == selectedType)
                .toList();

        var filteredRows = [...scopeRows];
        if (statusFilter != 'ALL') {
          filteredRows =
              filteredRows.where((r) => r.status == statusFilter).toList();
        }
        filteredRows.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

        final theme = Theme.of(context);
        final isDark = theme.brightness == Brightness.dark;
        final textScale =
            MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.6);
        final categoryTileHeight = 94.0 + (textScale - 1.0) * 38.0;

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
          children: [
            // 1. 读物分类网格（两行6个分类：全部 + 5个类型，按字体缩放自适应高度）
            _SectionTitle(
              tr('读物分类'),
              action: selectedType != null
                  ? TextButton(
                      onPressed: () => setState(() => selectedType = null),
                      child: Text(tr('显示全部')),
                    )
                  : null,
            ),
            GridView.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
                mainAxisExtent: categoryTileHeight,
              ),
              itemCount: 1 + ReadingType.values.length,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemBuilder: (context, index) {
                if (index == 0) {
                  return _buildCategoryCard(
                    null,
                    allRows.length,
                    selectedType == null,
                  );
                }
                final t = ReadingType.values[index - 1];
                final count = allRows
                    .where((r) => _parseType(r.readingType) == t)
                    .length;
                return _buildCategoryCard(t, count, selectedType == t);
              },
            ),
            const SizedBox(height: 12),

            // 2. 按状态查看胶囊栏（覆盖全部 5 种状态，与当前分类联动统计）
            _SectionTitle(tr('按状态查看')),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _buildStatusChip(
                  'ALL',
                  tr('全部'),
                  scopeRows.length,
                  theme.colorScheme.primary,
                ),
                _buildStatusChip(
                  'READING',
                  tr('在读'),
                  scopeRows.where((r) => r.status == 'READING').length,
                  isDark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB),
                ),
                _buildStatusChip(
                  'PLANNED',
                  tr('想读'),
                  scopeRows.where((r) => r.status == 'PLANNED').length,
                  isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706),
                ),
                _buildStatusChip(
                  'COMPLETED',
                  tr('已读完'),
                  scopeRows.where((r) => r.status == 'COMPLETED').length,
                  isDark ? const Color(0xFF34D399) : const Color(0xFF059669),
                ),
                _buildStatusChip(
                  'PAUSED',
                  tr('搁置'),
                  scopeRows.where((r) => r.status == 'PAUSED').length,
                  isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                ),
                _buildStatusChip(
                  'DROPPED',
                  tr('弃读'),
                  scopeRows.where((r) => r.status == 'DROPPED').length,
                  theme.colorScheme.error,
                ),
              ],
            ),
            const SizedBox(height: 14),

            // 3. 读物列表
            _SectionTitle(
              selectedType != null
                  ? '${readingTypeLabel(selectedType!)} · ${_statusName(statusFilter)} (${filteredRows.length})'
                  : tr('{0}读物 ({1})', [_statusName(statusFilter), filteredRows.length]),
            ),
            if (filteredRows.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 36),
                child: Center(
                  child: Text(
                    tr('当前分类与状态下暂无读物'),
                    style: TextStyle(
                      color: theme.colorScheme.outline,
                    ),
                  ),
                ),
              )
            else
              for (final row in filteredRows)
                _buildBookItemCard(repository, row),
          ],
        );
      },
    );
  }

  Widget _buildCategoryCard(ReadingType? t, int count, bool isSelected) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final color = t == null
        ? colorScheme.primary
        : readingTypeColor(t, theme.brightness);
    final icon = t == null ? Icons.auto_stories_rounded : readingTypeIcon(t);
    final label = t == null ? tr('全部') : readingTypeLabel(t);

    return Material(
      color: isSelected
          ? color.withValues(alpha: 0.16)
          : colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: isSelected
              ? color
              : colorScheme.outlineVariant.withValues(alpha: 0.45),
          width: isSelected ? 1.4 : 0.8,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => selectedType = t),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 19, color: color),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                  color: isSelected ? color : colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                tr('{0} 本', [count]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: isSelected ? color : colorScheme.outline,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatusChip(
    String statusKey,
    String label,
    int count,
    Color dotColor,
  ) {
    final isSelected = statusFilter == statusKey;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return ActionChip(
      avatar: Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(
          color: dotColor,
          shape: BoxShape.circle,
        ),
      ),
      label: Text('$label $count'),
      backgroundColor: isSelected
          ? colorScheme.primaryContainer
          : colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
      side: BorderSide(
        color: isSelected
            ? colorScheme.primary
            : colorScheme.outlineVariant.withValues(alpha: 0.45),
        width: isSelected ? 1.2 : 0.8,
      ),
      labelStyle: TextStyle(
        fontSize: 12.5,
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        color:
            isSelected ? colorScheme.onPrimaryContainer : colorScheme.onSurface,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
      onPressed: () => setState(() => statusFilter = statusKey),
    );
  }

  Widget _buildBookItemCard(
    ReadingRepository repository,
    ReadingItemEntry row,
  ) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final effectiveTotal = row.progressUnit == 'PERCENT'
        ? (row.totalProgress ?? 100)
        : row.totalProgress;
    final hasTotal = effectiveTotal != null && effectiveTotal > 0;
    final fraction = hasTotal
        ? (row.currentProgress / effectiveTotal).clamp(0.0, 1.0)
        : null;
    final percent =
        fraction != null ? (fraction * 100).toStringAsFixed(0) : null;
    final unit = readingUnitLabel(row.progressUnit);
    final isFinished = row.status == 'COMPLETED' ||
        (hasTotal && row.currentProgress >= effectiveTotal);
    final typeEnum = _parseType(row.readingType);
    final doneColor =
        isDark ? const Color(0xFF34D399) : const Color(0xFF059669);
    final ratingFg =
        isDark ? const Color(0xFFFCD34D) : const Color(0xFFB45309);
    final ratingBg =
        isDark ? const Color(0xFF451A03) : const Color(0xFFFEF3C7);

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.45),
          width: 0.8,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ReadingDetailPage(itemId: row.id),
            ),
          );
          if (mounted) setState(() => revision++);
        },
        onLongPress: () => _showBookActionsSheet(repository, row),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildBookCover(typeEnum, size: const Size(42, 56)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          row.title,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            height: 1.3,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (row.author?.isNotEmpty == true)
                              Text(
                                row.author!,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: colorScheme.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '${readingTypeLabel(typeEnum)} · $unit',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: colorScheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            if (row.rating != null)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: ratingBg,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.star_rounded,
                                      size: 11,
                                      color: ratingFg,
                                    ),
                                    const SizedBox(width: 2),
                                    Text(
                                      '${row.rating}',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        color: ratingFg,
                                        fontWeight: FontWeight.bold,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            if (row.status == 'PAUSED' ||
                                row.status == 'DROPPED')
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: row.status == 'DROPPED'
                                      ? colorScheme.errorContainer
                                      : colorScheme.surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  readingStatusLabel(row.status),
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: row.status == 'DROPPED'
                                        ? colorScheme.onErrorContainer
                                        : colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  if (isFinished)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: doneColor.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.check_circle_rounded,
                            size: 14,
                            color: doneColor,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            tr('已读完'),
                            style: TextStyle(
                              fontSize: 12,
                              color: doneColor,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: tr('修改进度'),
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.edit_note_rounded, size: 22),
                          onPressed: () => _editProgress(repository, row),
                        ),
                        IconButton.filledTonal(
                          tooltip: tr('进度+1'),
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.add_rounded, size: 20),
                          onPressed: () async {
                            HapticFeedback.lightImpact();
                            try {
                              await repository.updateProgress(
                                row.id,
                                row.currentProgress + 1,
                              );
                              _notifyRefresh();
                            } catch (e) {
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      tr('更新失败：{0}', [e is RangeError ? tr('已达全书总数') : e.toString()]),
                                    ),
                                  ),
                                );
                              }
                            }
                          },
                        ),
                      ],
                    ),
                ],
              ),
              if (row.notes?.isNotEmpty == true) ...[
                const SizedBox(height: 6),
                Text(
                  row.notes!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.outline,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              if (fraction != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: fraction,
                    minHeight: 6,
                    backgroundColor:
                        colorScheme.outlineVariant.withValues(alpha: 0.25),
                  ),
                ),
                const SizedBox(height: 5),
              ],
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(4),
                      onTap: () => _editProgress(repository, row),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: 2,
                          horizontal: 4,
                        ),
                        child: Text(
                          hasTotal
                              ? tr('进度：{0} / {1} {2}', [row.currentProgress, effectiveTotal, unit])
                              : tr('已读：{0} {1}', [row.currentProgress, unit]),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.primary,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (percent != null)
                    Text(
                      '$percent%',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colorScheme.outline,
                        fontWeight: FontWeight.bold,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBookCover(ReadingType typeEnum, {required Size size}) {
    final theme = Theme.of(context);
    final accent = readingTypeColor(typeEnum, theme.brightness);
    return Container(
      width: size.width,
      height: size.height,
      decoration: BoxDecoration(
        color: accent.withValues(
          alpha: theme.brightness == Brightness.dark ? 0.18 : 0.12,
        ),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: accent.withValues(alpha: 0.3),
          width: 0.8,
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: 4,
            child: Container(
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.45),
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(8),
                  bottomLeft: Radius.circular(8),
                ),
              ),
            ),
          ),
          Center(
            child: Icon(
              readingTypeIcon(typeEnum),
              color: accent,
              size: size.width * 0.45,
            ),
          ),
        ],
      ),
    );
  }

  void _showBookActionsSheet(
    ReadingRepository repository,
    ReadingItemEntry row,
  ) {
    final scheme = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              margin: const EdgeInsets.only(top: 10, bottom: 4),
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: scheme.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      row.title,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.edit_note_rounded),
              title: Text(tr('更新阅读进度')),
              onTap: () {
                Navigator.pop(sheetCtx);
                _editProgress(repository, row);
              },
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: Text(tr('编辑读物信息')),
              onTap: () async {
                Navigator.pop(sheetCtx);
                final draft = await showReadingForm(context, current: row);
                if (draft == null) return;
                await repository.update(row.id, draft);
                _notifyRefresh();
              },
            ),
            ListTile(
              leading: Icon(Icons.delete_outline, color: scheme.error),
              title: Text(tr('删除读物'), style: TextStyle(color: scheme.error)),
              onTap: () {
                Navigator.pop(sheetCtx);
                _confirmDelete(repository, row);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editProgress(
    ReadingRepository repository,
    ReadingItemEntry row,
  ) async {
    final unit = readingUnitLabel(row.progressUnit);
    final next = await showReadingProgressDialog(
      context,
      item: row,
      titlePrefix: tr('更新'),
    );
    if (next != null && mounted) {
      try {
        await repository.updateProgress(row.id, next);
        _notifyRefresh();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(tr('已更新《{0}》进度至 {1} {2}', [row.title, next, unit])),
              duration: const Duration(seconds: 2),
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                tr('更新进度失败：{0}', [e is RangeError ? tr('进度不能超过全书总数') : e.toString()]),
              ),
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
          );
        }
      }
    }
  }

  Future<void> _confirmDelete(
    ReadingRepository repository,
    ReadingItemEntry row,
  ) async {
    final scheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('删除读物')),
        content: Text(
          tr('确定删除《{0}》吗？删除后将不再出现在阅读列表和搜索中。', [row.title]),
        ),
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
    );
    if (confirmed == true && mounted) {
      await repository.delete(row.id);
      _notifyRefresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('已删除《{0}》', [row.title]))),
        );
      }
    }
  }

  Future<void> _add(ReadingRepository repository) async {
    final draft = await showReadingForm(context);
    if (draft == null) return;
    await repository.create(draft);
    _notifyRefresh();
  }

  ReadingType _parseType(String typeStr) {
    return ReadingType.values.firstWhere(
      (e) => e.name.toUpperCase() == typeStr.toUpperCase(),
      orElse: () => ReadingType.novel,
    );
  }

  String _statusName(String status) => switch (status) {
        'ALL' => tr('全部'),
        'READING' => tr('在读'),
        'PLANNED' => tr('想读'),
        'COMPLETED' => tr('已读完'),
        'PAUSED' => tr('搁置'),
        'DROPPED' => tr('弃读'),
        _ => status,
      };
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title, {this.action});
  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              title,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.2,
                  ),
            ),
          ),
          ?action,
        ],
      ),
    );
  }
}
