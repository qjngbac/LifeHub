import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/search/application/search_history_preferences.dart';
import 'package:lifehub/features/search/presentation/search_page.dart';
import 'package:lifehub/shared/ui/lifehub_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('SearchHistoryPreferences adds, deduplicates, removes single and clears',
      () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = SearchHistoryPreferences(prefs);

    expect(store.load(), isEmpty);
    await store.add('牙膏');
    await store.add('牛奶');
    await store.add('牙膏');
    expect(store.load(), ['牙膏', '牛奶']);

    await store.remove('牙膏');
    expect(store.load(), ['牛奶']);

    await store.clear();
    expect(store.load(), isEmpty);
  });

  testWidgets(
      'SearchPage shows compact inline history chips with single delete, clear all, and type filter in dark 340px 1.2x',
      (tester) async {
    tester.view.physicalSize = const Size(340, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({
      SearchHistoryPreferences.storageKey: ['牙膏', '周报', '机票'],
    });
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    await db.into(db.tasks).insert(TasksCompanion.insert(title: '买蓝莓酱任务'));
    await db
        .into(db.lists)
        .insert(ListsCompanion.insert(title: '蓝莓酱采购清单'));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
        child: MaterialApp(
          theme: LifeHubTheme.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.2)),
            child: child!,
          ),
          home: const SearchPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('最近搜索'), findsOneWidget);
    expect(find.text('全部删除'), findsOneWidget);
    expect(find.byType(InputChip), findsNWidgets(3));

    // Confirm chips adapt to text width and sit side-by-side (not full-row).
    final firstChipSize = tester.getSize(find.byType(InputChip).first);
    final firstChipTop = tester.getTopLeft(find.byType(InputChip).first).dy;
    final secondChipTop = tester.getTopLeft(find.byType(InputChip).at(1)).dy;
    expect(firstChipSize.width, lessThan(180));
    expect(firstChipTop, equals(secondChipTop));

    // Single-tap delete removes only '牙膏'.
    await tester.tap(find.byTooltip('删除 牙膏'));
    await tester.pumpAndSettle();
    expect(find.text('牙膏'), findsNothing);
    expect(find.text('周报'), findsOneWidget);
    expect(find.text('机票'), findsOneWidget);

    // Clear all removes remaining history.
    await tester.tap(find.text('全部删除'));
    await tester.pumpAndSettle();
    expect(find.byType(InputChip), findsNothing);
    expect(find.text('输入关键词开始搜索'), findsOneWidget);

    // Typing alone should not trigger search until user submits (presses Enter).
    final field = find.descendant(
      of: find.byType(SearchBar),
      matching: find.byType(TextField),
    );
    await tester.enterText(field, '蓝莓酱');
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('全部 (2)'), findsNothing);

    // Submit via keyboard search action -> results + category chips + saved to history.
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
      if (find.text('全部 (2)').evaluate().isNotEmpty) break;
    }

    expect(find.text('全部 (2)'), findsOneWidget);
    expect(find.text('任务 (1)'), findsOneWidget);
    expect(find.text('清单 (1)'), findsOneWidget);
    expect(find.text('买蓝莓酱任务'), findsOneWidget);
    expect(find.text('蓝莓酱采购清单'), findsOneWidget);

    await tester.ensureVisible(find.text('清单 (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清单 (1)'));
    await tester.pumpAndSettle();
    expect(find.text('买蓝莓酱任务'), findsNothing);
    expect(find.text('蓝莓酱采购清单'), findsOneWidget);

    // Clearing search returns to history containing the submitted term.
    await tester.tap(find.byTooltip('清空搜索'));
    await tester.pumpAndSettle();
    expect(find.text('最近搜索'), findsOneWidget);
    expect(find.text('蓝莓酱'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
