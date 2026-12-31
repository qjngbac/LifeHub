import 'dart:async';
import 'dart:convert' show utf8;

import 'package:drift/drift.dart'
    show ApplyInterceptor, QueryExecutor, QueryInterceptor;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/library/data/saved_item_repository.dart';
import 'package:lifehub/features/library/presentation/note_edit_page.dart';

/// 便签"后台被划掉内容全丢"的回归测试。
///
/// 用户场景：打开便签写了一些字，没点返回，直接在最近任务里把 App 划掉。
/// 修复前：保存只挂在返回 / 关闭编辑页上，进程一死内容全丢。
/// 修复后：App 一进入后台（inactive / paused）就落库。
Finder get _contentField => find.byWidgetPredicate(
  (widget) =>
      widget is TextField && widget.controller is NoteTextEditingController,
);

class _DatabaseGate extends QueryInterceptor {
  final _release = Completer<void>();
  bool holdNoteUpdate = false;
  bool holdTagRead = false;
  bool failNoteUpdate = false;
  bool entered = false;

  void release() => _release.complete();

  @override
  Future<int> runUpdate(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    if (statement.startsWith('UPDATE "saved_items"')) {
      if (holdNoteUpdate) {
        holdNoteUpdate = false;
        entered = true;
        await _release.future;
      }
      if (failNoteUpdate) {
        failNoteUpdate = false;
        throw StateError('便签暂时无法写入');
      }
    }
    return executor.runUpdate(statement, args);
  }

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    if (holdTagRead && statement.contains('FROM "tags"')) {
      holdTagRead = false;
      entered = true;
      await _release.future;
    }
    return executor.runSelect(statement, args);
  }
}

