import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifehub/l10n/app_localizations.dart';

void main() {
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

    test('pt_BR translates core terminology', () {
      const l10n = AppLocalizations(Locale('pt', 'BR'));
      expect(l10n.translate('日程'), 'Agenda');
      expect(l10n.translate('任务'), 'Tarefas');
      expect(l10n.translate('提醒中心'), 'Central de lembretes');
      expect(l10n.translate('外观与提醒'), 'Aparência e lembretes');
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
  });
}
