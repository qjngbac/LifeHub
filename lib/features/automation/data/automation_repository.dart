import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:uuid/uuid.dart';

class AutomationRuleDraft {
  const AutomationRuleDraft({
    required this.name,
    required this.triggerType,
    required this.triggerJson,
    required this.actionType,
    required this.actionJson,
    this.enabled = true,
  });

  final String name;
  final String triggerType;
  final String triggerJson;
  final String actionType;
  final String actionJson;
  final bool enabled;
}

class AutomationRepository {
  AutomationRepository(this._database);
  final AppDatabase _database;
  static const _maxAttempts = 2;
  static const _attemptCountKey = 'attemptCount';

  Future<AutomationRuleEntry> create(AutomationRuleDraft draft) async {
    final name = draft.name.trim();
    if (name.isEmpty) throw ArgumentError.value(draft.name, 'name');
    final id = const Uuid().v4();
    await _database.into(_database.automationRules).insert(
          AutomationRulesCompanion.insert(
            id: Value(id),
            name: name,
            triggerType: draft.triggerType,
            triggerJson: Value(draft.triggerJson),
            actionType: draft.actionType,
            actionJson: Value(draft.actionJson),
            enabled: Value(draft.enabled),
          ),
        );
    return get(id);
  }

  Future<AutomationRuleEntry> get(String id) async {
    final row = await (_database.select(_database.automationRules)
          ..where((value) => value.id.equals(id)))
        .getSingleOrNull();
    if (row == null) throw StateError('Automation rule not found.');
    return row;
  }

  Future<List<AutomationRuleEntry>> list({bool enabledOnly = false}) {
    final query = _database.select(_database.automationRules)
      ..where((row) {
        var filter = row.deletedAt.isNull();
        if (enabledOnly) filter = filter & row.enabled.equals(true);
        return filter;
      })
      ..orderBy([(row) => OrderingTerm(expression: row.createdAt)]);
    return query.get();
  }

  Future<void> setEnabled(String id, bool enabled) async {
    final current = await get(id);
    await (_database.update(_database.automationRules)
          ..where((row) => row.id.equals(id)))
        .write(AutomationRulesCompanion(
      enabled: Value(enabled),
      updatedAt: Value(DateTime.now().toUtc().millisecondsSinceEpoch),
      version: Value(current.version + 1),
    ));
  }

  Future<void> delete(String id) async {
    final current = await get(id);
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await (_database.update(_database.automationRules)
          ..where((row) => row.id.equals(id)))
        .write(AutomationRulesCompanion(
      enabled: const Value(false),
      deletedAt: Value(now),
      updatedAt: Value(now),
      version: Value(current.version + 1),
    ));
  }

  /// Call inside the same write transaction that records the attempt.
  Future<AutomationRunEntry?> claimAttempt({
    required String ruleId,
    required String key,
    required DateTime executedAt,
  }) async {
    // Reserve the occurrence before reading it so independent connections
    // cannot both start an action for the same key.
    await _database
        .into(_database.automationRuns)
        .insert(
          AutomationRunsCompanion.insert(
            ruleId: ruleId,
            idempotencyKey: key,
            status: const Value('FAILED'),
            metadata: Value(jsonEncode({_attemptCountKey: 0})),
            executedAt: executedAt.toUtc().millisecondsSinceEpoch,
          ),
          mode: InsertMode.insertOrIgnore,
        );
    final run = await (_database.select(
      _database.automationRuns,
    )..where((row) => row.idempotencyKey.equals(key))).getSingle();
    if (run.deletedAt != null || run.status != 'FAILED') return null;

    final metadata = _readRunMetadata(run.metadata);
    final storedCount = metadata[_attemptCountKey];
    // Failed rows made by older releases already consumed their first attempt.
    final attempts = storedCount is int && storedCount >= 0 ? storedCount : 1;
    if (attempts >= _maxAttempts) return null;
    metadata[_attemptCountKey] = attempts + 1;
    return run.copyWith(metadata: jsonEncode(metadata));
  }

  Future<void> recordAttempt(
    AutomationRunEntry run, {
    required DateTime executedAt,
    required String? failure,
  }) async {
    final timestamp = executedAt.toUtc().millisecondsSinceEpoch;
    await (_database.update(
      _database.automationRuns,
    )..where((row) => row.id.equals(run.id))).write(
      AutomationRunsCompanion(
        status: Value(failure == null ? 'SUCCESS' : 'FAILED'),
        message: Value(failure),
        metadata: Value(run.metadata),
        executedAt: Value(timestamp),
        updatedAt: Value(DateTime.now().toUtc().millisecondsSinceEpoch),
        version: Value(run.version + 1),
      ),
    );
    await (_database.update(_database.automationRules)
          ..where((row) => row.id.equals(run.ruleId)))
        .write(AutomationRulesCompanion(lastRunAt: Value(timestamp)));
  }

  Map<String, dynamic> _readRunMetadata(String source) {
    try {
      final decoded = jsonDecode(source);
      if (decoded is Map<String, dynamic>) return decoded;
    } on FormatException {
      // Legacy rows with invalid metadata can still use their remaining attempt.
    }
    return {};
  }

  Future<List<AutomationRunEntry>> runs({String? ruleId}) {
    final query = _database.select(_database.automationRuns)
      ..where((row) {
        var filter = row.deletedAt.isNull();
        if (ruleId != null) filter = filter & row.ruleId.equals(ruleId);
        return filter;
      })
      ..orderBy([(row) => OrderingTerm.desc(row.executedAt)]);
    return query.get();
  }
}
