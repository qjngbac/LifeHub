import 'package:drift/drift.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/time/date_keys.dart';
import 'package:lifehub/features/habit/domain/habit_rules.dart';
import 'package:uuid/uuid.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class HabitDraft {
  const HabitDraft({
    required this.name,
    this.scheduleRule = 'DAILY',
    this.targetCount = 1,
    this.unit = '次',
    this.reminderPolicy,
  });

  final String name;
  final String scheduleRule;
  final int targetCount;
  final String unit;
  final String? reminderPolicy;
}

class HabitOverviewItem {
  const HabitOverviewItem({
    required this.habit,
    required this.recentLogs,
    required this.streak,
    required this.weeklyProgress,
  });

  final HabitEntry habit;
  final Map<int, HabitLogEntry> recentLogs;
  final int streak;
  final double weeklyProgress;
}

class HabitDetailStats {
  const HabitDetailStats({
    required this.habit,
    required this.logsByDate,
    required this.currentStreak,
    required this.bestStreak,
    required this.last30DoneDays,
    required this.last30ScheduledDays,
    required this.totalDoneDays,
  });

  final HabitEntry habit;
  final Map<int, HabitLogEntry> logsByDate;
  final int currentStreak;
  final int bestStreak;
  final int last30DoneDays;
  final int last30ScheduledDays;
  final int totalDoneDays;

  double get last30CompletionRate => last30ScheduledDays == 0
      ? 0
      : (last30DoneDays / last30ScheduledDays).clamp(0.0, 1.0);
}

class HabitRepository {
  HabitRepository(this._database);

  final AppDatabase _database;

  Future<HabitEntry> create(HabitDraft draft) async {
    final name = draft.name.trim();
    if (name.isEmpty) {
      throw ArgumentError.value(draft.name, 'name', 'Habit name is required.');
    }
    if (draft.targetCount < 1) {
      throw ArgumentError.value(draft.targetCount, 'targetCount');
    }
    HabitRules.weeklyTarget(draft.scheduleRule);
    _validateReminder(draft.reminderPolicy);
    final id = const Uuid().v4();
    await _database.transaction(() async {
      await _database.into(_database.habits).insert(
            HabitsCompanion.insert(
              id: Value(id),
              name: name,
              scheduleRule: Value(draft.scheduleRule),
              targetCount: Value(draft.targetCount),
              unit: Value(draft.unit.trim().isEmpty ? tr('次') : draft.unit.trim()),
              reminderPolicy: Value(draft.reminderPolicy),
            ),
          );
      await _log('HABIT', id, 'CREATE');
    });
    return get(id);
  }

  Future<HabitEntry> get(String id) async {
    final value = await (_database.select(_database.habits)
          ..where((row) => row.id.equals(id)))
        .getSingleOrNull();
    if (value == null) throw StateError('Habit not found: $id');
    return value;
  }

  Future<HabitEntry> update(String id, HabitDraft draft) async {
    final current = await get(id);
    final name = draft.name.trim();
    if (name.isEmpty || draft.targetCount < 1) {
      throw ArgumentError('Habit name and target are required.');
    }
    HabitRules.weeklyTarget(draft.scheduleRule);
    _validateReminder(draft.reminderPolicy);
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await _database.transaction(() async {
      await (_database.update(_database.habits)
            ..where((row) => row.id.equals(id)))
          .write(HabitsCompanion(
        name: Value(name),
        scheduleRule: Value(draft.scheduleRule),
        targetCount: Value(draft.targetCount),
        unit: Value(draft.unit.trim().isEmpty ? tr('次') : draft.unit.trim()),
        reminderPolicy: Value(draft.reminderPolicy),
        updatedAt: Value(now),
        version: Value(current.version + 1),
      ));
      await _log('HABIT', id, 'UPDATE');
    });
    return get(id);
  }

  Future<List<HabitEntry>> list({bool activeOnly = true}) {
    final query = _database.select(_database.habits)
      ..where((row) {
        var filter = row.deletedAt.isNull();
        if (activeOnly) filter = filter & row.active.equals(true);
        return filter;
      })
      ..orderBy([(row) => OrderingTerm(expression: row.createdAt)]);
    return query.get();
  }

