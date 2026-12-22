import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/notifications/notification_ids.dart';
import 'package:lifehub/core/notifications/notification_action_handler.dart';
import 'package:lifehub/core/notifications/notification_payload.dart';
import 'package:lifehub/core/notifications/reminder_operation_queue.dart';
import 'package:lifehub/core/notifications/v1_9_reminder_rules.dart';
import 'package:lifehub/core/settings/app_settings.dart';
import 'package:lifehub/core/time/date_keys.dart';
import 'package:lifehub/core/time/time_zone_resolver.dart';
import 'package:lifehub/features/course/data/course_repository.dart';
import 'package:lifehub/features/event/data/event_repository.dart';
import 'package:lifehub/features/habit/data/habit_repository.dart';
import 'package:lifehub/features/habit/domain/habit_rules.dart';
import 'package:lifehub/features/matches/domain/match_models.dart';
import 'package:lifehub/features/matches/domain/match_rules.dart';
import 'package:lifehub/features/reminder/data/reminder_repository.dart';
import 'package:lifehub/features/task/data/task_repository.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:lifehub/l10n/app_localizations.dart';

@pragma('vm:entry-point')
void notificationTapBackground(NotificationResponse response) async {
  WidgetsFlutterBinding.ensureInitialized();
  final actionId = response.actionId;
  if (actionId == null || actionId.isEmpty) return;
  final database = AppDatabase();
  try {
    await NotificationService.instance._handleResponse(database, response);
  } finally {
    await database.close();
  }
}

class _ReminderPlan {
  const _ReminderPlan(this.row, this.title, this.body, {this.fixed = false});
  final RemindersCompanion row;
  final String title;
  final String body;
  final bool fixed;

  _ReminderPlan withRow(RemindersCompanion value) =>
      _ReminderPlan(value, title, body, fixed: fixed);
}

class NotificationService implements ReminderNotificationBridge {
  NotificationService._();
  static final instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  AppDatabase? _actionDatabase;
  bool _privacyMode = false;
  static const _focusNotificationId = 910001;

  void configureActions(AppDatabase database) {
    _actionDatabase = database;
  }

