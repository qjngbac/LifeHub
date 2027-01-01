import 'dart:io';
import 'package:drift/drift.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/features/media/application/media_cover_storage.dart';
import 'package:lifehub/features/media/domain/media_models.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class MediaSeriesDraft {
  const MediaSeriesDraft({
    required this.title,
    required this.category,
    this.description,
    this.coverPath,
    this.releaseYear,
    this.rating,
    this.note,
  });

  final String title;
  final MediaCategory category;
  final String? description;
  final String? coverPath;
  final int? releaseYear;
  final double? rating;
  final String? note;
}

class MediaEntryDraft {
  const MediaEntryDraft({
    required this.title,
    required this.category,
    required this.entryType,
    this.seriesId,
    this.subtitle,
    this.sortKey,
    this.seasonNumber,
    this.releaseYear,
    this.coverPath,
    this.description,
    this.watchStatus = MediaWatchStatus.plan,
    this.totalEpisodes,
    this.completedEpisodes = 0,
    this.durationSeconds,
    this.playbackPositionSeconds = 0,
    this.lastWatchedAt,
    this.rating,
    this.note,
  });

  final String title;
  final MediaCategory category;
  final MediaEntryType entryType;
  final String? seriesId;
  final String? subtitle;
  final double? sortKey;
  final int? seasonNumber;
  final int? releaseYear;
  final String? coverPath;
  final String? description;
  final MediaWatchStatus watchStatus;
  final int? totalEpisodes;
  final int completedEpisodes;
  final int? durationSeconds;
  final int playbackPositionSeconds;
  final DateTime? lastWatchedAt;
  final double? rating;
  final String? note;
}

class MediaLocalSearchResult {
  const MediaLocalSearchResult({
    required this.id,
    required this.title,
    required this.isSeries,
    required this.category,
    this.subtitle,
    this.watchStatus,
    this.progressText,
    this.seriesTitle,
    this.coverPath,
    this.rating,
  });

  final String id;
  final String title;
  final bool isSeries;
  final MediaCategory category;
  final String? subtitle;
  final MediaWatchStatus? watchStatus;
  final String? progressText;
  final String? seriesTitle;
  final String? coverPath;
  final double? rating;
}

class MediaContinueItem {
  const MediaContinueItem({
    required this.title,
    required this.entry,
    required this.activityAt,
    this.seriesId,
    this.coverPath,
    this.totalEntries = 1,
    this.completedEntries = 0,
  });

  /// 系列名；独立作品时为作品名。
  final String title;

  /// 当前最值得继续/开始的作品条目。
  final MediaEntry entry;
  final String? seriesId;
  final String? coverPath;
  final int activityAt;
  final int totalEntries;
  final int completedEntries;

  bool get isSeries => seriesId != null;
}

class MediaSeriesSummary {
  const MediaSeriesSummary({
    required this.totalEntries,
    required this.completedEntries,
    required this.current,
    required this.next,
    this.seasonCount = 0,
    this.completedSeasons = 0,
    this.movieCount = 0,
    this.completedMovies = 0,
    this.specialCount = 0,
    this.completedSpecials = 0,
    this.totalEpisodes = 0,
    this.completedEpisodes = 0,
    this.unknownEpisodeTotals = 0,
  });

  factory MediaSeriesSummary.fromEntries(List<MediaEntry> entries) {
    var seasons = 0;
    var completedSeasons = 0;
    var movies = 0;
    var completedMovies = 0;
    var specials = 0;
    var completedSpecials = 0;
    var totalEpisodes = 0;
    var completedEpisodes = 0;
    var unknownEpisodeTotals = 0;
    var completedEntries = 0;

    for (final entry in entries) {
      final type = MediaEntryType.fromDb(entry.entryType);
      final completed = entry.watchStatus == MediaWatchStatus.completed.dbValue;
      if (completed) completedEntries++;
      if (type == MediaEntryType.season) {
        seasons++;
        if (completed) completedSeasons++;
      } else if (type == MediaEntryType.movie ||
          type == MediaEntryType.documentary) {
        movies++;
        if (completed) completedMovies++;
      } else {
        specials++;
        if (completed) completedSpecials++;
      }

      if (type.usesEpisodeProgress) {
        final total = entry.totalEpisodes;
        if (total != null && total > 0) {
          totalEpisodes += total;
          completedEpisodes += entry.completedEpisodes.clamp(0, total);
        } else {
          unknownEpisodeTotals++;
          final watched = entry.completedEpisodes < 0
              ? 0
              : entry.completedEpisodes;
          totalEpisodes += watched;
          completedEpisodes += watched;
        }
      }
    }

    final current = _pickSeriesCurrent(entries);
    return MediaSeriesSummary(
      totalEntries: entries.length,
      completedEntries: completedEntries,
      current: current,
      next: current == null ? null : _pickNextUnfinished(entries, current.id),
      seasonCount: seasons,
      completedSeasons: completedSeasons,
      movieCount: movies,
      completedMovies: completedMovies,
      specialCount: specials,
      completedSpecials: completedSpecials,
      totalEpisodes: totalEpisodes,
      completedEpisodes: completedEpisodes,
      unknownEpisodeTotals: unknownEpisodeTotals,
    );
  }

