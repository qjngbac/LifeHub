import 'package:flutter/material.dart';
import 'package:lifehub/features/data_hub/application/data_hub_preferences.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class OnboardingPage extends StatefulWidget {
  const OnboardingPage({
    required this.onFinished,
    this.onPresetSelected,
    super.key,
  });

  final Future<void> Function() onFinished;
  final Future<void> Function(DataHubPreset preset)? onPresetSelected;

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  final controller = PageController();
  var page = 0;
  var finishing = false;
  String? _selectedPresetId;

  static List<_OnboardingItem> get pages => <_OnboardingItem>[
    _OnboardingItem(
      icon: Icons.today_outlined,
      title: tr('先从今天开始'),
      body: tr('首页集中显示今天的任务、日程和习惯。完成任务请点勾选框，点击卡片可以继续编辑。'),
    ),
    _OnboardingItem(
      icon: Icons.calendar_month_outlined,
      title: tr('安排日程和课程'),
      body: tr('日程适合按时间发生的事情；课程表独立展示，不会把每节课重复塞进日程列表。'),
    ),
    _OnboardingItem(
      icon: Icons.storage_outlined,
      title: tr('按需要整理数据页'),
      body: tr('数据页模块可以固定、排序或隐藏。隐藏只影响入口，不会删除任何本地数据。'),
      showPresetPicker: true,
    ),
    _OnboardingItem(
      icon: Icons.shield_outlined,
      title: tr('提醒与备份都在本地'),
      body: tr('通知、桌面组件和备份需要分别开启。建议先导出一次加密备份，并妥善保存密码。'),
    ),
  ];

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<void> finish({required bool applyPreset}) async {
    if (finishing) return;
    setState(() => finishing = true);
    if (applyPreset && _selectedPresetId != null) {
      final preset = DataHubPreset.byId(_selectedPresetId);
      if (preset != null && widget.onPresetSelected != null) {
        await widget.onPresetSelected!(preset);
      }
    }
    await widget.onFinished();
    if (mounted) setState(() => finishing = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Column(children: [
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: finishing ? null : () => finish(applyPreset: false),
                child: Text(tr('跳过引导')),
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: controller,
                itemCount: pages.length,
                onPageChanged: (value) => setState(() => page = value),
                itemBuilder: (context, index) => _OnboardingCard(
                  item: pages[index],
                  selectedPresetId: _selectedPresetId,
                  onSelectPreset: (id) =>
                      setState(() => _selectedPresetId = id),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
              child: Column(children: [
                Wrap(
                  spacing: 8,
                  children: List.generate(
                    pages.length,
                    (index) => AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      width: index == page ? 24 : 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: index == page
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(context).colorScheme.outlineVariant,
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: finishing
                        ? null
                        : () async {
                            if (page == pages.length - 1) {
                              await finish(applyPreset: true);
                            } else {
                              await controller.nextPage(
                                duration: const Duration(milliseconds: 220),
                                curve: Curves.easeOut,
                              );
                            }
                          },
                    child: Text(page == pages.length - 1 ? tr('开始使用') : tr('下一步')),
                  ),
                ),
              ]),
            ),
          ]),
        ),
      );
}

class _OnboardingCard extends StatelessWidget {
  const _OnboardingCard({
    required this.item,
    required this.selectedPresetId,
    required this.onSelectPreset,
  });

  final _OnboardingItem item;
  final String? selectedPresetId;
  final ValueChanged<String> onSelectPreset;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selected = DataHubPreset.byId(selectedPresetId);
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 320),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(item.icon, size: 84, color: theme.colorScheme.primary),
            const SizedBox(height: 28),
            Text(
              item.title,
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineMedium,
            ),
            const SizedBox(height: 16),
            Text(
              item.body,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge,
            ),
            if (item.showPresetPicker) ...[
              const SizedBox(height: 24),
              Text(
                tr('可选：先挑一套数据页布局（之后随时可改）'),
                textAlign: TextAlign.center,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final preset in DataHubPreset.presets)
                    ChoiceChip(
                      showCheckmark: false,
                      label: Text(preset.title),
                      selected: (selectedPresetId ?? 'all') == preset.id,
                      onSelected: (_) => onSelectPreset(preset.id),
                    ),
                ],
              ),
              if (selected != null) ...[
                const SizedBox(height: 10),
                Text(
                  selected.description,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _OnboardingItem {
  const _OnboardingItem({
    required this.icon,
    required this.title,
    required this.body,
    this.showPresetPicker = false,
  });

  final IconData icon;
  final String title;
  final String body;
  final bool showPresetPicker;
}