  Future<void> initialize() async {
    if (_initialized) return;
    tz_data.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Shanghai'));
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
      onDidReceiveNotificationResponse: (response) async {
        final database = _actionDatabase;
        final actionId = response.actionId;
        if (database == null || actionId == null || actionId.isEmpty) return;
        await _handleResponse(database, response);
      },
      onDidReceiveBackgroundNotificationResponse: notificationTapBackground,
    );
    _initialized = true;
  }

  Future<void> _handleResponse(
          AppDatabase database, NotificationResponse response) =>
      ReminderOperationQueue.enqueue(() async {
        final result = await NotificationActionHandler(database)
            .handle(response.actionId!, response.payload);
        if (result != NotificationActionResult.handled) return;
        if (response.actionId == 'SNOOZE_10') {
          await _rescheduleSnoozed(database, response.payload);
        } else if (response.actionId == 'TASK_DONE' ||
            response.actionId == 'HABIT_DONE') {
          await rebuildFuture(database);
        }
      });

  Future<bool> requestPermission() async {
    await initialize();
    return await _plugin
            .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin>()
            ?.requestNotificationsPermission() ??
        true;
  }

  Future<void> showFocus({
    required int plannedMinutes,
    required bool paused,
  }) async {
    await initialize();
    await _plugin.show(
      id: _focusNotificationId,
      title: paused ? tr('专注已暂停') : tr('LifeHub 专注中'),
      body: tr('计划 {0} 分钟 · 点击返回应用', [plannedMinutes]),
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          'lifehub_focus',
          tr('专注计时'),
          channelDescription: tr('显示正在进行的专注记录'),
          importance: Importance.low,
          priority: Priority.low,
          ongoing: true,
          onlyAlertOnce: true,
          showWhen: false,
        ),
      ),
      payload: 'FOCUS:ACTIVE',
    );
  }

  Future<void> cancelFocus() async {
    await initialize();
    await _plugin.cancel(id: _focusNotificationId);
  }

  Future<void> showFocusCompleted({required int plannedMinutes}) async {
    await initialize();
    await _plugin.show(
      id: _focusNotificationId,
      title: tr('专注完成'),
      body: tr('已完成 {0} 分钟专注，休息一下吧', [plannedMinutes]),
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          'lifehub_focus',
          tr('专注计时'),
          channelDescription: tr('显示正在进行和已经完成的专注记录'),
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
      payload: 'FOCUS:COMPLETED',
    );
  }

  @override
  Future<void> cancelReminder(int notificationId) async {
    await initialize();
    await _plugin.cancel(id: notificationId);
  }

  @override
  Future<void> scheduleReminder(ReminderEntry reminder, String title) async {
    await initialize();
    await _loadPrivacyMode();
    final trigger = DateTime.fromMillisecondsSinceEpoch(
      reminder.triggerAt,
      isUtc: true,
    ).toLocal();
    if (!reminder.enabled || !trigger.isAfter(DateTime.now())) {
      await _plugin.cancel(id: reminder.notificationId);
      return;
    }
    await _schedulePlugin(
      id: reminder.notificationId,
      type: reminder.entityType,
      entityId: reminder.entityId,
      title: title,
      body: tr('稍后提醒'),
      trigger: trigger,
      fixed: reminder.entityType == 'MATCH',
    );
  }

  Future<void> _rescheduleSnoozed(
    AppDatabase database,
    String? payload,
  ) async {
    await initialize();
    final parsed = NotificationPayload.parse(payload);
    if (parsed == null) return;
    final type = parsed.type;
    if (type == 'MATCH') return;
    final entityId = parsed.entityId;
    final reminder = await (database.select(database.reminders)
          ..where((row) {
            var filter = row.deletedAt.isNull() &
                row.enabled.equals(true) &
                row.entityType.equals(type) &
                row.entityId.equals(entityId);
            if (parsed.notificationId != null) {
              filter =
                  filter & row.notificationId.equals(parsed.notificationId!);
            }
            return filter;
          })
          ..orderBy([(row) => OrderingTerm(expression: row.triggerAt)])
          ..limit(1))
        .getSingleOrNull();
    if (reminder == null) return;
    final trigger = DateTime.fromMillisecondsSinceEpoch(
      reminder.triggerAt,
      isUtc: true,
    ).toLocal();
    await _plugin.zonedSchedule(
      id: reminder.notificationId,
      title: tr('LifeHub 稍后提醒'),
      body: tr('你刚才选择了稍后 10 分钟'),
      scheduledDate: tz.TZDateTime.from(trigger, tz.local),
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          'lifehub_reminders',
          tr('LifeHub 提醒'),
          channelDescription: tr('任务、日程与课程提醒'),
          importance: Importance.high,
          priority: Priority.high,
          actions: [
            AndroidNotificationAction('SNOOZE_10', tr('再稍后 10 分钟')),
          ],
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      payload: payload,
    );
  }

  Future<int> rebuildFuture(AppDatabase database) =>
      ReminderOperationQueue.run(() => _rebuildFuture(database));

  Future<int> _rebuildFuture(AppDatabase database) async {
    await initialize();
    await _loadPrivacyMode();
    final previous = await database.select(database.reminders).get();
    final previousByNotificationId = {
      for (final reminder in previous) reminder.notificationId: reminder,
    };
    final replacements = <_ReminderPlan>[];
    final now = DateTime.now();
    final horizon = now.add(const Duration(days: 60));
    var count = 0;
    final tasks = await (_activeTasks(database)).get();
    for (final task in tasks) {
      if (task.dueAt == null) continue;
      final due = DateTime.fromMillisecondsSinceEpoch(task.dueAt!, isUtc: true)
          .toLocal();
      if (due.isAfter(now) && due.isBefore(horizon)) {
        await _schedule(
          replacements,
          'TASK',
          task.id,
          task.title,
          tr('任务到期'),
          due,
          previousByNotificationId,
        );
        count++;
      }
    }
    final events =
        await EventRepository(database).occurrencesWindow(now, horizon);
    for (final occurrence in events) {
      final trigger = occurrence.start.subtract(const Duration(minutes: 10));
      if (trigger.isAfter(now)) {
        await _schedule(
          replacements,
          'EVENT',
          occurrence.event.id,
          occurrence.event.title,
          tr('10 分钟后开始'),
          trigger,
          previousByNotificationId,
        );
        count++;
      }
      if (occurrence.event.departureReminderEnabled &&
          !occurrence.event.allDay) {
        final departure = occurrence.start.subtract(Duration(
          minutes: occurrence.event.travelMinutes +
              occurrence.event.preparationMinutes,
        ));
        if (departure.isAfter(now)) {
          await _schedule(
            replacements,
            'EVENT',
            occurrence.event.id,
            occurrence.event.title,
            tr('现在应出发'),
            departure,
            previousByNotificationId,
            kind: 'DEPARTURE',
          );
          count++;
        }
      }
    }
    final courses =
        await CourseRepository(database).projectedEvents(now, horizon);
    for (final course in courses) {
      final reminderMinutes = course.reminderMinutes ?? 10;
      final trigger = course.start.subtract(Duration(minutes: reminderMinutes));
      if (trigger.isAfter(now)) {
        await _schedule(
          replacements,
          'COURSE',
          course.courseId,
          course.title,
          tr('{0} 分钟后上课', [reminderMinutes]),
          trigger,
          previousByNotificationId,
        );
        count++;
      }
    }
    final habits = await HabitRepository(database).list();
    final startDateKey = DateKeys.toLocalDateKey(now);
    final endDateKey =
        DateKeys.toLocalDateKey(now.add(const Duration(days: 13)));
    final completedLogs = await (database.select(database.habitLogs)
          ..where((row) =>
              row.deletedAt.isNull() &
              row.localDate.isBetweenValues(startDateKey, endDateKey) &
              row.value.isBiggerThanValue(0)))
        .get();
    final habitsById = {for (final habit in habits) habit.id: habit};
    final completedDates = completedLogs
        .where((row) =>
            row.value >=
            (habitsById[row.habitId]?.targetCount ?? double.infinity))
        .map((row) => '${row.habitId}:${row.localDate}')
        .toSet();
    for (final habit in habits) {
      final parts = habit.reminderPolicy?.split(':');
      if (parts == null || parts.length != 2) continue;
      final hour = int.tryParse(parts.first);
      final minute = int.tryParse(parts.last);
      if (hour == null ||
          minute == null ||
          hour < 0 ||
          hour > 23 ||
          minute < 0 ||
          minute > 59) {
        continue;
      }
      for (var offset = 0; offset < 14; offset++) {
        final date = DateTime(now.year, now.month, now.day + offset);
        if (!HabitRules.isScheduled(habit.scheduleRule, date)) continue;
        final dateKey = DateKeys.toLocalDateKey(date);
        if (completedDates.contains('${habit.id}:$dateKey')) continue;
        final trigger = DateTime(date.year, date.month, date.day, hour, minute);
        if (trigger.isAfter(now)) {
          await _schedule(
            replacements,
            'HABIT',
            habit.id,
            habit.name,
            tr('该完成今天的习惯了'),
            trigger,
            previousByNotificationId,
          );
          count++;
        }
      }
    }
    final medicationPlans = await (database.select(database.medicationPlans)
          ..where((row) => row.deletedAt.isNull() & row.active.equals(true)))
        .get();
    final medicationLogs = await (database.select(database.medicationLogs)
          ..where((row) =>
              row.deletedAt.isNull() &
              row.localDate.isBetweenValues(startDateKey, endDateKey)))
        .get();
    final medicationCheckIns = medicationLogs
        .map((row) => '${row.planId}:${row.localDate}:${row.timeMinutes}')
        .toSet();
    for (final plan in medicationPlans) {
      final rawTimes = _jsonList(plan.reminderTimesJson);
      for (var offset = 0; offset < 14; offset++) {
        final date = DateTime(now.year, now.month, now.day + offset);
        final dateKey = DateKeys.toLocalDateKey(date);
        if (dateKey < plan.startDate ||
            (plan.endDate != null && dateKey > plan.endDate!)) {
          continue;
        }
        for (final raw in rawTimes.whereType<String>()) {
          final parts = raw.split(':');
          if (parts.length != 2) continue;
          final minutes =
              int.tryParse(parts[0]) == null || int.tryParse(parts[1]) == null
                  ? null
                  : int.parse(parts[0]) * 60 + int.parse(parts[1]);
          if (minutes == null ||
              minutes < 0 ||
              minutes >= 24 * 60 ||
              medicationCheckIns.contains('${plan.id}:$dateKey:$minutes')) {
            continue;
          }
          final trigger = DateTime(
            date.year,
            date.month,
            date.day,
            minutes ~/ 60,
            minutes % 60,
          );
          if (trigger.isAfter(now)) {
            await _schedule(
              replacements,
              'MEDICATION',
              plan.id,
              plan.name,
              tr('这是你设置的记录提醒，请按自己的说明或专业医嘱处理'),
              trigger,
              previousByNotificationId,
            );
            count++;
          }
        }
      }
    }
    final subscriptions = await (database.select(database.subscriptions)
          ..where(
              (row) => row.deletedAt.isNull() & row.status.equals('ACTIVE')))
        .get();
    for (final subscription in subscriptions) {
      List<int> reminderDays;
      try {
        reminderDays =
            _jsonList(subscription.reminderDaysJson, fallback: const [7, 3, 1])
                .whereType<num>()
                .map((value) => value.toInt())
                .toList();
      } on FormatException {
        reminderDays = const [7, 3, 1];
      }
      final renewal = DateKeys.fromLocalDateKey(subscription.nextRenewalDate);
      final triggers = V19ReminderRules.subscriptionTriggers(
        renewalDate: renewal,
        reminderDays: reminderDays,
      );
      for (var index = 0; index < triggers.length; index++) {
        final trigger = triggers[index];
        if (!trigger.isAfter(now) || !trigger.isBefore(horizon)) continue;
        await _schedule(
          replacements,
          'SUBSCRIPTION',
          subscription.id,
          subscription.name,
          tr('订阅即将续费，请确认是否继续'),
          trigger,
          previousByNotificationId,
          kind: 'RENEWAL_$index',
        );
        count++;
      }
    }
    final consumables = await (database.select(database.householdItems)
          ..where((row) =>
              row.deletedAt.isNull() &
              row.status.equals('ARCHIVED').not() &
              row.itemKind.equals('CONSUMABLE') &
              row.expiryDate.isNotNull()))
        .get();
    for (final item in consumables) {
      final trigger = V19ReminderRules.expiryTrigger(
        DateKeys.fromLocalDateKey(item.expiryDate!),
      );
      if (!trigger.isAfter(now) || !trigger.isBefore(horizon)) continue;
      await _schedule(
        replacements,
        'HOUSEHOLD',
        item.id,
        item.name,
        tr('消耗品将在 7 天内到期'),
        trigger,
        previousByNotificationId,
        kind: 'EXPIRY',
      );
      count++;
    }
    final credentials = await (database.select(database.credentialRecords)
          ..where((row) =>
              row.deletedAt.isNull() &
              row.status.equals('ACTIVE') &
              row.reminderDays.isBiggerOrEqualValue(0) &
              row.expiryDate.isNotNull()))
        .get();
    for (final credential in credentials) {
      final trigger = V19ReminderRules.expiryTrigger(
        DateKeys.fromLocalDateKey(credential.expiryDate!),
        daysBefore: credential.reminderDays,
      );
      if (!trigger.isAfter(now) || !trigger.isBefore(horizon)) continue;
      await _schedule(
        replacements,
        'CREDENTIAL',
        credential.id,
        credential.name,
        tr('证件将在 {0} 天后到期', [credential.reminderDays]),
        trigger,
        previousByNotificationId,
        kind: 'EXPIRY',
      );
      count++;
    }
    final maintenancePlans = await (database.select(database.maintenancePlans)
          ..where((row) => row.deletedAt.isNull() & row.active.equals(true)))
        .get();
    for (final plan in maintenancePlans) {
      final trigger = V19ReminderRules.maintenanceTrigger(
        nextDueAt: DateTime.fromMillisecondsSinceEpoch(plan.nextDueAt),
        reminderDays: plan.reminderDays,
      );
      if (!trigger.isAfter(now) || !trigger.isBefore(horizon)) continue;
      await _schedule(
        replacements,
        'MAINTENANCE',
        plan.id,
        plan.title,
        tr('家庭物品维护即将到期'),
        trigger,
        previousByNotificationId,
        kind: 'DUE',
      );
      count++;
    }
    final parcels = await (database.select(database.parcels)
          ..where((row) =>
              row.deletedAt.isNull() &
              row.status.equals('READY') &
              row.pickupDeadline.isNotNull()))
        .get();
    for (final parcel in parcels) {
      final trigger = V19ReminderRules.parcelTrigger(
        DateTime.fromMillisecondsSinceEpoch(parcel.pickupDeadline!),
      );
      if (!trigger.isAfter(now) || !trigger.isBefore(horizon)) continue;
      final message = V19ReminderRules.parcelMessage(
        title: parcel.title,
        trackingNumber: parcel.trackingNumber,
        pickupCode: parcel.pickupCode,
      );
      await _schedule(
        replacements,
        'PARCEL',
        parcel.id,
        message.title,
        message.body,
        trigger,
        previousByNotificationId,
        kind: 'PICKUP',
      );
      count++;
    }
    await database.customStatement(
      'UPDATE match_records SET status = ? '
      'WHERE deleted_at IS NULL AND status = ? AND start_at IS NOT NULL '
      'AND start_at <= ?',
      [
        MatchStatuses.pendingResult,
        MatchStatuses.scheduled,
        now.toUtc().millisecondsSinceEpoch,
      ],
    );
    final matches = await (database.select(database.matchRecords)
          ..where((row) =>
              row.deletedAt.isNull() &
              row.status.equals(MatchStatuses.scheduled) &
              row.startAt.isNotNull()))
        .get();
    for (final match in matches) {
      final start = DateTime.fromMillisecondsSinceEpoch(
        match.startAt!,
        isUtc: true,
      );
      if (!start.isAfter(now) || !start.isBefore(horizon)) continue;
      final localStart = TimeZoneResolver.atInstant(start, match.timezoneId!);
      final title = '${match.sportType} · ${match.competition}：'
          '${match.participantA} vs ${match.participantB}';
      final body = tr('{0}月{1}日 ', [localStart.month, localStart.day]) +
          '${localStart.hour.toString().padLeft(2, '0')}:'
          + tr('{0} 开赛', [localStart.minute.toString().padLeft(2, '0')]);
      for (final trigger in MatchRules.computeReminderTriggers(start, now)) {
        await _schedule(
          replacements,
          'MATCH',
          match.id,
          title,
          body,
          trigger.triggerAt,
          previousByNotificationId,
          kind: trigger.kind,
          fixed: true,
        );
        count++;
      }
    }
    for (final reminder in previousByNotificationId.values) {
      if (!reminder.enabled ||
          !_isSnoozed(reminder) ||
          reminder.triggerAt <= now.toUtc().millisecondsSinceEpoch ||
          !await _entityStillExists(
              database, reminder.entityType, reminder.entityId)) {
        continue;
      }
      replacements.add(_ReminderPlan(
          _existingReminderCompanion(reminder), tr('LifeHub 稍后提醒'), tr('你稍后的提醒已保留')));
    }
    final removedIds = await _commitPlans(database, previous, replacements);
    for (final id in removedIds) {
      await _synchronizePlan(database, id);
    }
    for (final plan in replacements) {
      await _synchronizePlan(database, plan.row.notificationId.value,
          plan: plan);
    }
    return count;
  }

  // Keep the database lock short: native scheduling happens after the commit.
  // A second Flutter isolate may have changed a reminder since planning began.
  Future<Set<int>> _commitPlans(AppDatabase database,
          List<ReminderEntry> previous, List<_ReminderPlan> plans) =>
      database.transaction(() async {
        final latest = await database.select(database.reminders).get();
        final originalById = {
          for (final row in previous) row.notificationId: row
        };
        final latestById = {for (final row in latest) row.notificationId: row};
        final plannedIds = <int>{};
        final activeEntities = <(String, String), bool>{};
        for (var index = 0; index < plans.length; index++) {
          final plan = plans[index];
          final id = plan.row.notificationId.value;
          final current = latestById[id];
          final original = originalById[id];
          final entity = (plan.row.entityType.value, plan.row.entityId.value);
          final active = activeEntities[entity] ??=
              await _entityStillExists(database, entity.$1, entity.$2);
          if (!active || (original != null && current == null)) {
            plans.removeAt(index--);
            continue;
          }
          plannedIds.add(id);
          if (current != null &&
              (original == null || !_sameSchedulingState(current, original))) {
            plans[index] = plan.withRow(_existingReminderCompanion(current));
          }
        }
        for (final current in latest) {
          if (plannedIds.contains(current.notificationId)) continue;
          final original = originalById[current.notificationId];
          if ((original == null || !_sameSchedulingState(current, original)) &&
              await _entityStillExists(
                  database, current.entityType, current.entityId)) {
            plans.add(_ReminderPlan(_existingReminderCompanion(current),
                tr('LifeHub 提醒'), tr('打开 LifeHub 查看详情'),
                fixed: current.entityType == 'MATCH'));
            plannedIds.add(current.notificationId);
          }
        }
        await database.delete(database.reminders).go();
        for (final plan in plans) {
          await database.into(database.reminders).insert(plan.row);
        }
        return {...originalById.keys, ...latestById.keys}
            .where((id) => !plannedIds.contains(id))
            .toSet();
      });

  Future<void> _synchronizePlan(AppDatabase database, int id,
      {_ReminderPlan? plan}) async {
    while (true) {
      final current = await (database.select(database.reminders)
            ..where((row) => row.notificationId.equals(id)))
          .getSingleOrNull();
      try {
        if (current == null ||
            current.deletedAt != null ||
            !current.enabled ||
            current.triggerAt <=
                DateTime.now().toUtc().millisecondsSinceEpoch) {
          await _plugin.cancel(id: id);
        } else {
          await _schedulePlugin(
            id: id,
            type: current.entityType,
            entityId: current.entityId,
            title: plan?.title ?? tr('LifeHub 提醒'),
            body: plan?.body ?? tr('打开 LifeHub 查看详情'),
            trigger: DateTime.fromMillisecondsSinceEpoch(current.triggerAt,
                isUtc: true),
            fixed: plan?.fixed ?? current.entityType == 'MATCH',
          );
        }
      } catch (error, stackTrace) {
        // Retain the row so a later background rebuild can retry this alarm.
        debugPrint('Reminder $id scheduling failed: $error\n$stackTrace');
        return;
      }
      final latest = await (database.select(database.reminders)
            ..where((row) => row.notificationId.equals(id)))
          .getSingleOrNull();
      if (current == null && latest == null) return;
      if (current != null &&
          latest != null &&
          _sameSchedulingState(current, latest)) {
        return;
      }
    }
  }

  bool _sameSchedulingState(ReminderEntry a, ReminderEntry b) =>
      a.id == b.id &&
      a.version == b.version &&
      a.updatedAt == b.updatedAt &&
      a.triggerAt == b.triggerAt &&
      a.enabled == b.enabled &&
      a.deletedAt == b.deletedAt &&
      a.metadata == b.metadata;

  List<dynamic> _jsonList(String value, {List<dynamic> fallback = const []}) {
    try {
      final decoded = jsonDecode(value);
      if (decoded is List) return decoded;
    } on FormatException {
      // Invalid configuration affects this source only.
    }
    debugPrint('Skipping invalid reminder list configuration');
    return fallback;
  }

  SimpleSelectStatement<$TasksTable, TaskEntry> _activeTasks(
    AppDatabase database,
  ) =>
      database.select(database.tasks)
        ..where((row) =>
            row.deletedAt.isNull() &
            row.status.isNotIn([
              TaskStatus.done,
              TaskStatus.canceled,
              TaskStatus.archived,
            ]));

  Future<void> _schedule(
    List<_ReminderPlan> replacements,
    String type,
    String entityId,
    String title,
    String body,
    DateTime trigger,
    Map<int, ReminderEntry> previousByNotificationId, {
    String kind = 'DEFAULT',
    bool fixed = false,
  }) async {
    final milliseconds = trigger.toUtc().millisecondsSinceEpoch;
    final idType = kind == 'DEFAULT' ? type : '${type}_$kind';
    final id = NotificationIds.forOccurrence(idType, entityId, milliseconds);
    final previous = previousByNotificationId.remove(id);
    final enabled = fixed ? true : (previous?.enabled ?? true);
    final snoozed = !fixed && previous != null && _isSnoozed(previous);
    final retainSnooze = snoozed &&
        previous.triggerAt > DateTime.now().toUtc().millisecondsSinceEpoch;
    final effectiveMilliseconds =
        retainSnooze ? previous.triggerAt : milliseconds;
    String? metadata = previous?.metadata;
    if (snoozed && !retainSnooze) {
      final decoded = jsonDecode(metadata!) as Map<String, dynamic>;
      decoded.remove('snoozed');
      metadata = jsonEncode(decoded);
    }
    replacements.add(_ReminderPlan(
        RemindersCompanion.insert(
          id: previous == null ? const Value.absent() : Value(previous.id),
          entityType: type,
          entityId: entityId,
          triggerAt: effectiveMilliseconds,
          notificationId: id,
          enabled: Value(enabled),
          reminderKind: Value(kind),
          createdAt: previous == null
              ? const Value.absent()
              : Value(previous.createdAt),
          updatedAt: previous == null
              ? const Value.absent()
              : Value(snoozed && !retainSnooze
                  ? DateTime.now().toUtc().millisecondsSinceEpoch
                  : previous.updatedAt),
          version: previous == null
              ? const Value.absent()
              : Value(previous.version + (snoozed && !retainSnooze ? 1 : 0)),
          metadata: metadata == null ? const Value.absent() : Value(metadata),
        ),
        title,
        body,
        fixed: fixed));
  }

  bool _isSnoozed(ReminderEntry reminder) {
    try {
      final metadata = jsonDecode(reminder.metadata);
      return metadata is Map && metadata['snoozed'] == true;
    } on FormatException {
      return false;
    }
  }

  Future<void> _loadPrivacyMode() async {
    final preferences = await SharedPreferences.getInstance();
    _privacyMode = preferences.getBool(AppSettings.privacyModeKey) ?? false;
  }

  RemindersCompanion _existingReminderCompanion(ReminderEntry reminder) =>
      RemindersCompanion.insert(
        id: Value(reminder.id),
        entityType: reminder.entityType,
        entityId: reminder.entityId,
        triggerAt: reminder.triggerAt,
        notificationId: reminder.notificationId,
        enabled: Value(reminder.enabled),
        reminderKind: Value(reminder.reminderKind),
        createdAt: Value(reminder.createdAt),
        updatedAt: Value(reminder.updatedAt),
        version: Value(reminder.version),
        deletedAt: Value(reminder.deletedAt),
        syncState: Value(reminder.syncState),
        metadata: Value(reminder.metadata),
      );

  Future<bool> _entityStillExists(
    AppDatabase database,
    String entityType,
    String entityId,
  ) async {
    switch (entityType) {
      case 'TASK':
        return await (_activeTasks(database)
                  ..where((row) => row.id.equals(entityId)))
                .getSingleOrNull() !=
            null;
      case 'EVENT':
        return await (database.select(database.events)
                  ..where((row) =>
                      row.id.equals(entityId) &
                      row.deletedAt.isNull() &
                      row.archived.equals(false)))
                .getSingleOrNull() !=
            null;
      case 'COURSE':
        return await (database.select(database.courses)
                  ..where((row) =>
                      row.id.equals(entityId) & row.deletedAt.isNull()))
                .getSingleOrNull() !=
            null;
      case 'HABIT':
        return await (database.select(database.habits)
                  ..where((row) =>
                      row.id.equals(entityId) &
                      row.deletedAt.isNull() &
                      row.active.equals(true)))
                .getSingleOrNull() !=
            null;
      case 'MEDICATION':
        return await (database.select(database.medicationPlans)
                  ..where((row) =>
                      row.id.equals(entityId) &
                      row.deletedAt.isNull() &
                      row.active.equals(true)))
                .getSingleOrNull() !=
            null;
      case 'SUBSCRIPTION':
        return await (database.select(database.subscriptions)
                  ..where((row) =>
                      row.id.equals(entityId) &
                      row.deletedAt.isNull() &
                      row.status.equals('ACTIVE')))
                .getSingleOrNull() !=
            null;
      case 'HOUSEHOLD':
        return await (database.select(database.householdItems)
                  ..where((row) =>
                      row.id.equals(entityId) &
                      row.deletedAt.isNull() &
                      row.status.equals('ARCHIVED').not()))
                .getSingleOrNull() !=
            null;
      case 'MAINTENANCE':
        return await (database.select(database.maintenancePlans)
                  ..where((row) =>
                      row.id.equals(entityId) &
                      row.deletedAt.isNull() &
                      row.active.equals(true)))
                .getSingleOrNull() !=
            null;
      case 'PARCEL':
        return await (database.select(database.parcels)
                  ..where((row) =>
                      row.id.equals(entityId) &
                      row.deletedAt.isNull() &
                      row.status.equals('READY')))
                .getSingleOrNull() !=
            null;
      case 'CREDENTIAL':
        return await (database.select(database.credentialRecords)
                  ..where((row) =>
                      row.id.equals(entityId) &
                      row.deletedAt.isNull() &
                      row.status.equals('ACTIVE') &
                      row.reminderDays.isBiggerOrEqualValue(0) &
                      row.expiryDate.isNotNull()))
                .getSingleOrNull() !=
            null;
      case 'MATCH':
        return await (database.select(database.matchRecords)
                  ..where((row) =>
                      row.id.equals(entityId) &
                      row.deletedAt.isNull() &
                      row.status.equals(MatchStatuses.scheduled) &
                      row.startAt.isNotNull() &
                      row.startAt.isBiggerThanValue(
                          DateTime.now().toUtc().millisecondsSinceEpoch)))
                .getSingleOrNull() !=
            null;
      default:
        return false;
    }
  }

  Future<void> _schedulePlugin({
    required int id,
    required String type,
    required String entityId,
    required String title,
    required String body,
    required DateTime trigger,
    bool fixed = false,
  }) async {
    final primaryActions = switch (type) {
      'TASK' => [
          AndroidNotificationAction('TASK_DONE', tr('完成')),
        ],
      'HABIT' => [
          AndroidNotificationAction('HABIT_DONE', tr('打卡')),
        ],
      _ => const <AndroidNotificationAction>[],
    };
    await _plugin.zonedSchedule(
      id: id,
      title: _privacyMode ? tr('LifeHub 提醒') : title,
      body: _privacyMode ? tr('打开 LifeHub 查看详情') : body,
      scheduledDate: tz.TZDateTime.from(trigger, tz.local),
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          'lifehub_reminders',
          tr('LifeHub 提醒'),
          channelDescription: tr('任务、日程与课程提醒'),
          importance: Importance.high,
          priority: Priority.high,
          actions: fixed
              ? primaryActions
              : [
                  ...primaryActions,
                  AndroidNotificationAction(
                    'SNOOZE_10',
                    tr('稍后 10 分钟'),
                  ),
                ],
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      payload: NotificationPayload(
        type: type,
        entityId: entityId,
        notificationId: id,
      ).encode(),
    );
  }
}
