import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/media/data/media_repository.dart';
import 'package:lifehub/features/media/domain/media_models.dart';
import 'package:lifehub/features/media/presentation/media_category_page.dart';
import 'package:lifehub/features/media/presentation/media_editors.dart';
import 'package:lifehub/features/media/presentation/media_entry_page.dart';
import 'package:lifehub/features/media/presentation/media_series_page.dart';
import 'package:lifehub/features/media/presentation/media_ui_helpers.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class MediaHomePage extends ConsumerStatefulWidget {
  const MediaHomePage({super.key});

  @override
  ConsumerState<MediaHomePage> createState() => _MediaHomePageState();
}

class _MediaHomePageState extends ConsumerState<MediaHomePage> {
  final _searchController = TextEditingController();
  var query = '';
  var revision = 0;

  MediaRepository get repository => MediaRepository(ref.read(databaseProvider));

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final globalRefresh = ref.watch(refreshProvider);
    return Scaffold(
      appBar: AppBar(title: Text(tr('影视进度'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.add),
        label: Text(tr('添加影视')),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: SearchBar(
              controller: _searchController,
              hintText: tr('只搜索本模块的系列、作品和备注'),
              leading: const Icon(Icons.search),
              trailing: query.isEmpty
                  ? null
                  : [
                      IconButton(
                        tooltip: tr('清空搜索'),
                        icon: const Icon(Icons.close),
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
                ? _SearchResults(
                    key: ValueKey('$revision-$globalRefresh-$query'),
                    repository: repository,
                    query: query,
                    onReturn: _refresh,
                  )
                : FutureBuilder<_HomeData>(
                    key: ValueKey('$revision-$globalRefresh'),
                    future: _load(),
                    builder: (context, snapshot) {
                      if (!snapshot.hasData) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      final data = snapshot.data!;
                      if (data.series.isEmpty && data.entries.isEmpty) {
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.all(32),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.movie_creation_outlined,
                                  size: 64,
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  tr('还没有影视记录'),
                                  style: Theme.of(
                                    context,
                                  ).textTheme.headlineSmall,
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  tr('添加正在看的电视剧、动漫或电影，\n下次就不会忘记看到哪里。'),
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 16),
                                FilledButton(
                                  onPressed: _add,
                                  child: Text(tr('添加第一项')),
                                ),
                              ],
                            ),
                          ),
                        );
                      }
                      return ListView(
                        padding: const EdgeInsets.fromLTRB(14, 4, 14, 96),
                        children: [
                          if (data.continuing.isNotEmpty) ...[
                            _SectionTitle(
                              tr('继续观看'),
                              action: data.continuing.length > 3
                                  ? TextButton(
                                      onPressed: () => _openLibrary(
                                        status: MediaWatchStatus.watching,
                                      ),
                                      child: Text(tr('全部 >')),
                                    )
                                  : null,
                            ),
                            for (final item in data.continuing.take(3))
                              _ContinueCard(
                                key: ValueKey(
                                  'continue-card-${item.seriesId ?? item.entry.id}',
                                ),
                                item: item,
                                repository: repository,
                                onChanged: _refresh,
                              ),
                          ],
                          _SectionTitle(tr('按状态查看')),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: MediaWatchStatus.values
                                .map(
                                  (status) => ActionChip(
                                    avatar: Container(
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(
                                        color: mediaStatusColor(status),
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    label: Text(
                                      '${status.label} ${data.entries.where((entry) => entry.watchStatus == status.dbValue).length}',
                                    ),
                                    onPressed: () =>
                                        _openLibrary(status: status),
                                  ),
                                )
                                .toList(),
                          ),
                          _SectionTitle(tr('分类')),
                          GridView.count(
                            crossAxisCount: 3,
                            crossAxisSpacing: 8,
                            mainAxisSpacing: 8,
                            childAspectRatio: .96,
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            children: MediaCategory.values
                                .map(
                                  (category) => _CategoryCard(
                                    category: category,
                                    seriesCount: data.series
                                        .where(
                                          (series) =>
                                              series.category ==
                                              category.dbValue,
                                        )
                                        .length,
                                    entryCount: data.entries
                                        .where(
                                          (entry) =>
                                              entry.category ==
                                              category.dbValue,
                                        )
                                        .length,
                                    onTap: () =>
                                        _openLibrary(category: category),
                                  ),
                                )
                                .toList(),
                          ),
                          if (data.recent.isNotEmpty) ...[
                            _SectionTitle(tr('最近观看')),
                            for (final entry in data.recent.take(10))
                              _RecentEntryCard(
                                entry: entry,
                                series: entry.seriesId == null
                                    ? null
                                    : data.seriesById[entry.seriesId!],
                                onTap: () => _openEntry(entry),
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

  Future<_HomeData> _load() async {
    final series = await repository.listSeries();
    final entries = await repository.listEntries();
    final continuing = await repository.continueWatchingSeries(limit: 4);
    final continuingIds = continuing.map((item) => item.entry.id).toSet();
    final continuingSeriesIds = continuing
        .map((item) => item.seriesId)
        .whereType<String>()
        .toSet();
    final recent =
        entries
            .where(
              (entry) =>
                  entry.lastWatchedAt != null &&
                  !continuingIds.contains(entry.id) &&
                  (entry.seriesId == null ||
                      !continuingSeriesIds.contains(entry.seriesId)),
            )
            .toList()
          ..sort((a, b) => b.lastWatchedAt!.compareTo(a.lastWatchedAt!));
    return _HomeData(
      series: series,
      seriesById: {for (final item in series) item.id: item},
      entries: entries,
      continuing: continuing,
      recent: recent,
    );
  }

  void _refresh() {
    if (!mounted) return;
    setState(() => revision++);
    ref.read(refreshProvider.notifier).state++;
  }

  Future<void> _openLibrary({
    MediaCategory? category,
    MediaWatchStatus? status,
  }) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            MediaCategoryPage(initialCategory: category, initialStatus: status),
      ),
    );
    _refresh();
  }

  Future<void> _openEntry(MediaEntry entry) async {
    final deleted = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => MediaEntryPage(entryId: entry.id)),
    );
    if (deleted == true && mounted) {
      showDeletedEntryUndo(context, repository, entry, onRestored: _refresh);
    }
    _refresh();
  }

  Future<void> _add() async {
    final createdSeries = await showMediaAddFlow(context, repository);
    if (createdSeries != null && mounted) {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => MediaSeriesPage(seriesId: createdSeries.id),
        ),
      );
    }
    _refresh();
  }
}

class _HomeData {
  const _HomeData({
    required this.series,
    required this.seriesById,
    required this.entries,
    required this.continuing,
    required this.recent,
  });
  final List<MediaSeriesEntry> series;
  final Map<String, MediaSeriesEntry> seriesById;
  final List<MediaEntry> entries;
  final List<MediaContinueItem> continuing;
  final List<MediaEntry> recent;
}

class _RecentEntryCard extends StatelessWidget {
  const _RecentEntryCard({
    required this.entry,
    required this.onTap,
    this.series,
  });

