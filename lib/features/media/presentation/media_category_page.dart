import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/media/application/media_preferences.dart';
import 'package:lifehub/features/media/data/media_repository.dart';
import 'package:lifehub/features/media/domain/media_models.dart';
import 'package:lifehub/features/media/presentation/media_editors.dart';
import 'package:lifehub/features/media/presentation/media_entry_page.dart';
import 'package:lifehub/features/media/presentation/media_series_page.dart';
import 'package:lifehub/features/media/presentation/media_ui_helpers.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:lifehub/l10n/app_localizations.dart';

export 'package:lifehub/features/media/presentation/media_ui_helpers.dart'
    show mediaProgressText;

class MediaCategoryPage extends ConsumerStatefulWidget {
  const MediaCategoryPage({
    this.category,
    this.initialCategory,
    this.initialStatus,
    super.key,
  });

  /// Backwards-compatible alias for callers that open one category directly.
  final MediaCategory? category;
  final MediaCategory? initialCategory;
  final MediaWatchStatus? initialStatus;

  @override
  ConsumerState<MediaCategoryPage> createState() => _MediaCategoryPageState();
}

class _MediaCategoryPageState extends ConsumerState<MediaCategoryPage> {
  MediaCategory? category;
  MediaWatchStatus? status;
  MediaSortMode sortMode = MediaSortMode.recent;
  var revision = 0;

  @override
  void initState() {
    super.initState();
    category = widget.initialCategory ?? widget.category;
    status = widget.initialStatus;
    _loadSavedSortMode();
  }

