import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lifehub/app/home_screen.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/core/settings/app_settings.dart';
import 'package:lifehub/features/data_hub/application/data_hub_preferences.dart';
import 'package:lifehub/features/data_hub/presentation/data_hub_page.dart';
import 'package:lifehub/features/focus/application/focus_deadline_monitor.dart';
import 'package:lifehub/features/onboarding/application/onboarding_preferences.dart';
import 'package:lifehub/features/onboarding/presentation/onboarding_page.dart';
import 'package:lifehub/l10n/app_localizations.dart';
import 'package:lifehub/shared/ui/lifehub_theme.dart';

class LifeHubApp extends ConsumerStatefulWidget {
  const LifeHubApp({super.key});

  @override
  ConsumerState<LifeHubApp> createState() => _LifeHubAppState();
}

class _LifeHubAppState extends ConsumerState<LifeHubApp>
    with WidgetsBindingObserver {
  late final FocusDeadlineMonitor _focusDeadline;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _focusDeadline = ref.read(focusDeadlineMonitorProvider);
    unawaited(_focusDeadline.refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_focusDeadline.refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appSettingsProvider);
    return MaterialApp(
      title: 'LifeHub',
      debugShowCheckedModeBanner: false,
      theme: LifeHubTheme.light(
        accent: settings.accent,
        cardStyle: settings.cardStyle,
        cornerStyle: settings.cornerStyle,
      ),
      darkTheme: LifeHubTheme.dark(
        accent: settings.accent,
        cardStyle: settings.cardStyle,
        cornerStyle: settings.cornerStyle,
      ),
      themeMode: settings.themeMode,
      locale: settings.locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) => LifeHubBackground(
        child: child ?? const SizedBox.shrink(),
      ),
      home: const _OnboardingGate(),
    );
  }
}

class _OnboardingGate extends ConsumerStatefulWidget {
  const _OnboardingGate();

  @override
  ConsumerState<_OnboardingGate> createState() => _OnboardingGateState();
}

class _OnboardingGateState extends ConsumerState<_OnboardingGate> {
  var completedInSession = false;

  @override
  Widget build(BuildContext context) {
    final shared = ref.watch(sharedPreferencesProvider);
    if (shared == null ||
        completedInSession ||
        OnboardingPreferences(shared).isCompleted) {
      return const HomeScreen();
    }
    return OnboardingPage(
      onPresetSelected: (preset) async {
        await DataHubPreferences(shared).applyPreset(preset, kDataHubModuleIds);
      },
      onFinished: () async {
        await OnboardingPreferences(shared).complete();
        if (mounted) setState(() => completedInSession = true);
      },
    );
  }
}
