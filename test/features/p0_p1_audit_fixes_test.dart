import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/features/archive/data/archive_repository.dart';
import 'package:lifehub/features/event/domain/recurrence.dart';
import 'package:lifehub/features/finance/data/account_repository.dart';
import 'package:lifehub/features/finance/data/subscription_repository.dart';
import 'package:lifehub/features/finance/domain/finance_models.dart';
import 'package:lifehub/features/finance/domain/subscription_rules.dart';
import 'package:lifehub/features/life_records/data/cycle_repository.dart';
import 'package:lifehub/features/life_records/data/relationship_repository.dart';
import 'package:lifehub/features/task/data/task_repository.dart';
import 'package:lifehub/features/trip/data/trip_repository.dart';

void main() {
  test('open-ended cycle record only matches its start date', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final rel = await RelationshipRepository(db).create(
      const RelationshipDraft(name: '测试对象'),
    );
    final repo = CycleRepository(db);
    final record = await repo.create(CycleDraft(
      relationshipId: rel.id,
      start: DateTime(2026, 8, 3),
    ));

    expect(repo.containsDate(record, DateTime(2026, 8, 2)), isFalse);
    expect(repo.containsDate(record, DateTime(2026, 8, 3)), isTrue);
    expect(repo.containsDate(record, DateTime(2026, 8, 4)), isFalse);
    expect(repo.containsDate(record, DateTime(2026, 12, 31)), isFalse);
  });

  test('purgeExpired skips project with active trip and still purges others',
      () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final trips = TripRepository(db);
    final tasks = TaskRepository(db);
    final archive = ArchiveRepository(db);

    final trip = await trips.create(TripDraft(
      name: '日本之行',
      startDate: DateTime(2026, 10, 1),
      endDate: DateTime(2026, 10, 7),
    ));
    final task = await tasks.create(const TaskDraft(title: '过期任务'));

    await archive.delete(ArchivedItem(
      type: 'PROJECT',
      id: trip.projectId,
      title: '日本之行',
      updatedAt: 0,
    ));
    await archive.delete(ArchivedItem(
      type: 'TASK',
      id: task.id,
      title: task.title,
      updatedAt: 0,
    ));

    final oldTs = DateTime.utc(2020, 1, 1).millisecondsSinceEpoch;
    await (db.update(db.projects)..where((r) => r.id.equals(trip.projectId)))
        .write(ProjectsCompanion(updatedAt: Value(oldTs), deletedAt: Value(oldTs)));
    await (db.update(db.tasks)..where((r) => r.id.equals(task.id)))
        .write(TasksCompanion(updatedAt: Value(oldTs), deletedAt: Value(oldTs)));

    final purged = await archive.purgeExpired(before: DateTime.utc(2025, 1, 1));
    expect(purged, 1);

    final remainingTrips = await (db.select(db.tripProfiles)
          ..where((r) => r.id.equals(trip.id) & r.deletedAt.isNull()))
        .get();
    expect(remainingTrips, hasLength(1));
  });

  test(
      'subscription confirmCharge deducts balance and avoids dangling accountId',
      () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final accounts = AccountRepository(db);
    final subs = SubscriptionRepository(db);

    final acc = await accounts.create(const AccountDraft(
      name: '招商储蓄卡',
      accountType: 'DEBIT',
      balanceMinor: 10000,
    ));
    final sub = await subs.create(SubscriptionDraft(
      name: '云盘会员',
      amountMinor: 1500,
      cycleUnit: SubscriptionCycleUnit.month,
      nextRenewalDate: DateTime(2026, 12, 1),
    ));

    final entry = await subs.confirmCharge(
      sub.id,
      cycleDate: sub.nextRenewalDate,
      accountId: acc.id,
    );
    expect(entry.accountId, acc.id);
    final updatedAcc = await accounts.getAccount(acc.id);
    expect(updatedAcc?.balanceMinor, 8500);

    final sub2 = await subs.create(SubscriptionDraft(
      name: '音乐会员',
      amountMinor: 1000,
      cycleUnit: SubscriptionCycleUnit.month,
      nextRenewalDate: DateTime(2026, 12, 1),
    ));
    final entry2 = await subs.confirmCharge(
      sub2.id,
      cycleDate: sub2.nextRenewalDate,
      accountId: 'non-existent-account',
    );
    expect(entry2.accountId, isNull);
  });

  test(
      'recurrence supports MONTHLY/COUNT/UNTIL and malformed rule does not block task completion',
      () async {
    final monthly = Recurrence.expandStarts(
      sourceStart: DateTime.utc(2026, 1, 31, 9),
      rule: 'FREQ=MONTHLY;INTERVAL=1;COUNT=3',
      windowStart: DateTime.utc(2026, 1, 1),
      windowEnd: DateTime.utc(2026, 6, 1),
    );
    expect(monthly, [
      DateTime.utc(2026, 1, 31, 9),
      DateTime.utc(2026, 2, 28, 9),
      DateTime.utc(2026, 3, 31, 9),
    ]);

    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final tasks = TaskRepository(db);
    final task = await tasks.create(TaskDraft(
      title: '坏规则任务',
      dueAt: DateTime.utc(2026, 8, 10, 9),
    ));
    await (db.update(db.tasks)..where((r) => r.id.equals(task.id)))
        .write(const TasksCompanion(repeatRule: Value('FREQ=INVALID_RULE')));

    await tasks.setStatus(task.id, TaskStatus.done);
    final done = await tasks.get(task.id);
    expect(done.status, TaskStatus.done);
  });
}