  Stream<List<HabitEntry>> watch() {
    final query = _database.select(_database.habits)
      ..where((row) => row.deletedAt.isNull() & row.active.equals(true))
      ..orderBy([(row) => OrderingTerm(expression: row.createdAt)]);
    return query.watch();
  }

  Future<void> checkIn(
    String habitId,
    DateTime date, {
    int value = 1,
  }) async {
    await get(habitId);
    if (value < 0) throw ArgumentError.value(value, 'value');
    final localDate = DateKeys.toLocalDateKey(date);
    await _database.transaction(() async {
      final existing = await (_database.select(_database.habitLogs)
            ..where((row) =>
                row.habitId.equals(habitId) & row.localDate.equals(localDate)))
          .getSingleOrNull();
      if (existing == null) {
        final id = const Uuid().v4();
        await _database.into(_database.habitLogs).insert(
              HabitLogsCompanion.insert(
                id: Value(id),
                habitId: habitId,
                localDate: localDate,
                value: Value(value),
                status: Value(value > 0 ? 'DONE' : 'SKIPPED'),
              ),
            );
        await _log('HABIT_LOG', id, 'CREATE');
      } else {
        await (_database.update(_database.habitLogs)
              ..where((row) => row.id.equals(existing.id)))
            .write(HabitLogsCompanion(
          value: Value(value),
          status: Value(value > 0 ? 'DONE' : 'SKIPPED'),
          deletedAt: const Value(null),
          updatedAt: Value(DateTime.now().toUtc().millisecondsSinceEpoch),
          version: Value(existing.version + 1),
        ));
        await _log('HABIT_LOG', existing.id, 'UPDATE');
      }
    });
  }

  Future<List<HabitLogEntry>> logs(String habitId) {
    final query = _database.select(_database.habitLogs)
      ..where((row) => row.habitId.equals(habitId) & row.deletedAt.isNull())
      ..orderBy([(row) => OrderingTerm(expression: row.localDate)]);
    return query.get();
  }

  Future<Map<String, HabitLogEntry>> logsForDate(DateTime date) async {
    final key = DateKeys.toLocalDateKey(date);
    final values = await (_database.select(_database.habitLogs)
          ..where((row) => row.localDate.equals(key) & row.deletedAt.isNull()))
        .get();
    return {for (final value in values) value.habitId: value};
  }

  Future<Map<String, Map<int, HabitLogEntry>>> logsForDays(
    DateTime endingOn,
    int dayCount,
  ) async {
    final start = endingOn.subtract(Duration(days: dayCount - 1));
    final startKey =
        DateKeys.toLocalDateKey(DateTime(start.year, start.month, start.day));
    final endKey = DateKeys.toLocalDateKey(
      DateTime(endingOn.year, endingOn.month, endingOn.day),
    );
    final values = await (_database.select(_database.habitLogs)
          ..where((row) =>
              row.localDate.isBiggerOrEqualValue(startKey) &
              row.localDate.isSmallerOrEqualValue(endKey) &
              row.deletedAt.isNull()))
        .get();
    final result = <String, Map<int, HabitLogEntry>>{};
    for (final value in values) {
      result.putIfAbsent(value.habitId, () => {})[value.localDate] = value;
    }
    return result;
  }

  /// 连续达标天数：
  /// 1. 若当天（endingOn）尚未完成打卡，不立即清零进行中的连击，从前一天起续算；
  /// 2. 对每周 N 次（WEEKLY_X）弹性规则，只要本周仍可达标或既往周达到周目标，
  ///    休息日不会误打断连击。
  Future<int> streak(String habitId, DateTime endingOn) async {
    final habit = await get(habitId);
    final allLogs = await logs(habitId);
    return _computeStreak(habit, allLogs, endingOn);
  }

