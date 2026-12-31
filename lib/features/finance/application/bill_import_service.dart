import 'dart:convert';
import 'package:drift/drift.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/features/finance/application/bill_csv_parser.dart';
import 'package:lifehub/features/finance/data/account_repository.dart';
import 'package:lifehub/features/finance/data/finance_entry_metadata.dart';
import 'package:lifehub/features/finance/domain/finance_models.dart';

class BillImportResult {
  BillImportResult({
    required this.importedCount,
    required this.skippedCount,
    required this.totalExpenseMinor,
    required this.totalIncomeMinor,
  });

  final int importedCount;
  final int skippedCount;
  final int totalExpenseMinor;
  final int totalIncomeMinor;
}

class BillImportService {
  BillImportService(this._database);
  final AppDatabase _database;
  static final _orderIdPattern = RegExp(r'^[a-zA-Z0-9_-]+$');
  static final _legacyOrderIdPattern = RegExp(r'\[单号:\s*([a-zA-Z0-9_-]+)\]');

  /// Check which items already exist in the database to prevent duplicate writes.
  Future<void> checkDuplicates(List<ParsedBillItem> items) async {
    if (items.isEmpty) return;

    final seen = await _existingBillKeys();
    for (final item in items) {
      final key = _billKey(item);
      if (key == null) continue;
      if (_isDuplicate(item, key, seen)) {
        item.isDuplicate = true;
        item.selected = false;
      } else if (item.selected) {
        seen.add(key);
      }
    }
  }

  // Only these parsed channels provide an external order ID. Bank PDF parsers
  // synthesize an ID from information that can change between exports.
  static String? _billKey(ParsedBillItem item) {
    if (item.sourceType != BillSourceType.wechat &&
        item.sourceType != BillSourceType.alipay) {
      return null;
    }
    final orderId = item.orderId.trim();
    if (!_orderIdPattern.hasMatch(orderId)) return null;
    return jsonEncode([item.sourceType.name, orderId, item.direction]);
  }

  static String _legacyBillKey(
    String orderId,
    String direction,
    int occurredAt,
    int amountMinor,
  ) => jsonEncode(['legacy', orderId, direction, occurredAt, amountMinor]);

  static bool _isDuplicate(ParsedBillItem item, String key, Set<String> seen) =>
      seen.contains(key) ||
      seen.contains(_legacyBillKey(
        item.orderId.trim(),
        item.direction,
        item.transactionTime.millisecondsSinceEpoch,
        item.amountMinor,
      ));

  Future<Set<String>> _existingBillKeys() async {
    final table = _database.financeEntries;
    final rows = await (_database.selectOnly(table)
          ..addColumns([
            table.metadata,
            table.note,
            table.direction,
            table.occurredAt,
            table.amountMinor,
          ])
          ..where(table.deletedAt.isNull() &
              (table.metadata.like('%"$billImportKeyField"%') |
                  table.note.like('%[单号:%'))))
        .get();
    final keys = <String>{};
    for (final row in rows) {
      final metadata = readFinanceEntryMetadata(row.read(table.metadata)!);
      final key = metadata[billImportKeyField];
      if (key is String) {
        keys.add(key);
      } else {
        final orderId = _legacyOrderIdPattern
            .firstMatch(row.read(table.note) ?? '')
            ?.group(1);
        if (orderId != null) {
          keys.add(_legacyBillKey(
            orderId,
            row.read(table.direction)!,
            row.read(table.occurredAt)!,
            row.read(table.amountMinor)!,
          ));
        }
      }
    }
    return keys;
  }

  /// Match suggested account for parsed items based on existing accounts.
  Future<void> autoAssignAccounts(List<ParsedBillItem> items) async {
    final accountRepo = AccountRepository(_database);
    final accounts = await accountRepo.listAccounts();
    if (accounts.isEmpty) {
      await accountRepo.ensureDefaultAccounts();
    }
    final refreshed = await accountRepo.listAccounts();

    FinanceAccountEntry? wechatWallet;
    FinanceAccountEntry? alipayWallet;
    FinanceAccountEntry? defaultDebit;

    for (final a in refreshed) {
      if (a.name.contains('微信')) wechatWallet = a;
      if (a.name.contains('支付宝')) alipayWallet = a;
      if (a.accountType == FinanceAccountType.debit && defaultDebit == null) {
        defaultDebit = a;
      }
    }

    for (final item in items) {
      if (item.assignedAccountId != null) continue;

      if (item.direction == FinanceDirection.transfer) {
        if (item.subCategory == '零钱提现' || item.description.contains('提现')) {
          item.assignedAccountId = (item.sourceType == BillSourceType.alipay ? alipayWallet : wechatWallet)?.id;
          item.assignedTargetAccountId = defaultDebit?.id;
        } else if (item.subCategory == '储蓄充值' ||
            item.subCategory == '零钱充值' ||
            item.description.contains('充值')) {
          item.assignedAccountId = defaultDebit?.id;
          item.assignedTargetAccountId = (item.sourceType == BillSourceType.alipay ? alipayWallet : wechatWallet)?.id;
        } else {
          item.assignedAccountId = (item.sourceType == BillSourceType.alipay ? alipayWallet : wechatWallet)?.id;
          item.assignedTargetAccountId = defaultDebit?.id;
        }
        continue;
      }

      if (item.sourceType == BillSourceType.bank) {
        final cardAccount = refreshed.firstWhere(
          (a) =>
              (a.cardLastFour != null &&
                  a.cardLastFour!.isNotEmpty &&
                  item.sourcePaymentMethod.contains(a.cardLastFour!)) ||
              (item.sourcePaymentMethod.contains('招商') && a.name.contains('招商')),
          orElse: () => defaultDebit ?? (refreshed.isNotEmpty ? refreshed.first : defaultDebit!),
        );

        if (item.direction == FinanceDirection.transfer) {
          if (item.subCategory == '账户转入' ||
              item.subCategory == '定存支取' ||
              item.description.contains('网联收款')) {
            item.assignedTargetAccountId = cardAccount.id;
            item.assignedAccountId = wechatWallet?.id ?? alipayWallet?.id;
          } else if (item.subCategory == '定存理财' ||
              item.description.contains('享定存开户起息')) {
            item.assignedAccountId = cardAccount.id;
            item.assignedTargetAccountId = null;
          } else {
            item.assignedAccountId = cardAccount.id;
            item.assignedTargetAccountId = wechatWallet?.id ?? alipayWallet?.id;
          }
        } else {
          item.assignedAccountId = cardAccount.id;
        }
      } else if (item.sourceType == BillSourceType.wechat) {
        if (item.sourcePaymentMethod.contains('银行') ||
            item.sourcePaymentMethod.contains('卡')) {
          item.assignedAccountId = defaultDebit?.id ?? wechatWallet?.id;
        } else {
          item.assignedAccountId = wechatWallet?.id;
        }
      } else if (item.sourceType == BillSourceType.alipay) {
        if (item.sourcePaymentMethod.contains('银行') ||
            item.sourcePaymentMethod.contains('卡')) {
          item.assignedAccountId = defaultDebit?.id ?? alipayWallet?.id;
        } else {
          item.assignedAccountId = alipayWallet?.id;
        }
      } else {
        item.assignedAccountId = wechatWallet?.id ?? alipayWallet?.id;
      }
    }
  }

