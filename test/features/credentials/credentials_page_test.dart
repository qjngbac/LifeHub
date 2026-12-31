import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/credentials/data/credential_repository.dart';
import 'package:lifehub/features/credentials/presentation/credentials_page.dart';
import 'package:lifehub/shared/ui/lifehub_theme.dart';

void main() {
  testWidgets(
    'credentials empty state offers actionable CTA and detail avoids -1 reminder bug while preserving hidden fields on edit',
    (tester) async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final repository = CredentialRepository(database);

      // 1. 空状态展示引导操作按钮
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(database)],
          child: MaterialApp(
            theme: LifeHubTheme.dark(),
            home: const CredentialsPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('还没有证件记录'), findsOneWidget);
      expect(find.text('添加第一份证件'), findsOneWidget);

      // 2. 创建一条带签发日期、关闭提醒（reminderDays = -1）的证件
      final now = DateTime.now();
      final expiry = DateTime(now.year, now.month, now.day + 60);
      final issued = DateTime(now.year - 2, now.month, now.day);
      final record = await repository.create(
        CredentialDraft(
          name: '普通护照',
          credentialType: 'PASSPORT',
          holder: '本人',
          numberHint: '尾号 8899',
          issuedDate: issued,
          expiryDate: expiry,
          reminderDays: -1,
          sensitive: false,
        ),
      );

      final container = ProviderScope.containerOf(
        tester.element(find.byType(CredentialsPage)),
      );
      container.read(refreshProvider.notifier).state++;
      await tester.pumpAndSettle();

      // 进入详情页，验证显示“已关闭到期提醒”且绝无“提前 -1”
      await tester.tap(find.text('普通护照'));
      await tester.pumpAndSettle();
      expect(find.text('已关闭到期提醒'), findsOneWidget);
      expect(find.textContaining('提前 -1'), findsNothing);

      // 打开编辑弹窗并开启提醒，验证默认回填 30 且校验非法负数
      await tester.tap(find.byTooltip('编辑'));
      await tester.pumpAndSettle();
      final switchTile = find.byType(SwitchListTile);
      await tester.ensureVisible(switchTile);
      await tester.tap(switchTile);
      await tester.pumpAndSettle();

      final daysField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == '提前提醒',
      );
      await tester.ensureVisible(daysField);
      expect(tester.widget<TextField>(daysField).controller?.text, '30');

      await tester.enterText(daysField, '-5');
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await tester.pumpAndSettle();
      expect(find.text('请输入 0–3650 的整数'), findsOneWidget);

      // 点选预设芯片“90 天”并保存，验证原有隐藏字段完整保留
      final chip90 = find.widgetWithText(ChoiceChip, '90 天');
      await tester.ensureVisible(chip90);
      await tester.tap(chip90);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await tester.pumpAndSettle();

      final updated = await repository.get(record.id);
      expect(updated.reminderDays, 90);
      expect(updated.credentialType, 'PASSPORT');
      expect(updated.issuedDate, isNotNull);
      expect(updated.sensitive, isFalse);

      // 详情页应展示 90 天提醒且列表预警窗口联动（60 天 <= 90 天 -> 显示“60 天后到期”）
      expect(find.textContaining('提前 90 天提醒'), findsOneWidget);
      expect(find.text('60 天后到期'), findsOneWidget);
    },
  );
}