void main() {
  Future<void> pumpNote(
    WidgetTester tester,
    AppDatabase database, {
    SavedItemEntry? initialNote,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(database)],
        child: MaterialApp(home: NoteEditPage(initialNote: initialNote)),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// 走真实的 flutter/lifecycle 平台通道，与 Android 上
  /// Activity onPause / onStop 时 Flutter 引擎发出的消息完全一致。
  ///
  /// 注意：平台消息回调运行在与测试体不同的 Zone，其中发起的数据库写入由
  /// **真实事件循环**驱动（而非 FakeAsync），因此推送后必须用 [runAsync]
  /// 让真实事件循环转一会儿，否则测试里 await 数据库会永远等不到。
  Future<void> sendLifecycle(
    WidgetTester tester,
    AppLifecycleState state,
  ) async {
    final data = ByteData.sublistView(utf8.encoder.convert(state.toString()));
    ServicesBinding.instance.channelBuffers.push(
      SystemChannels.lifecycle.name,
      data,
      (_) {},
    );
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
  }

  Future<void> openNoteRoute(
    WidgetTester tester,
    AppDatabase database,
    SavedItemEntry note,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(database)],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => NoteEditPage(initialNote: note),
                  ),
                ),
                child: const Text('打开便签'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开便签'));
    await tester.pumpAndSettle();
  }

  testWidgets('系统返回等待慢写入，并保存写入期间的新内容', (tester) async {
    final gate = _DatabaseGate();
    final database = AppDatabase.forTesting(
      NativeDatabase.memory().interceptWith(gate),
    );
    addTearDown(database.close);
    final repository = SavedItemRepository(database);
    final note = await repository.create(
      const SavedItemDraft(title: '原标题', content: '原正文'),
    );
    await openNoteRoute(tester, database, note);

    gate.holdNoteUpdate = true;
    await tester.enterText(_contentField, '第一次保存');
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    final updateWasWaiting = gate.entered;
    await tester.enterText(_contentField, '等待保存时的新内容');
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    final editorWasStillOpen = find.byType(NoteEditPage).evaluate().isNotEmpty;

    gate.release();
    await tester.pumpAndSettle();
    expect(updateWasWaiting, isTrue);
    expect((await repository.get(note.id)).content, '等待保存时的新内容');
    expect(editorWasStillOpen, isTrue);
    expect(find.byType(NoteEditPage), findsNothing);
  });

  testWidgets('标签慢读时保存内容会保留原标签', (tester) async {
    final gate = _DatabaseGate();
    final database = AppDatabase.forTesting(
      NativeDatabase.memory().interceptWith(gate),
    );
    addTearDown(database.close);
    final repository = SavedItemRepository(database);
    final note = await repository.create(
      const SavedItemDraft(title: '原标题', content: '原正文'),
    );
    await repository.replaceTags(note.id, ['原标签']);

    gate.holdTagRead = true;
    await openNoteRoute(tester, database, note);
    final readWasWaiting = gate.entered;
    await tester.enterText(_contentField, '新内容');
    await tester.tap(find.byTooltip('返回并保存'));
    await tester.pumpAndSettle();
    gate.release();
    await tester.pumpAndSettle();

    expect(readWasWaiting, isTrue);
    expect((await repository.get(note.id)).content, '新内容');
    expect((await repository.tagsFor(note.id)).map((tag) => tag.name), ['原标签']);
  });

  testWidgets('保存失败时保留编辑页和草稿，下次返回能重试', (tester) async {
    final gate = _DatabaseGate();
    final database = AppDatabase.forTesting(
      NativeDatabase.memory().interceptWith(gate),
    );
    addTearDown(database.close);
    final repository = SavedItemRepository(database);
    final note = await repository.create(
      const SavedItemDraft(title: '原标题', content: '原正文'),
    );
    await openNoteRoute(tester, database, note);

    gate.failNoteUpdate = true;
    await tester.enterText(_contentField, '需要重试的草稿');
    await tester.tap(find.byTooltip('返回并保存'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(NoteEditPage), findsOneWidget);
    expect(tester.widget<TextField>(_contentField).controller!.text, '需要重试的草稿');
    expect((await repository.get(note.id)).content, '原正文');

    await tester.tap(find.byTooltip('返回并保存'));
    await tester.pumpAndSettle();
    expect(find.byType(NoteEditPage), findsNothing);
    expect((await repository.get(note.id)).content, '需要重试的草稿');
  });

  testWidgets(
    '新便签写完后 App 直接退到后台：不退出编辑页内容也已落库',
    (tester) async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final repository = SavedItemRepository(database);
      await pumpNote(tester, database);

      await tester.enterText(_contentField, '后台被划掉之前写下的内容');
      await tester.pump();

      // 模拟用户打开"最近任务"：App 依次 inactive → paused
      await sendLifecycle(tester, AppLifecycleState.inactive);
      await sendLifecycle(tester, AppLifecycleState.paused);

      // 用户并没有离开编辑页
      expect(find.byType(NoteEditPage), findsOneWidget);
      // 但便签已经保存到数据库了
      final notes = await repository.listNotes();
      expect(notes, hasLength(1));
      expect(notes.single.content, '后台被划掉之前写下的内容');
      expect(notes.single.title, '后台被划掉之前写下的内容');

      // 回到前台后继续写、再退后台：更新而不是重复新建
      await sendLifecycle(tester, AppLifecycleState.resumed);
      await tester.enterText(_contentField, '后台被划掉之前写下的内容，又补了一句');
      await tester.pump();
      await sendLifecycle(tester, AppLifecycleState.inactive);
      await sendLifecycle(tester, AppLifecycleState.paused);

      final savedAgain = await repository.listNotes();
      expect(savedAgain, hasLength(1));
      expect(savedAgain.single.content, '后台被划掉之前写下的内容，又补了一句');
    },
  );

  testWidgets('只是切后台、便签没有任何修改：不写库、不刷新更新时间', (tester) async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = SavedItemRepository(database);
    final created = await repository.create(
      const SavedItemDraft(title: '原有便签', content: '原有内容'),
    );
    await pumpNote(tester, database, initialNote: created);

    await sendLifecycle(tester, AppLifecycleState.inactive);
    await sendLifecycle(tester, AppLifecycleState.paused);

    final reloaded = await repository.get(created.id);
    expect(reloaded.updatedAt, created.updatedAt);
    expect(reloaded.version, created.version);
  });

  testWidgets('新建便签什么都没写就切后台：不会生成空便签', (tester) async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = SavedItemRepository(database);
    await pumpNote(tester, database);

    await sendLifecycle(tester, AppLifecycleState.inactive);
    await sendLifecycle(tester, AppLifecycleState.paused);

    expect(await repository.listNotes(), isEmpty);
  });
}
