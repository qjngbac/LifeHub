import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/household/data/maintenance_repository.dart';
import 'package:lifehub/shared/ui/actionable_empty_state.dart';
import 'package:lifehub/shared/ui/keyboard_safe_form_dialog.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class MaintenancePage extends ConsumerStatefulWidget {
  const MaintenancePage({super.key});
  @override
  ConsumerState<MaintenancePage> createState() => _MaintenancePageState();
}

class _MaintenancePageState extends ConsumerState<MaintenancePage> {
  var revision = 0;

  @override
  Widget build(BuildContext context) {
    ref.watch(refreshProvider);
    final repository = MaintenanceRepository(ref.watch(databaseProvider));
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final warningColor =
        isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706);

    return Scaffold(
      appBar: AppBar(title: Text(tr('周期维护'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _add(repository),
        icon: const Icon(Icons.add),
        label: Text(tr('维护计划')),
      ),
      body: FutureBuilder(
        key: ValueKey(revision),
        future: repository.list(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.error_outline,
                      size: 40,
                      color: colorScheme.error,
                    ),
                    const SizedBox(height: 10),
                    Text(tr('维护计划加载失败，请重试')),
                    const SizedBox(height: 12),
                    FilledButton.tonal(
                      onPressed: () => setState(() => revision++),
                      child: Text(tr('重试')),
                    ),
                  ],
                ),
              ),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final rows = snapshot.data!;
          if (rows.isEmpty) {
            return ActionableEmptyState(
              icon: Icons.home_repair_service_outlined,
              title: tr('还没有周期维护计划'),
              message: tr('滤芯更换、空调清洗、床品除螨等周期保养记在这里，到期自动提醒。'),
              actionLabel: tr('添加维护计划'),
              onAction: () => _add(repository),
            );
          }
          final now = DateTime.now();
          final today = DateTime(now.year, now.month, now.day);

          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 92),
            itemCount: rows.length,
            itemBuilder: (context, index) {
              final row = rows[index];
              final dueDate = DateTime.fromMillisecondsSinceEpoch(row.nextDueAt);
              final dueDay = DateTime(dueDate.year, dueDate.month, dueDate.day);
              final diffDays = dueDay.difference(today).inDays;
              final isOverdue = diffDays < 0;
              final isSoon = diffDays >= 0 && diffDays <= 7;

              final accent = isOverdue
                  ? colorScheme.error
                  : (isSoon ? warningColor : colorScheme.primary);
              final statusLabel = isOverdue
                  ? tr('已逾期 {0} 天', [-diffDays])
                  : (diffDays == 0 ? tr('今天到期') : tr('剩 {0} 天', [diffDays]));

              return Card(
                elevation: 0,
                margin: const EdgeInsets.only(bottom: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: BorderSide(
                    color: isOverdue
                        ? colorScheme.error.withValues(alpha: 0.45)
                        : colorScheme.outlineVariant.withValues(
                            alpha: isDark ? 0.42 : 0.58,
                          ),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
                  child: Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: isDark ? 0.18 : 0.12),
                          borderRadius: BorderRadius.circular(13),
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          Icons.home_repair_service_outlined,
                          color: accent,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    row.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: accent.withValues(
                                      alpha: isDark ? 0.20 : 0.14,
                                    ),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    statusLabel,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: accent,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              tr('下次 {0} · 每 {1} 天', [DateFormat('yyyy-MM-dd').format(dueDate), row.intervalDays]),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      PopupMenuButton<String>(
                        onSelected: (value) async {
                          if (value == 'task') {
                            await repository.ensureCurrentTask(row.id);
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(tr('已生成维护任务'))),
                              );
                            }
                          }
                          if (value == 'done') {
                            await repository.completePlan(row.id);
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(tr('已记录完成并推算下次周期'))),
                              );
                            }
                          }
                          if (mounted) setState(() => revision++);
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            value: 'done',
                            child: Row(
                              children: [
                                Icon(Icons.check_circle_outline, size: 18),
                                SizedBox(width: 8),
                                Text(tr('完成本次维护')),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'task',
                            child: Row(
                              children: [
                                Icon(Icons.add_task_outlined, size: 18),
                                SizedBox(width: 8),
                                Text(tr('生成维护任务')),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  InputDecoration _inputDecoration(
    BuildContext context, {
    required String label,
    String? hint,
  }) {
    final scheme = Theme.of(context).colorScheme;
    OutlineInputBorder border(Color color, double width) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: color, width: width),
        );
    final idle = scheme.outlineVariant.withValues(alpha: 0.75);
    return InputDecoration(
      labelText: label,
      hintText: hint,
      isDense: true,
      filled: true,
      fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: border(idle, 1),
      enabledBorder: border(idle, 1),
      focusedBorder: border(scheme.primary, 1.6),
    );
  }

  Future<void> _add(MaintenanceRepository repository) async {
    final title = TextEditingController();
    final days = TextEditingController(text: '30');
    var due = DateTime.now().add(const Duration(days: 30));
    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          final scheme = Theme.of(context).colorScheme;
          return KeyboardSafeFormDialog(
            title: Text(tr('添加维护计划')),
            body: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: title,
                  autofocus: true,
                  decoration: _inputDecoration(
                    context,
                    label: tr('维护事项'),
                    hint: tr('例如 更换净水器滤芯'),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: days,
                  keyboardType: TextInputType.number,
                  decoration: _inputDecoration(
                    context,
                    label: tr('间隔天数'),
                    hint: tr('如 30 / 90'),
                  ),
                ),
                const SizedBox(height: 12),
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () async {
                    final value = await showDatePicker(
                      context: context,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2100),
                      initialDate: due,
                      barrierDismissible: false,
                    );
                    if (value != null) setDialogState(() => due = value);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color:
                          scheme.surfaceContainerHighest.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: scheme.outlineVariant.withValues(alpha: 0.75),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tr('首次到期'),
                                style: Theme.of(context)
                                    .textTheme
                                    .labelSmall
                                    ?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                DateFormat('yyyy-MM-dd').format(due),
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.event_outlined,
                          size: 20,
                          color: scheme.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr('取消')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(tr('保存')),
              ),
            ],
          );
        },
      ),
    );
    if (accepted == true && title.text.trim().isNotEmpty) {
      final parsedDays = int.tryParse(days.text.trim());
      if (parsedDays == null || parsedDays <= 0) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr('请输入有效的天数'))),
          );
        }
      } else {
        await repository.create(
          MaintenanceDraft(
            title: title.text.trim(),
            intervalDays: parsedDays,
            nextDueAt: due,
          ),
        );
        if (mounted) setState(() => revision++);
      }
    }
    title.dispose();
    days.dispose();
  }
}
