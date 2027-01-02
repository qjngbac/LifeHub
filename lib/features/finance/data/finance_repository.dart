import 'dart:convert';
import 'package:drift/drift.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/features/finance/data/account_repository.dart';
import 'package:lifehub/features/finance/data/finance_entry_metadata.dart';
import 'package:lifehub/features/finance/domain/finance_models.dart';
import 'package:lifehub/l10n/app_localizations.dart';

export 'package:lifehub/features/finance/domain/finance_models.dart';

class FinanceSummary {
  const FinanceSummary({
    required this.incomeMinor,
    required this.expenseMinor,
    required this.expenseByCategory,
  });

  final int incomeMinor;
  final int expenseMinor;
  final Map<String, int> expenseByCategory;
  int get netMinor => incomeMinor - expenseMinor;
}

class FinanceRepository {
  FinanceRepository(this._database);
  final AppDatabase _database;
  late final _accounts = AccountRepository(_database);

  static int parseMinor(String input) {
    final value = input.trim();
    if (value.contains('+') || (value.contains('-') && !value.startsWith('-'))) {
      final calculated = _evalSimpleMath(value);
      if (calculated != null && calculated > 0) {
        return (calculated * 100).round();
      }
    }
    final match = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(value);
    if (match == null) throw ArgumentError.value(input, 'amount');
    final major = int.parse(match.group(1)!);
    final fraction = (match.group(2) ?? '').padRight(2, '0');
    final result = major * 100 + (fraction.isEmpty ? 0 : int.parse(fraction));
    if (result <= 0) throw ArgumentError.value(input, 'amount');
    return result;
  }

  static double? _evalSimpleMath(String expr) {
    try {
      final sanitized = expr.replaceAll(' ', '');
      final parts = sanitized.split(RegExp(r'(?<=[+-])|(?=[+-])'));
      if (parts.isEmpty) return null;
      double total = double.parse(parts[0]);
      for (var i = 1; i < parts.length; i += 2) {
        if (i + 1 >= parts.length) break;
        final op = parts[i];
        final val = double.parse(parts[i + 1]);
        if (op == '+') total += val;
        if (op == '-') total -= val;
      }
      return total;
    } catch (_) {
      return null;
    }
  }

  Future<FinanceEntry> create(FinanceDraft draft) async {
    _validate(draft);
    return _database.transaction(() async {
      if (draft.direction == FinanceDirection.transfer) {
        await _accounts.validateTransferAccounts(
          draft.accountId,
          draft.targetAccountId,
        );
      }
      final entry = await _database.into(_database.financeEntries).insertReturning(
            FinanceEntriesCompanion.insert(
              direction: draft.direction,
              amountMinor: draft.amountMinor,
              currency: Value(draft.currency),
              category: Value(draft.category),
              occurredAt: draft.occurredAt.millisecondsSinceEpoch,
              note: Value(_optional(draft.note)),
              sensitive: Value(draft.sensitive),
              accountId: Value(draft.accountId),
              targetAccountId: Value(draft.targetAccountId),
                metadata: _transferMetadata(draft, const {}),
              subCategory: Value(draft.subCategory),
              expenseNature: Value(draft.expenseNature),
              isReimbursable: Value(draft.isReimbursable),
              reimburseStatus: Value(draft.isReimbursable
                  ? (draft.reimburseStatus ?? 'UNPAID')
                  : null),
              tagsJson: Value(draft.tags.isNotEmpty ? jsonEncode(draft.tags) : null),
              relatedEntryId: Value(draft.relatedEntryId),
            ),
          );

      await _applyAccountImpact(entry, 1);
      return entry;
    });
  }

  Future<void> _applyAccountImpact(FinanceEntry entry, int sign) async {
    final source = entry.accountId;
    final target = entry.targetAccountId;
    final delta = sign * entry.amountMinor;
    final sourceDelta = switch (entry.direction) {
      FinanceDirection.income => delta,
      FinanceDirection.expense || FinanceDirection.transfer => -delta,
      _ => null,
    };
    if (source != null && sourceDelta != null) {
      await _accounts.adjustBalance(source, sourceDelta);
    }
    if (entry.direction == FinanceDirection.transfer &&
        target != null &&
        (source != null || !_hasUnverifiedTransferTarget(entry))) {
      await _accounts.adjustBalance(target, delta);
    }
  }

