import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifehub/core/backup/automatic_backup_service.dart';
import 'package:lifehub/core/backup/backup_service.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/time/date_keys.dart';
import 'package:lifehub/features/archive/data/archive_repository.dart';
import 'package:lifehub/features/course/data/academic_repository.dart';
import 'package:lifehub/features/course/data/course_repository.dart';
import 'package:lifehub/features/library/data/saved_item_repository.dart';
import 'package:lifehub/features/life_records/data/anniversary_repository.dart';
import 'package:lifehub/features/life_records/data/lunar_date_helper.dart';
import 'package:lifehub/features/media/application/media_cover_storage.dart';
import 'package:lifehub/features/media/data/media_repository.dart';
import 'package:path/path.dart' as p;
import 'package:lifehub/features/media/domain/media_models.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TempPathProvider extends PathProviderPlatform {
  _TempPathProvider(this.root);
  final String root;

  @override
  Future<String?> getApplicationDocumentsPath() async => root;

  @override
  Future<String?> getApplicationSupportPath() async => root;
}

void main() {
  test('automatic backup falls back to data-only when attachment file is missing',
      () async {
    final tempDir = await Directory.systemTemp.createTemp('lifehub_autobackup_');
    addTearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });
    final previousProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _TempPathProvider(tempDir.path);
    addTearDown(() => PathProviderPlatform.instance = previousProvider);

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    // Insert an active attachment whose physical file does not exist.
    await db.into(db.attachments).insert(
          AttachmentsCompanion.insert(
            id: const Value('missing-att-1'),
            displayName: 'missing.txt',
            mimeType: const Value('text/plain'),
            storedPath: '${tempDir.path}${Platform.pathSeparator}nonexistent.txt',
            byteSize: 5,
            contentDigest: 'abc123',
          ),
        );

    final service = AutomaticBackupService(db, prefs);
    final ran = await service.runNow();
    expect(ran, isTrue);
    expect(prefs.getString(AutomaticBackupService.lastResultKey), 'SUCCESS');
    expect(
      prefs.getString(AutomaticBackupService.failureReasonKey),
      contains('纯数据备份'),
    );
    final files = await BackupService(db).backupFiles(automaticOnly: true);
    expect(files, hasLength(1));
  });

  test('AnniversaryRepository.occursOn matches recurring lunar anniversary across years',
      () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = AnniversaryRepository(db);

    final created = await repo.create(
      AnniversaryDraft(
        title: '农历中秋生日',
        date: DateTime(2025, 10, 6),
        repeatYearly: true,
        isLunar: true,
        lunarYear: 2025,
        lunarMonth: 8,
        lunarDay: 15,
      ),
    );
    final solar2026 = LunarDateHelper.lunarToSolar(year: 2026, month: 8, day: 15);
    final solar2025 = LunarDateHelper.lunarToSolar(year: 2025, month: 8, day: 15);

    expect(AnniversaryRepository.occursOn(created, solar2026), isTrue);
    // Stored solar date from 2025 should not falsely match on the same solar month/day in 2026.
    if (solar2025.month != solar2026.month || solar2025.day != solar2026.day) {
      expect(
        AnniversaryRepository.occursOn(
          created,
          DateTime(2026, solar2025.month, solar2025.day),
        ),
        isFalse,
      );
    }
    expect(created.date, DateKeys.toLocalDateKey(solar2025));
  });

  test('MediaRepository.stepEpisodeProgress preserves concurrent +1 increments',
      () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = MediaRepository(db);

    final entry = await repo.createEntry(
      const MediaEntryDraft(
        title: '并发测试番剧',
        category: MediaCategory.anime,
        entryType: MediaEntryType.season,
        totalEpisodes: 12,
        completedEpisodes: 1,
      ),
    );
    await Future.wait([
      repo.stepEpisodeProgress(entry.id, delta: 1),
      repo.stepEpisodeProgress(entry.id, delta: 1),
      repo.stepEpisodeProgress(entry.id, delta: 1),
    ]);
    final after = await repo.getEntry(entry.id);
    expect(after!.completedEpisodes, 4);
  });

  test('restoring a course restores cascade-deleted exclusive material but not earlier deleted material',
      () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final courseRepo = CourseRepository(db);
    final academicRepo = AcademicRepository(db);
    final savedRepo = SavedItemRepository(db);
    final archiveRepo = ArchiveRepository(db);

    final sem = await courseRepo.createSemester(
      SemesterDraft(
        name: '2026秋',
        start: DateTime(2026, 9, 1),
        end: DateTime(2027, 1, 15),
        totalWeeks: 18,
      ),
    );
    final course = await courseRepo.createCourse(
      CourseDraft(semesterId: sem.id, name: '数据结构'),
    );
    final exclusive = await academicRepo.createMaterial(
      courseId: course.id,
      title: '专属笔记',
      content: '随课程删恢',
    );
    final manuallyDeleted = await academicRepo.createMaterial(
      courseId: course.id,
      title: '先前手删笔记',
      content: '不应被恢复',
    );
    // Delete manuallyDeleted strictly before deleteCourse
    await (db.update(db.savedItems)
          ..where((row) => row.id.equals(manuallyDeleted.id)))
        .write(const SavedItemsCompanion(deletedAt: Value(1000)));

    await courseRepo.deleteCourse(course.id);
    expect((await savedRepo.get(exclusive.id)).deletedAt, isNotNull);

    final trash = await archiveRepo.deletedItems();
    final courseItem = trash.singleWhere(
      (item) => item.type == 'COURSE' && item.id == course.id,
    );
    await archiveRepo.restoreDeleted(courseItem);

    expect((await savedRepo.get(exclusive.id)).deletedAt, isNull);
    expect((await savedRepo.get(manuallyDeleted.id)).deletedAt, 1000);
  });

  test('deleteSeries removes unreferenced managed covers and preserves shared covers',
      () async {
    final tempDir = await Directory.systemTemp.createTemp('lifehub_media_cover_');
    addTearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });
    final coverDir = await MediaCoverStorage.applicationDirectory(
      storageRoot: tempDir,
    );
    await coverDir.create(recursive: true);
    final exclusiveCover = File(p.join(coverDir.path, 'series_only.jpg'));
    final sharedCover = File(p.join(coverDir.path, 'shared.jpg'));
    await exclusiveCover.writeAsBytes([1, 2, 3]);
    await sharedCover.writeAsBytes([4, 5, 6]);

    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = MediaRepository(db);

    final series = await repo.createSeries(
      MediaSeriesDraft(
        title: '测试系列',
        category: MediaCategory.anime,
        coverPath: exclusiveCover.path,
      ),
    );
    await repo.createEntry(
      MediaEntryDraft(
        title: '第一季',
        category: MediaCategory.anime,
        entryType: MediaEntryType.season,
        seriesId: series.id,
        coverPath: sharedCover.path,
      ),
    );
    // Another independent active entry references sharedCover
    await repo.createEntry(
      MediaEntryDraft(
        title: '其他作品',
        category: MediaCategory.anime,
        entryType: MediaEntryType.season,
        coverPath: sharedCover.path,
      ),
    );

    await repo.deleteSeries(
      series.id,
      deleteEntries: true,
      coverStorageRoot: tempDir,
    );

    expect(await exclusiveCover.exists(), isFalse);
    expect(await sharedCover.exists(), isTrue);
  });
}
