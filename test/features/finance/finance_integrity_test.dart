import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/features/finance/application/bill_csv_parser.dart';
import 'package:lifehub/features/finance/application/bill_import_service.dart';
import 'package:lifehub/features/finance/data/account_repository.dart';
import 'package:lifehub/features/finance/data/finance_repository.dart';

final _time = DateTime(2026, 9, 15, 12);

ParsedBillItem _bill({
  String orderId = '',
  BillSourceType source = BillSourceType.wechat,
  String direction = FinanceDirection.expense,
  String? accountId,
  String? targetAccountId,
}) => ParsedBillItem(
  sourceType: source,
  transactionTime: _time,
  direction: direction,
  amountMinor: 100,
  counterparty: '商户',
  description: '商品',
  orderId: orderId,
  sourcePaymentMethod: '钱包',
  status: '交易成功',
  category: 'OTHER',
  subCategory: null,
  expenseNature: ExpenseNature.need,
  assignedAccountId: accountId,
  assignedTargetAccountId: targetAccountId,
);

FinanceDraft _transfer({String? source, String? target, int amount = 100}) =>
    FinanceDraft(
      direction: FinanceDirection.transfer,
      amountMinor: amount,
      occurredAt: _time,
      accountId: source,
      targetAccountId: target,
    );

