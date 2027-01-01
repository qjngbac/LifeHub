import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/attachment/presentation/attachment_panel.dart';
import 'package:lifehub/features/media/data/media_repository.dart';
import 'package:lifehub/features/media/domain/media_models.dart';
import 'package:lifehub/features/media/presentation/media_editors.dart';
import 'package:lifehub/features/media/presentation/media_series_page.dart';
import 'package:lifehub/features/media/presentation/media_ui_helpers.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class MediaEntryPage extends ConsumerStatefulWidget {
  const MediaEntryPage({required this.entryId, super.key});
  final String entryId;

  @override
  ConsumerState<MediaEntryPage> createState() => _MediaEntryPageState();
}

class _MediaEntryPageState extends ConsumerState<MediaEntryPage> {
  var revision = 0;
  MediaRepository get repository => MediaRepository(ref.read(databaseProvider));

  void _bumpRefresh() {
    if (!mounted) return;
    setState(() => revision++);
    ref.read(refreshProvider.notifier).state++;
  }

  @override
  Widget build(BuildContext context) {
    final globalRefresh = ref.watch(refreshProvider);
    return FutureBuilder<_EntryData?>(
      key: ValueKey('$revision-$globalRefresh'),
      future: _load(),
      builder: (context, snapshot) {
        final data = snapshot.data;
        final category = data == null
            ? null
            : MediaCategory.fromDb(data.entry.category);
        final coverPath = data == null
            ? null
            : data.entry.coverPath ?? data.series?.coverPath;
        final hasCover =
            coverPath != null &&
            coverPath.trim().isNotEmpty &&
            File(coverPath).existsSync();

        return Scaffold(
          appBar: AppBar(
            titleSpacing: 0,
            title: MediaMarqueeText(data?.entry.title ?? tr('影视作品')),
            actions: data == null
                ? null
                : [
                    IconButton(
                      tooltip: tr('修改'),
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 40,
                        minHeight: 40,
                      ),
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => _edit(data.entry),
                    ),
                    PopupMenuButton<String>(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      onSelected: (value) {
                        if (value == 'delete') _delete(data.entry);
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: 'delete',
                          child: Text(
                            tr('删除'),
                            style: TextStyle(color: Colors.red),
                          ),
                        ),
                      ],
                    ),
                  ],
          ),
          body: snapshot.connectionState != ConnectionState.done
              ? const Center(child: CircularProgressIndicator())
              : data == null
              ? Center(child: Text(tr('作品不存在或已删除')))
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  children: [
                    Card(
                      elevation: 0,
                      clipBehavior: Clip.antiAlias,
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
                              gradient: LinearGradient(
                                colors: mediaCategoryGradient(category!),
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    MediaCoverThumbnail(
                                      category: category,
                                      coverPath: coverPath,
                                      width: hasCover ? 60 : 44,
                                      height: hasCover ? 86 : 44,
                                      borderRadius: 12,
                                      iconSize: 24,
                                      onTap: hasCover
                                          ? () => showMediaCoverPreview(
                                              context,
                                              coverPath: coverPath,
                                              title: data.entry.title,
                                            )
                                          : null,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            data.entry.title,
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleLarge
                                                ?.copyWith(
                                                  fontWeight: FontWeight.bold,
                                                ),
                                          ),
                                          if (data.entry.subtitle != null &&
                                              data.entry.subtitle!
                                                  .trim()
                                                  .isNotEmpty) ...[
                                            const SizedBox(height: 2),
                                            Text(
                                              data.entry.subtitle!,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodyMedium
                                                  ?.copyWith(
                                                    color: Theme.of(context)
                                                        .colorScheme
                                                        .onSurfaceVariant,
                                                  ),
                                            ),
                                          ],
                                          const SizedBox(height: 6),
                                          Wrap(
                                            spacing: 6,
                                            runSpacing: 4,
                                            crossAxisAlignment:
                                                WrapCrossAlignment.center,
                                            children: [
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                      vertical: 2,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color:
                                                      mediaCategoryLightColor(
                                                        category,
                                                        context,
                                                      ),
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                ),
                                                child: Text(
                                                  mediaEntryTypeBadgeLabel(
                                                    data.entry,
                                                  ),
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w600,
                                                    color:
                                                        mediaCategoryTextColor(
                                                          category,
                                                          context,
                                                        ),
                                                  ),
                                                ),
                                              ),
                                              if (data.entry.releaseYear !=
                                                  null)
                                                Text(
                                                  tr('{0}年', [data.entry.releaseYear]),
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .bodySmall
                                                      ?.copyWith(
                                                        color: Theme.of(context)
                                                            .colorScheme
                                                            .onSurfaceVariant,
                                                      ),
                                                ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    ActionChip(
                                      avatar: Container(
                                        width: 8,
                                        height: 8,
                                        decoration: BoxDecoration(
                                          color: mediaStatusColor(
                                            MediaWatchStatus.fromDb(
                                              data.entry.watchStatus,
                                            ),
                                          ),
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      label: Text(
                                        tr('状态：{0}', [MediaWatchStatus.fromDb(data.entry.watchStatus).label]),
                                      ),
                                      onPressed: () =>
                                          _changeStatus(data.entry),
                                    ),
                                    if (data.series != null)
                                      ActionChip(
                                        key: const ValueKey(
                                          'entry-series-link',
                                        ),
                                        avatar: Icon(
                                          Icons.collections_bookmark_outlined,
                                          size: 16,
                                          color: Theme.of(
                                            context,
                                          ).colorScheme.primary,
                                        ),
                                        label: ConstrainedBox(
                                          constraints: const BoxConstraints(
                                            maxWidth: 220,
                                          ),
                                          child: MediaMarqueeText(
                                            tr('系列：{0}', [data.series!.title]),
                                          ),
                                        ),
                                        onPressed: () =>
                                            _openSeries(data.series!.id),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Text(mediaProgressText(data.entry)),
                                if (data.entry.lastWatchedAt != null)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                      tr('上次观看：{0}', [DateFormat('yyyy-MM-dd HH:mm').format(DateTime.fromMillisecondsSinceEpoch(data.entry.lastWatchedAt!))]),
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            color: Theme.of(
                                              context,
                                            ).colorScheme.outline,
                                          ),
                                    ),
                                  ),
                                const SizedBox(height: 12),
                                _ProgressActions(
                                  entry: data.entry,
                                  onEditEpisodes: () =>
                                      _editEpisodes(data.entry),
                                  onNextEpisode: (value) =>
                                      _watchNextEpisode(data.entry, value),
                                  onMovie: _updateMovie,
                                  onComplete: _complete,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (data.entry.description != null ||
                        data.entry.note != null ||
                        data.entry.rating != null)
                      Card(
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: BorderSide(
                            color: Theme.of(
                              context,
                            ).colorScheme.outlineVariant.withValues(alpha: 0.5),
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (data.entry.rating != null) ...[
                                Row(
                                  children: [
                                    const Icon(
                                      Icons.star_rounded,
                                      color: Colors.amber,
                                      size: 22,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      tr('评分：{0} / 10', [data.entry.rating]),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                              if (data.entry.description != null) ...[
                                const SizedBox(height: 8),
                                Text(data.entry.description!),
                              ],
                              if (data.entry.note != null) ...[
                                const SizedBox(height: 8),
                                Text(
                                  tr('备注：{0}', [data.entry.note!]),
                                  style: TextStyle(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    if (data.next != null)
                      Card(
                        color: Theme.of(context).colorScheme.secondaryContainer,
                        child: ListTile(
                          leading: const Icon(Icons.skip_next_outlined),
                          title: Text(tr('下一项')),
                          subtitle: MediaMarqueeText(data.next!.title),
                          trailing: TextButton(
                            onPressed: () async {
                              await repository.setStatus(
                                data.next!.id,
                                MediaWatchStatus.watching,
                              );
                              if (mounted) {
                                ref.read(refreshProvider.notifier).state++;
                                Navigator.pushReplacement(
                                  this.context,
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        MediaEntryPage(entryId: data.next!.id),
                                  ),
                                );
                              }
                            },
                            child: Text(tr('开始')),
                          ),
                        ),
                      ),
                    AttachmentPanel(
                      entityType: 'MEDIA_ENTRY',
                      entityId: data.entry.id,
                    ),
                  ],
                ),
        );
      },
    );
  }

  Future<_EntryData?> _load() async {
    final entry = await repository.getEntry(widget.entryId);
    if (entry == null) return null;
    return _EntryData(
      entry: entry,
      series: entry.seriesId == null
          ? null
          : await repository.getSeries(entry.seriesId!),
      next: await repository.nextEntry(entry.id),
    );
  }

  Future<void> _openSeries(String seriesId) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => MediaSeriesPage(seriesId: seriesId)),
    );
    _bumpRefresh();
  }

  Future<void> _edit(MediaEntry entry) async {
    await showMediaEntryEditor(context, repository, existing: entry);
    _bumpRefresh();
  }

  Future<void> _editEpisodes(MediaEntry entry) async {
    final value = await showEpisodeProgressDialog(context, entry);
    if (value == null) return;
    await repository.updateEpisodeProgress(entry.id, value);
    _bumpRefresh();
  }

  Future<void> _watchNextEpisode(MediaEntry entry, int value) async {
    await repository.updateEpisodeProgress(entry.id, value);
    _bumpRefresh();
  }

  Future<void> _changeStatus(MediaEntry entry) async {
    final selected = await showModalBottomSheet<MediaWatchStatus>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final status in MediaWatchStatus.values)
              ListTile(
                leading: entry.watchStatus == status.dbValue
                    ? const Icon(Icons.check)
                    : const SizedBox(width: 24),
                title: Text(status.label),
                onTap: () => Navigator.pop(sheetContext, status),
              ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (selected == null || selected.dbValue == entry.watchStatus) return;
    if (selected == MediaWatchStatus.completed) {
      await _complete(entry);
      return;
    }
    if (selected == MediaWatchStatus.plan && _hasProgress(entry)) {
      final reset = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: Text(tr('重置观看进度？')),
          content: Text(tr('改为“想看”会将当前进度重置为 0。')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(tr('取消')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(tr('重置')),
            ),
          ],
        ),
      );
      if (reset != true) return;
      if (MediaEntryType.fromDb(entry.entryType).usesEpisodeProgress) {
        await repository.updateEpisodeProgress(entry.id, 0);
      } else {
        await repository.updateMoviePosition(entry.id, 0);
      }
    }
    await repository.setStatus(entry.id, selected);
    _bumpRefresh();
  }

  Future<void> _updateMovie(MediaEntry entry) async {
    final seconds = await showMovieProgressDialog(context, entry);
    if (seconds == null || !mounted) return;
    try {
      await repository.updateMoviePosition(entry.id, seconds);
      _bumpRefresh();
    } on RangeError {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(tr('播放位置不能超过总时长'))));
      }
    }
  }

