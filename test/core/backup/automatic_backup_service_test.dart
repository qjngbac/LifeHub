import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:lifehub/core/backup/automatic_backup_service.dart';
import 'package:lifehub/core/backup/backup_service.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _BackupDirectories extends PathProviderPlatform {
  _BackupDirectories(this.directory);
  final Directory directory;

  @override
  Future<String?> getApplicationDocumentsPath() async => directory.path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('daily and weekly policies become due only after their interval', () {
    final now = DateTime.utc(2026, 8, 9, 12);
    expect(
      AutomaticBackupPolicy.isDue(
        frequency: BackupFrequency.daily,
        lastRun: now.subtract(const Duration(hours: 25)),
        now: now,
      ),
      isTrue,
    );
    expect(
      AutomaticBackupPolicy.isDue(
        frequency: BackupFrequency.weekly,
        lastRun: now.subtract(const Duration(days: 6)),
        now: now,
      ),
      isFalse,
    );
    expect(
      AutomaticBackupPolicy.isDue(
        frequency: BackupFrequency.disabled,
        lastRun: null,
        now: now,
      ),
      isFalse,
    );
  });

  test('retention and result settings have bounded offline defaults', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final service = AutomaticBackupService(database, preferences);

    expect(service.retention, 10);
    await service.setRetention(99);
    expect(service.retention, 30);
    expect(service.lastResult, isNull);
    expect(service.failureReason, isNull);
  });

  test('automatic retention preserves legacy backups and safety snapshots',
      () async {
    final directory = await Directory.systemTemp.createTemp('auto-retention-');
    final previousProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _BackupDirectories(directory);
    addTearDown(() => PathProviderPlatform.instance = previousProvider);
    addTearDown(() => directory.delete(recursive: true));
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    SharedPreferences.setMockInitialValues({
      AutomaticBackupService.retentionKey: 1,
    });
    final preferences = await SharedPreferences.getInstance();
    final backup = BackupService(database);
    final safety = await backup.exportToFile();
    final legacy = File(p.join(safety.parent.path, 'lifehub_20240101_010101.json'));
    await legacy.writeAsString(await backup.exportJson());

    final automatic = AutomaticBackupService(database, preferences);
    expect(await automatic.runNow(), isTrue);
    expect(await automatic.runNow(), isTrue);

    expect(await safety.exists(), isTrue);
    expect(await legacy.exists(), isTrue);
    final files = await backup.backupFiles();
    expect(files, hasLength(3));
    expect(files.map((file) => file.path), containsAll([safety.path, legacy.path]));
    expect(await backup.backupFiles(automaticOnly: true), hasLength(1));
  });

  test('concurrent due checks publish one automatic backup', () async {
    final directory = await Directory.systemTemp.createTemp('auto-concurrent-');
    final previousProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _BackupDirectories(directory);
    addTearDown(() => PathProviderPlatform.instance = previousProvider);
    addTearDown(() => directory.delete(recursive: true));
    final first = AppDatabase.forTesting(
      NativeDatabase(File('${directory.path}/data.db')),
    );
    final second = AppDatabase.forTesting(
      NativeDatabase(File('${directory.path}/data.db')),
    );
    addTearDown(first.close);
    addTearDown(second.close);
    await first.customSelect('SELECT 1').get();
    await second.customSelect('SELECT 1').get();
    SharedPreferences.setMockInitialValues({
      AutomaticBackupService.frequencyKey: BackupFrequency.daily.name,
    });
    final preferences = await SharedPreferences.getInstance();
    final now = DateTime.utc(2026, 12, 6);

    final results = await Future.wait([
      AutomaticBackupService(first, preferences).runIfDue(now: now),
      AutomaticBackupService(second, preferences).runIfDue(now: now),
    ]);

    expect(results.where((saved) => saved), hasLength(1));
    final files = await BackupService(first).backupFiles();
    expect(files, hasLength(1));
    expect(
      BackupService(first).inspectJson(await files.single.readAsString())
          .schemaVersion,
      first.schemaVersion,
    );
  });
}