  // Older import and repository paths recorded the same target-only row shape,
  // but only the import applied a balance delta.
  static bool _hasUnverifiedTransferTarget(FinanceEntry entry) =>
      entry.direction == FinanceDirection.transfer &&
      entry.accountId == null &&
      entry.targetAccountId != null &&
      readFinanceEntryMetadata(entry.metadata)[transferTargetAppliedField] !=
          true;

  static Value<String> _transferMetadata(
    FinanceDraft draft,
    Map<String, Object?> metadata,
  ) {
    if (draft.direction == FinanceDirection.transfer &&
        draft.accountId == null &&
        draft.targetAccountId != null &&
        metadata[transferTargetAppliedField] != true) {
      return Value(jsonEncode({...metadata, transferTargetAppliedField: true}));
    }
    return const Value.absent();
  }

  Future<List<FinanceEntry>> list({
    DateTime? start,
    DateTime? end,
    String? direction,
    String? category,
    String? accountId,
    bool? isReimbursable,
    String? reimburseStatus,
  }) {
    final query = _database.select(_database.financeEntries)
      ..where((row) {
        var expression = row.deletedAt.isNull();
        if (start != null) {
          expression = expression &
              row.occurredAt.isBiggerOrEqualValue(start.millisecondsSinceEpoch);
        }
        if (end != null) {
          expression = expression &
              row.occurredAt.isSmallerThanValue(end.millisecondsSinceEpoch);
        }
        if (direction != null) {
          expression = expression & row.direction.equals(direction);
        }
        if (category != null) {
          expression = expression & row.category.equals(category);
        }
        if (accountId != null) {
          expression = expression &
              (row.accountId.equals(accountId) |
                  row.targetAccountId.equals(accountId));
        }
        if (isReimbursable != null) {
          expression = expression & row.isReimbursable.equals(isReimbursable);
        }
        if (reimburseStatus != null) {
          expression = expression & row.reimburseStatus.equals(reimburseStatus);
        }
        return expression;
      })
      ..orderBy([(row) => OrderingTerm.desc(row.occurredAt)]);
    return query.get();
  }

  Future<FinanceSummary> monthlySummary(int year, int month) async {
    if (month < 1 || month > 12) throw ArgumentError.value(month, 'month');
    final start = DateTime(year, month);
    final end = DateTime(year, month + 1);
    final rows = await list(start: start, end: end);
    var income = 0;
    var expense = 0;
    final categories = <String, int>{};
    for (final row in rows) {
      if (row.direction == FinanceDirection.income) {
        income += row.amountMinor;
      } else if (row.direction == FinanceDirection.expense) {
        if (row.isReimbursable && row.reimburseStatus == 'UNPAID') {
          continue;
        }
        expense += row.amountMinor;
        categories.update(
          row.category,
          (value) => value + row.amountMinor,
          ifAbsent: () => row.amountMinor,
        );
      }
    }
    return FinanceSummary(
      incomeMinor: income,
      expenseMinor: expense,
      expenseByCategory: categories,
    );
  }

  Future<RichFinanceSummary> richMonthlySummary(int year, int month) async {
    if (month < 1 || month > 12) throw ArgumentError.value(month, 'month');
    final start = DateTime(year, month);
    final end = DateTime(year, month + 1);
    final rows = await list(start: start, end: end);

    int income = 0;
    int expense = 0;
    int transfers = 0;
    int need = 0;
    int want = 0;
    int pendingReimburse = 0;

    final expCat = <String, int>{};
    final incCat = <String, int>{};
    final expSubCat = <String, int>{};
    final daily = <int, int>{};
    final tags = <String, int>{};

    for (final row in rows) {
      final dt = DateTime.fromMillisecondsSinceEpoch(row.occurredAt);
      final day = dt.day;

      if (row.isReimbursable && row.reimburseStatus == 'UNPAID') {
        pendingReimburse += row.amountMinor;
      }

      if (row.direction == FinanceDirection.income) {
        income += row.amountMinor;
        incCat.update(
          row.category,
          (v) => v + row.amountMinor,
          ifAbsent: () => row.amountMinor,
        );
      } else if (row.direction == FinanceDirection.expense) {
        if (row.isReimbursable && row.reimburseStatus == 'UNPAID') {
          continue;
        }
        expense += row.amountMinor;

        if (row.expenseNature == ExpenseNature.want) {
          want += row.amountMinor;
        } else {
          need += row.amountMinor;
        }

        expCat.update(
          row.category,
          (v) => v + row.amountMinor,
          ifAbsent: () => row.amountMinor,
        );

        final subKey = row.subCategory?.isNotEmpty == true
            ? row.subCategory!
            : row.category;
        expSubCat.update(
          subKey,
          (v) => v + row.amountMinor,
          ifAbsent: () => row.amountMinor,
        );

        daily.update(
          day,
          (v) => v + row.amountMinor,
          ifAbsent: () => row.amountMinor,
        );

        if (row.tagsJson != null && row.tagsJson!.isNotEmpty) {
          try {
            final parsedTags = jsonDecode(row.tagsJson!) as List;
            for (final t in parsedTags) {
              final tagStr = t.toString();
              tags.update(
                tagStr,
                (v) => v + row.amountMinor,
                ifAbsent: () => row.amountMinor,
              );
            }
          } catch (_) {}
        }
      } else if (row.direction == FinanceDirection.transfer) {
        transfers++;
      }
    }

    return RichFinanceSummary(
      incomeMinor: income,
      expenseMinor: expense,
      transferCount: transfers,
      needMinor: need,
      wantMinor: want,
      pendingReimburseMinor: pendingReimburse,
      expenseByCategory: expCat,
      incomeByCategory: incCat,
      expenseBySubCategory: expSubCat,
      dailyExpense: daily,
      tagBreakdown: tags,
    );
  }

