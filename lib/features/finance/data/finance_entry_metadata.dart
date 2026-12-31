import 'dart:convert';

const billImportKeyField = 'billImportKey';
const transferTargetAppliedField = 'transferTargetApplied';
const reimbursedTargetAccountIdField = 'reimbursedTargetAccountId';
const reimbursedAmountMinorField = 'reimbursedAmountMinor';

Map<String, Object?> readFinanceEntryMetadata(String raw) {
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, Object?>) return decoded;
  } on FormatException {
    // Older metadata can be absent or malformed.
  }
  return {};
}