  /// Batch import selected items inside a transaction.
  Future<BillImportResult> importBatch(List<ParsedBillItem> items) async {
    final toImport = items.where((e) => e.selected && !e.isDuplicate).toList();
    if (toImport.isEmpty) {
      return BillImportResult(
        importedCount: 0,
        skippedCount: items.length,
        totalExpenseMinor: 0,
        totalIncomeMinor: 0,
      );
    }

    final accountRepo = AccountRepository(_database);
    int importedCount = 0;
    int totalExpense = 0;
    int totalIncome = 0;

    await _database.transaction(() async {
      final seen = await _existingBillKeys();
      for (final item in toImport) {
        final key = _billKey(item);
        if (key != null) {
          if (_isDuplicate(item, key, seen)) continue;
          seen.add(key);
        }
        final accountId = item.assignedAccountId;
        final targetAccountId = item.assignedTargetAccountId;
        final isTransfer = item.direction == FinanceDirection.transfer;
        if (isTransfer) {
          await accountRepo.validateTransferAccounts(accountId, targetAccountId);
        }
        final metadata = {
          billImportKeyField: ?key,
          if (isTransfer && accountId == null && targetAccountId != null)
            transferTargetAppliedField: true,
        };

        final descClean = item.description.trim();
        final partyClean = item.counterparty.trim();
        final hasDesc = descClean.isNotEmpty && descClean != '/';
        final hasParty = partyClean.isNotEmpty && partyClean != '/';

        String note;
        if (hasParty && hasDesc) {
          if (descClean == partyClean || descClean.startsWith(partyClean)) {
            note = descClean;
          } else {
            note = '$partyClean - $descClean';
          }
        } else if (hasParty) {
          note = partyClean;
        } else if (hasDesc) {
          note = descClean;
        } else {
          note = item.subCategory ?? item.category;
        }

        if (item.orderId.isNotEmpty) {
          note = '$note [单号: ${item.orderId}]';
        }

        final tagsJson = item.tags.isNotEmpty ? jsonEncode(item.tags) : null;

        await _database.into(_database.financeEntries).insert(
              FinanceEntriesCompanion.insert(
                direction: item.direction,
                amountMinor: item.amountMinor,
                currency: const Value('CNY'),
                category: Value(item.category),
                subCategory: Value(item.subCategory),
                accountId: Value(accountId),
                targetAccountId: Value(targetAccountId),
                metadata: metadata.isEmpty
                    ? const Value.absent()
                    : Value(jsonEncode(metadata)),
                expenseNature: Value(item.expenseNature),
                isReimbursable: const Value(false),
                reimburseStatus: const Value(null),
                tagsJson: Value(tagsJson),
                occurredAt: item.transactionTime.millisecondsSinceEpoch,
                note: Value(note),
              ),
            );

        // Atomically update account balances
        if (isTransfer) {
          if (accountId != null) {
            await accountRepo.adjustBalance(accountId, -item.amountMinor);
          }
          if (targetAccountId != null) {
            await accountRepo.adjustBalance(targetAccountId, item.amountMinor);
          }
        } else if (item.direction == FinanceDirection.income) {
          totalIncome += item.amountMinor;
          if (accountId != null) {
            await accountRepo.adjustBalance(accountId, item.amountMinor);
          }
        } else {
          totalExpense += item.amountMinor;
          if (accountId != null) {
            await accountRepo.adjustBalance(accountId, -item.amountMinor);
          }
        }
        importedCount++;
      }
    });

    return BillImportResult(
      importedCount: importedCount,
      skippedCount: items.length - importedCount,
      totalExpenseMinor: totalExpense,
      totalIncomeMinor: totalIncome,
    );
  }
}