  Future<void> _loadSavedSortMode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = MediaPreferences(prefs).loadSortMode();
      if (mounted && saved != sortMode) {
        setState(() => sortMode = saved);
      }
    } catch (_) {
      // Ignore in test environments without mocked SharedPreferences.
    }
  }

  Future<void> _setSortMode(MediaSortMode mode) async {
    if (mode == sortMode) return;
    setState(() => sortMode = mode);
    try {
      final prefs = await SharedPreferences.getInstance();
      await MediaPreferences(prefs).saveSortMode(mode);
    } catch (_) {
      // Ignore persistence error.
    }
  }

  MediaRepository get repository => MediaRepository(ref.read(databaseProvider));

  void _bumpRefresh() {
    if (!mounted) return;
    setState(() => revision++);
    ref.read(refreshProvider.notifier).state++;
  }

  @override
  Widget build(BuildContext context) {
    final globalRefresh = ref.watch(refreshProvider);
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: MediaMarqueeText(category?.label ?? status?.label ?? tr('全部影视')),
        actions: [
          PopupMenuButton<MediaSortMode>(
            tooltip: tr('排序方式'),
            icon: const Icon(Icons.sort_rounded),
            initialValue: sortMode,
            onSelected: _setSortMode,
            itemBuilder: (_) => MediaSortMode.values
                .map(
                  (mode) => PopupMenuItem<MediaSortMode>(
                    value: mode,
                    child: Row(
                      children: [
                        if (mode == sortMode)
                          Icon(
                            Icons.check,
                            size: 18,
                            color: colorScheme.primary,
                          )
                        else
                          const SizedBox(width: 18),
                        const SizedBox(width: 8),
                        Text(mode.label),
                      ],
                    ),
                  ),
                )
                .toList(),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.add),
        label: Text(tr('添加影视')),
      ),
      body: Column(
        children: [
          _FilterRow(
            children: [
              _StyledFilterChip(
                label: tr('全部分类'),
                selected: category == null,
                onSelected: () => setState(() => category = null),
              ),
              for (final value in MediaCategory.values)
                _StyledFilterChip(
                  label: value.label,
                  selected: category == value,
                  accentColor: mediaCategoryColor(value),
                  onSelected: () => setState(() => category = value),
                ),
            ],
          ),
          _FilterRow(
            children: [
              _StyledFilterChip(
                label: tr('全部状态'),
                selected: status == null,
                onSelected: () => setState(() => status = null),
              ),
              for (final value in MediaWatchStatus.values)
                _StyledFilterChip(
                  label: value.label,
                  selected: status == value,
                  accentColor: mediaStatusColor(value),
                  onSelected: () => setState(() => status = value),
                ),
            ],
          ),
          Expanded(
            child: FutureBuilder<_CategoryData>(
              key: ValueKey(
                '$revision-$globalRefresh-${category?.dbValue}-${status?.dbValue}-${sortMode.dbValue}',
              ),
              future: _load(),
              builder: (context, snapshot) {
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final data = snapshot.data!;
                if (data.series.isEmpty && data.entries.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          status == null && category == null
                              ? tr('还没有影视记录')
                              : tr('没有符合筛选的影视记录'),
                        ),
                        const SizedBox(height: 12),
                        if (status != null || category != null)
                          OutlinedButton(
                            onPressed: () => setState(() {
                              status = null;
                              category = null;
                            }),
                            child: Text(tr('清除筛选')),
                          )
                        else
                          FilledButton(
                            onPressed: _add,
                            child: Text(tr('添加影视')),
                          ),
                      ],
                    ),
                  );
                }
                return ListView(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
                  children: [
                    if (data.series.isNotEmpty) ...[
                      _SectionTitle(tr('系列')),
                      for (final series in data.series)
                        _SeriesListCard(
                          series: series,
                          entries: data.entriesBySeries[series.id] ?? const [],
                          matchingCount: data.matchingBySeries[series.id],
                          onTap: () async {
                            await Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) =>
                                    MediaSeriesPage(seriesId: series.id),
                              ),
                            );
                            _bumpRefresh();
                          },
                        ),
                    ],
                    if (data.entries.isNotEmpty) ...[
                      _SectionTitle(tr('独立作品')),
                      for (final entry in data.entries)
                        _EntryTile(
                          entry: entry,
                          onStep: () => _stepEpisode(entry),
                          onMovieProgress: () => _updateMovie(entry),
                          onTap: () async {
                            final deleted = await Navigator.push<bool>(
                              context,
                              MaterialPageRoute(
                                builder: (_) =>
                                    MediaEntryPage(entryId: entry.id),
                              ),
                            );
                            if (!context.mounted) return;
                            if (deleted == true) {
                              showDeletedEntryUndo(
                                context,
                                repository,
                                entry,
                                onRestored: _bumpRefresh,
                              );
                            }
                            _bumpRefresh();
                          },
                        ),
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<_CategoryData> _load() async {
    final series = await repository.listSeries(category: category);
    final allEntries = await repository.listEntries(category: category);
    final visibleEntries = status == null
        ? allEntries
        : allEntries
              .where((entry) => entry.watchStatus == status!.dbValue)
              .toList();
    final visibleSeries = status == null
        ? [...series]
        : series
              .where(
                (item) =>
                    visibleEntries.any((entry) => entry.seriesId == item.id),
              )
              .toList();
    final entriesBySeries = {
      for (final item in visibleSeries)
        item.id: allEntries
            .where((entry) => entry.seriesId == item.id)
            .toList(),
    };

    _sortSeries(visibleSeries, entriesBySeries);
    final independent = visibleEntries
        .where((entry) => entry.seriesId == null)
        .toList();
    _sortEntries(independent);

    return _CategoryData(
      series: visibleSeries,
      entries: independent,
      entriesBySeries: entriesBySeries,
      matchingBySeries: status == null
          ? const {}
          : {
              for (final item in visibleSeries)
                item.id: visibleEntries
                    .where((entry) => entry.seriesId == item.id)
                    .length,
            },
    );
  }

  void _sortSeries(
    List<MediaSeriesEntry> seriesList,
    Map<String, List<MediaEntry>> entriesBySeries,
  ) {
    int seriesActivity(MediaSeriesEntry item) {
      var latest = item.updatedAt;
      for (final entry in entriesBySeries[item.id] ?? const <MediaEntry>[]) {
        final ts = entry.lastWatchedAt ?? entry.updatedAt;
        if (ts > latest) latest = ts;
      }
      return latest;
    }

    seriesList.sort((a, b) {
      return switch (sortMode) {
        MediaSortMode.recent => () {
          final byTime = seriesActivity(b).compareTo(seriesActivity(a));
          return byTime != 0 ? byTime : a.title.compareTo(b.title);
        }(),
        MediaSortMode.rating => () {
          final ra = a.rating ?? -1;
          final rb = b.rating ?? -1;
          final byRating = rb.compareTo(ra);
          return byRating != 0 ? byRating : a.title.compareTo(b.title);
        }(),
        MediaSortMode.title => a.title.compareTo(b.title),
      };
    });
  }

  void _sortEntries(List<MediaEntry> entries) {
    entries.sort((a, b) {
      return switch (sortMode) {
        MediaSortMode.recent => () {
          final ta = a.lastWatchedAt ?? a.updatedAt;
          final tb = b.lastWatchedAt ?? b.updatedAt;
          final byTime = tb.compareTo(ta);
          return byTime != 0 ? byTime : a.title.compareTo(b.title);
        }(),
        MediaSortMode.rating => () {
          final ra = a.rating ?? -1;
          final rb = b.rating ?? -1;
          final byRating = rb.compareTo(ra);
          return byRating != 0 ? byRating : a.title.compareTo(b.title);
        }(),
        MediaSortMode.title => a.title.compareTo(b.title),
      };
    });
  }

  Future<void> _add() async {
    final createdSeries = await showMediaAddFlow(
      context,
      repository,
      presetCategory: category,
    );
    if (createdSeries != null && mounted) {
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => MediaSeriesPage(seriesId: createdSeries.id),
        ),
      );
    }
    _bumpRefresh();
  }

  Future<void> _stepEpisode(MediaEntry entry) async {
    final updated = await repository.stepEpisodeProgress(entry.id, delta: 1);
    if (!mounted) return;
    _bumpRefresh();
    final isFinished =
        updated.totalEpisodes != null &&
        updated.completedEpisodes >= updated.totalEpisodes!;
    if (isFinished) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('《{0}》已全部完结！🎉', [entry.title])),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _updateMovie(MediaEntry entry) async {
    final seconds = await showMovieProgressDialog(context, entry);
    if (seconds == null || !mounted) return;
    await repository.updateMoviePosition(entry.id, seconds);
    _bumpRefresh();
  }
}