  static int _computeStreak(
    HabitEntry habit,
    List<HabitLogEntry> allLogs,
    DateTime endingOn,
  ) {
    final values = {for (final log in allLogs) log.localDate: log};
    final today = DateTime(endingOn.year, endingOn.month, endingOn.day);

    if (habit.scheduleRule.startsWith('WEEKLY_X:')) {
      final target = HabitRules.weeklyTarget(habit.scheduleRule);
      final currentMonday = today.subtract(Duration(days: today.weekday - 1));
      var result = 0;

      // 当前进行中的一周：累加已完成天数
      var weekStart = currentMonday;
      var thisWeekDone = 0;
      for (var d = 0; d < today.weekday; d++) {
        final day = weekStart.add(Duration(days: d));
        final log = values[DateKeys.toLocalDateKey(day)];
        if ((log?.value ?? 0) >= habit.targetCount) {
          thisWeekDone++;
        }
      }
      result += thisWeekDone;

      // 若本周剩余天数已不可能达到周目标，则不再向前延续上周连击
      final remainingDaysInWeek = 7 - today.weekday;
      if (thisWeekDone + remainingDaysInWeek < target) {
        return result;
      }

      // 向前逐周检查，完整达标周的完成天数累加，遇到未达标周即止
      for (var w = 1; w <= 520; w++) {
        final prevMonday = currentMonday.subtract(Duration(days: 7 * w));
        var doneInWeek = 0;
        for (var d = 0; d < 7; d++) {
          final day = prevMonday.add(Duration(days: d));
          final log = values[DateKeys.toLocalDateKey(day)];
          if ((log?.value ?? 0) >= habit.targetCount) {
            doneInWeek++;
          }
        }
        if (doneInWeek < target) break;
        result += doneInWeek;
      }
      return result;
    }

    var date = today;
    // 若今天是计划日但尚未打卡，从昨天起续算正在保持的连击
    if (HabitRules.isScheduled(habit.scheduleRule, date)) {
      final todayLog = values[DateKeys.toLocalDateKey(date)];
      if ((todayLog?.value ?? 0) < habit.targetCount) {
        date = date.subtract(const Duration(days: 1));
      }
    }

    var result = 0;
    for (var checked = 0; checked < 3660; checked++) {
      if (!HabitRules.isScheduled(habit.scheduleRule, date)) {
        date = date.subtract(const Duration(days: 1));
        continue;
      }
      final log = values[DateKeys.toLocalDateKey(date)];
      if ((log?.value ?? 0) < habit.targetCount) {
        break;
      }
      result++;
      date = date.subtract(const Duration(days: 1));
    }
    return result;
  }

  Future<double> weeklyProgress(String habitId, DateTime withinWeek) async {
    final habit = await get(habitId);
    final allLogs = await logs(habitId);
    return _computeWeeklyProgress(habit, allLogs, withinWeek);
  }

  static double _computeWeeklyProgress(
    HabitEntry habit,
    List<HabitLogEntry> allLogs,
    DateTime withinWeek,
  ) {
    final day = DateTime(withinWeek.year, withinWeek.month, withinWeek.day);
    final monday = day.subtract(Duration(days: day.weekday - 1));
    final sunday = monday.add(const Duration(days: 6));
    final completed = allLogs.where((log) {
      final date = DateKeys.fromLocalDateKey(log.localDate);
      return !date.isBefore(monday) &&
          !date.isAfter(sunday) &&
          HabitRules.isScheduled(habit.scheduleRule, date) &&
          log.value >= habit.targetCount;
    }).length;
    final target = HabitRules.weeklyTarget(habit.scheduleRule);
    return (completed / target).clamp(0.0, 1.0);
  }

  /// 一次批量加载活跃习惯、近 7 天记录、连续天数、本周进度与归档计数，消除页面 N+1 查询。
  Future<({List<HabitOverviewItem> items, int archivedCount})> loadOverview(
    DateTime today,
  ) async {
    final allHabits = await list(activeOnly: false);
    final activeHabits = allHabits.where((h) => h.active).toList();
    final archivedCount = allHabits.length - activeHabits.length;

    if (activeHabits.isEmpty) {
      return (items: const <HabitOverviewItem>[], archivedCount: archivedCount);
    }

    final activeIds = activeHabits.map((h) => h.id).toSet();
    final allLogs = await (_database.select(_database.habitLogs)
          ..where((row) => row.deletedAt.isNull()))
        .get();

    final logsByHabit = <String, List<HabitLogEntry>>{};
    for (final log in allLogs) {
      if (!activeIds.contains(log.habitId)) continue;
      logsByHabit.putIfAbsent(log.habitId, () => []).add(log);
    }

    final start7 = today.subtract(const Duration(days: 6));
    final startKey = DateKeys.toLocalDateKey(
      DateTime(start7.year, start7.month, start7.day),
    );
    final endKey = DateKeys.toLocalDateKey(
      DateTime(today.year, today.month, today.day),
    );

    final items = activeHabits.map((habit) {
      final hLogs = logsByHabit[habit.id] ?? const <HabitLogEntry>[];
      final recent = <int, HabitLogEntry>{};
      for (final log in hLogs) {
        if (log.localDate >= startKey && log.localDate <= endKey) {
          recent[log.localDate] = log;
        }
      }
      return HabitOverviewItem(
        habit: habit,
        recentLogs: recent,
        streak: _computeStreak(habit, hLogs, today),
        weeklyProgress: _computeWeeklyProgress(habit, hLogs, today),
      );
    }).toList();

    return (items: items, archivedCount: archivedCount);
  }

