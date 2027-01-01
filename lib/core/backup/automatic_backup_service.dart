import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:lifehub/core/backup/backup_service.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

enum BackupFrequency { disabled, daily, weekly }

abstract final class AutomaticBackupPolicy {
  static bool isDue({
    required BackupFrequency frequency,
    required DateTime? lastRun,
    required DateTime now,
  }) {
    if (frequency == BackupFrequency.disabled) return false;
    if (lastRun == null) return true;
    final interval = frequency == BackupFrequency.daily
        ? const Duration(days: 1)
        : const Duration(days: 7);
    return !lastRun.add(interval).isAfter(now);
  }
}

class AutomaticBackupService {
  AutomaticBackupService(this._database, this._preferences);
  final AppDatabase _database;
  final SharedPreferences _preferences;

  static const frequencyKey = 'backup.auto.frequency';
  static const lastRunKey = 'backup.auto.lastRun';
  static const lastResultKey = 'backup.auto.lastResult';
  static const failureReasonKey = 'backup.auto.failureReason';
  static const retentionKey = 'backup.auto.retention';

  BackupFrequency get frequency {
    final stored = _preferences.getString(frequencyKey);
    return BackupFrequency.values.firstWhere(
      (value) => value.name == stored,
      orElse: () => BackupFrequency.disabled,
    );
  }

  Future<void> setFrequency(BackupFrequency value) =>
      _preferences.setString(frequencyKey, value.name);

  int get retention => (_preferences.getInt(retentionKey) ?? 10).clamp(1, 30);
  String? get lastResult => _preferences.getString(lastResultKey);
  String? get failureReason => _preferences.getString(failureReasonKey);

  Future<void> setRetention(int value) =>
      _preferences.setInt(retentionKey, value.clamp(1, 30));

  Future<bool> runIfDue({DateTime? now}) =>
      _run(now ?? DateTime.now(), onlyIfDue: true);

  Future<bool> runNow({DateTime? now}) =>
      _run(now ?? DateTime.now(), onlyIfDue: false);

  Future<bool> _run(DateTime timestamp, {required bool onlyIfDue}) async {
    QueryExecutor? coordination;
    var acquired = false;
    try {
      if (onlyIfDue) {
        await _preferences.reload();
        if (frequency == BackupFrequency.disabled) return false;
      }
      final directory = await BackupService.automaticBackupDirectory();
      await directory.create(recursive: true);
      coordination = NativeDatabase.createInBackground(
        File(p.join(directory.path, 'backup_state.sqlite')),
        enableMigrations: false,
        setup: (database) => database.execute('PRAGMA busy_timeout = 30000'),
      );
      await coordination.ensureOpen(const _BackupStateSchema());
      // Both Flutter isolates acquire this SQLite lock on independent connections.
      await coordination.runCustom('BEGIN IMMEDIATE');
      acquired = true;
      await coordination.runCustom(
        'CREATE TABLE IF NOT EXISTS backup_state '
        '(id INTEGER PRIMARY KEY, last_run TEXT NOT NULL)',
      );
      await _preferences.reload();
      final state = await coordination.runSelect(
        'SELECT last_run FROM backup_state WHERE id = 1',
        const [],
      );
      final lastText = state.isEmpty
          ? _preferences.getString(lastRunKey)
          : state.single['last_run'] as String;
      if (onlyIfDue &&
          !AutomaticBackupPolicy.isDue(
            frequency: frequency,
            lastRun: lastText == null ? null : DateTime.tryParse(lastText),
            now: timestamp,
          )) {
        return false;
      }

      final backup = BackupService(_database);
      var dataOnlyFallback = false;
      try {
        await backup.exportToFile(automatic: true);
      } on FormatException {
        await backup.exportToFile(
          automatic: true,
          includeAttachmentFiles: false,
        );
        dataOnlyFallback = true;
      }
      var retainedFilesNeedCleanup = false;
      try {
        final files = await backup.backupFiles(automaticOnly: true);
        for (final file in files.skip(retention)) {
          try {
            await file.delete();
          } on FileSystemException {
            retainedFilesNeedCleanup = true;
          }
        }
      } on FileSystemException {
        retainedFilesNeedCleanup = true;
      }
      final lastRun = timestamp.toIso8601String();
      await coordination.runCustom(
        'INSERT OR REPLACE INTO backup_state (id, last_run) VALUES (1, ?)',
        [lastRun],
      );
      await _preferences.setString(lastRunKey, lastRun);
      await _preferences.setString(lastResultKey, 'SUCCESS');
      if (retainedFilesNeedCleanup) {
        await _preferences.setString(failureReasonKey, '备份已保存，旧自动备份需清理');
      } else if (dataOnlyFallback) {
        await _preferences.setString(
          failureReasonKey,
          '部分附件缺失或不可用，已自动完成纯数据备份',
        );
      } else {
        await _preferences.remove(failureReasonKey);
      }
      await coordination.runCustom('COMMIT');
      return true;
    } catch (error) {
      if (acquired || coordination == null) {
        await _preferences.setString(lastResultKey, 'FAILED');
        await _preferences.setString(failureReasonKey, '$error');
      } else {
        // Another writer may be publishing successfully. Keep its status.
        debugPrint('Automatic backup coordination unavailable: $error');
      }
      return false;
    } finally {
      await coordination?.close();
    }
  }
}

class _BackupStateSchema implements QueryExecutorUser {
  const _BackupStateSchema();

  @override
  int get schemaVersion => 1;

  @override
  Future<void> beforeOpen(QueryExecutor executor, OpeningDetails details) async {}
}
