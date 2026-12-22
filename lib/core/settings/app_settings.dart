import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/l10n/app_localizations.dart';

enum LifeMode { student, work, daily, outdoor }

extension LifeModeLabel on LifeMode {
  String get label => switch (this) {
        LifeMode.student => tr('学生'),
        LifeMode.work => tr('工作'),
        LifeMode.daily => tr('日常'),
        LifeMode.outdoor => tr('户外'),
      };
}

class AppSettings {
  static const privacyModeKey = 'privacy_mode';
  static const localeKey = 'app_locale';

  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.modes = const {LifeMode.daily},
    this.privacyMode = false,
    this.locale = const Locale('zh', 'CN'),
  });
  final ThemeMode themeMode;
  final Set<LifeMode> modes;
  final bool privacyMode;
  final Locale locale;

  AppSettings copyWith({
    ThemeMode? themeMode,
    Set<LifeMode>? modes,
    bool? privacyMode,
    Locale? locale,
  }) =>
      AppSettings(
        themeMode: themeMode ?? this.themeMode,
        modes: modes ?? this.modes,
        privacyMode: privacyMode ?? this.privacyMode,
        locale: locale ?? this.locale,
      );
}

class AppSettingsNotifier extends StateNotifier<AppSettings> {
  AppSettingsNotifier(this.ref) : super(_load(ref));
  final Ref ref;

  static AppSettings _load(Ref ref) {
    final preferences = ref.read(sharedPreferencesProvider);
    final themeName = preferences?.getString('theme_mode');
    final theme =
        ThemeMode.values.where((value) => value.name == themeName).firstOrNull;
    final savedModes = preferences?.getStringList('life_modes');
    final modes = savedModes
        ?.map((name) =>
            LifeMode.values.where((value) => value.name == name).firstOrNull)
        .whereType<LifeMode>()
        .toSet();
    final savedLocale = preferences?.getString(AppSettings.localeKey);
    return AppSettings(
      themeMode: theme ?? ThemeMode.system,
      modes: modes == null || modes.isEmpty ? {LifeMode.daily} : modes,
      privacyMode: preferences?.getBool(AppSettings.privacyModeKey) ?? false,
      locale: savedLocale == 'pt_BR'
          ? const Locale('pt', 'BR')
          : const Locale('zh', 'CN'),
    );
  }

  Future<void> setTheme(ThemeMode mode) async {
    state = state.copyWith(themeMode: mode);
    await ref
        .read(sharedPreferencesProvider)
        ?.setString('theme_mode', mode.name);
  }

  Future<void> toggleMode(LifeMode mode, bool enabled) async {
    final modes = {...state.modes};
    if (enabled) {
      modes.add(mode);
    } else if (modes.length > 1) {
      modes.remove(mode);
    }
    state = state.copyWith(modes: modes);
    await ref.read(sharedPreferencesProvider)?.setStringList(
        'life_modes', modes.map((value) => value.name).toList());
  }

  Future<void> setLocale(Locale locale) async {
    state = state.copyWith(locale: locale);
    await ref.read(sharedPreferencesProvider)?.setString(
        AppSettings.localeKey, '${locale.languageCode}_${locale.countryCode}');
  }

  Future<void> setPrivacyMode(bool enabled) async {
    state = state.copyWith(privacyMode: enabled);
    await ref
        .read(sharedPreferencesProvider)
        ?.setBool(AppSettings.privacyModeKey, enabled);
  }
}

final appSettingsProvider =
    StateNotifierProvider<AppSettingsNotifier, AppSettings>(
  (ref) => AppSettingsNotifier(ref),
);
