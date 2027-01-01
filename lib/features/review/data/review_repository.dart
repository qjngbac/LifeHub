import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/time/date_keys.dart';
import 'package:lifehub/features/focus/data/focus_repository.dart';
import 'package:uuid/uuid.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class ReviewSummary {
  const ReviewSummary({
    required this.completedTasks,
    required this.habitCheckIns,
    required this.focusMinutes,
    required this.activeGoals,
    required this.moodDays,
    required this.lifeEvents,
  });

  final int completedTasks;
  final int habitCheckIns;
  final int focusMinutes;
  final int activeGoals;
  final int moodDays;
  final int lifeEvents;

  Map<String, Object?> toJson() => {
        'completedTasks': completedTasks,
        'habitCheckIns': habitCheckIns,
        'focusMinutes': focusMinutes,
        'activeGoals': activeGoals,
        'moodDays': moodDays,
        'lifeEvents': lifeEvents,
      };
}

class ReviewPeriodPoint {
  const ReviewPeriodPoint({
    required this.label,
    required this.start,
    required this.end,
    required this.summary,
  });

  final String label;
  final DateTime start;
  final DateTime end;
  final ReviewSummary summary;
}

class ReviewDraft {
  const ReviewDraft({
    required this.periodType,
    required this.start,
    required this.end,
    required this.summary,
    this.wins,
    this.blockers,
    this.nextPriorities,
  });

  final String periodType;
  final DateTime start;
  final DateTime end;
  final ReviewSummary summary;
  final String? wins;
  final String? blockers;
  final String? nextPriorities;
}

class ReviewRepository {
  ReviewRepository(this._database);
  final AppDatabase _database;

  Future<ReviewSummary> summary(DateTime start, DateTime end) async {
    if (!end.isAfter(start)) throw ArgumentError('Invalid review period.');
    final startMs = start.toUtc().millisecondsSinceEpoch;
    final endMs = end.toUtc().millisecondsSinceEpoch;
    final startKey = DateKeys.toLocalDateKey(start);
    final endKey = DateKeys.toLocalDateKey(end);

    final tasks = await (_database.select(_database.tasks)
          ..where((row) =>
              row.deletedAt.isNull() &
              row.completedAt.isBiggerOrEqualValue(startMs) &
              row.completedAt.isSmallerThanValue(endMs)))
        .get();

    final habits = await (_database.select(_database.habits)
          ..where((row) => row.deletedAt.isNull()))
        .get();
    final targetByHabit = {for (final h in habits) h.id: h.targetCount};

    final habitLogs = await (_database.select(_database.habitLogs)
          ..where((row) =>
              row.deletedAt.isNull() &
              row.localDate.isBiggerOrEqualValue(startKey) &
              row.localDate.isSmallerThanValue(endKey) &
              row.status.equals('DONE')))
        .get();
    final completedHabitLogs = habitLogs.where((log) {
      final target = targetByHabit[log.habitId];
      if (target == null) return false;
      return log.value >= target;
    }).length;

    final focus = await (_database.select(_database.focusSessions)
          ..where((row) =>
              row.deletedAt.isNull() &
              row.status.equals('FINISHED') &
              row.endedAt.isBiggerOrEqualValue(startMs) &
              row.endedAt.isSmallerThanValue(endMs)))
        .get();
    final effectiveFocusMinutes = focus
        .where((session) => !FocusNoteTag.isBreak(session))
        .fold<int>(0, (sum, session) => sum + (session.actualMinutes ?? 0));

    final goals = await (_database.select(_database.goals)
          ..where(
              (row) => row.deletedAt.isNull() & row.status.equals('ACTIVE')))
        .get();
    final moods = await (_database.select(_database.moodLogs)
          ..where((row) =>
              row.deletedAt.isNull() &
              row.contextKey.equals('SELF') &
              row.localDate.isBiggerOrEqualValue(startKey) &
              row.localDate.isSmallerThanValue(endKey)))
        .get();
    final events = await (_database.select(_database.lifeEvents)
          ..where((row) =>
              row.deletedAt.isNull() &
              row.relationshipId.isNull() &
              row.localDate.isBiggerOrEqualValue(startKey) &
              row.localDate.isSmallerThanValue(endKey)))
        .get();
    return ReviewSummary(
      completedTasks: tasks.length,
      habitCheckIns: completedHabitLogs,
      focusMinutes: effectiveFocusMinutes,
      activeGoals: goals.length,
      moodDays: moods.length,
      lifeEvents: events.length,
    );
  }

  Future<List<ReviewPeriodPoint>> trendSeries(
    String periodType,
    DateTime currentStart, {
    int count = 4,
  }) async {
    final points = <ReviewPeriodPoint>[];
    for (var offset = count - 1; offset >= 0; offset--) {
      final DateTime start;
      final DateTime end;
      final String label;
      if (periodType == 'MONTH') {
        start = DateTime(currentStart.year, currentStart.month - offset);
        end = DateTime(start.year, start.month + 1);
        label = offset == 0 ? tr('本期') : tr('{0}月', [start.month]);
      } else {
        start = currentStart.subtract(Duration(days: 7 * offset));
        end = start.add(const Duration(days: 7));
        label = offset == 0 ? tr('本期') : '${start.month}/${start.day}';
      }
      final value = await summary(start, end);
      points.add(
        ReviewPeriodPoint(
          label: label,
          start: start,
          end: end,
          summary: value,
        ),
      );
    }
    return points;
  }