  Future<void> _applyReimbursementImpact(FinanceEntry entry, int sign) async {
    if (entry.reimburseStatus != 'REIMBURSED') return;
    final meta = readFinanceEntryMetadata(entry.metadata);
    final accountId = meta[reimbursedTargetAccountIdField];
    final amountMinor = meta[reimbursedAmountMinorField];
    if (accountId is! String || accountId.isEmpty) return;
    if (amountMinor is! int || amountMinor <= 0) return;
    await _accounts.adjustBalance(accountId, sign * amountMinor);
  }

  Future<void> markReimbursed(String id, {String? targetAccountId}) async {
    await _database.transaction(() async {
      final entries = _database.financeEntries;
      final current = await (_database.select(entries)
            ..where(
              (row) =>
                  row.id.equals(id) &
                  row.deletedAt.isNull() &
                  row.isReimbursable.equals(true) &
                  row.reimburseStatus.equals('UNPAID'),
            ))
          .getSingleOrNull();
      if (current == null) return;
      if (targetAccountId != null &&
          await _accounts.getAccount(targetAccountId) == null) {
        throw ArgumentError(tr('报销入账账户不存在或已删除'));
      }
      final updatedMeta = targetAccountId == null
          ? null
          : jsonEncode({
              ...readFinanceEntryMetadata(current.metadata),
              reimbursedTargetAccountIdField: targetAccountId,
              reimbursedAmountMinorField: current.amountMinor,
            });
      final changed = await (_database.update(entries)
            ..where(
              (row) =>
                  row.id.equals(id) &
                  row.deletedAt.isNull() &
                  row.isReimbursable.equals(true) &
                  row.reimburseStatus.equals('UNPAID'),
            ))
          .writeReturning(FinanceEntriesCompanion.custom(
        reimburseStatus: const Variable('REIMBURSED'),
        metadata: updatedMeta == null ? null : Variable(updatedMeta),
        updatedAt: Variable(DateTime.now().millisecondsSinceEpoch),
        version: entries.version + const Variable(1),
      ));
      if (changed.isEmpty || targetAccountId == null) return;
      await _accounts.adjustBalance(targetAccountId, changed.single.amountMinor);
    });
  }