class _StyledFilterChip extends StatelessWidget {
  const _StyledFilterChip({
    required this.label,
    required this.selected,
    required this.onSelected,
    this.accentColor,
  });

  final String label;
  final bool selected;
  final VoidCallback onSelected;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final accent = accentColor ?? colorScheme.primary;
    return ChoiceChip(
      showCheckmark: false,
      label: Text(label),
      selected: selected,
      selectedColor: accent.withValues(alpha: 0.18),
      side: BorderSide(
        color: selected
            ? accent.withValues(alpha: 0.55)
            : colorScheme.outlineVariant.withValues(alpha: 0.5),
      ),
      labelStyle: TextStyle(
        color: selected ? accent : colorScheme.onSurfaceVariant,
        fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
      ),
      onSelected: (_) => onSelected(),
    );
  }
}

class _SeriesListCard extends StatelessWidget {
  const _SeriesListCard({
    required this.series,
    required this.entries,
    required this.onTap,
    this.matchingCount,
  });

  final MediaSeriesEntry series;
  final List<MediaEntry> entries;
  final int? matchingCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final category = MediaCategory.fromDb(series.category);
    final coverPath = series.coverPath;
    final hasCover =
        coverPath != null &&
        coverPath.trim().isNotEmpty &&
        File(coverPath).existsSync();
    final meta = <String>[
      if (series.releaseYear != null) tr('{0}年', [series.releaseYear]),
      if (series.rating != null) '★ ${series.rating}',
    ];

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: Theme.of(
            context,
          ).colorScheme.outlineVariant.withValues(alpha: 0.4),
        ),
      ),
      child: ListTile(
        leading: MediaCoverThumbnail(
          category: category,
          coverPath: coverPath,
          width: hasCover ? 38 : 40,
          height: hasCover ? 52 : 40,
          borderRadius: 10,
          iconSize: 22,
        ),
        title: MediaMarqueeText(
          series.title,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_seriesSubtitle(entries, matchingCount: matchingCount)),
            if (meta.isNotEmpty)
              Text(
                meta.join(' · '),
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.outline,
                ),
              ),
          ],
        ),
        trailing: const Icon(Icons.chevron_right, size: 20),
        onTap: onTap,
      ),
    );
  }
}