  final int totalEntries;
  final int completedEntries;
  final MediaEntry? current;
  final MediaEntry? next;
  final int seasonCount;
  final int completedSeasons;
  final int movieCount;
  final int completedMovies;
  final int specialCount;
  final int completedSpecials;
  final int totalEpisodes;
  final int completedEpisodes;
  final int unknownEpisodeTotals;

  bool get hasEpisodeProgress => totalEpisodes > 0;
  bool get allCompleted => totalEntries > 0 && completedEntries == totalEntries;

  int get remainingEntries => totalEntries - completedEntries;
}

MediaEntry? _pickSeriesCurrent(List<MediaEntry> ordered) {
  final unfinished = ordered
      .where(
        (entry) =>
            entry.watchStatus != MediaWatchStatus.completed.dbValue &&
            entry.watchStatus != MediaWatchStatus.dropped.dbValue,
      )
      .toList();
  if (unfinished.isEmpty) return null;
  final active =
      unfinished
          .where(
            (entry) =>
                entry.watchStatus == MediaWatchStatus.watching.dbValue ||
                entry.watchStatus == MediaWatchStatus.paused.dbValue,
          )
          .toList()
        ..sort((a, b) => _entryActivityAt(b).compareTo(_entryActivityAt(a)));
  if (active.isNotEmpty) return active.first;
  return unfinished.first;
}

MediaEntry? _pickNextUnfinished(List<MediaEntry> ordered, String currentId) {
  final index = ordered.indexWhere((entry) => entry.id == currentId);
  if (index < 0) return null;
  for (final entry in ordered.skip(index + 1)) {
    if (entry.watchStatus != MediaWatchStatus.completed.dbValue) {
      return entry;
    }
  }
  return null;
}

int _entryActivityAt(MediaEntry entry) =>
    entry.lastWatchedAt ?? entry.updatedAt;

MediaEntry? _pickSeriesContinueEntry(List<MediaEntry> ordered) {
  if (ordered.isEmpty) return null;
  final allCompleted = ordered.every(
    (entry) => entry.watchStatus == MediaWatchStatus.completed.dbValue,
  );
  if (allCompleted) return null;
  final hasStarted = ordered.any(
    (entry) =>
        entry.watchStatus == MediaWatchStatus.watching.dbValue ||
        entry.watchStatus == MediaWatchStatus.paused.dbValue ||
        entry.watchStatus == MediaWatchStatus.completed.dbValue ||
        entry.completedEpisodes > 0 ||
        entry.playbackPositionSeconds > 0 ||
        entry.lastWatchedAt != null,
  );
  if (!hasStarted) return null;
  return _pickSeriesCurrent(ordered);
}

class MediaRepository {
  MediaRepository(this._database);
  final AppDatabase _database;

  Future<MediaSeriesEntry> createSeries(MediaSeriesDraft draft) {
    _validateSeries(draft);
    return _database
        .into(_database.mediaSeries)
        .insertReturning(
          MediaSeriesCompanion.insert(
            title: draft.title.trim(),
            category: draft.category.dbValue,
            description: Value(_optional(draft.description)),
            coverPath: Value(_optional(draft.coverPath)),
            releaseYear: Value(draft.releaseYear),
            rating: Value(draft.rating),
            note: Value(_optional(draft.note)),
          ),
        );
  }

  Future<MediaSeriesEntry> updateSeries(
    String id,
    MediaSeriesDraft draft,
  ) async {
    _validateSeries(draft);
    final now = _now();
    await (_database.update(
      _database.mediaSeries,
    )..where((row) => row.id.equals(id) & row.deletedAt.isNull())).write(
      MediaSeriesCompanion(
        title: Value(draft.title.trim()),
        category: Value(draft.category.dbValue),
        description: Value(_optional(draft.description)),
        coverPath: Value(_optional(draft.coverPath)),
        releaseYear: Value(draft.releaseYear),
        rating: Value(draft.rating),
        note: Value(_optional(draft.note)),
        updatedAt: Value(now),
      ),
    );
    final entries = await listEntries(seriesId: id);
    if (entries.any((entry) => entry.category != draft.category.dbValue)) {
      await (_database.update(_database.mediaEntries)
            ..where((row) => row.seriesId.equals(id) & row.deletedAt.isNull()))
          .write(
            MediaEntriesCompanion(
              category: Value(draft.category.dbValue),
              updatedAt: Value(now),
            ),
          );
    }
    return (await getSeries(id))!;
  }

