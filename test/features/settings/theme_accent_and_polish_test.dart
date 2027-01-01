import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lifehub/app/home_screen.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/core/settings/app_settings.dart';
import 'package:lifehub/features/data_hub/presentation/data_hub_page.dart';
import 'package:lifehub/features/settings/presentation/appearance_settings_page.dart';
import 'package:lifehub/features/settings/presentation/my_page.dart';
import 'package:lifehub/shared/ui/actionable_empty_state.dart';
import 'package:lifehub/shared/ui/lifehub_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

AppDatabase createTestDatabase() =>
    AppDatabase.forTesting(NativeDatabase.memory());

void main() {
  setUpAll(() async {
    await initializeDateFormatting('zh_CN');
  });

  test('AppSettingsNotifier persists ThemeAccent, CardStyle, CornerStyle and haptics',
      () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);

    final initial = container.read(appSettingsProvider);
    expect(initial.accent, ThemeAccent.lavender);
    expect(initial.cardStyle, CardStyle.glass);
    expect(initial.cornerStyle, CornerStyle.rounded);
    expect(initial.hapticFeedback, isTrue);

    final notifier = container.read(appSettingsProvider.notifier);
    await notifier.setAccent(ThemeAccent.ocean);
    await notifier.setCardStyle(CardStyle.outlined);
    await notifier.setCornerStyle(CornerStyle.compact);
    await notifier.setHapticFeedback(false);

    final reloaded = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(reloaded.dispose);
    final restored = reloaded.read(appSettingsProvider);
    expect(restored.accent, ThemeAccent.ocean);
    expect(restored.cardStyle, CardStyle.outlined);
    expect(restored.cornerStyle, CornerStyle.compact);
    expect(restored.hapticFeedback, isFalse);
  });

  testWidgets(
      'All ThemeAccent palettes produce valid themes and dark background stays deep',
      (tester) async {
    for (final accent in ThemeAccent.values) {
      final lightTheme = LifeHubTheme.light(accent: accent);
      final darkTheme = LifeHubTheme.dark(accent: accent);

      expect(lightTheme.colorScheme.brightness, Brightness.light);
      expect(darkTheme.colorScheme.brightness, Brightness.dark);
      expect(lightTheme.bottomSheetTheme.showDragHandle, isTrue);
      expect(darkTheme.snackBarTheme.behavior, SnackBarBehavior.floating);

      await tester.pumpWidget(
        MaterialApp(
          theme: darkTheme,
          home: const LifeHubBackground(child: SizedBox.expand()),
        ),
      );
      final box = tester.widget<DecoratedBox>(
        find.descendant(
          of: find.byType(LifeHubBackground),
          matching: find.byType(DecoratedBox),
        ),
      );
      final gradient =
          (box.decoration as BoxDecoration).gradient! as LinearGradient;
      for (final color in gradient.colors) {
        expect(
          color.computeLuminance(),
          lessThan(0.15),
          reason: 'Dark background for ${accent.name} should stay deep',
        );
      }
    }
  });

  testWidgets(
      'MyPage opens AppearanceSettingsPage and updates accent, card style, corner style on 340x820 dark 1.2x',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = createTestDatabase();
    addTearDown(db.close);

    tester.view.physicalSize = const Size(340, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            final s = ref.watch(appSettingsProvider);
            return MediaQuery(
              data: const MediaQueryData(
                size: Size(340, 820),
                textScaler: TextScaler.linear(1.2),
              ),
              child: MaterialApp(
                theme: LifeHubTheme.dark(
                  accent: s.accent,
                  cardStyle: s.cardStyle,
                  cornerStyle: s.cornerStyle,
                ),
                home: const LifeHubBackground(child: MyPage()),
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    // MyPage shows single-row 外观与主题 entry and separate 提醒与引导 section.
    final appearanceEntry = find.byKey(const ValueKey('my_appearance_entry'));
    await tester.ensureVisible(appearanceEntry);
    expect(find.text('外观'), findsOneWidget);
    expect(find.text('提醒与引导'), findsOneWidget);
    await tester.tap(appearanceEntry);
    await tester.pumpAndSettle();

    expect(find.byType(AppearanceSettingsPage), findsOneWidget);
    expect(find.text('实时效果预览'), findsOneWidget);

    final sageSwatch = find.byKey(const ValueKey('theme_accent_sage'));
    await tester.ensureVisible(sageSwatch);
    await tester.tap(sageSwatch);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('简约描边'));
    await tester.tap(find.text('简约描边'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('利落微圆'));
    await tester.tap(find.text('利落微圆'));
    await tester.pumpAndSettle();

    expect(prefs.getString(AppSettings.themeAccentKey), 'sage');
    expect(prefs.getString(AppSettings.cardStyleKey), 'outlined');
    expect(prefs.getString(AppSettings.cornerStyleKey), 'compact');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'DataHubPage has no inline TextField and HomeScreen renders cleanly on 340x820 dark 1.2x',
      (tester) async {
    SharedPreferences.setMockInitialValues({'onboarding_completed': true});
    final prefs = await SharedPreferences.getInstance();
    final db = createTestDatabase();
    addTearDown(db.close);

    tester.view.physicalSize = const Size(340, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
        child: MediaQuery(
          data: const MediaQueryData(
            size: Size(340, 820),
            textScaler: TextScaler.linear(1.2),
          ),
          child: MaterialApp(
            theme: LifeHubTheme.dark(accent: ThemeAccent.rose),
            home: const LifeHubBackground(child: DataHubPage()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
        child: MediaQuery(
          data: const MediaQueryData(
            size: Size(340, 820),
            textScaler: TextScaler.linear(1.2),
          ),
          child: MaterialApp(
            theme: LifeHubTheme.dark(accent: ThemeAccent.amber),
            home: const LifeHubBackground(child: HomeScreen()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('＋'), findsOneWidget);
    expect(find.byType(ActionableEmptyState), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
