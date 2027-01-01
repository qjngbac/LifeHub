import 'package:drift/drift.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/features/reading/domain/reading_models.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class ReadingDraft {
  const ReadingDraft({
    required this.title,
    this.author,
    this.readingType = ReadingType.novel,
    this.progressUnit = ReadingUnit.chapter,
    this.currentProgress = 0,
    this.totalProgress,
    this.status = ReadingStatus.planned,
    this.rating,
    this.notes,
    this.coverPath,
  });

  final String title;
  final String? author;
  final ReadingType readingType;
  final ReadingUnit progressUnit;
  final int currentProgress;
  final int? totalProgress;
  final ReadingStatus status;
  final double? rating;
  final String? notes;
  final String? coverPath;
}

class ReadingRepository {
  ReadingRepository(this._database);
  final AppDatabase _database;

  Future<ReadingItemEntry> create(ReadingDraft draft) async {
    final title = draft.title.trim();
    if (title.isEmpty) throw ArgumentError.value(draft.title, 'title');
    final effectiveTotal = _normalizeTotal(draft);
    ReadingProgressRules.fraction(
      current: draft.currentProgress,
      total: effectiveTotal,
    );
    if (draft.rating != null && (draft.rating! < 0 || draft.rating! > 10)) {
      throw RangeError(tr('评分必须在 0 到 10 之间'));
    }
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final resolvedStatus = _resolveStatus(
      draft: draft,
      effectiveTotal: effectiveTotal,
    );
    final isCompleted = resolvedStatus == ReadingStatus.completed;
    final hasStarted =
        draft.currentProgress > 0 ||
        resolvedStatus == ReadingStatus.reading ||
        isCompleted;

    return _database
        .into(_database.readingItems)
        .insertReturning(
          ReadingItemsCompanion.insert(
            title: title,
            author: Value(_optional(draft.author)),
            readingType: Value(draft.readingType.name.toUpperCase()),
            progressUnit: Value(draft.progressUnit.name.toUpperCase()),
            currentProgress: Value(draft.currentProgress),
            totalProgress: Value(effectiveTotal),
            status: Value(resolvedStatus.dbValue),
            rating: Value(draft.rating),
            notes: Value(_optional(draft.notes)),
            coverPath: Value(_optional(draft.coverPath)),
            startedAt: Value(hasStarted ? now : null),
            lastReadAt: Value(draft.currentProgress > 0 ? now : null),
            completedAt: Value(isCompleted ? now : null),
          ),
        );
  }

  Future<ReadingItemEntry> get(String id) async {
    final row = await (_database.select(
      _database.readingItems,
    )..where((item) => item.id.equals(id))).getSingleOrNull();
    if (row == null) throw StateError('Reading item not found: $id');
    return row;
  }

  Future<ReadingItemEntry> update(String id, ReadingDraft draft) async {
    final title = draft.title.trim();
    if (title.isEmpty) throw ArgumentError.value(draft.title, 'title');
    final effectiveTotal = _normalizeTotal(draft);
    ReadingProgressRules.fraction(
      current: draft.currentProgress,
      total: effectiveTotal,
    );
    if (draft.rating != null && (draft.rating! < 0 || draft.rating! > 10)) {
      throw RangeError(tr('评分必须在 0 到 10 之间'));
    }
    final current = await get(id);
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final resolvedStatus = _resolveStatus(
      draft: draft,
      effectiveTotal: effectiveTotal,
    );
    final isCompleted = resolvedStatus == ReadingStatus.completed;
    final hasStarted =
        draft.currentProgress > 0 ||
        resolvedStatus == ReadingStatus.reading ||
        isCompleted;

    await (_database.update(
      _database.readingItems,
    )..where((item) => item.id.equals(id))).write(
      ReadingItemsCompanion(
        title: Value(title),
        author: Value(_optional(draft.author)),
        readingType: Value(draft.readingType.name.toUpperCase()),
        progressUnit: Value(draft.progressUnit.name.toUpperCase()),
        currentProgress: Value(draft.currentProgress),
        totalProgress: Value(effectiveTotal),
        status: Value(resolvedStatus.dbValue),
        rating: Value(draft.rating),
        notes: Value(_optional(draft.notes)),
        coverPath: Value(_optional(draft.coverPath)),
        startedAt: Value(
          hasStarted ? current.startedAt ?? now : current.startedAt,
        ),
        lastReadAt: Value(
          draft.currentProgress != current.currentProgress &&
                  draft.currentProgress > 0
              ? now
              : current.lastReadAt,
        ),
        completedAt: Value(
          isCompleted ? current.completedAt ?? now : null,
        ),
        updatedAt: Value(now),
        version: Value(current.version + 1),
      ),
    );
    return get(id);
  }

  Future<List<ReadingItemEntry>> list({String? status}) =>
      (_database.select(_database.readingItems)
            ..where((row) {
              var result = row.deletedAt.isNull();
              if (status != null) result = result & row.status.equals(status);
              return result;
            })
            ..orderBy([(row) => OrderingTerm.desc(row.updatedAt)]))
          .get();