class _CategoryData {
  const _CategoryData({
    required this.series,
    required this.entries,
    required this.entriesBySeries,
    required this.matchingBySeries,
  });
  final List<MediaSeriesEntry> series;
  final List<MediaEntry> entries;
  final Map<String, List<MediaEntry>> entriesBySeries;
  final Map<String, int> matchingBySeries;
}

class _FilterRow extends StatelessWidget {
  const _FilterRow({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
    child: Row(
      children: [
        for (final child in children) ...[child, const SizedBox(width: 8)],
      ],
    ),
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({
    required this.entry,
    required this.onTap,
    this.onStep,
    this.onMovieProgress,
  });
  final MediaEntry entry;
  final VoidCallback onTap;
  final VoidCallback? onStep;
  final VoidCallback? onMovieProgress;

  @override
  Widget build(BuildContext context) {
    final category = MediaCategory.fromDb(entry.category);
    final usesEpisodes = MediaEntryType.fromDb(
      entry.entryType,
    ).usesEpisodeProgress;
    final isCompleted = entry.watchStatus == MediaWatchStatus.completed.dbValue;
    final coverPath = entry.coverPath;
    final hasCover =
        coverPath != null &&
        coverPath.trim().isNotEmpty &&
        File(coverPath).existsSync();
    final meta = <String>[
      if (entry.releaseYear != null) tr('{0}年', [entry.releaseYear]),
      if (entry.rating != null) '★ ${entry.rating}',
    ];

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: Theme.of(
            context,
          ).colorScheme.outlineVariant.withValues(alpha: 0.4),
        ),
      ),
      child: ListTile(
        leading: MediaCoverThumbnail(
          category: category,
          coverPath: coverPath,
          width: hasCover ? 38 : 40,
          height: hasCover ? 52 : 40,
          borderRadius: 10,
          iconSize: 22,
        ),
        title: MediaMarqueeText(
          entry.title,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(mediaProgressText(entry)),
            if (meta.isNotEmpty)
              Text(
                meta.join(' · '),
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.outline,
                ),
              ),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isCompleted)
              const Padding(
                padding: EdgeInsets.only(right: 8),
                child: Icon(
                  Icons.check_circle_rounded,
                  color: Colors.green,
                  size: 22,
                ),
              )
            else if (usesEpisodes && onStep != null) ...[
              FilledButton.tonal(
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  visualDensity: VisualDensity.compact,
                  minimumSize: const Size(40, 30),
                ),
                onPressed: () {
                  HapticFeedback.lightImpact();
                  onStep!();
                },
                child: Text(
                  tr('+1 集'),
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(width: 4),
            ] else if (!usesEpisodes && onMovieProgress != null) ...[
              FilledButton.tonal(
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  visualDensity: VisualDensity.compact,
                  minimumSize: const Size(40, 30),
                ),
                onPressed: onMovieProgress,
                child: Text(
                  tr('记进度'),
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(width: 4),
            ],
            const Icon(Icons.chevron_right, size: 20),
          ],
        ),
        onTap: onTap,
      ),
    );
  }
}

String _seriesSubtitle(List<MediaEntry> entries, {int? matchingCount}) {
  final summary = MediaSeriesSummary.fromEntries(entries);
  final parts = <String>[
    if (summary.seasonCount > 0) tr('{0} 季', [summary.seasonCount]),
    if (summary.movieCount > 0) tr('{0} 部影片', [summary.movieCount]),
    if (summary.specialCount > 0) tr('{0} 项番外', [summary.specialCount]),
    if (summary.hasEpisodeProgress)
      tr('已看 {0}/{1} 集', [summary.completedEpisodes, summary.totalEpisodes])
    else
      tr('{0}/{1} 部完成', [summary.completedEntries, summary.totalEntries]),
  ];
  final progress = parts.join(' · ');
  return matchingCount == null ? progress : tr('{0} 项符合筛选 · {1}', [matchingCount, progress]);
}