void main() {
  late AppDatabase db;
  late FinanceRepository finance;
  late BillImportService importer;
  late AccountRepository accounts;
  late FinanceAccountEntry wallet;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    finance = FinanceRepository(db);
    importer = BillImportService(db);
    accounts = AccountRepository(db);
    wallet = await accounts.create(
      const AccountDraft(name: '钱包', accountType: 'WALLET'),
    );
  });

  tearDown(() => db.close());

  Future<FinanceAccountEntry> balanceAccount() async =>
      (await accounts.getAccount(wallet.id))!;

  test('repeated and concurrent reimbursement credits exactly once', () async {
    final entry = await finance.create(
      FinanceDraft(
        direction: FinanceDirection.expense,
        amountMinor: 100,
        occurredAt: _time,
        isReimbursable: true,
      ),
    );
    final ordinary = await finance.create(
      FinanceDraft(
        direction: FinanceDirection.expense,
        amountMinor: 500,
        occurredAt: _time,
      ),
    );

    await Future.wait([
      finance.markReimbursed(entry.id, targetAccountId: wallet.id),
      finance.markReimbursed(entry.id, targetAccountId: wallet.id),
    ]);
    await finance.markReimbursed(entry.id, targetAccountId: wallet.id);
    await finance.markReimbursed(ordinary.id, targetAccountId: wallet.id);

    final rows = {for (final row in await finance.list()) row.id: row};
    expect(rows[entry.id]!.reimburseStatus, 'REIMBURSED');
    expect(rows[entry.id]!.version, entry.version + 1);
    expect(rows[ordinary.id]!.reimburseStatus, isNull);
    expect((await balanceAccount()).balanceMinor, 100);
  });

  test('invalid reimbursement account rolls back the resolution', () async {
    final draft = FinanceDraft(
      direction: FinanceDirection.expense,
      amountMinor: 100,
      occurredAt: _time,
      isReimbursable: true,
    );
    final entry = await finance.create(draft);
    await expectLater(
      finance.markReimbursed(entry.id, targetAccountId: 'missing'),
      throwsArgumentError,
    );
    expect((await finance.list()).single.reimburseStatus, 'UNPAID');
    await Future.wait([
      finance.markReimbursed(entry.id, targetAccountId: wallet.id),
      finance.update(entry.id, draft),
    ]);
    expect((await finance.list()).single.reimburseStatus, 'REIMBURSED');
    expect((await balanceAccount()).balanceMinor, 100);
  });

  test('toggling the reimbursement flag cannot reopen a settled entry', () async {
    FinanceDraft draft({required bool reimbursable}) => FinanceDraft(
          direction: FinanceDirection.expense,
          amountMinor: 100,
          category: '餐饮',
          occurredAt: _time,
          isReimbursable: reimbursable,
        );
    final entry = await finance.create(draft(reimbursable: true));
    await finance.markReimbursed(entry.id, targetAccountId: wallet.id);
    await finance.update(entry.id, draft(reimbursable: false));
    await finance.update(entry.id, draft(reimbursable: true));
    await finance.markReimbursed(entry.id, targetAccountId: wallet.id);

    expect((await balanceAccount()).balanceMinor, 100);
  });

  test(
    'import rechecks concurrent batches and deduplicates within a batch',
    () async {
      final first = [
        _bill(orderId: 'ORDER_1', accountId: wallet.id),
        _bill(orderId: 'ORDER_1', accountId: wallet.id),
      ];
      final second = [_bill(orderId: 'ORDER_1', accountId: wallet.id)];
      await importer.checkDuplicates(first);
      await importer.checkDuplicates(second);

      final results = await Future.wait([
        importer.importBatch(first),
        BillImportService(db).importBatch(second),
      ]);
      expect(results.fold(0, (sum, result) => sum + result.importedCount), 1);
      expect(results.fold(0, (sum, result) => sum + result.skippedCount), 2);
      expect(
        results.fold(0, (sum, result) => sum + result.totalExpenseMinor),
        100,
      );
      expect((await finance.list()).length, 1);
      expect((await balanceAccount()).balanceMinor, -100);
    },
  );

  test(
    'order ID is checked against simultaneous writers to the same file',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'lifehub_import_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/finance.sqlite');
      final first = AppDatabase.forTesting(
        NativeDatabase.createInBackground(file),
      );
      final second = AppDatabase.forTesting(
        NativeDatabase.createInBackground(file),
      );
      addTearDown(first.close);
      addTearDown(second.close);
      await first.select(first.financeEntries).get();
      await second.select(second.financeEntries).get();

      final results = await Future.wait([
        BillImportService(first).importBatch([_bill(orderId: 'ORDER_1')]),
        BillImportService(second).importBatch([_bill(orderId: 'ORDER_1')]),
      ]);
      expect(
        results.map((result) => result.importedCount),
        unorderedEquals([0, 1]),
      );
      expect(await first.select(first.financeEntries).get(), hasLength(1));
    },
  );

  test(
    'import preserves same-time same-amount rows with distinct identities',
    () async {
      await importer.importBatch([_bill(orderId: 'ORDER_1')]);
      final items = [
        _bill(orderId: 'ORDER_2'),
        _bill(orderId: 'ORDER_1', source: BillSourceType.alipay),
        _bill(orderId: 'ORDER_1', direction: FinanceDirection.income),
        _bill(orderId: '/'),
        _bill(orderId: '/'),
        _bill(),
        _bill(),
      ];
      await importer.checkDuplicates(items);
      expect(items.every((item) => item.selected && !item.isDuplicate), isTrue);
      expect((await importer.importBatch(items)).importedCount, items.length);
      expect((await finance.list()).length, items.length + 1);
    },
  );

  test(
    'import recognizes previously stored order IDs in legacy notes',
    () async {
      await finance.create(
        FinanceDraft(
          direction: FinanceDirection.expense,
          amountMinor: 100,
          occurredAt: _time,
          note: '商户 - 商品 [单号: ORDER_1]',
        ),
      );
      final item = _bill(orderId: 'ORDER_1', accountId: wallet.id);
      final result = await importer.importBatch([item]);
      expect(result.importedCount, 0);
      expect(result.skippedCount, 1);
      expect((await balanceAccount()).balanceMinor, 0);
    },
  );

  test(
    'active account increment accumulates concurrent deltas and versions',
    () async {
      await Future.wait([
        for (var i = 0; i < 10; i++) accounts.adjustBalance(wallet.id, 100),
      ]);
      final account = await balanceAccount();
      expect(account.balanceMinor, 1000);
      expect(account.version, wallet.version + 10);
    },
  );

  test(
    'repository and import reject transfers with same or inactive accounts',
    () async {
      final deleted = await accounts.create(
        const AccountDraft(name: '已删除钱包', accountType: 'WALLET'),
      );
      await accounts.delete(deleted.id);
      await expectLater(
        finance.create(_transfer(source: wallet.id, target: wallet.id)),
        throwsArgumentError,
      );
      await expectLater(
        finance.create(_transfer(source: wallet.id, target: deleted.id)),
        throwsArgumentError,
      );
      await expectLater(
        importer.importBatch([
          _bill(accountId: wallet.id),
          _bill(
            direction: FinanceDirection.transfer,
            accountId: wallet.id,
            targetAccountId: 'missing',
          ),
        ]),
        throwsArgumentError,
      );
      expect(await finance.list(), isEmpty);
      expect((await balanceAccount()).balanceMinor, 0);
    },
  );

  test(
    'edit and delete reverse the credited side of a target-only import',
    () async {
      await importer.importBatch([
        _bill(direction: FinanceDirection.transfer, targetAccountId: wallet.id),
      ]);
      expect((await balanceAccount()).balanceMinor, 100);
      final entry = (await finance.list()).single;
      await finance.update(entry.id, _transfer(target: wallet.id, amount: 200));
      expect((await balanceAccount()).balanceMinor, 200);
      await finance.delete(entry.id);
      expect((await balanceAccount()).balanceMinor, 0);
    },
  );

  test('new target-only recording credits and reverses the target', () async {
    final entry = await finance.create(_transfer(target: wallet.id));
    expect((await balanceAccount()).balanceMinor, 100);
    await finance.delete(entry.id);
    expect((await balanceAccount()).balanceMinor, 0);
  });

  test(
    'unmarked legacy target-only entry keeps its unknown balance impact',
    () async {
      final entry = await db
          .into(db.financeEntries)
          .insertReturning(
            FinanceEntriesCompanion.insert(
              direction: FinanceDirection.transfer,
              amountMinor: 100,
              occurredAt: _time.millisecondsSinceEpoch,
              targetAccountId: Value(wallet.id),
            ),
          );
      await finance.update(entry.id, _transfer(target: wallet.id));
      await expectLater(
        finance.update(entry.id, _transfer(target: wallet.id, amount: 200)),
        throwsArgumentError,
      );
      expect((await finance.list()).single.amountMinor, 100);
      await finance.delete(entry.id);
      expect((await balanceAccount()).balanceMinor, 0);
    },
  );
}
