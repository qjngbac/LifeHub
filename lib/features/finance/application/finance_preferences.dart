import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class UserMerchantRule {
  final String counterparty;
  final String category;
  final String? subCategory;
  final String? expenseNature;

  const UserMerchantRule({
    required this.counterparty,
    required this.category,
    this.subCategory,
    this.expenseNature,
  });

  Map<String, dynamic> toJson() => {
        'counterparty': counterparty,
        'category': category,
        if (subCategory != null) 'subCategory': subCategory,
        if (expenseNature != null) 'expenseNature': expenseNature,
      };

  factory UserMerchantRule.fromJson(Map<String, dynamic> json) =>
      UserMerchantRule(
        counterparty: json['counterparty'] as String,
        category: json['category'] as String,
        subCategory: json['subCategory'] as String?,
        expenseNature: json['expenseNature'] as String?,
      );
}

class FinanceQuickTemplate {
  final String id;
  final String label;
  final String direction;
  final String category;
  final String? subCategory;
  final int amountMinor;
  final String? note;
  final String? expenseNature;

  const FinanceQuickTemplate({
    required this.id,
    required this.label,
    required this.direction,
    required this.category,
    this.subCategory,
    required this.amountMinor,
    this.note,
    this.expenseNature,
  });

  static final List<FinanceQuickTemplate> defaults = [
    FinanceQuickTemplate(
      id: 'tpl_breakfast',
      label: tr('早餐'),
      direction: 'EXPENSE',
      category: 'FOOD',
      subCategory: tr('早餐'),
      amountMinor: 1000,
      note: tr('早餐'),
      expenseNature: 'NEED',
    ),
    FinanceQuickTemplate(
      id: 'tpl_lunch',
      label: tr('午餐'),
      direction: 'EXPENSE',
      category: 'FOOD',
      subCategory: tr('正餐'),
      amountMinor: 2500,
      note: tr('午餐'),
      expenseNature: 'NEED',
    ),
    FinanceQuickTemplate(
      id: 'tpl_commute',
      label: tr('通勤'),
      direction: 'EXPENSE',
      category: 'TRANSPORT',
      subCategory: tr('公交地铁'),
      amountMinor: 600,
      note: tr('地铁公交'),
      expenseNature: 'NEED',
    ),
    FinanceQuickTemplate(
      id: 'tpl_coffee',
      label: tr('咖啡饮品'),
      direction: 'EXPENSE',
      category: 'FOOD',
      subCategory: tr('茶饮咖啡'),
      amountMinor: 1800,
      note: tr('咖啡饮品'),
      expenseNature: 'WANT',
    ),
  ];

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'direction': direction,
        'category': category,
        if (subCategory != null) 'subCategory': subCategory,
        'amountMinor': amountMinor,
        if (note != null) 'note': note,
        if (expenseNature != null) 'expenseNature': expenseNature,
      };

  factory FinanceQuickTemplate.fromJson(Map<String, dynamic> json) =>
      FinanceQuickTemplate(
        id: json['id'] as String,
        label: json['label'] as String,
        direction: json['direction'] as String,
        category: json['category'] as String,
        subCategory: json['subCategory'] as String?,
        amountMinor: (json['amountMinor'] as num).toInt(),
        note: json['note'] as String?,
        expenseNature: json['expenseNature'] as String?,
      );
}

class FinancePreferences {
  final SharedPreferences _preferences;

  FinancePreferences(this._preferences);

  static const _monthlyBudgetPrefix = 'finance.budget.';
  static const _defaultMonthlyBudget = 'finance.budget.default';
  static const _merchantRulesKey = 'finance.merchant_rules';
  static const _quickTemplatesKey = 'finance.quick_templates';

  /// Get monthly budget in minor units (cents/分). Returns null if not set.
  int? getMonthlyBudget(int year, int month) {
    final key = '$_monthlyBudgetPrefix${year}_${month.toString().padLeft(2, '0')}';
    if (_preferences.containsKey(key)) {
      return _preferences.getInt(key);
    }
    // Fallback to default monthly budget if any
    if (_preferences.containsKey(_defaultMonthlyBudget)) {
      return _preferences.getInt(_defaultMonthlyBudget);
    }
    return null;
  }

  /// Set monthly budget in minor units. If [budgetMinor] is null or <= 0, removes the budget.
  Future<void> setMonthlyBudget(int year, int month, int? budgetMinor) async {
    final key = '$_monthlyBudgetPrefix${year}_${month.toString().padLeft(2, '0')}';
    if (budgetMinor == null || budgetMinor <= 0) {
      await _preferences.remove(key);
    } else {
      await _preferences.setInt(key, budgetMinor);
    }
  }

  /// Get all learned merchant rules
  Map<String, UserMerchantRule> getMerchantRules() {
    final raw = _preferences.getString(_merchantRulesKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return decoded.map(
        (key, value) => MapEntry(
          key,
          UserMerchantRule.fromJson(value as Map<String, dynamic>),
        ),
      );
    } catch (_) {
      return {};
    }
  }

  /// Save or update a learned merchant rule
  Future<void> saveMerchantRule(
    String counterparty, {
    required String category,
    String? subCategory,
    String? expenseNature,
  }) async {
    final trimmed = counterparty.trim();
    if (trimmed.isEmpty) return;
    final rules = getMerchantRules();
    rules[trimmed] = UserMerchantRule(
      counterparty: trimmed,
      category: category,
      subCategory: subCategory,
      expenseNature: expenseNature,
    );
    final encoded = jsonEncode(rules.map((k, v) => MapEntry(k, v.toJson())));
    await _preferences.setString(_merchantRulesKey, encoded);
  }

  /// Remove a merchant rule
  Future<void> removeMerchantRule(String counterparty) async {
    final trimmed = counterparty.trim();
    final rules = getMerchantRules();
    if (rules.remove(trimmed) != null) {
      final encoded = jsonEncode(rules.map((k, v) => MapEntry(k, v.toJson())));
      await _preferences.setString(_merchantRulesKey, encoded);
    }
  }

  /// Load quick bookkeeping templates (falls back to built-in defaults if never customized).
  List<FinanceQuickTemplate> getQuickTemplates() {
    if (!_preferences.containsKey(_quickTemplatesKey)) {
      return List<FinanceQuickTemplate>.of(FinanceQuickTemplate.defaults);
    }
    final raw = _preferences.getString(_quickTemplatesKey);
    if (raw == null || raw.isEmpty) return const <FinanceQuickTemplate>[];
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded
          .map((e) => FinanceQuickTemplate.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return List<FinanceQuickTemplate>.of(FinanceQuickTemplate.defaults);
    }
  }

  Future<void> saveQuickTemplates(List<FinanceQuickTemplate> templates) async {
    final encoded = jsonEncode(templates.map((t) => t.toJson()).toList());
    await _preferences.setString(_quickTemplatesKey, encoded);
  }

  Future<List<FinanceQuickTemplate>> addQuickTemplate(
    FinanceQuickTemplate template,
  ) async {
    final current = getQuickTemplates();
    final next = [
      template,
      ...current.where((t) => t.id != template.id && t.label != template.label),
    ].take(12).toList();
    await saveQuickTemplates(next);
    return next;
  }

  Future<List<FinanceQuickTemplate>> removeQuickTemplate(String id) async {
    final current = getQuickTemplates();
    final next = current.where((t) => t.id != id).toList();
    await saveQuickTemplates(next);
    return next;
  }
}
