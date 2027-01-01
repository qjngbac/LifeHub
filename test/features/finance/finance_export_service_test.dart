import 'dart:convert';

import 'package:csv/csv.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/features/finance/application/finance_export_service.dart';
import 'package:lifehub/features/finance/data/account_repository.dart';
import 'package:lifehub/features/finance/data/finance_repository.dart';

void main() {
  test(
    'CSV export protects text prefixes and preserves ordinary fields',
    () async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final repo = FinanceRepository(database);
      final account = await AccountRepository(
        database,
      ).create(const AccountDraft(name: '@钱包', accountType: 'WALLET'));
      final date = DateTime(2026, 1, 2, 12);
      const ordinaryNote = '普通备注,"双引号"\n下一行';
      await repo.create(
        FinanceDraft(
          direction: FinanceDirection.expense,
          amountMinor: 1234,
          occurredAt: date,
          category: '=分类',
          subCategory: ' \t＋细分类',
          accountId: account.id,
          tags: const ['-常用', '餐饮'],
          note: '+前缀文字',
        ),
      );
      await repo.create(
        FinanceDraft(
          direction: FinanceDirection.expense,
          amountMinor: 500,
          occurredAt: date,
          category: '餐饮',
          note: ordinaryNote,
        ),
      );

      final bytes = await FinanceExportService(database).exportToCsvBytes();
      expect(bytes.take(3), [0xEF, 0xBB, 0xBF]);
      final raw = utf8.decode(bytes.sublist(3));
      final rows = csv.decode(raw);
      expect(raw, contains(',12.34,'));
      expect(raw, contains(',5.00,'));
      expect(rows[0][2], '金额(元)');
      final protected = rows.skip(1).singleWhere((row) => row[5] != '默认账户');
      expect(protected[3], "'=分类");
      expect(protected[4], "' \t＋细分类");
      expect(protected[5], "'@钱包");
      expect(protected[8], "'-常用; 餐饮");
      expect(protected[9], "'+前缀文字");
      final ordinary = rows.skip(1).singleWhere((row) => row[5] == '默认账户');
      expect(ordinary[3], '餐饮');
      expect(ordinary[7], '-');
      expect(ordinary[9], ordinaryNote);
    },
  );
}
