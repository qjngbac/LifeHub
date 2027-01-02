import 'package:drift/native.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/extensions/module_registry.dart';
import 'package:lifehub/core/settings/app_settings.dart';
import 'package:lifehub/features/finance/application/finance_preferences.dart';
import 'package:lifehub/features/finance/data/account_repository.dart';
import 'package:lifehub/features/finance/domain/finance_models.dart';
import 'package:lifehub/features/household/data/household_repository.dart';
import 'package:lifehub/features/life_records/domain/mood_catalog.dart';
import 'package:lifehub/features/list/data/list_repository.dart';
import 'package:lifehub/features/relations/data/relation_repository.dart';
import 'package:lifehub/features/reminder/data/reminder_repository.dart';
import 'package:lifehub/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  tearDown(() {
    AppLocalizations.currentLocale = const Locale('zh', 'CN');
  });

  group('AppLocalizations', () {
    test('supports zh_CN (default) and pt_BR', () {
      expect(
        AppLocalizations.supportedLocales,
        containsAll(const [Locale('zh', 'CN'), Locale('pt', 'BR')]),
      );
      expect(AppLocalizations.supportedLocales.first,
          const Locale('zh', 'CN'));
    });

    test('zh_CN keeps the original strings', () {
      const l10n = AppLocalizations(Locale('zh', 'CN'));
      expect(l10n.translate('日程'), '日程');
      expect(l10n.translate('任务'), '任务');
    });

    test('pt_BR translates core terminology and multiline keys', () {
      const l10n = AppLocalizations(Locale('pt', 'BR'));
      expect(l10n.translate('日程'), 'Agenda');
      expect(l10n.translate('任务'), 'Tarefas');
      expect(l10n.translate('提醒中心'), 'Central de lembretes');
      expect(l10n.translate('外观与提醒'), 'Aparência e lembretes');
      expect(
        l10n.translate('\nAndroid 省电策略可能延后自动备份。'),
        isNot('\nAndroid 省电策略可能延后自动备份。'),
      );
      expect(
        l10n.translate('\n较上期变化：{0}。', ['+10%']),
        contains('+10%'),
      );
    });

    test('untranslated strings fall back to the source', () {
      const l10n = AppLocalizations(Locale('pt', 'BR'));
      expect(l10n.translate('未翻译的字符串'), '未翻译的字符串');
    });

    test('delegate supports both locales', () {
      expect(AppLocalizations.delegate.isSupported(const Locale('zh', 'CN')),
          isTrue);
      expect(AppLocalizations.delegate.isSupported(const Locale('pt', 'BR')),
          isTrue);
    });

    test('switching locale dynamically updates catalog getters and dateLocale',
        () {
      AppLocalizations.currentLocale = const Locale('zh', 'CN');
      expect(AppLocalizations.dateLocale, 'zh_CN');
      final zhFood = FinanceCategoryCatalog.expenseCategories.first.name;
      final zhTemplate = FinanceQuickTemplate.defaults.first.label;
      final zhMood = MoodCatalog.values.first.label;
      final zhModule = coreModules.first.title;
      final zhReminder = reminderTypeLabels['TASK'];
      final zhListItem = ListRepository.templates['购物']!.first;

      AppLocalizations.currentLocale = const Locale('pt', 'BR');
      expect(AppLocalizations.dateLocale, 'pt_BR');
      final ptFood = FinanceCategoryCatalog.expenseCategories.first.name;
      final ptTemplate = FinanceQuickTemplate.defaults.first.label;
      final ptMood = MoodCatalog.values.first.label;
      final ptModule = coreModules.first.title;
      final ptReminder = reminderTypeLabels['TASK'];
      final ptListItem = ListRepository.templates['购物']!.first;

      expect(ptFood, isNot(zhFood));
      expect(ptTemplate, isNot(zhTemplate));
      expect(ptMood, isNot(zhMood));
      expect(ptModule, isNot(zhModule));
      expect(ptReminder, isNot(zhReminder));
      expect(ptListItem, isNot(zhListItem));

      // Persisted keys stay canonical Chinese even in pt_BR
      expect(FinanceCategoryCatalog.commonSceneTags, contains('异地消费'));
      expect(FinanceCategoryCatalog.transferSubcategories, contains('储蓄充值'));
      expect(
        FinanceCategoryCatalog.expenseCategories.first.subcategories,
        contains('外卖午餐'),
      );
      expect(FinanceQuickTemplate.defaults.first.subCategory, '早餐');

      AppLocalizations.currentLocale = const Locale('zh', 'CN');
      expect(FinanceCategoryCatalog.expenseCategories.first.name, zhFood);
      expect(MoodCatalog.values.first.label, zhMood);
      expect(coreModules.first.title, zhModule);
    });

    test('syncLocaleFromPreferences restores saved locale for background tasks',
        () async {
      SharedPreferences.setMockInitialValues({AppSettings.localeKey: 'pt_BR'});
      final prefs = await SharedPreferences.getInstance();
      final locale = AppSettings.syncLocaleFromPreferences(prefs);
      expect(locale, const Locale('pt', 'BR'));
      expect(AppLocalizations.isPtBr, isTrue);
    });

    test('ensureDefaultAccounts persists canonical names independent of locale',
        () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = AccountRepository(db);

      AppLocalizations.currentLocale = const Locale('pt', 'BR');
      await repo.ensureDefaultAccounts();
      final accounts = await repo.listAccounts();

      expect(accounts.map((a) => a.name), contains('微信钱包'));
      expect(accounts.map((a) => a.name), contains('支付宝'));
      final wechat = accounts.firstWhere((a) => a.name == '微信钱包');
      expect(tr(wechat.name), isNot('微信钱包'));

      AppLocalizations.currentLocale = const Locale('zh', 'CN');
      expect(tr(wechat.name), '微信钱包');
    });

    test('list templates, household restock, and relation SQL work in pt_BR',
        () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      AppLocalizations.currentLocale = const Locale('pt', 'BR');

      final listRepo = ListRepository(db);
      final created = await listRepo.createFromTemplate('购物');
      expect(created.title, '购物');

      final householdRepo = HouseholdRepository(db);
      final item1 = await householdRepo.create(
        const HouseholdDraft(name: '牙膏', itemKind: HouseholdItemKind.consumable),
      );
      final item2 = await householdRepo.create(
        const HouseholdDraft(name: '洗发水', itemKind: HouseholdItemKind.consumable),
      );
      await householdRepo.addToShoppingList(item1.id);
      await householdRepo.addToShoppingList(item2.id);
      final shoppingLists = (await listRepo.lists())
          .where((l) => l.title == '购物')
          .toList();
      expect(shoppingLists.length, 1);

      final relationRepo = RelationRepository(db);
      final candidates = await relationRepo.candidates(query: '');
      expect(candidates, isNotNull);
    });
  });
}