  Future<MediaSeriesEntry?> getSeries(String id) =>
      (_database.select(_database.mediaSeries)
            ..where((row) => row.id.equals(id) & row.deletedAt.isNull()))
          .getSingleOrNull();

  Future<List<MediaSeriesEntry>> listSeries({MediaCategory? category}) {
    final query = _database.select(_database.mediaSeries)
      ..where((row) {
        var expression = row.deletedAt.isNull();
        if (category != null) {
          expression = expression & row.category.equals(category.dbValue);
        }
        return expression;
      })
      ..orderBy([(row) => OrderingTerm(expression: row.title)]);
    return query.get();
  }

  Future<MediaEntry> createEntry(MediaEntryDraft draft) async {
    await _validateEntry(draft);
    return _insertEntry(draft);
  }

  Future<List<MediaEntry>> createEntries(List<MediaEntryDraft> drafts) async {
    if (drafts.isEmpty) {
      throw ArgumentError(tr('至少添加一个作品。'));
    }
    for (final draft in drafts) {
      await _validateEntry(draft);
    }
    return _database.transaction(() async {
      final entries = <MediaEntry>[];
      for (final draft in drafts) {
        entries.add(await _insertEntry(draft));
      }
      return entries;
    });
  }

  Future<MediaEntry> _insertEntry(MediaEntryDraft draft) async {
    final progress = _normalizeProgress(draft);
    final usesEpisodes = draft.entryType.usesEpisodeProgress;
    final sortKey = draft.sortKey ?? await _nextSortKey(draft.seriesId);
    final seasonNumber = draft.entryType == MediaEntryType.season
        ? draft.seasonNumber ??
              (draft.seriesId == null
                  ? null
                  : await nextSeasonNumber(draft.seriesId))
        : null;
    final watchedAt =
        draft.lastWatchedAt ??
        (progress.status == MediaWatchStatus.completed ? DateTime.now() : null);
    return _database
        .into(_database.mediaEntries)
        .insertReturning(
          MediaEntriesCompanion.insert(
            seriesId: Value(draft.seriesId),
            category: draft.category.dbValue,
            entryType: draft.entryType.dbValue,
            title: draft.title.trim(),
            subtitle: Value(_optional(draft.subtitle)),
            sortKey: Value(sortKey),
            seasonNumber: Value(seasonNumber),
            releaseYear: Value(draft.releaseYear),
            coverPath: Value(_optional(draft.coverPath)),
            description: Value(_optional(draft.description)),
            watchStatus: Value(progress.status.dbValue),
            totalEpisodes: Value(usesEpisodes ? draft.totalEpisodes : null),
            completedEpisodes: Value(
              usesEpisodes ? progress.completedEpisodes : 0,
            ),
            durationSeconds: Value(usesEpisodes ? null : draft.durationSeconds),
            playbackPositionSeconds: Value(
              usesEpisodes ? 0 : progress.playbackPositionSeconds,
            ),
            lastWatchedAt: Value(watchedAt?.millisecondsSinceEpoch),
            completedAt: Value(
              progress.status == MediaWatchStatus.completed
                  ? watchedAt!.millisecondsSinceEpoch
                  : null,
            ),
            rating: Value(draft.rating),
            note: Value(_optional(draft.note)),
          ),
        );
  }

  Future<MediaEntry> updateEntry(String id, MediaEntryDraft draft) async {
    await _validateEntry(draft);
    final existing = await _requireEntry(id);
    final progress = _normalizeProgress(draft);
    final usesEpisodes = draft.entryType.usesEpisodeProgress;
    final seasonNumber = draft.entryType == MediaEntryType.season
        ? draft.seasonNumber ??
              existing.seasonNumber ??
              (draft.seriesId == null
                  ? null
                  : await nextSeasonNumber(draft.seriesId))
        : null;
    final completedAt = progress.status == MediaWatchStatus.completed
        ? existing.completedAt ?? _now()
        : null;
    final watchedAt =
        draft.lastWatchedAt?.millisecondsSinceEpoch ??
        (progress.status == MediaWatchStatus.completed ? _now() : null);
    await (_database.update(
      _database.mediaEntries,
    )..where((row) => row.id.equals(id) & row.deletedAt.isNull())).write(
      MediaEntriesCompanion(
        seriesId: Value(draft.seriesId),
        category: Value(draft.category.dbValue),
        entryType: Value(draft.entryType.dbValue),
        title: Value(draft.title.trim()),
        subtitle: Value(_optional(draft.subtitle)),
        sortKey: Value(draft.sortKey ?? existing.sortKey),
        seasonNumber: Value(seasonNumber),
        releaseYear: Value(draft.releaseYear),
        coverPath: Value(_optional(draft.coverPath)),
        description: Value(_optional(draft.description)),
        watchStatus: Value(progress.status.dbValue),
        totalEpisodes: Value(usesEpisodes ? draft.totalEpisodes : null),
        completedEpisodes: Value(usesEpisodes ? progress.completedEpisodes : 0),
        durationSeconds: Value(usesEpisodes ? null : draft.durationSeconds),
        playbackPositionSeconds: Value(
          usesEpisodes ? 0 : progress.playbackPositionSeconds,
        ),
        lastWatchedAt: Value(watchedAt),
        completedAt: Value(completedAt),
        rating: Value(draft.rating),
        note: Value(_optional(draft.note)),
        updatedAt: Value(_now()),
      ),
    );
    return _requireEntry(id);
  }

