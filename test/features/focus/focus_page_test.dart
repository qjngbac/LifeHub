import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifehub/app/app.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/focus/application/focus_controller.dart';
import 'package:lifehub/features/focus/application/focus_deadline_monitor.dart';
import 'package:lifehub/features/focus/application/white_noise_service.dart';
import 'package:lifehub/features/focus/data/focus_repository.dart';
import 'package:lifehub/features/focus/presentation/focus_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('lifehub/white_noise');
  const notificationChannel =
      MethodChannel('dexterous.com/flutter/local_notifications');

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(notificationChannel, (_) async => true);
  });

  tearDown(() async {
    await WhiteNoiseService.instance.stop();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(notificationChannel, null);
  });

  Future<void> pumpApp(WidgetTester tester, AppDatabase database) async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(database),
        sharedPreferencesProvider.overrideWithValue(preferences),
      ],
      child: const LifeHubApp(),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('app startup settles an overdue countdown without the focus page',
      (tester) async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = FocusRepository(database);
    final start = DateTime.now().subtract(const Duration(minutes: 10));
    final session = await repository.start(
      const FocusDraft(plannedMinutes: 1),
      now: start,
    );

    await pumpApp(tester, database);

    expect(find.byType(FocusPage), findsNothing);
    final saved = await repository.get(session.id);
    expect(saved.status, FocusStatus.finished);
    expect(saved.endedAt, start.add(const Duration(minutes: 1)).millisecondsSinceEpoch);
    expect(saved.actualMinutes, 1);
  });

  testWidgets('app resume reconciles the persisted countdown without the focus page',
      (tester) async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = FocusRepository(database);
    await pumpApp(tester, database);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    final session = await repository.start(
      const FocusDraft(plannedMinutes: 1),
      now: DateTime.now().subtract(const Duration(minutes: 10)),
    );

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(find.byType(FocusPage), findsNothing);
    expect((await repository.get(session.id)).status, FocusStatus.finished);
  });

  testWidgets('app keeps its native alarm aligned with the persisted session',
      (tester) async {
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    final pending = <int, Object?>{};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(notificationChannel, (call) async {
      if (call.method == 'zonedSchedule') {
        final args = call.arguments as Map;
        pending[args['id'] as int] = args['scheduledDateTime'];
      } else if (call.method == 'cancel') {
        pending.remove((call.arguments as Map)['id']);
      }
      return true;
    });
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = FocusRepository(database);
    await pumpApp(tester, database);
    final monitor = ProviderScope.containerOf(tester.element(find.byType(MaterialApp)))
        .read(focusDeadlineMonitorProvider);

    final started = DateTime.now();
    final session = await repository.start(
      const FocusDraft(plannedMinutes: 25),
      now: started,
    );
    await monitor.refresh();
    await tester.pumpAndSettle();
    final alarm = pending.entries.single;
    expect(alarm.value, isNotNull);

    await repository.pause(session.id, now: started);
    await monitor.refresh();
    await tester.pumpAndSettle();
    expect(pending, isEmpty);

    await repository.resume(session.id,
        now: started.add(const Duration(minutes: 3)));
    await monitor.refresh();
    await tester.pumpAndSettle();
    expect(pending.keys.single, alarm.key);
    expect(pending[alarm.key], isNot(alarm.value));

    await repository.discard(session.id);
    await monitor.refresh();
    await tester.pumpAndSettle();
    expect(pending, isEmpty);

    await repository.start(const FocusDraft(plannedMinutes: 25));
    await monitor.refresh();
    expect(pending, isNotEmpty);
    await database.delete(database.focusSessions).go();
    final restored = await repository.start(
      const FocusDraft(plannedMinutes: 25),
      now: started.subtract(const Duration(minutes: 30)),
    );
    await monitor.refresh();
    expect((await repository.get(restored.id)).status, FocusStatus.finished);
    expect(pending, isEmpty);
    await tester.pumpWidget(const SizedBox());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('fullscreen resume updates controller and completes at deadline',
      (tester) async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = FocusRepository(database);
    final started = DateTime.now().toUtc();
    final session = await repository.start(
      const FocusDraft(plannedMinutes: 1),
      now: started,
    );
    await repository.pause(session.id, now: started);
    var completions = 0;
    final controller = FocusController(
      repository,
      onCompleted: (_) async => completions++,
    );
    final paused = (await controller.load())!;
    await tester.pumpWidget(MaterialApp(
        home: FullscreenClockPage(
      session: paused,
      repository: repository,
      controller: controller,
    )));
    await tester.tap(find.byIcon(Icons.play_arrow));
    await tester.pumpAndSettle();

    expect(controller.session!.status, FocusStatus.running);
    expect(
        await controller.tick(started.add(const Duration(minutes: 2))), isTrue);
    expect((await repository.get(session.id)).status, FocusStatus.finished);
    expect(completions, 1);
    await tester.pumpWidget(const SizedBox());
  });

  for (final mode in [FocusMode.countdown, FocusMode.stopwatch]) {
    testWidgets('returning from fullscreen retains resumed $mode state',
        (tester) async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final repository = FocusRepository(database);
      final session = await repository.start(FocusDraft(
        plannedMinutes: mode == FocusMode.stopwatch ? 0 : 25,
        mode: mode,
      ));
      await repository.pause(session.id);
      await tester.pumpWidget(ProviderScope(
        overrides: [databaseProvider.overrideWithValue(database)],
        child: const MaterialApp(home: FocusPage()),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('全屏沉浸大时钟'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.play_arrow));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.fullscreen_exit));
      await tester.pumpAndSettle();

      expect(find.text('暂停'), findsOneWidget);
      expect(find.text('继续'), findsNothing);
      await tester.tap(find.text('暂停'));
      await tester.pumpAndSettle();
      expect((await repository.get(session.id)).status, FocusStatus.paused);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('white noise failure is visible and the same sound can retry',
      (tester) async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    var attempts = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'play' && ++attempts == 1) {
        throw PlatformException(code: 'AUDIO_ERROR', message: 'prepare failed');
      }
      return true;
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(database)],
      child: const MaterialApp(home: FocusPage()),
    ));
    await tester.pumpAndSettle();
    final rainChip = find.widgetWithText(ChoiceChip, '细雨');
    await tester.ensureVisible(rainChip);
    await tester.tap(rainChip);
    await tester.pumpAndSettle();

    expect(find.text('白噪音播放失败，请重试'), findsOneWidget);
    expect(WhiteNoiseService.instance.currentSoundId, isNull);
    expect(WhiteNoiseService.instance.isPlaying, isFalse);
    await tester.tap(rainChip);
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(WhiteNoiseService.instance.currentSoundId, 'rain');
    expect(WhiteNoiseService.instance.isPlaying, isTrue);
    expect(find.text('播放中'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
