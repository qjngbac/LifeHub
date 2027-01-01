import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/time/date_keys.dart';
import 'package:lifehub/features/automation/data/automation_repository.dart';
import 'package:lifehub/features/finance/data/subscription_repository.dart';
import 'package:lifehub/features/household/data/household_repository.dart';
import 'package:lifehub/features/life_records/data/anniversary_repository.dart';
import 'package:lifehub/features/task/data/task_repository.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class AutomationEngine {
  AutomationEngine(this._database);
  final AppDatabase _database;

  Future<int> runDue(DateTime now) async {
    final repository = AutomationRepository(_database);
    final rules = await repository.list(enabledOnly: true);
    var executed = 0;
    for (final rule in rules) {
      if (!await _matches(rule, now)) continue;
      final key = '${rule.id}:${DateKeys.toLocalDateKey(now)}';
      final didRun = await _database.transaction(() async {
        final attempt = await repository.claimAttempt(
          ruleId: rule.id,
          key: key,
          executedAt: now,
        );
        if (attempt == null) return false;

        String? failure;
        try {
          await _database.transaction(
            () => _execute(rule, now),
            requireNew: true,
          );
        } catch (error) {
          failure = error.toString();
        }
        await repository.recordAttempt(
          attempt,
          executedAt: now,
          failure: failure,
        );
        return failure == null;
      });
      if (didRun) executed++;
    }
    return executed;
  }

  /// Safely previews whether [rule] would trigger at [now] without writing data.
  Future<String> dryRunPreview(AutomationRuleEntry rule, DateTime now) async {
    if (!rule.enabled) {
      return tr('当前规则已关闭，开启后才会参与自动检查。');
    }
    switch (rule.triggerType) {
      case 'LOW_STOCK':
        final items = await _lowStockConsumables();
        if (items.isEmpty) return tr('当前未命中：所有家庭消耗品库存充足。');
        final names = items.take(3).map((e) => e.name).join('、');
        final suffix = items.length > 3 ? tr('等 {0} 件', [items.length]) : '';
        return tr('当前命中：检测到 {0}{1} 低库存，将自动加入「购物」清单。', [names, suffix]);
      case 'SUBSCRIPTION_BEFORE':
        final trigger = _decodeMap(rule.triggerJson);
        final daysBefore = _parseNonNegativeInt(trigger['daysBefore']) ?? 3;
        final subs = await _dueSubscriptions(now, daysBefore);
        if (subs.isEmpty) {
          return tr('当前未命中：未来 {0} 天内没有即将续费的订阅。', [daysBefore]);
        }
        final names = subs.take(3).map((e) => e.name).join('、');
        final suffix = subs.length > 3 ? tr('等 {0} 项', [subs.length]) : '';
        return tr('当前命中：即将续费 {0}{1}，将创建核对续费任务。', [names, suffix]);
      default:
        final matched = await _matches(rule, now);
        return matched
            ? tr('当前命中触发条件，点击右上角「立即检查规则」即可执行（同一天最多成功一次）。')
            : tr('当前时间未命中此规则的触发条件。');
    }
  }

  Future<bool> _matches(AutomationRuleEntry rule, DateTime now) async {
    final trigger = jsonDecode(rule.triggerJson);
    if (trigger is! Map) return false;
    switch (rule.triggerType) {
      case 'WEEKLY':
        return trigger['weekday'] == now.weekday;
      case 'DAILY':
        return true;
      case 'COURSE_REVIEW':
        final afterMinutes = trigger['afterMinutes'];
        return trigger['weekday'] == now.weekday &&
            afterMinutes is int &&
            now.hour * 60 + now.minute >= afterMinutes;
      case 'ANNIVERSARY_BEFORE':
        return await _matchingAnniversary(rule, now) != null;
      case 'LOW_STOCK':
        return (await _lowStockConsumables()).isNotEmpty;
      case 'SUBSCRIPTION_BEFORE':
        final daysBefore = _parseNonNegativeInt(trigger['daysBefore']) ?? 3;
        return (await _dueSubscriptions(now, daysBefore)).isNotEmpty;
      default:
        return false;
    }
  }

  Future<void> _execute(AutomationRuleEntry rule, DateTime now) async {
    final action = jsonDecode(rule.actionJson);
    if (action is! Map) throw const FormatException('Invalid action');
    switch (rule.actionType) {
      case 'CREATE_TASK':
        if (rule.triggerType == 'SUBSCRIPTION_BEFORE') {
          final trigger = _decodeMap(rule.triggerJson);
          final daysBefore = _parseNonNegativeInt(trigger['daysBefore']) ?? 3;
          final subs = await _dueSubscriptions(now, daysBefore);
          if (subs.isEmpty) return;
          final template =
              action['title']?.toString().trim().isNotEmpty == true
                  ? action['title']!.toString().trim()
                  : tr('确认续费：{subscription}');
          final taskRepo = TaskRepository(_database);
          for (final sub in subs) {
            final title = template.replaceAll('{subscription}', sub.name);
            await taskRepo.create(TaskDraft(title: title));
          }
          return;
        }
        var title = action['title']?.toString().trim() ?? '';
        if (rule.triggerType == 'ANNIVERSARY_BEFORE') {
          final anniversary = await _matchingAnniversary(rule, now);
          if (anniversary == null) return;
          title = title.replaceAll('{anniversary}', anniversary.title);
        }
        if (title.isEmpty) throw const FormatException('Missing task title');
        await TaskRepository(_database).create(TaskDraft(title: title));
      case 'ROLLOVER_TASKS':
        await _rolloverTasks(now);
      case 'ADD_TO_SHOPPING_LIST':
        final items = await _lowStockConsumables();
        final household = HouseholdRepository(_database);
        for (final item in items) {
          await household.addToShoppingList(item.id);
        }
      default:
        throw UnsupportedError('Unsupported automation action.');
    }
  }

  Future<List<HouseholdItemEntry>> _lowStockConsumables() async {
    final all = await HouseholdRepository(_database).list();
    return all.where((item) {
      if (item.itemKind != HouseholdItemKind.consumable.dbValue) return false;
      if (item.quantity <= 0) return true;
      final minQty = item.minimumQuantity;
      return minQty != null && item.quantity <= minQty;
    }).toList();
  }

  Future<List<SubscriptionEntry>> _dueSubscriptions(
    DateTime now,
    int daysBefore,
  ) async {
    final today = DateTime(now.year, now.month, now.day);
    final subs = await SubscriptionRepository(_database).list();
    return subs.where((sub) {
      final renewalDate = DateKeys.fromLocalDateKey(sub.nextRenewalDate);
      final diff = renewalDate.difference(today).inDays;
      return diff >= 0 && diff <= daysBefore;
    }).toList();
  }

  Future<AnniversaryEntry?> _matchingAnniversary(
    AutomationRuleEntry rule,
    DateTime now,
  ) async {
    final trigger = jsonDecode(rule.triggerJson);
    if (trigger is! Map) return null;
    final id = trigger['anniversaryId']?.toString();
    final daysBefore = trigger['daysBefore'];
    if (id == null || daysBefore is! int || daysBefore < 0) return null;
    final repository = AnniversaryRepository(_database);
    for (final value in await repository.listAll()) {
      if (value.id == id && repository.daysUntil(value, now) == daysBefore) {
        return value;
      }
    }
    return null;
  }

  Future<void> _rolloverTasks(DateTime now) async {
    final today = DateTime(now.year, now.month, now.day);
    final startMs = today.toUtc().millisecondsSinceEpoch;
    final dueMs = DateTime(now.year, now.month, now.day, 23, 59)
        .toUtc()
        .millisecondsSinceEpoch;
    final changedAt = now.toUtc().millisecondsSinceEpoch;
    final overdue = await (_database.select(_database.tasks)
          ..where((row) =>
              row.deletedAt.isNull() &
              row.status.equals('TODO') &
              row.dueAt.isSmallerThanValue(startMs)))
        .get();
    for (final task in overdue) {
      await (_database.update(_database.tasks)
            ..where((row) => row.id.equals(task.id)))
          .write(TasksCompanion(
        dueAt: Value(dueMs),
        updatedAt: Value(changedAt),
        version: Value(task.version + 1),
      ));
    }
  }

  static Map<String, dynamic> _decodeMap(String source) {
    try {
      final decoded = jsonDecode(source);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return decoded.map((k, v) => MapEntry('$k', v));
    } catch (_) {}
    return const {};
  }

  static int? _parseNonNegativeInt(Object? value) {
    if (value is int && value >= 0) return value;
    return null;
  }
}