  static String buildAutoSummary({
    required String periodType,
    required ReviewSummary current,
    ReviewSummary? previous,
  }) {
    final periodLabel = periodType == 'MONTH' ? tr('本月') : tr('本周');
    final buffer = StringBuffer()
      ..write(
        tr('{0}完成任务 {1} 项、', [periodLabel, current.completedTasks]) +
        tr('习惯打卡 {0} 次、', [current.habitCheckIns]) +
        tr('专注 {0} 分钟；', [current.focusMinutes]) +
        tr('当前进行中目标 {0} 个，', [current.activeGoals]) +
        tr('记录心情 {0} 天、每日事件 {1} 条。', [current.moodDays, current.lifeEvents]),
      );
    if (previous != null) {
      final changes = <String>[];
      final taskDelta = current.completedTasks - previous.completedTasks;
      if (taskDelta != 0) {
        changes.add(tr('任务{0}{1} 项', [taskDelta > 0 ? '+' : '', taskDelta]));
      }
      final habitDelta = current.habitCheckIns - previous.habitCheckIns;
      if (habitDelta != 0) {
        changes.add(tr('打卡{0}{1} 次', [habitDelta > 0 ? '+' : '', habitDelta]));
      }
      final focusDelta = current.focusMinutes - previous.focusMinutes;
      if (focusDelta != 0) {
        changes.add(tr('专注{0}{1} 分钟', [focusDelta > 0 ? '+' : '', focusDelta]));
      }
      if (changes.isNotEmpty) {
        buffer.write(tr('\n较上期变化：{0}。', [changes.join('，')]));
      }
    }
    return buffer.toString();
  }

  Future<ReviewEntry> save(ReviewDraft draft) async {
    if (!draft.end.isAfter(draft.start)) {
      throw ArgumentError('Invalid review period.');
    }
    final startKey = DateKeys.toLocalDateKey(draft.start);
    final endKey = DateKeys.toLocalDateKey(draft.end);
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final encodedSummary = jsonEncode(draft.summary.toJson());

    final existing = await (_database.select(_database.reviews)
          ..where((row) =>
              row.periodType.equals(draft.periodType) &
              row.startDate.equals(startKey) &
              row.endDate.equals(endKey)))
        .getSingleOrNull();

    if (existing != null) {
      await (_database.update(_database.reviews)
            ..where((row) => row.id.equals(existing.id)))
          .write(ReviewsCompanion(
        summaryJson: Value(encodedSummary),
        wins: Value(_optional(draft.wins)),
        blockers: Value(_optional(draft.blockers)),
        nextPriorities: Value(_optional(draft.nextPriorities)),
        deletedAt: const Value(null),
        updatedAt: Value(now),
        version: Value(existing.version + 1),
      ));
      return (_database.select(_database.reviews)
            ..where((row) => row.id.equals(existing.id)))
          .getSingle();
    }

    final id = const Uuid().v4();
    await _database.into(_database.reviews).insert(
          ReviewsCompanion.insert(
            id: Value(id),
            periodType: draft.periodType,
            startDate: startKey,
            endDate: endKey,
            summaryJson: Value(encodedSummary),
            wins: Value(_optional(draft.wins)),
            blockers: Value(_optional(draft.blockers)),
            nextPriorities: Value(_optional(draft.nextPriorities)),
          ),
        );
    return (_database.select(_database.reviews)
          ..where((row) => row.id.equals(id)))
        .getSingle();
  }

  Future<void> delete(String id) async {
    final existing = await (_database.select(_database.reviews)
          ..where((row) => row.id.equals(id)))
        .getSingleOrNull();
    if (existing == null) return;
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await (_database.update(_database.reviews)
          ..where((row) => row.id.equals(id)))
        .write(ReviewsCompanion(
      deletedAt: Value(now),
      updatedAt: Value(now),
      version: Value(existing.version + 1),
    ));
  }

  Future<List<ReviewEntry>> list() => (_database.select(_database.reviews)
        ..where((row) => row.deletedAt.isNull())
        ..orderBy([(row) => OrderingTerm.desc(row.startDate)]))
      .get();

  Future<ReviewEntry?> forPeriod(
    String periodType,
    DateTime start,
    DateTime end,
  ) =>
      (_database.select(_database.reviews)
            ..where((row) =>
                row.deletedAt.isNull() &
                row.periodType.equals(periodType) &
                row.startDate.equals(DateKeys.toLocalDateKey(start)) &
                row.endDate.equals(DateKeys.toLocalDateKey(end))))
          .getSingleOrNull();

  static String? _optional(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }
}
