import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/entertainment/data/entertainment_repository.dart';
import 'package:lifehub/features/entertainment/domain/entertainment_models.dart';
import 'package:lifehub/features/entertainment/presentation/entertainment_page.dart';
import 'package:lifehub/features/household/data/household_repository.dart';
import 'package:lifehub/features/household/data/maintenance_repository.dart';
import 'package:lifehub/features/household/presentation/household_page.dart';
import 'package:lifehub/features/household/presentation/maintenance_page.dart';
import 'package:lifehub/features/medication/data/medication_repository.dart';
import 'package:lifehub/features/medication/presentation/emergency_card_page.dart';
import 'package:lifehub/features/medication/presentation/medication_page.dart';
import 'package:lifehub/features/weather/data/weather_repository.dart';
import 'package:lifehub/features/weather/presentation/weather_locations_page.dart';
import 'package:lifehub/shared/ui/lifehub_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _darkNarrowApp({
  required Widget home,
  AppDatabase? database,
}) {
  final app = MaterialApp(
    theme: LifeHubTheme.dark(),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: const TextScaler.linear(1.2)),
      child: child!,
    ),
    home: home,
  );
  if (database == null) return app;
  return ProviderScope(
    overrides: [databaseProvider.overrideWithValue(database)],
    child: app,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('笑话与故事详情页在暗黑窄屏大字号下无溢出，且切下一条会重置谜底', (tester) async {
    await tester.binding.setSurfaceSize(const Size(340, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({});
    final repository = EntertainmentRepository(
      preferences: await SharedPreferences.getInstance(),
    );
    const items = [
      EntertainmentItem(
        id: 'r1',
        categoryId: 'riddle',
        category: '脑筋急转弯',
        group: 'joke',
        contentType: 'riddle',
        title: '什么门永远关不上？',
        body: '答案：球门',
        estimatedReadSeconds: 8,
      ),
      EntertainmentItem(
        id: 'r2',
        categoryId: 'riddle',
        category: '脑筋急转弯',
        group: 'joke',
        contentType: 'riddle',
        title: '什么瓜不能吃？',
        body: '答案：傻瓜',
        estimatedReadSeconds: 8,
      ),
    ];

    await tester.pumpWidget(
      _darkNarrowApp(
        home: EntertainmentItemPage(
          item: items.first,
          items: items,
          repository: repository,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('点击揭晓答案'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('点击揭晓答案'));
    await tester.pumpAndSettle();
    expect(find.text('球门'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, '下一条'));
    await tester.pumpAndSettle();
    expect(find.text('什么瓜不能吃？'), findsOneWidget);
    expect(find.text('点击揭晓答案'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('天气地区页在暗黑窄屏大字号下展示主城与备用城市且无溢出', (tester) async {
    await tester.binding.setSurfaceSize(const Size(340, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final repo = WeatherRepository(database);

    await repo.saveLocation(
      const WeatherLocationDraft(
        name: '呼和浩特市赛罕区',
        country: '中国',
        admin1: '内蒙古自治区',
        admin2: '呼和浩特市',
        latitude: 40.79,
        longitude: 111.70,
        timezone: 'Asia/Shanghai',
      ),
      makeDefault: true,
    );
    await repo.saveLocation(
      const WeatherLocationDraft(
        name: '昆明市呈贡区',
        country: '中国',
        admin1: '云南省',
        admin2: '昆明市',
        latitude: 24.89,
        longitude: 102.80,
        timezone: 'Asia/Shanghai',
      ),
      makeDefault: false,
    );

    await tester.pumpWidget(
      _darkNarrowApp(database: database, home: const WeatherLocationsPage()),
    );
    await tester.pumpAndSettle();

    expect(find.text('呼和浩特市赛罕区'), findsWidgets);
    expect(find.text('昆明市呈贡区'), findsOneWidget);
    expect(find.text('设为主城'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('家庭物品与周期维护页在暗黑窄屏大字号下展示汇总与状态标签无溢出', (tester) async {
    await tester.binding.setSurfaceSize(const Size(340, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final now = DateTime.now();
    final houseRepo = HouseholdRepository(database);
    await houseRepo.create(
      HouseholdDraft(
        name: '洗烘一体滚筒洗衣机',
        brandModel: '西门子 iQ500',
        purchaseAmountMinor: 529900,
        warrantyEndDate: now.add(const Duration(days: 120)),
      ),
    );
    await houseRepo.create(
      HouseholdDraft(
        name: '净水器前置滤芯',
        itemKind: HouseholdItemKind.consumable,
        quantity: 1,
        minimumQuantity: 2,
        unit: '支',
        expiryDate: now.add(const Duration(days: 10)),
      ),
    );

    await tester.pumpWidget(
      _darkNarrowApp(database: database, home: const HouseholdPage()),
    );
    await tester.pumpAndSettle();

    expect(find.text('物品总数'), findsOneWidget);
    expect(find.text('洗烘一体滚筒洗衣机'), findsOneWidget);
    expect(find.text('净水器前置滤芯'), findsOneWidget);
    expect(find.text('需补货'), findsOneWidget);
    expect(tester.takeException(), isNull);

    final maintRepo = MaintenanceRepository(database);
    await maintRepo.create(
      MaintenanceDraft(
        title: '清洗客厅空调滤网',
        intervalDays: 90,
        nextDueAt: now.subtract(const Duration(days: 2)),
      ),
    );

    await tester.pumpWidget(
      _darkNarrowApp(database: database, home: const MaintenancePage()),
    );
    await tester.pumpAndSettle();

    expect(find.text('清洗客厅空调滤网'), findsOneWidget);
    expect(find.text('已逾期 2 天'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('用药提醒与急救卡在暗黑窄屏大字号下展示打卡进度与关键信息无溢出', (tester) async {
    await tester.binding.setSurfaceSize(const Size(340, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final repo = MedicationRepository(database);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    final plan = await repo.createPlan(
      MedicationPlanDraft(
        name: '维生素D3软胶囊',
        instructions: '午饭后温水送服',
        startDate: today,
        reminderTimes: const ['08:30', '20:30'],
      ),
    );
    await repo.checkIn(plan.id, today, 8 * 60 + 30);

    await tester.pumpWidget(
      _darkNarrowApp(database: database, home: const MedicationPage()),
    );
    await tester.pumpAndSettle();

    expect(find.text('今日用药打卡进度'), findsOneWidget);
    expect(find.text('1 / 2 次'), findsOneWidget);
    expect(find.text('08:30 已打卡'), findsOneWidget);
    expect(find.text('20:30 打卡'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await repo.saveEmergencyCard(
      EmergencyCardDraft(
        name: '林晓明',
        birthDate: DateTime(1998, 6, 15),
        bloodType: 'O 型',
        allergies: '青霉素过敏',
        emergencyContacts: '林母 · 13800138000',
      ),
    );

    await tester.pumpWidget(
      _darkNarrowApp(database: database, home: const EmergencyCardPage()),
    );
    await tester.pumpAndSettle();

    expect(find.text('林晓明'), findsOneWidget);
    expect(find.text('O 型'), findsOneWidget);
    expect(find.text('青霉素过敏'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
