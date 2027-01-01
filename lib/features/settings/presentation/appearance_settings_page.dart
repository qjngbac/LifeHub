import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lifehub/core/settings/app_settings.dart';
import 'package:lifehub/shared/ui/lifehub_theme.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class AppearanceSettingsPage extends ConsumerWidget {
  const AppearanceSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(appSettingsProvider);
    final notifier = ref.read(appSettingsProvider.notifier);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    void feedback() {
      if (settings.hapticFeedback) HapticFeedback.selectionClick();
    }

    return LifeHubBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: Text(tr('外观与主题'))),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            _PreviewCard(settings: settings),
            const SizedBox(height: 12),
            Text(tr('深浅模式'), style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<ThemeMode>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(
                        value: ThemeMode.system,
                        label: Text(tr('跟随系统')),
                        icon: Icon(Icons.brightness_auto_outlined, size: 18),
                      ),
                      ButtonSegment(
                        value: ThemeMode.light,
                        label: Text(tr('浅色')),
                        icon: Icon(Icons.light_mode_outlined, size: 18),
                      ),
                      ButtonSegment(
                        value: ThemeMode.dark,
                        label: Text(tr('深色')),
                        icon: Icon(Icons.dark_mode_outlined, size: 18),
                      ),
                    ],
                    selected: {settings.themeMode},
                    onSelectionChanged: (values) {
                      feedback();
                      notifier.setTheme(values.first);
                    },
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(tr('主题色'), style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 16, 12, 14),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: ThemeAccent.values.map((accent) {
                    final selected = settings.accent == accent;
                    return Expanded(
                      child: InkWell(
                        key: ValueKey('theme_accent_${accent.name}'),
                        borderRadius: BorderRadius.circular(14),
                        onTap: () {
                          feedback();
                          notifier.setAccent(accent);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 180),
                                width: 40,
                                height: 40,
                                padding: const EdgeInsets.all(3),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: selected
                                        ? accent.seedColor
                                        : Colors.transparent,
                                    width: 2.2,
                                  ),
                                ),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: accent.seedColor,
                                    shape: BoxShape.circle,
                                  ),
                                  child: selected
                                      ? const Icon(
                                          Icons.check_rounded,
                                          size: 18,
                                          color: Colors.white,
                                        )
                                      : null,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                accent.label,
                                textAlign: TextAlign.center,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontWeight: selected
                                      ? FontWeight.w600
                                      : FontWeight.normal,
                                  color: selected
                                      ? colors.primary
                                      : colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(tr('卡片风格'), style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<CardStyle>(
                        showSelectedIcon: false,
                        segments: CardStyle.values
                            .map(
                              (style) => ButtonSegment(
                                value: style,
                                label: Text(style.label),
                              ),
                            )
                            .toList(),
                        selected: {settings.cardStyle},
                        onSelectionChanged: (values) {
                          feedback();
                          notifier.setCardStyle(values.first);
                        },
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      settings.cardStyle.description,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(tr('圆角风格'), style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<CornerStyle>(
                    showSelectedIcon: false,
                    segments: CornerStyle.values
                        .map(
                          (style) => ButtonSegment(
                            value: style,
                            label: Text(style.label),
                          ),
                        )
                        .toList(),
                    selected: {settings.cornerStyle},
                    onSelectionChanged: (values) {
                      feedback();
                      notifier.setCornerStyle(values.first);
                    },
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(tr('交互反馈'), style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Card(
              child: SwitchListTile(
                secondary: const Icon(Icons.vibration_outlined),
                title: Text(tr('轻触觉反馈')),
                subtitle: Text(tr('切换底部页签、快速新建与外观选项时给予轻微震动提示')),
                value: settings.hapticFeedback,
                onChanged: (value) {
                  if (value) HapticFeedback.selectionClick();
                  notifier.setHapticFeedback(value);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PreviewCard extends StatelessWidget {
  const _PreviewCard({required this.settings});

  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(
                      settings.cornerStyle.controlRadius,
                    ),
                  ),
                  child: Icon(
                    Icons.auto_awesome_rounded,
                    size: 20,
                    color: colors.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('实时效果预览'),
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        '${settings.accent.label} · ${settings.cardStyle.label} · ${settings.cornerStyle.label}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                Chip(
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  label: Text(settings.accent.label),
                ),
                FilledButton.tonal(
                  onPressed: () {},
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(tr('按钮样式')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