  Future<List<ReadingItemEntry>> search(String query) {
    final value = query.trim();
    if (value.isEmpty) return list();
    final pattern =
        '%${value.replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_')}%';
    return (_database.select(_database.readingItems)
          ..where(
            (row) =>
                row.deletedAt.isNull() &
                (row.title.like(pattern, escapeChar: r'\') |
                    row.author.like(pattern, escapeChar: r'\') |
                    row.notes.like(pattern, escapeChar: r'\')),
          )
          ..orderBy([(row) => OrderingTerm.desc(row.updatedAt)]))
        .get();
  }

  Future<List<ReadingItemEntry>> continueReading() =>
      (_database.select(_database.readingItems)
            ..where(
              (row) => row.deletedAt.isNull() & row.status.equals('READING'),
            )
            ..orderBy([
              (row) => OrderingTerm.desc(row.lastReadAt),
              (row) => OrderingTerm.desc(row.updatedAt),
            ]))
          .get();

  Future<ReadingItemEntry> updateProgress(
    String id,
    int next, {
    DateTime? now,
  }) async {
    final row = await get(id);
    final time = now ?? DateTime.now();
    final effectiveTotal = row.progressUnit == 'PERCENT'
        ? (row.totalProgress ?? 100)
        : row.totalProgress;
    final update = ReadingProgressRules.update(
      current: row.currentProgress,
      next: next,
      total: effectiveTotal,
      status: ReadingStatus.fromDb(row.status),
      now: time,
    );
    await (_database.update(
      _database.readingItems,
    )..where((item) => item.id.equals(id))).write(
      ReadingItemsCompanion(
        currentProgress: Value(update.current),
        totalProgress: row.progressUnit == 'PERCENT' && row.totalProgress == null
            ? const Value(100)
            : const Value.absent(),
        status: Value(update.status.dbValue),
        startedAt: Value(
          row.startedAt ?? (next > 0 ? time.millisecondsSinceEpoch : null),
        ),
        lastReadAt: Value(time.millisecondsSinceEpoch),
        completedAt: Value(update.completedAt?.millisecondsSinceEpoch),
        updatedAt: Value(DateTime.now().toUtc().millisecondsSinceEpoch),
        version: Value(row.version + 1),
      ),
    );
    return get(id);
  }

  Future<ReadingItemEntry> markCompleted(String id, {DateTime? now}) async {
    final row = await get(id);
    final time = now ?? DateTime.now();
    final timeMs = time.millisecondsSinceEpoch;
    final nextProgress = row.totalProgress != null && row.totalProgress! > 0
        ? row.totalProgress!
        : (row.progressUnit == 'PERCENT' ? 100 : row.currentProgress);
    await (_database.update(
      _database.readingItems,
    )..where((item) => item.id.equals(id))).write(
      ReadingItemsCompanion(
        currentProgress: Value(nextProgress),
        totalProgress: row.progressUnit == 'PERCENT' && row.totalProgress == null
            ? const Value(100)
            : const Value.absent(),
        status: Value(ReadingStatus.completed.dbValue),
        startedAt: Value(row.startedAt ?? timeMs),
        lastReadAt: Value(timeMs),
        completedAt: Value(timeMs),
        updatedAt: Value(DateTime.now().toUtc().millisecondsSinceEpoch),
        version: Value(row.version + 1),
      ),
    );
    return get(id);
  }

  Future<void> delete(String id) async {
    final row = await get(id);
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await (_database.update(
      _database.readingItems,
    )..where((item) => item.id.equals(id))).write(
      ReadingItemsCompanion(
        deletedAt: Value(now),
        updatedAt: Value(now),
        version: Value(row.version + 1),
      ),
    );
  }

  static int? _normalizeTotal(ReadingDraft draft) {
    if (draft.progressUnit == ReadingUnit.percent) {
      final total = draft.totalProgress ?? 100;
      if (total < 0 || total > 100) {
        throw RangeError(tr('百分比总进度必须在 0 到 100 之间'));
      }
      return total;
    }
    return draft.totalProgress;
  }

  /// 尊重用户显式选择的「搁置」「弃读」「已读完」状态；
  /// 仅当进度达到总数（且非搁置/弃读）时自动完结，或在「想读」下填了正进度时自动进入「在读」。
  static ReadingStatus _resolveStatus({
    required ReadingDraft draft,
    required int? effectiveTotal,
  }) {
    if (draft.status == ReadingStatus.paused ||
        draft.status == ReadingStatus.dropped) {
      return draft.status;
    }
    final reachedTotal = effectiveTotal != null &&
        effectiveTotal > 0 &&
        draft.currentProgress == effectiveTotal;
    if (reachedTotal || draft.status == ReadingStatus.completed) {
      return ReadingStatus.completed;
    }
    if (draft.currentProgress > 0 && draft.status == ReadingStatus.planned) {
      return ReadingStatus.reading;
    }
    return draft.status;
  }
}

String? _optional(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}
