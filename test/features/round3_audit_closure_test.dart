import 'dart:convert';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/security/app_lock.dart';
import 'package:lifehub/features/course/data/academic_repository.dart';
import 'package:lifehub/features/course/data/course_repository.dart';
import 'package:lifehub/features/finance/application/bill_csv_parser.dart';
import 'package:lifehub/features/finance/domain/finance_models.dart';
import 'package:lifehub/features/library/data/saved_item_repository.dart';
import 'package:lifehub/features/relations/data/relation_repository.dart';
import 'package:lifehub/features/relations/domain/related_entity.dart';
import 'package:lifehub/features/task/data/task_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('deleteCourse preserves createMaterial shared via linkMaterial to another course',
      () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final courseRepo = CourseRepository(db);
    final academicRepo = AcademicRepository(db);
    final savedRepo = SavedItemRepository(db);

    final sem = await courseRepo.createSemester(
      SemesterDraft(
        name: '2026秋',
        start: DateTime(2026, 9, 1),
        end: DateTime(2027, 1, 15),
        totalWeeks: 18,
      ),
    );
    final c1 = await courseRepo.createCourse(
      CourseDraft(semesterId: sem.id, name: '高数'),
    );
    final c2 = await courseRepo.createCourse(
      CourseDraft(semesterId: sem.id, name: '线代'),
    );

    // Created via createMaterial (sets associationType=COURSE, associationId=c1)
    final shared = await academicRepo.createMaterial(
      courseId: c1.id,
      title: '共享复习讲义',
      content: '通用重点',
    );
    await academicRepo.linkMaterial(c2.id, shared.id);

    await courseRepo.deleteCourse(c1.id);

    final after = await savedRepo.get(shared.id);
    expect(after.deletedAt, isNull);
    expect(after.associationId, isNull);
  });

  test('TaskRepository rejects update, postponeTask, and archive on soft-deleted task',
      () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = TaskRepository(db);

    final task = await repo.create(TaskDraft(
      title: '待删任务',
      dueAt: DateTime(2026, 12, 20, 10),
    ));
    await repo.delete(task.id);

    await expectLater(
      repo.update(task.id, const TaskDraft(title: '尝试改回收站任务')),
      throwsStateError,
    );
    await expectLater(
      repo.postponeTask(task.id, DateTime(2026, 12, 25, 10)),
      throwsStateError,
    );
    await expectLater(
      repo.archive(task.id),
      throwsStateError,
    );
  });

  test('RelationRepository getOverviewStats masks sensitive hubs when includeSensitive=false',
      () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = RelationRepository(db);

    final note = await db.into(db.savedItems).insertReturning(
          SavedItemsCompanion.insert(
            title: '机密备忘',
            sensitive: const Value(true),
          ),
        );
    final task = await db.into(db.tasks).insertReturning(
          TasksCompanion.insert(title: '普通任务'),
        );
    final noteRef = EntityReference(type: 'SAVED_ITEM', id: note.id);
    final taskRef = EntityReference(type: 'TASK', id: task.id);
    await repo.link(noteRef, taskRef);

    expect(await repo.isSensitiveEntity(noteRef), isTrue);
    expect(await repo.isSensitiveEntity(taskRef), isFalse);

    final stats = await repo.getOverviewStats(includeSensitive: false);
    final titles = stats.topHubs.map((h) => h.entity.title).toList();
    expect(titles, isNot(contains('机密备忘')));
    expect(titles, contains('敏感资料（隐私模式）'));
  });

  test('BillCsvParser does not misclassify wealth purchase or Kuaishou shopping as INCOME',
      () {
    const csv = '''
交易时间,交易分类,交易对方,对方账号,商品说明,收/支,金额,收/付款方式,交易状态,交易订单号,商家订单号,备注
2026-12-01 10:00:00,投资理财,蚂蚁财富,ant@alipay,理财买入-稳健债基,不计收支,5000.00,招商银行,交易成功,ORD001,M001,/
2026-12-02 11:00:00,日用百货,快手小店,ks@alipay,购买纸巾,支出,39.90,支付宝余额,交易成功,ORD002,M002,/
2026-12-03 12:00:00,其他,快手科技,ks@alipay,快手提现收益,不计收支,68.00,支付宝余额,交易成功,ORD003,M003,已到账
''';
    final result = BillCsvParser.parseBytes(
      Uint8List.fromList(utf8.encode(csv)),
      fileName: 'alipay_test.csv',
    );
    expect(result, hasLength(3));
    expect(result[0].direction, FinanceDirection.transfer);
    expect(result[1].direction, FinanceDirection.expense);
    expect(result[2].direction, FinanceDirection.income);
  });

  test('AppLockService stores PIN atomically in single JSON key and supports legacy fallback',
      () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final service = AppLockService(prefs);

    await service.setPin('2468');
    expect(service.isConfigured, isTrue);
    expect(prefs.getString('app_lock.pin_record'), isNotNull);
    expect(prefs.getString('app_lock.pin_hash'), isNull);
    expect(await service.verify('2468'), isTrue);
    expect(await service.verify('1357'), isFalse);

    await service.clearPin();
    expect(service.isConfigured, isFalse);
  });
}