  final MediaEntry entry;
  final MediaSeriesEntry? series;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final category = MediaCategory.fromDb(entry.category);
    final coverPath = entry.coverPath ?? series?.coverPath;
    final hasCover =
        coverPath != null &&
        coverPath.trim().isNotEmpty &&
        File(coverPath).existsSync();
    final titleText = series == null
        ? entry.title
        : '${series!.title} · ${mediaEntryDisplayTitle(entry)}';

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
          titleText,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(mediaProgressText(entry)),
              if (entry.lastWatchedAt != null)
                Text(
                  formatRelativeDate(
                    DateTime.fromMillisecondsSinceEpoch(entry.lastWatchedAt!),
                  ),
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.outline,
                  ),
                ),
            ],
          ),
        ),
        trailing: const Icon(Icons.chevron_right, size: 20),
        onTap: onTap,
      ),
    );
  }
}

class _SearchResults extends StatelessWidget {
  const _SearchResults({
    required this.repository,
    required this.query,
    required this.onReturn,
    super.key,
  });
  final MediaRepository repository;
  final String query;
  final VoidCallback onReturn;

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<List<MediaLocalSearchResult>>(
        future: repository.search(query),
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final results = snapshot.data!;
          if (results.isEmpty) {
            return Center(child: Text(tr('没有找到相关影视记录')));
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 96),
            children: [
              _SectionTitle(tr('模块内搜索结果')),
              for (final result in results)
                Card(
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
                      category: result.category,
                      coverPath: result.coverPath,
                      width: 40,
                      height: 40,
                      borderRadius: 10,
                      iconSize: 22,
                    ),
                    title: MediaMarqueeText(
                      result.title,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: _SearchResultSubtitle(result: result),
                    trailing: const Icon(Icons.chevron_right, size: 20),
                    onTap: () async {
                      final entry = result.isSeries
                          ? null
                          : await repository.getEntry(result.id);
                      if (!context.mounted) return;
                      final deleted = await Navigator.push<bool>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => result.isSeries
                              ? MediaSeriesPage(seriesId: result.id)
                              : MediaEntryPage(entryId: result.id),
                        ),
                      );
                      if (deleted == true && entry != null && context.mounted) {
                        showDeletedEntryUndo(
                          context,
                          repository,
                          entry,
                          onRestored: onReturn,
                        );
                      }
                      onReturn();
                    },
                  ),
                ),
            ],
          );
        },
      );
}

