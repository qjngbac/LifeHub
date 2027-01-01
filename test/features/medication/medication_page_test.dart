import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/medication/data/medication_repository.dart';
import 'package:lifehub/features/medication/presentation/medication_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const notificationChannel =
      MethodChannel('dexterous.com/flutter/local_notifications');
  setUpAll(AndroidFlutterLocalNotificationsPlugin.registerWith);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMethodCallHandler(notificationChannel, (call) async {
      return switch (call.method) {
        'initialize' => true,
        'canScheduleExactNotifications' => false,
        'pendingNotificationRequests' => const <Object>[],
        _ => null,
      };
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(notificationChannel, null));

  for (final (stored, recovered) in [
    ('malformed JSON', <String>[]),
    ('{"time":"08:00"}', <String>[]),
    ('["7:05",42,"25:00",null,"20:30","07:05"]', ['07:05', '20:30']),
  ]) {
    testWidgets('invalid stored reminder times remain editable: $stored',
        (tester) async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final repository = MedicationRepository(database);
      final plan = await repository.createPlan(MedicationPlanDraft(
        name: '原有计划',
        startDate: DateTime.now(),
        reminderTimes: const ['08:00'],
      ));
      await (database.update(database.medicationPlans)
            ..where((row) => row.id.equals(plan.id)))
          .write(MedicationPlansCompanion(reminderTimesJson: Value(stored)));

      await tester.pumpWidget(ProviderScope(
        overrides: [databaseProvider.overrideWithValue(database)],
        child: const MaterialApp(home: MedicationPage()),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('原有计划'), findsOneWidget);
      expect(find.textContaining('有误'), findsOneWidget);
      expect(find.textContaining('25:00'), findsNothing);
      for (final time in recovered) {
        expect(find.text('$time 打卡'), findsOneWidget);
      }

      if (recovered.isNotEmpty) {
        await tester.tap(find.byType(PopupMenuButton<String>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('停用提醒'));
        await tester.pumpAndSettle();
        final disabled = await repository.getPlan(plan.id);
        expect(disabled.active, isFalse);
        expect(disabled.reminderTimesJson, stored);
      }

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      final timeField = find.byWidgetPredicate(
        (widget) => widget is TextField &&
            widget.decoration?.labelText == '时间，用逗号分隔',
      );
      expect(tester.widget<TextField>(timeField).controller!.text,
          recovered.join(','));
      expect((await repository.getPlan(plan.id)).reminderTimesJson, stored);

      if (recovered.isEmpty) {
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        expect((await repository.getPlan(plan.id)).reminderTimesJson, stored);
        return;
      }
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('有误'), findsNothing);
      expect(repository.reminderTimes(await repository.getPlan(plan.id)), recovered);
    });
  }

  testWidgets('only plans active today expose normal check-in buttons',
      (tester) async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = MedicationRepository(database);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    await repository.createPlan(MedicationPlanDraft(
      name: '未来计划', startDate: today.add(const Duration(days: 1)),
      reminderTimes: const ['08:00'],
    ));
    await repository.createPlan(MedicationPlanDraft(
      name: '已结束计划', startDate: today.subtract(const Duration(days: 2)),
      endDate: today.subtract(const Duration(days: 1)),
      reminderTimes: const ['09:00'],
    ));
    await repository.createPlan(MedicationPlanDraft(
      name: '当前计划', startDate: today, endDate: today,
      reminderTimes: const ['10:00'],
    ));
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(database)],
      child: const MaterialApp(home: MedicationPage()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('未来计划'), findsOneWidget);
    expect(find.text('已结束计划'), findsOneWidget);
    expect(find.text('08:00 打卡'), findsNothing);
    expect(find.text('09:00 打卡'), findsNothing);
    expect(find.text('10:00 打卡'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