  Future<MediaEntry?> getEntry(String id) =>
      (_database.select(_database.mediaEntries)
            ..where((row) => row.id.equals(id) & row.deletedAt.isNull()))
          .getSingleOrNull();

  Future<List<MediaEntry>> listEntries({
    MediaCategory? category,
    String? seriesId,
    MediaWatchStatus? status,
    bool independentOnly = false,
  }) {
    final query = _database.select(_database.mediaEntries)
      ..where((row) {
        var expression = row.deletedAt.isNull();
        if (category != null) {
          expression = expression & row.category.equals(category.dbValue);
        }
        if (seriesId != null) {
          expression = expression & row.seriesId.equals(seriesId);
        } else if (independentOnly) {
          expression = expression & row.seriesId.isNull();
        }
        if (status != null) {
          expression = expression & row.watchStatus.equals(status.dbValue);
        }
        return expression;
      })
      ..orderBy([
        (row) => OrderingTerm(expression: row.sortKey),
        (row) => OrderingTerm(expression: row.createdAt),
      ]);
    return query.get();
  }

  Future<List<MediaEntry>> continueWatching({int limit = 10}) {
    final query = _database.select(_database.mediaEntries)
      ..where(
        (row) =>
            row.deletedAt.isNull() &
            row.watchStatus.equals(MediaWatchStatus.watching.dbValue),
      )
      ..orderBy([
        (row) => OrderingTerm.desc(row.lastWatchedAt),
        (row) => OrderingTerm.desc(row.updatedAt),
      ])
      ..limit(limit);
    return query.get();
  }

  /// 系列级“继续观看”：一个系列只返回一条，优先最近观看的未完成条目。
  ///
  /// 如果某一季刚看完而下一季仍是“想看”，系列仍会留在继续观看中；
  /// 全部看完或从未开始（全是“想看”）的系列不会出现。
  Future<List<MediaContinueItem>> continueWatchingSeries({int? limit}) async {
    final series = await listSeries();
    final entries = await listEntries();
    final bySeries = <String, List<MediaEntry>>{};
    final standalone = <MediaEntry>[];
    for (final entry in entries) {
      final seriesId = entry.seriesId;
      if (seriesId == null) {
        standalone.add(entry);
      } else {
        (bySeries[seriesId] ??= <MediaEntry>[]).add(entry);
      }
    }

    final items = <MediaContinueItem>[];
    for (final item in series) {
      final group = bySeries[item.id];
      if (group == null || group.isEmpty) continue;
      final current = _pickSeriesContinueEntry(group);
      if (current == null) continue;
      var activityAt = 0;
      for (final entry in group) {
        final value = _entryActivityAt(entry);
        if (value > activityAt) activityAt = value;
      }
      items.add(
        MediaContinueItem(
          title: item.title,
          entry: current,
          seriesId: item.id,
          coverPath: current.coverPath ?? item.coverPath,
          activityAt: activityAt,
          totalEntries: group.length,
          completedEntries: group
              .where(
                (entry) =>
                    entry.watchStatus == MediaWatchStatus.completed.dbValue,
              )
              .length,
        ),
      );
    }
    for (final entry in standalone) {
      if (entry.watchStatus != MediaWatchStatus.watching.dbValue) continue;
      items.add(
        MediaContinueItem(
          title: entry.title,
          entry: entry,
          coverPath: entry.coverPath,
          activityAt: _entryActivityAt(entry),
          totalEntries: 1,
          completedEntries:
              entry.watchStatus == MediaWatchStatus.completed.dbValue ? 1 : 0,
        ),
      );
    }
    items.sort((a, b) {
      final byActivity = b.activityAt.compareTo(a.activityAt);
      if (byActivity != 0) return byActivity;
      return a.entry.sortKey.compareTo(b.entry.sortKey);
    });
    if (limit != null && items.length > limit) {
      return items.take(limit).toList();
    }
    return items;
  }