class _SearchResultSubtitle extends StatelessWidget {
  const _SearchResultSubtitle({required this.result});
  final MediaLocalSearchResult result;

  @override
  Widget build(BuildContext context) {
    final parts = <String>[
      if (result.isSeries)
        result.subtitle ?? tr('系列')
      else ...[
        if (result.seriesTitle != null) tr('系列：{0}', [result.seriesTitle]),
        if (result.watchStatus != null) result.watchStatus!.label,
      ],
      if (result.progressText != null) result.progressText!,
      if (result.rating != null) '★ ${result.rating}',
    ];
    final status = result.watchStatus;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (status != null) ...[
          Container(
            width: 7,
            height: 7,
            margin: const EdgeInsets.only(right: 6),
            decoration: BoxDecoration(
              color: mediaStatusColor(status),
              shape: BoxShape.circle,
            ),
          ),
        ],
        Expanded(child: MediaMarqueeText(parts.join(' · '))),
      ],
    );
  }
}

class _ContinueCard extends StatelessWidget {
  const _ContinueCard({
    super.key,
    required this.item,
    required this.repository,
    required this.onChanged,
  });

  final MediaContinueItem item;
  final MediaRepository repository;
  final VoidCallback onChanged;

  MediaEntry get entry => item.entry;

  @override
  Widget build(BuildContext context) {
    final category = MediaCategory.fromDb(entry.category);
    final usesEpisodes = MediaEntryType.fromDb(
      entry.entryType,
    ).usesEpisodeProgress;
    final next = usesEpisodes
        ? MediaProgressRules.nextEpisode(
            completed: entry.completedEpisodes,
            total: entry.totalEpisodes,
          )
        : null;
    final progress = mediaProgressFraction(entry);
    final secondary = [
      mediaEntryTypeBadgeLabel(entry),
      mediaProgressValueText(entry),
    ].join(' · ');
    final coverPath = item.coverPath;
    final hasCover =
        coverPath != null &&
        coverPath.trim().isNotEmpty &&
        File(coverPath).existsSync();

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
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () async {
          if (item.isSeries) {
            await Navigator.push<void>(
              context,
              MaterialPageRoute(
                builder: (_) => MediaSeriesPage(seriesId: item.seriesId!),
              ),
            );
          } else {
            final deleted = await Navigator.push<bool>(
              context,
              MaterialPageRoute(
                builder: (_) => MediaEntryPage(entryId: entry.id),
              ),
            );
            if (deleted == true && context.mounted) {
              showDeletedEntryUndo(
                context,
                repository,
                entry,
                onRestored: onChanged,
              );
            }
          }
          onChanged();
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
          child: Row(
            children: [
              MediaCoverThumbnail(
                category: category,
                coverPath: coverPath,
                width: hasCover ? 34 : 38,
                height: hasCover ? 48 : 38,
                borderRadius: 9,
                iconSize: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    MediaMarqueeText(
                      item.title,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 1),
                    MediaMarqueeText(
                      secondary,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (progress != null && progress > 0) ...[
                      const SizedBox(height: 5),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 3,
                          backgroundColor: Theme.of(
                            context,
                          ).colorScheme.outlineVariant.withValues(alpha: 0.3),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (next != null) ...[
                const SizedBox(width: 6),
                FilledButton.tonal(
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 30),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => _advance(context, next),
                  child: Text(
                    tr('看完第 {0} 集', [next]),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ] else if (!usesEpisodes &&
                  entry.watchStatus != MediaWatchStatus.completed.dbValue) ...[
                const SizedBox(width: 6),
                FilledButton.tonal(
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 30),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => _updateMovie(context),
                  child: Text(
                    tr('记进度'),
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
              Icon(
                Icons.chevron_right,
                size: 18,
                color: Theme.of(context).colorScheme.outline,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _advance(BuildContext context, int next) async {
    HapticFeedback.lightImpact();
    final updated = await repository.stepEpisodeProgress(entry.id, delta: 1);
    if (!context.mounted) return;
    final following = updated.watchStatus == MediaWatchStatus.completed.dbValue
        ? await repository.nextEntry(entry.id)
        : null;
    if (!context.mounted) return;
    if (following != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(tr('已完成《{0}》；下一项：{1}', [entry.title, following.title])),
            action: SnackBarAction(
              label: tr('继续'),
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => MediaEntryPage(entryId: following.id),
                  ),
                );
              },
            ),
          ),
        );
    }
    onChanged();
  }

  Future<void> _updateMovie(BuildContext context) async {
    final seconds = await showMovieProgressDialog(context, entry);
    if (seconds == null || !context.mounted) return;
    await repository.updateMoviePosition(entry.id, seconds);
    if (!context.mounted) return;
    onChanged();
  }
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({
    required this.category,
    required this.seriesCount,
    required this.entryCount,
    required this.onTap,
  });
  final MediaCategory category;
  final int seriesCount;
  final int entryCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = mediaCategoryColor(category);
    final titleColor = mediaCategoryTextColor(category, context);
    final gradient = mediaCategoryGradient(category);
    final background = mediaCategoryCardBackground(category, context);
    final colorScheme = Theme.of(context).colorScheme;
    final isEmpty = seriesCount == 0 && entryCount == 0;
    final countLabel = isEmpty
        ? tr('暂无记录')
        : seriesCount == 0
        ? tr('共 {0} 项', [entryCount])
        : tr('{0} 个系列 · {1} 项', [seriesCount, entryCount]);

    return Card(
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isEmpty
              ? colorScheme.outlineVariant.withValues(alpha: 0.55)
              : accent.withValues(alpha: 0.28),
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: isEmpty
                  ? [
                      colorScheme.surfaceContainerLow,
                      colorScheme.surfaceContainerLowest,
                    ]
                  : background,
            ),
          ),
          child: Stack(
            children: [
              Positioned(
                right: -8,
                bottom: -8,
                child: Icon(
                  mediaCategoryIcon(category),
                  size: 64,
                  color: accent.withValues(alpha: isEmpty ? 0.08 : 0.14),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(11, 11, 10, 11),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: isEmpty
                              ? gradient
                                    .map((c) => c.withValues(alpha: 0.72))
                                    .toList()
                              : gradient,
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        mediaCategoryIcon(category),
                        color: Colors.white,
                        size: 19,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      category.label,
                      maxLines: 1,
                      softWrap: false,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: isEmpty
                            ? titleColor.withValues(alpha: 0.85)
                            : titleColor,
                      ),
                    ),
                    const SizedBox(height: 3),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        countLabel,
                        maxLines: 1,
                        softWrap: false,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: isEmpty
                              ? colorScheme.outline
                              : colorScheme.onSurfaceVariant.withValues(
                                  alpha: 0.92,
                                ),
                          fontWeight: isEmpty
                              ? FontWeight.normal
                              : FontWeight.w500,
                        ),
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
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text, {this.action});
  final String text;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
    child: action == null
        ? Text(
            text,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
          )
        : Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                text,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
              action!,
            ],
          ),
  );
}