  Future<void> update(String id, FinanceDraft draft) async {
    _validate(draft);
    await _database.transaction(() async {
      final old = await (_database.select(_database.financeEntries)
            ..where((row) => row.id.equals(id) & row.deletedAt.isNull()))
          .getSingleOrNull();
      if (old == null) return;

      final accountsChanged = old.direction != draft.direction ||
          old.accountId != draft.accountId ||
          old.targetAccountId != draft.targetAccountId;
      final impactChanged =
          accountsChanged || old.amountMinor != draft.amountMinor;
      final unverifiedTarget = _hasUnverifiedTransferTarget(old);
      if (unverifiedTarget && impactChanged) {
        throw ArgumentError(tr('无法确认该旧转账是否已入账，不能修改金额或账户'));
      }
      if (impactChanged && draft.direction == FinanceDirection.transfer) {
        await _accounts.validateTransferAccounts(
          draft.accountId,
          draft.targetAccountId,
        );
      }

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      // Hiding a settled entry from reimbursements must not reopen the payment.
      final reimburseStatus = switch ((old.reimburseStatus, draft.isReimbursable)) {
        ('REIMBURSED', _) => 'REIMBURSED',
        (final status, true) => draft.reimburseStatus ?? status ?? 'UNPAID',
        _ => null,
      };
      final oldMeta = readFinanceEntryMetadata(old.metadata);
      final hasReimbursementImpact = old.reimburseStatus == 'REIMBURSED' &&
          oldMeta[reimbursedTargetAccountIdField] is String &&
          oldMeta[reimbursedAmountMinorField] is int;
      final reimbursementChanged = hasReimbursementImpact &&
          (old.amountMinor != draft.amountMinor ||
              old.direction != draft.direction);
      final Value<String> nextMetadata;
      if (unverifiedTarget) {
        nextMetadata = const Value.absent();
      } else if (reimbursementChanged) {
        final merged = Map<String, Object?>.from(oldMeta);
        if (draft.direction == FinanceDirection.expense) {
          merged[reimbursedAmountMinorField] = draft.amountMinor;
        } else {
          merged.remove(reimbursedTargetAccountIdField);
          merged.remove(reimbursedAmountMinorField);
        }
        nextMetadata = Value(jsonEncode(merged));
      } else {
        nextMetadata = _transferMetadata(draft, oldMeta);
      }
      final updated = await (_database.update(_database.financeEntries)
            ..where((row) => row.id.equals(id)))
          .writeReturning(FinanceEntriesCompanion(
        direction: Value(draft.direction),
        amountMinor: Value(draft.amountMinor),
        currency: Value(draft.currency),
        category: Value(draft.category),
        subCategory: Value(draft.subCategory),
        accountId: Value(draft.accountId),
        targetAccountId: Value(draft.targetAccountId),
        metadata: nextMetadata,
        expenseNature: Value(draft.expenseNature),
        isReimbursable: Value(draft.isReimbursable),
        reimburseStatus: Value(reimburseStatus),
        tagsJson: Value(draft.tags.isNotEmpty ? jsonEncode(draft.tags) : null),
        relatedEntryId: Value(draft.relatedEntryId),
        occurredAt: Value(draft.occurredAt.millisecondsSinceEpoch),
        note: Value(_optional(draft.note)),
        sensitive: Value(draft.sensitive),
        updatedAt: Value(now),
        version: Value(old.version + 1),
      ));

      if (impactChanged) {
        await _applyAccountImpact(old, -1);
        await _applyAccountImpact(updated.single, 1);
      }
      if (reimbursementChanged) {
        await _applyReimbursementImpact(old, -1);
        await _applyReimbursementImpact(updated.single, 1);
      }
    });
  }

  Future<void> delete(String id) async {
    await _database.transaction(() async {
      final entry = await (_database.select(_database.financeEntries)
            ..where((row) => row.id.equals(id) & row.deletedAt.isNull()))
          .getSingleOrNull();
      if (entry == null) return;
      await _applyAccountImpact(entry, -1);
      await _applyReimbursementImpact(entry, -1);

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await (_database.update(_database.financeEntries)
            ..where((row) => row.id.equals(id)))
          .write(FinanceEntriesCompanion(
        deletedAt: Value(now),
        updatedAt: Value(now),
        version: Value(entry.version + 1),
      ));
    });
  }

  /// Automatically heals historical bill entries that were misclassified as transfers
  /// and restores the associated account balance.
  Future<int> healMisclassifiedTransfers() =>
      _database.healMisclassifiedTransfers();

  /// Automatically heals historical campus card recharges and financial repayments.
  Future<int> healCampusAndRepaymentEntries() =>
      _database.healCampusAndRepaymentEntries();

  /// Automatically heals historical food and takeout entries in database.
  Future<int> healFoodSubcategories() =>
      _database.healFoodSubcategories();

  static void _validate(FinanceDraft draft) {
    if (draft.amountMinor <= 0) {
      throw ArgumentError.value(draft.amountMinor, 'amountMinor');
    }
    if (draft.direction != FinanceDirection.income &&
        draft.direction != FinanceDirection.expense &&
        draft.direction != FinanceDirection.transfer) {
      throw ArgumentError.value(draft.direction, 'direction');
    }
    if (draft.currency.trim().isEmpty || draft.category.trim().isEmpty) {
      throw ArgumentError('Currency and category are required.');
    }
  }
}

String? _optional(String? value) =>
    value == null || value.trim().isEmpty ? null : value.trim();