  Future<List<MediaLocalSearchResult>> search(String query) async {
    final term = query.trim();
    if (term.isEmpty) return const [];
    final pattern =
        '%${term.replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_')}%';
    final series =
        await (_database.select(_database.mediaSeries)
              ..where(
                (row) =>
                    row.deletedAt.isNull() &
                    (row.title.like(pattern, escapeChar: r'\') |
                        row.description.like(pattern, escapeChar: r'\') |
                        row.note.like(pattern, escapeChar: r'\')),
              )
              ..limit(50))
            .get();
    final entries =
        await (_database.select(_database.mediaEntries)
              ..where(
                (row) =>
                    row.deletedAt.isNull() &
                    (row.title.like(pattern, escapeChar: r'\') |
                        row.subtitle.like(pattern, escapeChar: r'\') |
                        row.description.like(pattern, escapeChar: r'\') |
                        row.note.like(pattern, escapeChar: r'\')),
              )
              ..limit(100))
            .get();
    final allSeries = await listSeries();
    final seriesById = {for (final item in allSeries) item.id: item};
    final seriesIds = series.map((item) => item.id).toSet();
    final entriesBySeries = <String, List<MediaEntry>>{};
    if (seriesIds.isNotEmpty) {
      final matchedSeriesEntries =
          await (_database.select(_database.mediaEntries)
                ..where(
                  (row) => row.deletedAt.isNull() & row.seriesId.isIn(seriesIds),
                ))
              .get();
      for (final item in matchedSeriesEntries) {
        final sid = item.seriesId;
        if (sid != null) {
          (entriesBySeries[sid] ??= <MediaEntry>[]).add(item);
        }
      }
    }
    return [
      ...series.map((item) {
        final group = entriesBySeries[item.id] ?? const <MediaEntry>[];
        final summary = MediaSeriesSummary.fromEntries(group);
        final progressText = group.isEmpty
            ? tr('暂无作品')
            : summary.hasEpisodeProgress
            ? tr('已看 {0}/{1} 集', [summary.completedEpisodes, summary.totalEpisodes])
            : tr('{0}/{1} 部完成', [summary.completedEntries, summary.totalEntries]);
        return MediaLocalSearchResult(
          id: item.id,
          title: item.title,
          isSeries: true,
          category: MediaCategory.fromDb(item.category),
          subtitle: tr('系列 · 共 {0} 项', [group.length]),
          progressText: progressText,
          coverPath: item.coverPath,
          rating: item.rating,
        );
      }),
      ...entries.map((item) {
        final parent = item.seriesId == null ? null : seriesById[item.seriesId!];
        final status = MediaWatchStatus.fromDb(item.watchStatus);
        return MediaLocalSearchResult(
          id: item.id,
          title: item.title,
          isSeries: false,
          category: MediaCategory.fromDb(item.category),
          subtitle: item.subtitle,
          watchStatus: status,
          progressText: _searchEntryProgress(item),
          seriesTitle: parent?.title,
          coverPath: item.coverPath ?? parent?.coverPath,
          rating: item.rating,
        );
      }),
    ];
  }

  static String _searchEntryProgress(MediaEntry entry) {
    if (MediaEntryType.fromDb(entry.entryType).usesEpisodeProgress) {
      return entry.totalEpisodes == null
          ? tr('已看 {0} 集', [entry.completedEpisodes])
          : tr('{0}/{1} 集', [entry.completedEpisodes, entry.totalEpisodes]);
    }
    final posMinutes = entry.playbackPositionSeconds ~/ 60;
    final durMinutes = entry.durationSeconds == null
        ? null
        : entry.durationSeconds! ~/ 60;
    if (durMinutes == null) return tr('已看 {0} 分钟', [posMinutes]);
    return tr('{0} / {1} 分钟', [posMinutes, durMinutes]);
  }

  Future<MediaEntry> stepEpisodeProgress(
    String id, {
    int delta = 1,
    DateTime? now,
  }) =>
      _database.transaction(() async {
        final entry = await _requireEntry(id);
        final update = MediaProgressRules.updateEpisodes(
          current: entry.completedEpisodes,
          delta: delta,
          total: entry.totalEpisodes,
          status: MediaWatchStatus.fromDb(entry.watchStatus),
          now: now ?? DateTime.now(),
        );
        await (_database.update(
          _database.mediaEntries,
        )..where((row) => row.id.equals(id) & row.deletedAt.isNull())).write(
          MediaEntriesCompanion(
            completedEpisodes: Value(update.value),
            watchStatus: Value(update.status.dbValue),
            lastWatchedAt: delta > 0
                ? Value(update.lastWatchedAt.millisecondsSinceEpoch)
                : const Value.absent(),
            completedAt: Value(update.completedAt?.millisecondsSinceEpoch),
            updatedAt: Value(_now()),
          ),
        );
        return _requireEntry(id);
      });

  Future<MediaEntry> updateEpisodeProgress(
    String id,
    int completedEpisodes, {
    DateTime? now,
  }) async {
    final entry = await _requireEntry(id);
    final update = MediaProgressRules.updateEpisodes(
      current: entry.completedEpisodes,
      delta: completedEpisodes - entry.completedEpisodes,
      total: entry.totalEpisodes,
      status: MediaWatchStatus.fromDb(entry.watchStatus),
      now: now ?? DateTime.now(),
    );
    await (_database.update(
      _database.mediaEntries,
    )..where((row) => row.id.equals(id) & row.deletedAt.isNull())).write(
      MediaEntriesCompanion(
        completedEpisodes: Value(update.value),
        watchStatus: Value(update.status.dbValue),
        lastWatchedAt: completedEpisodes > entry.completedEpisodes
            ? Value(update.lastWatchedAt.millisecondsSinceEpoch)
            : const Value.absent(),
        completedAt: Value(update.completedAt?.millisecondsSinceEpoch),
        updatedAt: Value(_now()),
      ),
    );
    return _requireEntry(id);
  }

  Future<MediaEntry> updateMoviePosition(
    String id,
    int positionSeconds, {
    DateTime? now,
  }) async {
    final entry = await _requireEntry(id);
    final update = MediaProgressRules.updateMoviePosition(
      positionSeconds: positionSeconds,
      durationSeconds: entry.durationSeconds,
      status: MediaWatchStatus.fromDb(entry.watchStatus),
      now: now ?? DateTime.now(),
    );
    await (_database.update(
      _database.mediaEntries,
    )..where((row) => row.id.equals(id) & row.deletedAt.isNull())).write(
      MediaEntriesCompanion(
        playbackPositionSeconds: Value(update.value),
        watchStatus: Value(update.status.dbValue),
        lastWatchedAt: positionSeconds > entry.playbackPositionSeconds
            ? Value(update.lastWatchedAt.millisecondsSinceEpoch)
            : const Value.absent(),
        completedAt: Value(update.completedAt?.millisecondsSinceEpoch),
        updatedAt: Value(_now()),
      ),
    );
    return _requireEntry(id);
  }

  Future<MediaEntry> setStatus(String id, MediaWatchStatus status) async {
    final entry = await _requireEntry(id);
    final now = _now();
    var completedEpisodes = entry.completedEpisodes;
    var playbackPositionSeconds = entry.playbackPositionSeconds;
    if (status == MediaWatchStatus.completed) {
      if (MediaEntryType.fromDb(entry.entryType).usesEpisodeProgress) {
        completedEpisodes = entry.totalEpisodes ?? completedEpisodes;
      } else {
        playbackPositionSeconds =
            entry.durationSeconds ?? playbackPositionSeconds;
      }
    }
    final normalizedStatus = _normalizedStatus(
      requested: status,
      progress: MediaEntryType.fromDb(entry.entryType).usesEpisodeProgress
          ? completedEpisodes
          : playbackPositionSeconds,
      total: MediaEntryType.fromDb(entry.entryType).usesEpisodeProgress
          ? entry.totalEpisodes
          : entry.durationSeconds,
    );
    await (_database.update(
      _database.mediaEntries,
    )..where((row) => row.id.equals(id) & row.deletedAt.isNull())).write(
      MediaEntriesCompanion(
        watchStatus: Value(normalizedStatus.dbValue),
        completedEpisodes: Value(completedEpisodes),
        playbackPositionSeconds: Value(playbackPositionSeconds),
        lastWatchedAt:
            normalizedStatus == MediaWatchStatus.watching ||
                normalizedStatus == MediaWatchStatus.completed
            ? Value(now)
            : const Value.absent(),
        completedAt: Value(
          normalizedStatus == MediaWatchStatus.completed ? now : null,
        ),
        updatedAt: Value(now),
      ),
    );
    return _requireEntry(id);
  }

  Future<void> reorderEntries(String seriesId, List<String> orderedIds) async {
    final existing = await listEntries(seriesId: seriesId);
    if (existing.map((entry) => entry.id).toSet().length != orderedIds.length ||
        !existing.every((entry) => orderedIds.contains(entry.id))) {
      throw ArgumentError(tr('排序列表必须包含系列中的全部作品且不得重复。'));
    }
    await _database.transaction(() async {
      for (var index = 0; index < orderedIds.length; index++) {
        await (_database.update(
          _database.mediaEntries,
        )..where((row) => row.id.equals(orderedIds[index]))).write(
          MediaEntriesCompanion(
            sortKey: Value((index + 1) * 10.0),
            updatedAt: Value(_now()),
          ),
        );
      }
    });
  }

  Future<MediaEntry?> nextEntry(String currentId) async {
    final current = await _requireEntry(currentId);
    if (current.seriesId == null) return null;
    final entries = await listEntries(seriesId: current.seriesId);
    final nextId = MediaProgressRules.nextEntryId(
      currentId: current.id,
      entries: entries
          .map(
            (entry) => MediaSequenceItem(
              id: entry.id,
              sortKey: entry.sortKey,
              completed:
                  entry.watchStatus == MediaWatchStatus.completed.dbValue,
            ),
          )
          .toList(),
    );
    return nextId == null ? null : getEntry(nextId);
  }

  Future<MediaSeriesSummary> seriesSummary(String seriesId) async {
    final entries = await listEntries(seriesId: seriesId);
    return MediaSeriesSummary.fromEntries(entries);
  }

  /// 同系列下一季自动编号；旧数据没有 seasonNumber 时按已有季数量顺延。
  Future<int> nextSeasonNumber(String? seriesId) async {
    if (seriesId == null) return 1;
    final entries = await listEntries(seriesId: seriesId);
    var seasonCount = 0;
    var highest = 0;
    for (final entry in entries) {
      if (entry.entryType != MediaEntryType.season.dbValue) continue;
      seasonCount++;
      final value = entry.seasonNumber;
      if (value != null && value > highest) highest = value;
    }
    final base = highest > seasonCount ? highest : seasonCount;
    return base + 1;
  }

  Future<void> deleteSeries(
    String id, {
    bool deleteEntries = false,
    Directory? coverStorageRoot,
  }) async {
    final now = _now();
    final coversToDelete = <String>[];
    await _database.transaction(() async {
      final candidateCovers = <String>{};
      final seriesRow = await (_database.select(_database.mediaSeries)
            ..where((row) => row.id.equals(id)))
          .getSingleOrNull();
      if (seriesRow?.coverPath case final path? when path.trim().isNotEmpty) {
        candidateCovers.add(path);
      }
      if (deleteEntries) {
        final entries = await (_database.select(_database.mediaEntries)
              ..where((row) => row.seriesId.equals(id) & row.deletedAt.isNull()))
            .get();
        for (final entry in entries) {
          if (entry.coverPath case final path? when path.trim().isNotEmpty) {
            candidateCovers.add(path);
          }
        }
      }

      await (_database.update(
        _database.mediaSeries,
      )..where((row) => row.id.equals(id))).write(
        MediaSeriesCompanion(deletedAt: Value(now), updatedAt: Value(now)),
      );
      await (_database.update(_database.mediaEntries)
            ..where((row) => row.seriesId.equals(id) & row.deletedAt.isNull()))
          .write(
            MediaEntriesCompanion(
              seriesId: deleteEntries
                  ? const Value.absent()
                  : const Value(null),
              deletedAt: deleteEntries ? Value(now) : const Value.absent(),
              updatedAt: Value(now),
            ),
          );

      for (final path in candidateCovers) {
        final usedBySeries = await (_database.select(_database.mediaSeries)
              ..where(
                (row) => row.deletedAt.isNull() & row.coverPath.equals(path),
              )
              ..limit(1))
            .get();
        if (usedBySeries.isNotEmpty) continue;
        final usedByEntry = await (_database.select(_database.mediaEntries)
              ..where(
                (row) => row.deletedAt.isNull() & row.coverPath.equals(path),
              )
              ..limit(1))
            .get();
        if (usedByEntry.isEmpty) {
          coversToDelete.add(path);
        }
      }
    });

    for (final path in coversToDelete) {
      try {
        await MediaCoverStorage.deleteIfManaged(
          path,
          storageRoot: coverStorageRoot,
        );
      } catch (_) {
        // Ignore best-effort cover cleanup failures after DB commit.
      }
    }
  }

  Future<void> deleteEntry(String id) async {
    final now = _now();
    await (_database.update(
      _database.mediaEntries,
    )..where((row) => row.id.equals(id))).write(
      MediaEntriesCompanion(deletedAt: Value(now), updatedAt: Value(now)),
    );
  }

  Future<void> restoreEntry(String id) async {
    await (_database.update(
      _database.mediaEntries,
    )..where((row) => row.id.equals(id))).write(
      MediaEntriesCompanion(
        deletedAt: const Value(null),
        updatedAt: Value(_now()),
      ),
    );
  }

  Future<MediaEntry> _requireEntry(String id) async {
    final entry = await getEntry(id);
    if (entry == null) throw StateError(tr('影视作品不存在或已删除。'));
    return entry;
  }

  Future<double> _nextSortKey(String? seriesId) async {
    final max = _database.mediaEntries.sortKey.max();
    final query = _database.selectOnly(_database.mediaEntries)
      ..addColumns([max]);
    query.where(
      _database.mediaEntries.deletedAt.isNull() &
          (seriesId == null
              ? _database.mediaEntries.seriesId.isNull()
              : _database.mediaEntries.seriesId.equals(seriesId)),
    );
    final current = (await query.getSingle()).read(max);
    return current == null ? 10 : current + 10;
  }

  Future<void> _validateEntry(MediaEntryDraft draft) async {
    if (draft.title.trim().isEmpty) {
      throw ArgumentError.value(draft.title, 'title');
    }
    if (draft.category == MediaCategory.movie &&
        draft.entryType != MediaEntryType.movie &&
        draft.entryType != MediaEntryType.documentary) {
      throw ArgumentError.value(draft.entryType, 'entryType', tr('电影分类只支持电影或纪录片。'));
    }
    _validateRating(draft.rating);
    if (draft.entryType == MediaEntryType.season &&
        draft.seasonNumber != null &&
        draft.seasonNumber! < 1) {
      throw RangeError(tr('季序号必须大于等于 1。'));
    }
    if (draft.totalEpisodes != null && draft.totalEpisodes! < 0 ||
        draft.completedEpisodes < 0 ||
        draft.totalEpisodes != null &&
            draft.completedEpisodes > draft.totalEpisodes!) {
      throw RangeError(tr('影视集数进度无效'));
    }
    if (draft.durationSeconds != null && draft.durationSeconds! < 0 ||
        draft.playbackPositionSeconds < 0 ||
        draft.durationSeconds != null &&
            draft.playbackPositionSeconds > draft.durationSeconds!) {
      throw RangeError(tr('影视播放位置无效'));
    }
    if (draft.seriesId != null) {
      final series = await getSeries(draft.seriesId!);
      if (series == null) throw ArgumentError.value(draft.seriesId, 'seriesId');
      if (series.category != draft.category.dbValue) {
        throw ArgumentError(tr('作品分类必须与系列分类一致。'));
      }
    }
  }

  static void _validateSeries(MediaSeriesDraft draft) {
    if (draft.title.trim().isEmpty) {
      throw ArgumentError.value(draft.title, 'title');
    }
    _validateRating(draft.rating);
  }
}

class _NormalizedProgress {
  const _NormalizedProgress({
    required this.status,
    required this.completedEpisodes,
    required this.playbackPositionSeconds,
  });

  final MediaWatchStatus status;
  final int completedEpisodes;
  final int playbackPositionSeconds;
}

_NormalizedProgress _normalizeProgress(MediaEntryDraft draft) {
  var completedEpisodes = draft.completedEpisodes;
  var playbackPositionSeconds = draft.playbackPositionSeconds;
  final usesEpisodes = draft.entryType.usesEpisodeProgress;
  if (draft.watchStatus == MediaWatchStatus.completed) {
    if (usesEpisodes && draft.totalEpisodes != null) {
      completedEpisodes = draft.totalEpisodes!;
    } else if (!usesEpisodes && draft.durationSeconds != null) {
      playbackPositionSeconds = draft.durationSeconds!;
    }
  }
  return _NormalizedProgress(
    status: _normalizedStatus(
      requested: draft.watchStatus,
      progress: usesEpisodes ? completedEpisodes : playbackPositionSeconds,
      total: usesEpisodes ? draft.totalEpisodes : draft.durationSeconds,
    ),
    completedEpisodes: completedEpisodes,
    playbackPositionSeconds: playbackPositionSeconds,
  );
}

MediaWatchStatus _normalizedStatus({
  required MediaWatchStatus requested,
  required int progress,
  required int? total,
}) {
  if (total != null && total > 0 && progress >= total) {
    return MediaWatchStatus.completed;
  }
  if (requested == MediaWatchStatus.completed ||
      requested == MediaWatchStatus.paused ||
      requested == MediaWatchStatus.dropped ||
      requested == MediaWatchStatus.watching) {
    return requested;
  }
  return progress > 0 ? MediaWatchStatus.watching : MediaWatchStatus.plan;
}

int _now() => DateTime.now().toUtc().millisecondsSinceEpoch;
String? _optional(String? value) =>
    value == null || value.trim().isEmpty ? null : value.trim();
void _validateRating(double? value) {
  if (value != null && (value < 0 || value > 10)) {
    throw RangeError.range(value, 0, 10, 'rating');
  }
}