  Future<void> archive(String habitId) async {
    final habit = await get(habitId);
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await _database.transaction(() async {
      await (_database.update(_database.habits)
            ..where((row) => row.id.equals(habitId)))
          .write(HabitsCompanion(
        active: const Value(false),
        updatedAt: Value(now),
        version: Value(habit.version + 1),
      ));
      await _log('HABIT', habitId, 'UPDATE');
    });
  }

  Future<void> restore(String habitId) async {
    final habit = await get(habitId);
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await _database.transaction(() async {
      await (_database.update(_database.habits)
            ..where((row) => row.id.equals(habitId)))
          .write(HabitsCompanion(
        active: const Value(true),
        updatedAt: Value(now),
        version: Value(habit.version + 1),
      ));
      await _log('HABIT', habitId, 'RESTORE');
    });
  }

  Future<void> delete(String habitId) async {
    final habit = await get(habitId);
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await _database.transaction(() async {
      await (_database.update(_database.habits)
            ..where((row) => row.id.equals(habitId)))
          .write(HabitsCompanion(
        deletedAt: Value(now),
        updatedAt: Value(now),
        version: Value(habit.version + 1),
      ));
      await _log('HABIT', habitId, 'DELETE');
    });
  }

  Future<HabitDetailStats> load30DayDetail(
    String habitId,
    DateTime today,
  ) async {
    final habit = await get(habitId);
    final allLogs = await logs(habitId);
    final logsByDate = {for (final log in allLogs) log.localDate: log};
    final dayEnd = DateTime(today.year, today.month, today.day);
    var last30Done = 0;
    var last30Scheduled = 0;
    for (var i = 0; i < 30; i++) {
      final day = dayEnd.subtract(Duration(days: i));
      final key = DateKeys.toLocalDateKey(day);
      final done = (logsByDate[key]?.value ?? 0) >= habit.targetCount;
      final scheduled = HabitRules.isScheduled(habit.scheduleRule, day);
      if (scheduled) last30Scheduled++;
      if (done) last30Done++;
    }
    final totalDone = allLogs.where((l) => l.value >= habit.targetCount).length;
    final currentStreak = _computeStreak(habit, allLogs, dayEnd);

    final doneDates = allLogs
        .where((l) => l.value >= habit.targetCount)
        .map((l) => DateKeys.fromLocalDateKey(l.localDate))
        .toList()
      ..sort();
    var bestStreak = currentStreak;
    var run = 0;
    DateTime? prev;
    for (final d in doneDates) {
      if (prev != null && d.difference(prev).inDays == 1) {
        run++;
      } else if (prev == null || d.difference(prev).inDays > 1) {
        run = 1;
      }
      if (run > bestStreak) bestStreak = run;
      prev = d;
    }

    return HabitDetailStats(
      habit: habit,
      logsByDate: logsByDate,
      currentStreak: currentStreak,
      bestStreak: bestStreak,
      last30DoneDays: last30Done,
      last30ScheduledDays: last30Scheduled,
      totalDoneDays: totalDone,
    );
  }

  Future<void> _log(String type, String id, String operation) {
    return _database.into(_database.changeLogs).insert(
          ChangeLogsCompanion.insert(
            entityType: type,
            entityId: id,
            operation: operation,
          ),
        );
  }

  static void _validateReminder(String? value) {
    if (value == null) return;
    final parts = value.split(':');
    final hour = parts.length == 2 ? int.tryParse(parts.first) : null;
    final minute = parts.length == 2 ? int.tryParse(parts.last) : null;
    if (hour == null ||
        minute == null ||
        hour < 0 ||
        hour > 23 ||
        minute < 0 ||
        minute > 59) {
      throw ArgumentError.value(value, 'reminderPolicy');
    }
  }
}
