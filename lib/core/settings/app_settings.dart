import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lifehub/core/providers.dart';

enum LifeMode { student, work, daily, outdoor }

enum ThemeAccent { lavender, sage, ocean, amber, rose }

enum CardStyle { glass, outlined, elevated }

enum CornerStyle { rounded, compact, pill }

extension ThemeAccentMeta on ThemeAccent {
  String get label => switch (this) {
        ThemeAccent.lavender => '薰衣草紫',
        ThemeAccent.sage => '青瓷绿',
        ThemeAccent.ocean => '海盐蓝',
        ThemeAccent.amber => '暖琥珀',
        ThemeAccent.rose => '玫瑰豆沙',
      };

  Color get seedColor => switch (this) {
        ThemeAccent.lavender => const Color(0xFF8B79C6),
        ThemeAccent.sage => const Color(0xFF2E8B7D),
        ThemeAccent.ocean => const Color(0xFF3B7DD8),
        ThemeAccent.amber => const Color(0xFFD97706),
        ThemeAccent.rose => const Color(0xFFC05672),
      };
}

extension CardStyleMeta on CardStyle {
  String get label => switch (this) {
        CardStyle.glass => '柔光玻璃',
        CardStyle.outlined => '简约描边',
        CardStyle.elevated => '立体浮雕',
      };

  String get description => switch (this) {
        CardStyle.glass => '半透明柔光卡片与细描边，通透轻盈',
        CardStyle.outlined => '纯色卡片配清晰轮廓线，视觉更干练',
        CardStyle.elevated => '柔和投影突出层级，信息区分更鲜明',
      };
}

extension CornerStyleMeta on CornerStyle {
  String get label => switch (this) {
        CornerStyle.rounded => '柔和圆角',
        CornerStyle.compact => '利落微圆',
        CornerStyle.pill => '饱满圆润',
      };

  double get cardRadius => switch (this) {
        CornerStyle.rounded => 20,
        CornerStyle.compact => 12,
        CornerStyle.pill => 26,
      };

  double get controlRadius => switch (this) {
        CornerStyle.rounded => 14,
        CornerStyle.compact => 9,
        CornerStyle.pill => 18,
      };

  double get sheetRadius => switch (this) {
        CornerStyle.rounded => 24,
        CornerStyle.compact => 16,
        CornerStyle.pill => 28,
      };
}

extension LifeModeLabel on LifeMode {
  String get label => switch (this) {
        LifeMode.student => '学生',
        LifeMode.work => '工作',
        LifeMode.daily => '日常',
        LifeMode.outdoor => '户外',
      };
}

class AppSettings {
  static const privacyModeKey = 'privacy_mode';
  static const themeAccentKey = 'theme_accent';
  static const cardStyleKey = 'card_style';
  static const cornerStyleKey = 'corner_style';
  static const hapticFeedbackKey = 'haptic_feedback';

  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.accent = ThemeAccent.lavender,
    this.cardStyle = CardStyle.glass,
    this.cornerStyle = CornerStyle.rounded,
    this.hapticFeedback = true,
    this.modes = const {LifeMode.daily},
    this.privacyMode = false,
  });

  final ThemeMode themeMode;
  final ThemeAccent accent;
  final CardStyle cardStyle;
  final CornerStyle cornerStyle;
  final bool hapticFeedback;
  final Set<LifeMode> modes;
  final bool privacyMode;

  AppSettings copyWith({
    ThemeMode? themeMode,
    ThemeAccent? accent,
    CardStyle? cardStyle,
    CornerStyle? cornerStyle,
    bool? hapticFeedback,
    Set<LifeMode>? modes,
    bool? privacyMode,
  }) =>
      AppSettings(
        themeMode: themeMode ?? this.themeMode,
        accent: accent ?? this.accent,
        cardStyle: cardStyle ?? this.cardStyle,
        cornerStyle: cornerStyle ?? this.cornerStyle,
        hapticFeedback: hapticFeedback ?? this.hapticFeedback,
        modes: modes ?? this.modes,
        privacyMode: privacyMode ?? this.privacyMode,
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
    final accentName = preferences?.getString(AppSettings.themeAccentKey);
    final accent = ThemeAccent.values
        .where((value) => value.name == accentName)
        .firstOrNull;
    final cardStyleName = preferences?.getString(AppSettings.cardStyleKey);
    final cardStyle = CardStyle.values
        .where((value) => value.name == cardStyleName)
        .firstOrNull;
    final cornerStyleName = preferences?.getString(AppSettings.cornerStyleKey);
    final cornerStyle = CornerStyle.values
        .where((value) => value.name == cornerStyleName)
        .firstOrNull;
    final savedModes = preferences?.getStringList('life_modes');
    final modes = savedModes
        ?.map((name) =>
            LifeMode.values.where((value) => value.name == name).firstOrNull)
        .whereType<LifeMode>()
        .toSet();
    return AppSettings(
      themeMode: theme ?? ThemeMode.system,
      accent: accent ?? ThemeAccent.lavender,
      cardStyle: cardStyle ?? CardStyle.glass,
      cornerStyle: cornerStyle ?? CornerStyle.rounded,
      hapticFeedback:
          preferences?.getBool(AppSettings.hapticFeedbackKey) ?? true,
      modes: modes == null || modes.isEmpty ? {LifeMode.daily} : modes,
      privacyMode: preferences?.getBool(AppSettings.privacyModeKey) ?? false,
    );
  }

  Future<void> setTheme(ThemeMode mode) async {
    state = state.copyWith(themeMode: mode);
    await ref
        .read(sharedPreferencesProvider)
        ?.setString('theme_mode', mode.name);
  }

  Future<void> setAccent(ThemeAccent accent) async {
    state = state.copyWith(accent: accent);
    await ref
        .read(sharedPreferencesProvider)
        ?.setString(AppSettings.themeAccentKey, accent.name);
  }

  Future<void> setCardStyle(CardStyle style) async {
    state = state.copyWith(cardStyle: style);
    await ref
        .read(sharedPreferencesProvider)
        ?.setString(AppSettings.cardStyleKey, style.name);
  }

  Future<void> setCornerStyle(CornerStyle style) async {
    state = state.copyWith(cornerStyle: style);
    await ref
        .read(sharedPreferencesProvider)
        ?.setString(AppSettings.cornerStyleKey, style.name);
  }

  Future<void> setHapticFeedback(bool enabled) async {
    state = state.copyWith(hapticFeedback: enabled);
    await ref
        .read(sharedPreferencesProvider)
        ?.setBool(AppSettings.hapticFeedbackKey, enabled);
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