  Future<void> _complete(MediaEntry entry) async {
    if (MediaEntryType.fromDb(entry.entryType).usesEpisodeProgress &&
        entry.totalEpisodes != null) {
      await repository.updateEpisodeProgress(entry.id, entry.totalEpisodes!);
    } else if (!MediaEntryType.fromDb(entry.entryType).usesEpisodeProgress &&
        entry.durationSeconds != null) {
      await repository.updateMoviePosition(entry.id, entry.durationSeconds!);
    } else {
      await repository.setStatus(entry.id, MediaWatchStatus.completed);
    }
    _bumpRefresh();
  }

  Future<void> _delete(MediaEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr('删除作品？')),
        content: Text(tr('删除《{0}》后将不再显示。', [entry.title])),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(tr('取消')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(tr('删除')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await repository.deleteEntry(entry.id);
    if (mounted) {
      ref.read(refreshProvider.notifier).state++;
      Navigator.pop(context, true);
    }
  }
}

class _EntryData {
  const _EntryData({required this.entry, this.series, this.next});
  final MediaEntry entry;
  final MediaSeriesEntry? series;
  final MediaEntry? next;
}

class _ProgressActions extends StatelessWidget {
  const _ProgressActions({
    required this.entry,
    required this.onEditEpisodes,
    required this.onNextEpisode,
    required this.onMovie,
    required this.onComplete,
  });
  final MediaEntry entry;
  final VoidCallback onEditEpisodes;
  final ValueChanged<int> onNextEpisode;
  final ValueChanged<MediaEntry> onMovie;
  final ValueChanged<MediaEntry> onComplete;

