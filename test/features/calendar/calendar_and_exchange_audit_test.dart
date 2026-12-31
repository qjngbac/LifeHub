import 'dart:io';

import 'package:drift/native.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/core/time/date_keys.dart';
import 'package:lifehub/features/calendar/domain/ics_codec.dart';
import 'package:lifehub/features/calendar/presentation/calendar_exchange_page.dart';
import 'package:lifehub/features/calendar/presentation/calendar_page.dart';
import 'package:lifehub/features/event/data/event_repository.dart';
import 'package:lifehub/shared/ui/lifehub_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void _useNarrowViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(340, 820);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Widget _darkNarrowApp({
  required Widget home,
  required AppDatabase database,
  SharedPreferences? preferences,
}) {
  return ProviderScope(
    key: UniqueKey(),
    overrides: [
      databaseProvider.overrideWithValue(database),
      if (preferences != null)
        sharedPreferencesProvider.overrideWithValue(preferences),
    ],
    child: MaterialApp(
      theme: LifeHubTheme.dark(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(1.2)),
        child: child!,
      ),
      home: home,
    ),
  );
}

class _FakeIcsImportPicker extends FilePicker {
  _FakeIcsImportPicker(this.filePath, this.size);
  final String filePath;
  final int size;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    return FilePickerResult([
      PlatformFile(
        name: 'import.ics',
        size: size,
        path: filePath,
      ),
    ]);
  }
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await initializeDateFormatting('zh_CN');
  });

  group('CalendarPage 与 EventForm 暗黑 340px 1.2x 回归', () {
    testWidgets('窄屏下 CalendarPage 与 EventForm 打开日期选择器均无溢出',
        (tester) async {
      _useNarrowViewport(tester);
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      await tester.pumpWidget(
        _darkNarrowApp(
          database: db,
          preferences: preferences,
          home: const CalendarPage(),
        ),
      );
      await tester.pumpAndSettle();

      // 1) CalendarPage 顶栏“选择日期”打开窄屏安全 DatePicker
      await tester.tap(find.byTooltip('选择日期'));
      await tester.pumpAndSettle();
      expect(find.byType(DatePickerDialog), findsOneWidget);
      expect(tester.takeException(), isNull);
      final cancelLabel = MaterialLocalizations.of(
        tester.element(find.byType(DatePickerDialog)),
      ).cancelButtonLabel;
      await tester.tap(find.widgetWithText(TextButton, cancelLabel));
      await tester.pumpAndSettle();

      // 2) 新建日程表单打开“选择开始日期”同样无溢出
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      expect(find.text('新建日程'), findsOneWidget);
      await tester.tap(find.byTooltip('选择开始日期'));
      await tester.pumpAndSettle();
      expect(find.byType(DatePickerDialog), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.widgetWithText(TextButton, cancelLabel));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('月视图日期条无对勾无溢出，点选日期实时过滤列表并可切回全月', (tester) async {
      _useNarrowViewport(tester);
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      final now = DateTime.now();
      final day1 = DateTime(now.year, now.month, 1, 10, 0);
      final day2 = DateTime(now.year, now.month, 2, 14, 0);
      final repo = EventRepository(db);
      await repo.create(
        EventDraft(
          title: '一号例会',
          start: day1,
          end: day1.add(const Duration(hours: 1)),
        ),
      );
      await repo.create(
        EventDraft(
          title: '二号评审',
          start: day2,
          end: day2.add(const Duration(hours: 1)),
        ),
      );

      await tester.pumpWidget(
        _darkNarrowApp(
          database: db,
          preferences: preferences,
          home: const CalendarPage(),
        ),
      );
      await tester.pumpAndSettle();

      // 切换到月视图，默认显示全月两项日程
      await tester.tap(find.text('月'));
      await tester.pumpAndSettle();
      expect(find.text('全月'), findsOneWidget);
      expect(find.text('一号例会'), findsOneWidget);
      expect(find.text('二号评审'), findsOneWidget);

      // 所有 ChoiceChip 均关闭对勾避免窄屏拥挤
      final chips =
          tester.widgetList<ChoiceChip>(find.byType(ChoiceChip)).toList();
      expect(chips, isNotEmpty);
      expect(chips.every((chip) => chip.showCheckmark == false), isTrue);

      // 点选“1”号，列表过滤只显示一号例会，标题包含“· 1日”
      final day1Chip = find.widgetWithText(ChoiceChip, '1');
      await tester.tap(day1Chip);
      await tester.pumpAndSettle();
      expect(find.textContaining('· 1日'), findsOneWidget);
      expect(find.text('一号例会'), findsOneWidget);
      expect(find.text('二号评审'), findsNothing);

      // 再次点击“全月”恢复整月展示
      await tester.tap(find.widgetWithText(ChoiceChip, '全月'));
      await tester.pumpAndSettle();
      expect(find.textContaining('· 1日'), findsNothing);
      expect(find.text('一号例会'), findsOneWidget);
      expect(find.text('二号评审'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('删除确认按钮暗黑前景为 onError 且文案准确说明进入最近删除', (tester) async {
      _useNarrowViewport(tester);
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      final now = DateTime.now();
      final todayStart = DateTime(now.year, now.month, now.day, 15, 0);
      final repo = EventRepository(db);
      final created = await repo.create(
        EventDraft(
          title: '待删除日程',
          start: todayStart,
          end: todayStart.add(const Duration(hours: 1)),
        ),
      );

      await tester.pumpWidget(
        _darkNarrowApp(
          database: db,
          preferences: preferences,
          home: const CalendarPage(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('待删除日程'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除日程'));
      await tester.pumpAndSettle();

      // 校验软删除说明文案与暗黑 onError 前景色
      expect(find.textContaining('归档 → 最近删除'), findsOneWidget);
      expect(find.textContaining('30 天内恢复'), findsOneWidget);
      final deleteButtonFinder = find.widgetWithText(FilledButton, '删除');
      final deleteButton = tester.widget<FilledButton>(deleteButtonFinder);
      final scheme =
          Theme.of(tester.element(deleteButtonFinder)).colorScheme;
      expect(
        deleteButton.style?.backgroundColor?.resolve(<WidgetState>{}),
        scheme.error,
      );
      expect(
        deleteButton.style?.foregroundColor?.resolve(<WidgetState>{}),
        scheme.onError,
      );

      await tester.tap(deleteButtonFinder);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      final stored = await repo.get(created.id);
      expect(stored.deletedAt, isNotNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('日程加载失败时提供错误图标与重试按钮', (tester) async {
      _useNarrowViewport(tester);
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      await db.customStatement('DROP TABLE events');

      await tester.pumpWidget(
        _darkNarrowApp(
          database: db,
          preferences: preferences,
          home: const CalendarPage(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.text('日程加载失败，请稍后重试'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, '重试'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('CalendarExchangePage 时区校正、预览格式化与提醒重建回归', () {
    test('全天日程导入草稿使用本地时区计算 localDate，避免跨时区偏移', () {
      final offset = DateTime.now().timeZoneOffset;
      // 构造一个在非零时区下 UTC 日期与本地日期不同的时间戳
      final utcStart = offset.inMinutes >= 0
          ? DateTime.utc(2026, 12, 19, 23, 30)
          : DateTime.utc(2026, 12, 20, 0, 30);
      final item = CalendarExchangeItem(
        uid: 'all-day-tz-test',
        title: '跨时区全天日程',
        start: utcStart,
        end: utcStart.add(const Duration(days: 1)),
        allDay: true,
      );
      final draft = buildImportedEventDraft(item);
      expect(draft.localDate, DateKeys.toLocalDateKey(utcStart.toLocal()));
      if (offset.inHours.abs() >= 1) {
        final wrongUtcKey =
            utcStart.year * 10000 + utcStart.month * 100 + utcStart.day;
        expect(draft.localDate, isNot(wrongUtcKey));
      }
    });

    test('预览时间格式化覆盖单日全天、多日全天与同日/跨日时段且无毫秒后缀', () {
      final singleAllDay = formatExchangePreviewTime(
        CalendarExchangeItem(
          uid: '1',
          title: '单日全天',
          start: DateTime(2026, 12, 20),
          end: DateTime(2026, 12, 21),
          allDay: true,
        ),
      );
      expect(singleAllDay, '2026-12-20 · 全天');

      final multiAllDay = formatExchangePreviewTime(
        CalendarExchangeItem(
          uid: '2',
          title: '多日全天',
          start: DateTime(2026, 12, 20),
          end: DateTime(2026, 12, 23),
          allDay: true,
        ),
      );
      expect(multiAllDay, '2026-12-20 至 2026-12-22 · 全天');

      final sameDayTimed = formatExchangePreviewTime(
        CalendarExchangeItem(
          uid: '3',
          title: '同日会议',
          start: DateTime(2026, 12, 20, 9, 30),
          end: DateTime(2026, 12, 20, 11, 0),
        ),
      );
      expect(sameDayTimed, '2026-12-20 09:30–11:00');
      expect(sameDayTimed, isNot(contains('.000')));

      final crossDayTimed = formatExchangePreviewTime(
        CalendarExchangeItem(
          uid: '4',
          title: '跨夜值班',
          start: DateTime(2026, 12, 20, 22, 0),
          end: DateTime(2026, 12, 21, 2, 30),
        ),
      );
      expect(crossDayTimed, '2026-12-20 22:00 – 2026-12-21 02:30');
    });

    testWidgets('暗黑 340px 1.2x 下导入 ICS 展示格式化时间、落库并刷新提醒',
        (tester) async {
      _useNarrowViewport(tester);
      SharedPreferences.setMockInitialValues({});
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      final tomorrow = DateTime.now().add(const Duration(days: 1));
      final dayStr = DateFormat('yyyyMMdd').format(tomorrow);
      final nextDayStr =
          DateFormat('yyyyMMdd').format(tomorrow.add(const Duration(days: 1)));
      final icsContent = [
        'BEGIN:VCALENDAR',
        'VERSION:2.0',
        'BEGIN:VEVENT',
        'UID:ics-allday-1',
        'SUMMARY:全天峰会',
        'DTSTART;VALUE=DATE:$dayStr',
        'DTEND;VALUE=DATE:$nextDayStr',
        'END:VEVENT',
        'BEGIN:VEVENT',
        'UID:ics-timed-1',
        'SUMMARY:项目同步会',
        'DTSTART:${dayStr}T100000',
        'DTEND:${dayStr}T113000',
        'END:VEVENT',
        'END:VCALENDAR',
      ].join('\r\n');

      late Directory tempDir;
      late File icsFile;
      late int fileSize;
      await tester.runAsync(() async {
        tempDir = await Directory.systemTemp.createTemp('lifehub_ics_');
        icsFile = File('${tempDir.path}/sample.ics');
        await icsFile.writeAsString(icsContent);
        fileSize = await icsFile.length();
      });
      addTearDown(() async {
        if (tempDir.existsSync()) {
          await tempDir.delete(recursive: true);
        }
      });

      FilePicker.platform = _FakeIcsImportPicker(
        icsFile.path,
        fileSize,
      );
      addTearDown(() => FilePicker.platform = FilePickerIO());

      await tester.pumpWidget(
        _darkNarrowApp(
          database: db,
          home: const CalendarExchangePage(),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> pumpIOUntil(Finder finder) async {
        for (var attempt = 0; attempt < 60; attempt++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)),
          );
          await tester.pump(const Duration(milliseconds: 50));
          if (finder.evaluate().isNotEmpty) return;
        }
      }

      await tester.runAsync(() => tester.tap(find.text('导入 ICS 文件')));
      await pumpIOUntil(find.text('预览 2 项日程'));
      await tester.pumpAndSettle();

      final expectedDate = DateFormat('yyyy-MM-dd').format(tomorrow);
      expect(find.text('预览 2 项日程'), findsOneWidget);
      expect(find.text('$expectedDate · 全天'), findsOneWidget);
      expect(find.text('$expectedDate 10:00–11:30'), findsOneWidget);
      expect(find.textContaining('.000'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.runAsync(
        () => tester.tap(find.widgetWithText(FilledButton, '确认导入')),
      );
      await pumpIOUntil(find.text('已导入 2 项'));

      expect(
        find.text('已导入 2 项'),
        findsOneWidget,
        reason: tester
            .widgetList<Text>(find.byType(Text))
            .map((t) => t.data)
            .join(' | '),
      );
      final events = await EventRepository(db).occurrencesWindow(
        DateTime(tomorrow.year, tomorrow.month, tomorrow.day),
        DateTime(tomorrow.year, tomorrow.month, tomorrow.day + 2),
      );
      expect(events.map((e) => e.event.title), containsAll(['全天峰会', '项目同步会']));
      final allDayEvent =
          events.firstWhere((e) => e.event.title == '全天峰会').event;
      expect(allDayEvent.localDate, DateKeys.toLocalDateKey(tomorrow));
      expect(tester.takeException(), isNull);
    });
  });
}
