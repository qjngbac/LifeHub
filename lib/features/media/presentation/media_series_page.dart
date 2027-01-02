import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/media/data/media_repository.dart';
import 'package:lifehub/features/media/domain/media_models.dart';
import 'package:lifehub/features/media/presentation/media_editors.dart';
import 'package:lifehub/features/media/presentation/media_entry_page.dart';
import 'package:lifehub/features/media/presentation/media_ui_helpers.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class MediaSeriesPage extends ConsumerStatefulWidget {
  const MediaSeriesPage({required this.seriesId, super.key});
  final String seriesId;

  @override
  ConsumerState<MediaSeriesPage> createState() => _MediaSeriesPageState();
}

class _MediaSeriesPageState extends ConsumerState<MediaSeriesPage> {
  var revision = 0;
  var reordering = false;
  MediaRepository get repository => MediaRepository(ref.read(databaseProvider));

  void _bumpRefresh() {
    if (!mounted) return;
    setState(() => revision++);
    ref.read(refreshProvider.notifier).state++;
  }

  @override
  Widget build(BuildContext context) {
    final globalRefresh = ref.watch(refreshProvider);
    return FutureBuilder<_SeriesData?>(
      key: ValueKey('$revision-$globalRefresh'),
      future: _load(),
      builder: (context, snapshot) {
        final data = snapshot.data;
        return Scaffold(
          appBar: AppBar(
            titleSpacing: 0,
            title: MediaMarqueeText(data?.series.title ?? tr('影视系列')),
            actions: data == null
                ? null
                : [
                    if (data.entries.length > 1)
                      IconButton(
                        tooltip: reordering ? tr('完成调整') : tr('调整顺序'),
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(
                          minWidth: 38,
                          minHeight: 40,
                        ),
                        icon: Icon(reordering ? Icons.check : Icons.swap_vert),
                        onPressed: () =>
                            setState(() => reordering = !reordering),
                      ),
                    IconButton(
                      tooltip:
                          data.series.category == MediaCategory.movie.dbValue
                          ? tr('批量添加影片')
                          : tr('批量添加作品'),
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 38,
                        minHeight: 40,
                      ),
                      icon: const Icon(Icons.playlist_add),
                      onPressed: () => _batchAddSeasons(data.series),
                    ),
                    IconButton(
                      tooltip: tr('修改系列'),
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 38,
                        minHeight: 40,
                      ),
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => _edit(data.series),
                    ),
                    PopupMenuButton<String>(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      onSelected: (value) {
                        if (value == 'delete') _delete(data.series);
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: 'delete',
                          child: Text(
                            tr('删除系列'),
                            style: TextStyle(color: Colors.red),
                          ),
                        ),
                      ],
                    ),
                  ],
          ),
          floatingActionButton: data == null
              ? null
              : FloatingActionButton.extended(
                  onPressed: () => _addEntry(data.series),
                  icon: const Icon(Icons.add),
                  label: Text(tr('添加作品')),
                ),
          body: snapshot.connectionState != ConnectionState.done
              ? const Center(child: CircularProgressIndicator())
              : data == null
              ? Center(child: Text(tr('系列不存在或已删除')))
              : data.entries.isEmpty
              ? ListView(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
                  children: [
                    if (_seriesHasMeta(data.series))
                      _SeriesSummaryCard(
                        series: data.series,
                        summary: data.summary,
                        onContinue: () {},
                      ),
                    Padding(
                      padding: const EdgeInsets.only(top: 48),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(tr('系列里还没有作品')),
                            const SizedBox(height: 12),
                            FilledButton.icon(
                              onPressed: () => _addEntry(data.series),
                              icon: const Icon(Icons.add),
                              label: Text(tr('添加第一项')),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                )
              : Column(
                  children: [
                    _SeriesSummaryCard(
                      series: data.series,
                      summary: data.summary,
                      onContinue: () => _openEntry(data.summary.current!),
                      onQuickStep: data.summary.current == null
                          ? null
                          : () => _stepEpisode(data.summary.current!),
                    ),
                    if (reordering)
                      Padding(
                        padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(tr('拖动右侧手柄调整观看顺序')),
                        ),
                      ),
                    Expanded(
                      child: ReorderableListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 96),
                        buildDefaultDragHandles: false,
                        itemCount: data.entries.length,
                        onReorderItem: (oldIndex, newIndex) =>
                            _reorder(data.entries, oldIndex, newIndex),
                        itemBuilder: (context, index) {
                          final entry = data.entries[index];
                          final category = MediaCategory.fromDb(entry.category);
                          final isCompleted =
                              entry.watchStatus ==
                              MediaWatchStatus.completed.dbValue;
                          final isWatching =
                              entry.watchStatus ==
                              MediaWatchStatus.watching.dbValue;
                          final usesEpisodes = MediaEntryType.fromDb(
                            entry.entryType,
                          ).usesEpisodeProgress;
                          final nextEp = usesEpisodes
                              ? MediaProgressRules.nextEpisode(
                                  completed: entry.completedEpisodes,
                                  total: entry.totalEpisodes,
                                )
                              : null;
                          final hasOwnCover =
                              entry.coverPath != null &&
                              entry.coverPath!.trim().isNotEmpty &&
                              File(entry.coverPath!).existsSync();

                          return Card(
                            key: ValueKey(entry.id),
                            elevation: 0,
                            margin: const EdgeInsets.only(bottom: 8),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: BorderSide(
                                color: isWatching
                                    ? Theme.of(
                                        context,
                                      ).colorScheme.primary.withValues(
                                        alpha: 0.5,
                                      )
                                    : Theme.of(context)
                                          .colorScheme
                                          .outlineVariant
                                          .withValues(alpha: 0.4),
                                width: isWatching ? 1.5 : 1.0,
                              ),
                            ),
                            child: ListTile(
                              leading: hasOwnCover
                                  ? MediaCoverThumbnail(
                                      category: category,
                                      coverPath: entry.coverPath,
                                      width: 36,
                                      height: 50,
                                      borderRadius: 8,
                                    )
                                  : CircleAvatar(
                                      backgroundColor: isCompleted
                                          ? Colors.green.withValues(alpha: 0.15)
                                          : isWatching
                                          ? Theme.of(
                                              context,
                                            ).colorScheme.primaryContainer
                                          : Theme.of(context)
                                                .colorScheme
                                                .surfaceContainerHighest,
                                      foregroundColor: isCompleted
                                          ? Colors.green
                                          : isWatching
                                          ? Theme.of(
                                              context,
                                            ).colorScheme.onPrimaryContainer
                                          : Theme.of(
                                              context,
                                            ).colorScheme.onSurfaceVariant,
                                      child: isCompleted
                                          ? const Icon(Icons.check, size: 18)
                                          : Text(
                                              '${index + 1}',
                                              style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                    ),
                              title: MediaMarqueeText(
                                mediaEntryDisplayTitle(entry),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: MediaMarqueeText(
                                '${MediaEntryType.fromDb(entry.entryType).label} · ${mediaProgressText(entry)}'
                                '${entry.rating != null ? ' · ★ ${entry.rating}' : ''}',
                              ),
                              trailing: reordering
                                  ? ReorderableDragStartListener(
                                      index: index,
                                      child: const Padding(
                                        padding: EdgeInsets.all(12),
                                        child: Icon(Icons.drag_handle),
                                      ),
                                    )
                                  : Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (!isCompleted &&
                                            usesEpisodes &&
                                            nextEp != null) ...[
                                          FilledButton.tonal(
                                            key: ValueKey(
                                              'series-step-${entry.id}',
                                            ),
                                            style: FilledButton.styleFrom(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 10,
                                                  ),
                                              visualDensity:
                                                  VisualDensity.compact,
                                              minimumSize: const Size(40, 30),
                                            ),
                                            onPressed: () =>
                                                _stepEpisode(entry),
                                            child: Text(
                                              tr('+1 集'),
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                        ] else if (!isCompleted &&
                                            !usesEpisodes) ...[
                                          FilledButton.tonal(
                                            key: ValueKey(
                                              'series-movie-${entry.id}',
                                            ),
                                            style: FilledButton.styleFrom(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 10,
                                                  ),
                                              visualDensity:
                                                  VisualDensity.compact,
                                              minimumSize: const Size(40, 30),
                                            ),
                                            onPressed: () =>
                                                _updateMovie(entry),
                                            child: Text(
                                              tr('记进度'),
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                        ],
                                        const Icon(
                                          Icons.chevron_right,
                                          size: 20,
                                        ),
                                      ],
                                    ),
                              onTap: reordering
                                  ? null
                                  : () => _openEntry(entry),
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

  Future<_SeriesData?> _load() async {
    final series = await repository.getSeries(widget.seriesId);
    if (series == null) return null;
    final entries = await repository.listEntries(seriesId: series.id);
    return _SeriesData(
      series: series,
      entries: entries,
      summary: MediaSeriesSummary.fromEntries(entries),
    );
  }

  Future<void> _openEntry(MediaEntry entry) async {
    final deleted = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => MediaEntryPage(entryId: entry.id)),
    );
    if (deleted == true && mounted) {
      showDeletedEntryUndo(
        context,
        repository,
        entry,
        onRestored: _bumpRefresh,
      );
    }
    _bumpRefresh();
  }

  Future<void> _stepEpisode(MediaEntry entry) async {
    final next = MediaProgressRules.nextEpisode(
      completed: entry.completedEpisodes,
      total: entry.totalEpisodes,
    );
    if (next == null) return;
    HapticFeedback.lightImpact();
    final updated = await repository.stepEpisodeProgress(entry.id, delta: 1);
    if (!mounted) return;
    if (updated.watchStatus == MediaWatchStatus.completed.dbValue) {
      final following = await repository.nextEntry(entry.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              following != null
                  ? tr('已完成《{0}》；下一项：{1}', [entry.title, following.title])
                  : tr('《{0}》已全部完结！🎉', [entry.title]),
            ),
            action: following == null
                ? null
                : SnackBarAction(
                    label: tr('继续'),
                    onPressed: () => _openEntry(following),
                  ),
          ),
        );
    }
    _bumpRefresh();
  }

  Future<void> _updateMovie(MediaEntry entry) async {
    final seconds = await showMovieProgressDialog(context, entry);
    if (seconds == null || !mounted) return;
    await repository.updateMoviePosition(entry.id, seconds);
    _bumpRefresh();
  }

  Future<void> _edit(MediaSeriesEntry series) async {
    await showMediaSeriesEditor(context, repository, existing: series);
    _bumpRefresh();
  }

  Future<void> _addEntry(MediaSeriesEntry series) async {
    await showMediaEntryEditor(
      context,
      repository,
      presetCategory: MediaCategory.fromDb(series.category),
      presetSeriesId: series.id,
    );
    _bumpRefresh();
  }

  Future<void> _batchAddSeasons(MediaSeriesEntry series) async {
    final created = await showMediaSeriesBatchEditor(
      context,
      repository,
      series: series,
    );
    if (created == null || !mounted) return;
    _bumpRefresh();
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(tr('已添加 {0} 项', [created.length]))));
  }

  Future<void> _reorder(
    List<MediaEntry> entries,
    int oldIndex,
    int newIndex,
  ) async {
    final reordered = [...entries];
    final entry = reordered.removeAt(oldIndex);
    final targetIndex = oldIndex < newIndex ? newIndex - 1 : newIndex;
    reordered.insert(targetIndex, entry);
    await repository.reorderEntries(
      widget.seriesId,
      reordered.map((item) => item.id).toList(),
    );
    _bumpRefresh();
  }

  Future<void> _delete(MediaSeriesEntry series) async {
    var deleteEntries = false;
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(tr('删除系列《{0}》？', [series.title])),
          content: RadioGroup<bool>(
            groupValue: deleteEntries,
            onChanged: (value) =>
                setDialogState(() => deleteEntries = value ?? false),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                RadioListTile<bool>(
                  value: false,
                  title: Text(tr('仅删除系列')),
                  subtitle: Text(tr('作品保留并转为独立作品（推荐）')),
                ),
                RadioListTile<bool>(value: true, title: Text(tr('删除系列及全部作品'))),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(tr('取消')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(tr('确认删除')),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
    await repository.deleteSeries(series.id, deleteEntries: deleteEntries);
    if (mounted) {
      ref.read(refreshProvider.notifier).state++;
      Navigator.pop(context, true);
    }
  }
}

bool _seriesHasMeta(MediaSeriesEntry series) =>
    series.releaseYear != null ||
    series.rating != null ||
    (series.description != null && series.description!.trim().isNotEmpty) ||
    (series.note != null && series.note!.trim().isNotEmpty) ||
    (series.coverPath != null && series.coverPath!.trim().isNotEmpty);

class _SeriesSummaryCard extends StatefulWidget {
  const _SeriesSummaryCard({
    required this.series,
    required this.summary,
    required this.onContinue,
    this.onQuickStep,
  });

  final MediaSeriesEntry series;
  final MediaSeriesSummary summary;
  final VoidCallback onContinue;
  final VoidCallback? onQuickStep;

  @override
  State<_SeriesSummaryCard> createState() => _SeriesSummaryCardState();
}

class _SeriesSummaryCardState extends State<_SeriesSummaryCard> {
  var _metaExpanded = false;

  @override
  Widget build(BuildContext context) {
    final series = widget.series;
    final summary = widget.summary;
    final category = MediaCategory.fromDb(series.category);
    final counts = <String>[
      if (summary.seasonCount > 0) tr('{0} 季', [summary.seasonCount]),
      if (summary.movieCount > 0) tr('{0} 部影片', [summary.movieCount]),
      if (summary.specialCount > 0) tr('{0} 项番外', [summary.specialCount]),
    ].join(' · ');
    final titleText = counts.isEmpty ? tr('共 {0} 部作品', [summary.totalEntries]) : counts;
    final progressText = summary.hasEpisodeProgress
        ? tr('已看 {0}/{1} 集', [summary.completedEpisodes, summary.totalEpisodes])
        : tr('{0}/{1} 部完成', [summary.completedEntries, summary.totalEntries]);
    final progress = summary.hasEpisodeProgress
        ? summary.totalEpisodes <= 0
              ? 0.0
              : summary.completedEpisodes / summary.totalEpisodes
        : summary.totalEntries <= 0
        ? 0.0
        : summary.completedEntries / summary.totalEntries;
    final current = summary.current;
    final currentUsesEpisodes =
        current != null &&
        MediaEntryType.fromDb(current.entryType).usesEpisodeProgress;
    final currentNext = currentUsesEpisodes
        ? MediaProgressRules.nextEpisode(
            completed: current.completedEpisodes,
            total: current.totalEpisodes,
          )
        : null;
    final coverPath = series.coverPath;
    final hasCover =
        coverPath != null &&
        coverPath.trim().isNotEmpty &&
        File(coverPath).existsSync();
    final hasDescription =
        series.description != null && series.description!.trim().isNotEmpty;
    final hasNote = series.note != null && series.note!.trim().isNotEmpty;
    final totalTextLength =
        (series.description?.length ?? 0) + (series.note?.length ?? 0);
    final needsCollapse = totalTextLength > 80;

    return Card(
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: Theme.of(
            context,
          ).colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 4,
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: mediaCategoryGradient(category)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MediaCoverThumbnail(
                      category: category,
                      coverPath: coverPath,
                      width: hasCover ? 52 : 42,
                      height: hasCover ? 74 : 42,
                      borderRadius: 12,
                      iconSize: 22,
                      fallbackIcon: Icons.video_collection_rounded,
                      onTap: hasCover
                          ? () => showMediaCoverPreview(
                              context,
                              coverPath: coverPath,
                              title: series.title,
                            )
                          : null,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            titleText,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            progressText,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                          ),
                          if (series.releaseYear != null ||
                              series.rating != null) ...[
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (series.releaseYear != null)
                                  Text(
                                    tr('{0}年', [series.releaseYear]),
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelMedium
                                        ?.copyWith(
                                          color: Theme.of(
                                            context,
                                          ).colorScheme.onSurfaceVariant,
                                        ),
                                  ),
                                if (series.rating != null)
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.star_rounded,
                                        color: Colors.amber,
                                        size: 16,
                                      ),
                                      const SizedBox(width: 2),
                                      Text(
                                        tr('评分：{0} / 10', [series.rating]),
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelMedium
                                            ?.copyWith(
                                              fontWeight: FontWeight.bold,
                                            ),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                          ],
                          if (summary.unknownEpisodeTotals > 0)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                tr('{0} 项未填总集数', [summary.unknownEpisodeTotals]),
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.outline,
                                    ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (hasDescription || hasNote) ...[
                  const SizedBox(height: 10),
                  if (hasDescription)
                    Text(
                      series.description!,
                      maxLines: needsCollapse && !_metaExpanded ? 2 : null,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  if (hasNote) ...[
                    if (hasDescription) const SizedBox(height: 4),
                    Text(
                      tr('备注：{0}', [series.note!]),
                      maxLines: needsCollapse && !_metaExpanded ? 2 : null,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  if (needsCollapse)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          minimumSize: const Size(0, 28),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () =>
                            setState(() => _metaExpanded = !_metaExpanded),
                        child: Text(_metaExpanded ? tr('收起简介') : tr('展开全部')),
                      ),
                    ),
                ],
                if (summary.totalEntries > 0) ...[
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: progress.clamp(0.0, 1.0),
                      minHeight: 5,
                      backgroundColor: Theme.of(
                        context,
                      ).colorScheme.outlineVariant.withValues(alpha: 0.3),
                    ),
                  ),
                ],
                if (summary.hasEpisodeProgress &&
                    summary.movieCount > 0 &&
                    summary.seasonCount + summary.specialCount > 0) ...[
                  const SizedBox(height: 6),
                  Text(
                    tr('影片 {0}/{1} 已看', [summary.completedMovies, summary.movieCount]),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
                if (current != null) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      FilledButton.tonalIcon(
                        icon: const Icon(Icons.play_arrow_rounded, size: 18),
                        onPressed: widget.onContinue,
                        label: Text(_continueLabel(current)),
                      ),
                      if (currentNext != null && widget.onQuickStep != null)
                        OutlinedButton(
                          onPressed: widget.onQuickStep,
                          child: Text(tr('看完第 {0} 集', [currentNext])),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _continueLabel(MediaEntry entry) {
  final badge = mediaEntryTypeBadgeLabel(entry);
  if (!MediaEntryType.fromDb(entry.entryType).usesEpisodeProgress) {
    return entry.watchStatus == MediaWatchStatus.completed.dbValue
        ? tr('查看{0}', [badge])
        : tr('继续{0}', [badge]);
  }
  final next = MediaProgressRules.nextEpisode(
    completed: entry.completedEpisodes,
    total: entry.totalEpisodes,
  );
  if (entry.completedEpisodes <= 0) return tr('开始{0}', [badge]);
  if (next != null) return tr('继续{0} · 第 {1} 集', [badge, next]);
  return tr('查看{0}', [badge]);
}

class _SeriesData {
  const _SeriesData({
    required this.series,
    required this.entries,
    required this.summary,
  });
  final MediaSeriesEntry series;
  final List<MediaEntry> entries;
  final MediaSeriesSummary summary;
}