  @override
  Widget build(BuildContext context) {
    final episodes = MediaEntryType.fromDb(entry.entryType).usesEpisodeProgress;
    if (!episodes) {
      final hasDuration =
          entry.durationSeconds != null && entry.durationSeconds! > 0;
      final fraction = hasDuration
          ? (entry.playbackPositionSeconds / entry.durationSeconds!).clamp(
              0.0,
              1.0,
            )
          : 0.0;
      final percent = (fraction * 100).toInt();

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasDuration) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  tr('播放进度'),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: Theme.of(context).colorScheme.outline,
                  ),
                ),
                Text(
                  '$percent%',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: Theme.of(context).colorScheme.outline,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                key: const ValueKey('movie-detail-progress-bar'),
                value: fraction,
                minHeight: 6,
                backgroundColor: Theme.of(
                  context,
                ).colorScheme.outlineVariant.withValues(alpha: 0.3),
              ),
            ),
            const SizedBox(height: 12),
          ],
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => onMovie(entry),
                icon: const Icon(Icons.timelapse),
                label: Text(tr('修改进度')),
              ),
              FilledButton.tonal(
                onPressed:
                    entry.watchStatus == MediaWatchStatus.completed.dbValue
                    ? null
                    : () => onComplete(entry),
                child: Text(tr('标记看完')),
              ),
            ],
          ),
        ],
      );
    }

    final next = MediaProgressRules.nextEpisode(
      completed: entry.completedEpisodes,
      total: entry.totalEpisodes,
    );
    final hasTotal = entry.totalEpisodes != null && entry.totalEpisodes! > 0;
    final progressFraction = hasTotal
        ? (entry.completedEpisodes / entry.totalEpisodes!).clamp(0.0, 1.0)
        : 0.0;
    final progressPercent = (progressFraction * 100).toInt();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (hasTotal) ...[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                tr('当前进度'),
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: Theme.of(context).colorScheme.outline,
                ),
              ),
              Text(
                '$progressPercent%',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: Theme.of(context).colorScheme.outline,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: progressFraction,
              minHeight: 6,
              backgroundColor: Theme.of(
                context,
              ).colorScheme.outlineVariant.withValues(alpha: 0.3),
            ),
          ),
          const SizedBox(height: 8),
        ],
        if (next != null)
          Row(
            children: [
              Icon(
                Icons.play_circle_fill_rounded,
                size: 16,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 4),
              Text(
                tr('下一集：第 {0} 集', [next]),
                style: TextStyle(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        const SizedBox(height: 8),
        Row(
          children: [
            OutlinedButton(
              onPressed: onEditEpisodes,
              child: Text(tr('修改进度')),
            ),
            const Spacer(),
            FilledButton(
              onPressed: next == null
                  ? null
                  : () {
                      HapticFeedback.lightImpact();
                      onNextEpisode(next);
                    },
              child: Text(next == null ? tr('已看完') : tr('看完第 {0} 集', [next])),
            ),
          ],
        ),
        if (hasTotal)
          _EpisodePicker(entry: entry, onSelectEpisode: onNextEpisode),
      ],
    );
  }
}

