import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/features/habit/data/habit_repository.dart';

void main() {
  late AppDatabase database;
  late HabitRepository repository;

  setUp(() {
    database = AppDatabase.forTesting(NativeDatabase.memory());
    repository = HabitRepository(database);
  });

  tearDown(() => database.close());

  test('checking in twice on one date updates one log', () async {
    final habit = await repository.create(const HabitDraft(name: '阅读'));
    final date = DateTime(2026, 8, 8);

    await repository.checkIn(habit.id, date, value: 1);
    await repository.checkIn(habit.id, date, value: 2);

    final logs = await repository.logs(habit.id);
    expect(logs, hasLength(1));
    expect(logs.single.value, 2);
  });

  test('concurrent check-ins keep one daily row and record each update',
      () async {
    final habit = await repository.create(const HabitDraft(name: '阅读'));
    final date = DateTime(2026, 8, 8);
    final otherRepository = HabitRepository(database);

    await Future.wait([
      repository.checkIn(habit.id, date, value: 2),
      otherRepository.checkIn(habit.id, date, value: 2),
    ]);
    final created = (await repository.logs(habit.id)).single;
    expect(created.value, 2);

    await Future.wait([
      repository.checkIn(habit.id, date, value: 0),
      otherRepository.checkIn(habit.id, date, value: 0),
    ]);
    final skipped = (await repository.logs(habit.id)).single;
    expect(skipped.id, created.id);
    expect(skipped.version, created.version + 2);
    expect(skipped.status, 'SKIPPED');
    expect(skipped.value, 0);
    final changes = await database.select(database.changeLogs).get();
    expect(
      changes
          .where((log) => log.entityId == skipped.id)
          .map((log) => log.operation),
      unorderedEquals(['CREATE', 'UPDATE', 'UPDATE', 'UPDATE']),
    );
  });

  test('concurrent check-ins work across independent WAL connections',
      () async {
    final directory = await Directory.systemTemp.createTemp('habit_concurrency');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/habits.sqlite');
    final first = AppDatabase.forTesting(NativeDatabase.createInBackground(file));
    addTearDown(first.close);
    await first.customSelect('PRAGMA journal_mode = WAL').get();
    final firstRepository = HabitRepository(first);
    final habit = await firstRepository.create(const HabitDraft(name: '阅读'));
    final second = AppDatabase.forTesting(NativeDatabase.createInBackground(file));
    addTearDown(second.close);
    final secondRepository = HabitRepository(second);
    await secondRepository.get(habit.id);

    for (var day = 1; day <= 6; day++) {
      final date = DateTime(2026, 8, day);
      await Future.wait([
        firstRepository.checkIn(habit.id, date, value: 2),
        secondRepository.checkIn(habit.id, date, value: 2),
      ]);
    }

    final logs = await secondRepository.logs(habit.id);
    expect(logs, hasLength(6));
    expect(logs.map((log) => log.version), everyElement(2));
    expect(logs.map((log) => log.value), everyElement(2));
  });
  test('streak and weekly progress are derived from logs', () async {
    final habit = await repository.create(const HabitDraft(name: '阅读'));
    await repository.checkIn(habit.id, DateTime(2026, 8, 6));
    await repository.checkIn(habit.id, DateTime(2026, 8, 7));
    await repository.checkIn(habit.id, DateTime(2026, 8, 8));

    expect(await repository.streak(habit.id, DateTime(2026, 8, 8)), 3);
    expect(
      await repository.weeklyProgress(habit.id, DateTime(2026, 8, 8)),
      closeTo(3 / 7, 0.001),
    );
  });

  test('habit can be updated and archived', () async {
    final habit = await repository.create(const HabitDraft(name: 'old'));
    final updated = await repository.update(
      habit.id,
      const HabitDraft(
        name: 'new',
        scheduleRule: 'WEEKDAYS',
        targetCount: 2,
        reminderPolicy: '20:30',
      ),
    );
    expect(updated.name, 'new');
    expect(updated.targetCount, 2);
    await repository.archive(habit.id);
    expect(await repository.list(), isEmpty);
  });

  test('archived habit can be restored and deleted habit stays hidden',
      () async {
    final habit = await repository.create(const HabitDraft(name: '阅读'));
    await repository.archive(habit.id);
    expect((await repository.list(activeOnly: false)).single.active, isFalse);

    await repository.restore(habit.id);
    expect((await repository.list()).single.active, isTrue);

    await repository.delete(habit.id);
    expect(await repository.list(activeOnly: false), isEmpty);
  });

  test('fixed weekday progress ignores off-schedule logs and partial targets',
      () async {
    for (final rule in ['WEEKDAY_SET:1,3,5', 'WEEKDAYS']) {
      final habit = await repository.create(HabitDraft(
        name: rule, scheduleRule: rule, targetCount: 2,
      ));
      await repository.checkIn(habit.id, DateTime(2026, 8, 3), value: 2);
      await repository.checkIn(habit.id, DateTime(2026, 8, 5), value: 1);
      await repository.checkIn(habit.id, DateTime(2026, 8, 8), value: 2);
      expect(await repository.weeklyProgress(habit.id, DateTime(2026, 8, 9)),
          closeTo(rule == 'WEEKDAYS' ? 1 / 5 : 1 / 3, .0001));
    }
  });

  test('weekly count progress accepts arbitrary weekdays', () async {
    final habit = await repository.create(const HabitDraft(
      name: 'weekly', scheduleRule: 'WEEKLY_X:3',
    ));
    for (final day in [4, 6, 8]) {
      await repository.checkIn(habit.id, DateTime(2026, 8, day));
    }
    expect(await repository.weeklyProgress(habit.id, DateTime(2026, 8, 9)), 1);
  });
}
