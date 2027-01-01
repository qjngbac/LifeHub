import 'dart:convert';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/core/time/time_zone_resolver.dart';
import 'package:lifehub/features/course/data/academic_repository.dart';
import 'package:lifehub/features/course/data/course_repository.dart';
import 'package:lifehub/features/finance/data/account_repository.dart';
import 'package:lifehub/features/finance/data/finance_repository.dart';
import 'package:lifehub/features/library/data/saved_item_repository.dart';
import 'package:lifehub/features/library/presentation/note_edit_page.dart';
import 'package:lifehub/features/relations/data/relation_repository.dart';
import 'package:lifehub/features/relations/domain/related_entity.dart';
import 'package:lifehub/features/task/data/task_repository.dart';

void main() {
  test('relation link upgrades RELATED to CHARGE without dropping relationType',
      () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = RelationRepository(db);

    const sub = EntityReference(type: 'SUBSCRIPTION', id: 'sub-1');
    const fin = EntityReference(type: 'FINANCE', id: 'fin-1');

    await repo.link(sub, fin, relationType: 'RELATED');
    await repo.link(sub, fin, relationType: 'CHARGE', note: '自动续费扣款');

    final rows = await db.select(db.entityLinks).get();
    expect(rows, hasLength(1));
    expect(rows.single.relationType, 'CHARGE');
    expect(rows.single.note, '自动续费扣款');
  });

  test('relation candidates and resolveEntity respect includeSensitive=false',
      () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = RelationRepository(db);

    final secNote = await db.into(db.savedItems).insertReturning(
          SavedItemsCompanion.insert(
            title: '绝密笔记',
            sensitive: const Value(true),
          ),
        );
    final pubNote = await db.into(db.savedItems).insertReturning(
          SavedItemsCompanion.insert(
            title: '公开笔记',
            sensitive: const Value(false),
          ),
        );
    final secFin = await db.into(db.financeEntries).insertReturning(
          FinanceEntriesCompanion.insert(
            direction: 'EXPENSE',
            amountMinor: 5000,
            occurredAt: 1000,
            note: const Value('私密支出'),
            sensitive: const Value(true),
          ),
        );
    final cred = await db.into(db.credentialRecords).insertReturning(
          CredentialRecordsCompanion.insert(name: '护照号'),
        );

    final hidden = await repo.candidates(includeSensitive: false);
    expect(hidden.map((e) => e.reference.id), contains(pubNote.id));
    expect(hidden.map((e) => e.reference.id), isNot(contains(secNote.id)));
    expect(hidden.map((e) => e.reference.id), isNot(contains(secFin.id)));
    expect(hidden.map((e) => e.reference.id), isNot(contains(cred.id)));

    final maskedFin = await repo.resolveEntity(
      EntityReference(type: 'FINANCE', id: secFin.id),
      includeSensitive: false,
    );
    expect(maskedFin?.title, '敏感收支（隐私模式）');

    final maskedCred = await repo.resolveEntity(
      EntityReference(type: 'CREDENTIAL', id: cred.id),
      includeSensitive: false,
    );
    expect(maskedCred?.title, '敏感证件（隐私模式）');
  });

  test('deleteCourse preserves shared SAVED_ITEM linked to another course',
      () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final courseRepo = CourseRepository(db);
    final academicRepo = AcademicRepository(db);
    final savedRepo = SavedItemRepository(db);
    final relationRepo = RelationRepository(db);

    final sem = await courseRepo.createSemester(
      SemesterDraft(
        name: '2026秋',
        start: DateTime(2026, 9, 1),
        end: DateTime(2027, 1, 15),
        totalWeeks: 18,
      ),
    );
    final c1 = await courseRepo.createCourse(
      CourseDraft(semesterId: sem.id, name: '高等数学'),
    );
    final c2 = await courseRepo.createCourse(
      CourseDraft(semesterId: sem.id, name: '线性代数'),
    );

    final shared = await savedRepo.create(
      const SavedItemDraft(title: '通用公式手册', content: '微积分与线代'),
    );
    await relationRepo.link(
      EntityReference(type: 'COURSE', id: c1.id),
      EntityReference(type: 'SAVED_ITEM', id: shared.id),
    );
    await relationRepo.link(
      EntityReference(type: 'COURSE', id: c2.id),
      EntityReference(type: 'SAVED_ITEM', id: shared.id),
    );

    final exclusive = await academicRepo.createMaterial(
      courseId: c1.id,
      title: '高数专属作业',
      content: '仅高数使用',
    );

    await courseRepo.deleteCourse(c1.id);

    expect((await savedRepo.get(shared.id)).deletedAt, isNull);
    expect((await savedRepo.get(exclusive.id)).deletedAt, isNotNull);
  });

  test('reimbursed finance entry reverses target account on update and delete',
      () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final accounts = AccountRepository(db);
    final finance = FinanceRepository(db);

    final wallet = await accounts.create(
      const AccountDraft(name: '工资卡', accountType: 'BANK', balanceMinor: 0),
    );
    final entry = await finance.create(
      FinanceDraft(
        direction: FinanceDirection.expense,
        amountMinor: 10000,
        occurredAt: DateTime(2026, 12, 1),
        isReimbursable: true,
      ),
    );

    await finance.markReimbursed(entry.id, targetAccountId: wallet.id);
    expect((await accounts.getAccount(wallet.id))!.balanceMinor, 10000);

    // Update amount from 10000 -> 15000: reimbursement target should adjust +5000
    await finance.update(
      entry.id,
      FinanceDraft(
        direction: FinanceDirection.expense,
        amountMinor: 15000,
        occurredAt: DateTime(2026, 12, 1),
        isReimbursable: true,
      ),
    );
    expect((await accounts.getAccount(wallet.id))!.balanceMinor, 15000);

    // Delete reimbursed entry: target account should reverse back to 0
    await finance.delete(entry.id);
    expect((await accounts.getAccount(wallet.id))!.balanceMinor, 0);
  });

  test('repeating task completion bumps version when persisting nextOccurrenceId',
      () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = TaskRepository(db);

    final task = await repo.create(TaskDraft(
      title: '每周总结',
      dueAt: DateTime(2026, 12, 10, 20),
      repeatRule: 'FREQ=WEEKLY;INTERVAL=1',
    ));
    final v0 = task.version;
    await repo.setStatus(task.id, TaskStatus.done);

    final done = await repo.get(task.id);
    final meta = jsonDecode(done.metadata) as Map<String, dynamic>;
    expect(meta['lifehub.task.nextOccurrenceId'], isNotNull);
    expect(done.version, greaterThan(v0 + 1));

    await repo.delete(task.id);
    await expectLater(
      repo.setStatus(task.id, TaskStatus.todo),
      throwsStateError,
    );
  });

  test('TimeZoneResolver rejects invalid timezone strings', () {
    expect(TimeZoneResolver.isValid('Asia/Shanghai'), isTrue);
    expect(TimeZoneResolver.isValid('Invalid/Mars_City'), isFalse);
  });

  testWidgets('NoteEditPage first undo immediately reverts and reaches empty',
      (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const MaterialApp(home: NoteEditPage()),
      ),
    );
    await tester.pumpAndSettle();

    final bodyField = find.byType(TextField).last;
    await tester.enterText(bodyField, 'A');
    await tester.pump();
    await tester.enterText(bodyField, 'AB');
    await tester.pump();

    // First tap on Undo must immediately revert AB -> A (not no-op!)
    await tester.tap(find.byIcon(Icons.undo_rounded));
    await tester.pump();
    expect(tester.widget<TextField>(bodyField).controller!.text, 'A');

    // Second tap on Undo must revert A -> ''
    await tester.tap(find.byIcon(Icons.undo_rounded));
    await tester.pump();
    expect(tester.widget<TextField>(bodyField).controller!.text, '');

    // Redo restores '' -> 'A' -> 'AB'
    await tester.tap(find.byIcon(Icons.redo_rounded));
    await tester.pump();
    expect(tester.widget<TextField>(bodyField).controller!.text, 'A');
  });
}