class _EpisodePicker extends StatefulWidget {
  const _EpisodePicker({required this.entry, required this.onSelectEpisode});

  final MediaEntry entry;
  final ValueChanged<int> onSelectEpisode;

  @override
  State<_EpisodePicker> createState() => _EpisodePickerState();
}

class _EpisodePickerState extends State<_EpisodePicker> {
  static const _segmentSize = 50;
  var _expanded = false;
  late int _segmentIndex;

  int _defaultSegmentFor(MediaEntry entry) {
    final total = entry.totalEpisodes ?? 1;
    final focusEp = (entry.completedEpisodes + 1).clamp(1, total);
    return (focusEp - 1) ~/ _segmentSize;
  }

  @override
  void initState() {
    super.initState();
    _segmentIndex = _defaultSegmentFor(widget.entry);
  }

  @override
  void didUpdateWidget(covariant _EpisodePicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    final total = widget.entry.totalEpisodes ?? 1;
    final maxSegment = (total - 1) ~/ _segmentSize;
    if (_segmentIndex > maxSegment) {
      _segmentIndex = maxSegment;
    }
    if (oldWidget.entry.id != widget.entry.id) {
      _segmentIndex = _defaultSegmentFor(widget.entry);
    }
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.entry.totalEpisodes!;
    final completed = widget.entry.completedEpisodes;
    final isSegmented = total > _segmentSize;
    final segmentCount = (total + _segmentSize - 1) ~/ _segmentSize;
    final startEpisode = isSegmented ? _segmentIndex * _segmentSize + 1 : 1;
    final endEpisode = isSegmented
        ? ((_segmentIndex + 1) * _segmentSize).clamp(1, total)
        : (total <= 24 || _expanded)
        ? total
        : 24;
    final itemCount = endEpisode - startEpisode + 1;
    final itemWidth = endEpisode >= 1000
        ? 64.0
        : endEpisode >= 100
        ? 56.0
        : 48.0;
    final colorScheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(
                  Icons.grid_view_rounded,
                  size: 15,
                  color: colorScheme.primary,
                ),
                const SizedBox(width: 4),
                Text(
                  tr('选集打卡'),
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: colorScheme.primary,
                  ),
                ),
              ],
            ),
            if (!isSegmented && total > 24)
              GestureDetector(
                onTap: () => setState(() => _expanded = !_expanded),
                child: Text(
                  _expanded ? tr('收起') : tr('展开全部 ({0} 集)', [total]),
                  style: TextStyle(
                    fontSize: 12,
                    color: colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              )
            else if (isSegmented)
              Text(
                tr('共 {0} 集', [total]),
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: colorScheme.outline),
              ),
          ],
        ),
        if (isSegmented) ...[
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var seg = 0; seg < segmentCount; seg++) ...[
                  ChoiceChip(
                    key: ValueKey('episode-segment-$seg'),
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      '${seg * _segmentSize + 1}-${((seg + 1) * _segmentSize).clamp(1, total)}',
                    ),
                    selected: _segmentIndex == seg,
                    onSelected: (_) => setState(() => _segmentIndex = seg),
                  ),
                  const SizedBox(width: 6),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: List.generate(itemCount, (index) {
            final ep = startEpisode + index;
            final isCompleted = ep <= completed;
            final isNext = ep == completed + 1;

            Color bgColor;
            Color textColor;
            Border? border;

            if (isCompleted) {
              bgColor = colorScheme.primaryContainer;
              textColor = colorScheme.onPrimaryContainer;
            } else if (isNext) {
              bgColor = colorScheme.surface;
              textColor = colorScheme.primary;
              border = Border.all(color: colorScheme.primary, width: 2);
            } else {
              bgColor = colorScheme.surfaceContainerHighest.withValues(
                alpha: 0.5,
              );
              textColor = colorScheme.onSurfaceVariant;
            }

            return InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () {
                HapticFeedback.lightImpact();
                widget.onSelectEpisode(ep);
              },
              child: Container(
                width: itemWidth,
                height: 38,
                decoration: BoxDecoration(
                  color: bgColor,
                  borderRadius: BorderRadius.circular(8),
                  border: border,
                ),
                alignment: Alignment.center,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (isCompleted) ...[
                      Icon(Icons.check, size: 12, color: textColor),
                      const SizedBox(width: 2),
                    ],
                    Text(
                      '$ep',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: isNext || isCompleted
                            ? FontWeight.bold
                            : FontWeight.normal,
                        color: textColor,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ),
      ],
    );
  }
}

bool _hasProgress(MediaEntry entry) =>
    MediaEntryType.fromDb(entry.entryType).usesEpisodeProgress
    ? entry.completedEpisodes > 0
    : entry.playbackPositionSeconds > 0;
