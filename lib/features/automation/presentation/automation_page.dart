import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/automation/application/automation_engine.dart';
import 'package:lifehub/features/automation/data/automation_repository.dart';
import 'package:lifehub/features/life_records/data/anniversary_repository.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class AutomationPage extends ConsumerWidget {
  const AutomationPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(refreshProvider);
    final repository = AutomationRepository(ref.read(databaseProvider));
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('本地自动化')),
        actions: [
          IconButton(
            tooltip: tr('执行历史'),
            onPressed: () => _showHistory(context, repository),
            icon: const Icon(Icons.history),
          ),
          IconButton(
            tooltip: tr('立即检查规则'),
            onPressed: () async {
              final count = await AutomationEngine(ref.read(databaseProvider))
                  .runDue(DateTime.now());
              ref.read(refreshProvider.notifier).state++;
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      count > 0 ? tr('已执行 {0} 条到期规则', [count]) : tr('已检查所有规则，暂无待执行项'),
                    ),
                  ),
                );
              }
            },
            icon: const Icon(Icons.play_arrow),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _create(context, ref, repository),
        icon: const Icon(Icons.add),
        label: Text(tr('新建规则')),
      ),
      body: FutureBuilder<List<AutomationRuleEntry>>(
        future: repository.list(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.error_outline, size: 48),
                  const SizedBox(height: 12),
                  Text(tr('规则加载失败')),
                  const SizedBox(height: 12),
                  FilledButton.tonal(
                    onPressed: () => ref.read(refreshProvider.notifier).state++,
                    child: Text(tr('重试')),
                  ),
                ],
              ),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final rules = snapshot.data!;
          if (rules.isEmpty) {
            return Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.auto_awesome_outlined, size: 64),
                    SizedBox(height: 16),
                    Text(tr('还没有自动化规则')),
                    SizedBox(height: 8),
                    Text(
                      tr('这里只支持可预览、可关闭的本地规则，不执行任意脚本。'),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
            itemCount: rules.length,
            itemBuilder: (context, index) {
              final rule = rules[index];
              return Card(
                child: ListTile(
                  onTap: () => _preview(context, ref, repository, rule),
                  title: Text(rule.name),
                  subtitle: Text(
                    '${_triggerLabel(rule.triggerType, rule.triggerJson)} → ${_actionLabel(rule.actionType, rule.actionJson)}',
                  ),
                  trailing: Switch(
                    value: rule.enabled,
                    onChanged: (value) async {
                      await repository.setEnabled(rule.id, value);
                      ref.read(refreshProvider.notifier).state++;
                    },
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _create(
    BuildContext context,
    WidgetRef ref,
    AutomationRepository repository,
  ) async {
    final template = await showModalBottomSheet<String>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(tr('选择规则模板')),
                subtitle: Text(tr('创建前可以确认触发条件和结果')),
              ),
              ListTile(
                leading: const Icon(Icons.shopping_cart_checkout_outlined),
                title: Text(tr('低库存自动补货')),
                subtitle: Text(tr('家庭消耗品低于安全库存或用完时，自动加入购物清单')),
                onTap: () => Navigator.pop(context, 'LOW_STOCK'),
              ),
              ListTile(
                leading: const Icon(Icons.autorenew),
                title: Text(tr('订阅续费前提醒')),
                subtitle: Text(tr('订阅即将扣费前自动创建核对任务，避免忘记取消')),
                onTap: () => Navigator.pop(context, 'SUBSCRIPTION'),
              ),
              ListTile(
                leading: const Icon(Icons.event_repeat),
                title: Text(tr('每周创建任务')),
                subtitle: Text(tr('适合周复盘、每周整理等固定任务')),
                onTap: () => Navigator.pop(context, 'WEEKLY'),
              ),
              ListTile(
                leading: const Icon(Icons.school_outlined),
                title: Text(tr('课程结束后复习')),
                subtitle: Text(tr('在指定星期和时间后创建复习任务')),
                onTap: () => Navigator.pop(context, 'COURSE'),
              ),
              ListTile(
                leading: const Icon(Icons.celebration_outlined),
                title: Text(tr('纪念日前准备')),
                subtitle: Text(tr('提前若干天创建准备任务')),
                onTap: () => Navigator.pop(context, 'ANNIVERSARY'),
              ),
              ListTile(
                leading: const Icon(Icons.update),
                title: Text(tr('未完成任务顺延')),
                subtitle: Text(tr('每天把逾期未完成任务移动到当天')),
                onTap: () => Navigator.pop(context, 'ROLLOVER'),
              ),
              ListTile(
                leading: const Icon(Icons.close),
                title: Text(tr('取消')),
                onTap: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
      ),
    );
    if (!context.mounted || template == null) return;
    switch (template) {
      case 'LOW_STOCK':
        await _createLowStock(context, ref, repository);
      case 'SUBSCRIPTION':
        await _createSubscription(context, ref, repository);
      case 'WEEKLY':
        await _createWeekly(context, ref, repository);
      case 'COURSE':
        await _createCourse(context, ref, repository);
      case 'ANNIVERSARY':
        await _createAnniversary(context, ref, repository);
      case 'ROLLOVER':
        await _createRollover(context, ref, repository);
    }
  }

  Future<void> _createLowStock(
    BuildContext context,
    WidgetRef ref,
    AutomationRepository repository,
  ) async {
    final confirmed = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            title: Text(tr('低库存自动补货')),
            content: Text(
              tr('检测到家庭物品中的消耗品余量为 0 或低于安全库存时，自动将物品名称加入「购物」清单（已存在未勾选条目不会重复添加）。'),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr('取消')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(tr('创建')),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed) return;
    await repository.create(AutomationRuleDraft(
      name: tr('低库存自动补货'),
      triggerType: 'LOW_STOCK',
      triggerJson: '{}',
      actionType: 'ADD_TO_SHOPPING_LIST',
      actionJson: '{}',
    ));
    ref.read(refreshProvider.notifier).state++;
  }

  Future<void> _createSubscription(
    BuildContext context,
    WidgetRef ref,
    AutomationRepository repository,
  ) async {
    var days = 3;
    final confirmed = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => StatefulBuilder(
            builder: (context, setState) => AlertDialog(
              title: Text(tr('订阅续费前提醒')),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<int>(
                      initialValue: days,
                      isExpanded: true,
                      decoration: InputDecoration(labelText: tr('提前检查天数')),
                      items: const [1, 3, 7, 14]
                          .map((value) => DropdownMenuItem(
                                value: value,
                                child: Text(tr('提前 {0} 天内', [value])),
                              ))
                          .toList(),
                      onChanged: (value) =>
                          setState(() => days = value ?? days),
                    ),
                    const SizedBox(height: 12),
                    Text(tr('预览：有订阅在 {0} 天内续费时，自动创建「确认续费：订阅名」任务。', [days])),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: Text(tr('取消')),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(tr('创建')),
                ),
              ],
            ),
          ),
        ) ??
        false;
    if (!confirmed) return;
    await repository.create(AutomationRuleDraft(
      name: tr('订阅续费前提醒'),
      triggerType: 'SUBSCRIPTION_BEFORE',
      triggerJson: jsonEncode({'daysBefore': days}),
      actionType: 'CREATE_TASK',
      actionJson: jsonEncode({'title': tr('确认续费：{subscription}')}),
    ));
    ref.read(refreshProvider.notifier).state++;
  }

  Future<void> _createWeekly(
    BuildContext context,
    WidgetRef ref,
    AutomationRepository repository,
  ) async {
    final draft = await showDialog<AutomationRuleDraft>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _WeeklyRuleDialog(),
    );
    if (draft == null) return;
    await repository.create(draft);
    ref.read(refreshProvider.notifier).state++;
  }

  Future<void> _createCourse(
    BuildContext context,
    WidgetRef ref,
    AutomationRepository repository,
  ) async {
    final draft = await showDialog<AutomationRuleDraft>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _CourseRuleDialog(),
    );
    if (draft == null) return;
    await repository.create(draft);
    ref.read(refreshProvider.notifier).state++;
  }

  Future<void> _createAnniversary(
    BuildContext context,
    WidgetRef ref,
    AutomationRepository repository,
  ) async {
    final values =
        await AnniversaryRepository(ref.read(databaseProvider)).listAll();
    if (!context.mounted) return;
    if (values.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('请先在生活记录中添加纪念日'))),
      );
      return;
    }
    var selected = values.first.id;
    var days = 3;
    final confirmed = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => StatefulBuilder(
            builder: (context, setState) => AlertDialog(
              title: Text(tr('纪念日前准备')),
              content: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  DropdownButtonFormField<String>(
                    initialValue: selected,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: tr('纪念日')),
                    items: values
                        .map((value) => DropdownMenuItem(
                              value: value.id,
                              child: Text(
                                value.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ))
                        .toList(),
                    onChanged: (value) =>
                        setState(() => selected = value ?? selected),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    initialValue: days,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: tr('提前')),
                    items: const [1, 3, 7, 14]
                        .map((value) => DropdownMenuItem(
                              value: value,
                              child: Text(tr('{0} 天', [value])),
                            ))
                        .toList(),
                    onChanged: (value) => setState(() => days = value ?? days),
                  ),
                  const SizedBox(height: 12),
                  Text(tr('预览：到期时创建“准备＋纪念日名称”任务。')),
                ]),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: Text(tr('取消')),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(tr('创建')),
                ),
              ],
            ),
          ),
        ) ??
        false;
    if (confirmed) {
      await repository.create(AutomationRuleDraft(
        name: tr('纪念日前准备'),
        triggerType: 'ANNIVERSARY_BEFORE',
        triggerJson:
            jsonEncode({'anniversaryId': selected, 'daysBefore': days}),
        actionType: 'CREATE_TASK',
        actionJson: jsonEncode({'title': tr('准备{anniversary}')}),
      ));
      ref.read(refreshProvider.notifier).state++;
    }
  }

  Future<void> _createRollover(
    BuildContext context,
    WidgetRef ref,
    AutomationRepository repository,
  ) async {
    final confirmed = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            title: Text(tr('未完成任务顺延')),
            content:
                Text(tr('每天首次打开应用时，把截止日期早于今天且仍未完成的任务移动到今天 23:59。已完成任务不会改变。')),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr('取消')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(tr('创建')),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed) return;
    await repository.create(AutomationRuleDraft(
      name: tr('未完成任务顺延'),
      triggerType: 'DAILY',
      triggerJson: '{}',
      actionType: 'ROLLOVER_TASKS',
      actionJson: '{}',
    ));
    ref.read(refreshProvider.notifier).state++;
  }

  Future<void> _showHistory(
    BuildContext context,
    AutomationRepository repository,
  ) async {
    final rules = await repository.list();
    final runs = await repository.runs();
    if (!context.mounted) return;
    final names = {for (final rule in rules) rule.id: rule.name};
    final dateFmt = DateFormat('yyyy-MM-dd HH:mm');
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: runs.isEmpty
            ? SizedBox(height: 180, child: Center(child: Text(tr('还没有执行记录'))))
            : ListView(
                children: [
                  ListTile(title: Text(tr('执行历史'))),
                  for (final run in runs)
                    ListTile(
                      leading: Icon(
                        run.status == 'SUCCESS'
                            ? Icons.check_circle_outline
                            : Icons.error_outline,
                        color: run.status == 'SUCCESS'
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(context).colorScheme.error,
                      ),
                      title: Text(names[run.ruleId] ?? tr('已删除规则')),
                      subtitle: Text(
                        '${run.status == 'SUCCESS' ? '执行成功' : '执行失败'} · ${dateFmt.format(DateTime.fromMillisecondsSinceEpoch(run.executedAt, isUtc: true).toLocal())}',
                      ),
                    ),
                ],
              ),
      ),
    );
  }

  Future<void> _preview(
    BuildContext context,
    WidgetRef ref,
    AutomationRepository repository,
    AutomationRuleEntry rule,
  ) async {
    String? dryRunText;
    final action = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(rule.name),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('{0}\n→ {1}\n\n同一规则在同一天最多成功执行一次，可随时关闭或删除。', [_triggerLabel(rule.triggerType, rule.triggerJson), _actionLabel(rule.actionType, rule.actionJson)]),
                ),
                if (dryRunText != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Theme.of(dialogContext)
                          .colorScheme
                          .surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      dryRunText!,
                      style: Theme.of(dialogContext).textTheme.bodySmall,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(dialogContext).colorScheme.error,
              ),
              onPressed: () => Navigator.pop(dialogContext, 'delete'),
              child: Text(tr('删除规则')),
            ),
            TextButton(
              onPressed: () async {
                final text = await AutomationEngine(ref.read(databaseProvider))
                    .dryRunPreview(rule, DateTime.now());
                if (dialogContext.mounted) {
                  setDialogState(() => dryRunText = text);
                }
              },
              child: Text(tr('试运行预览')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(tr('关闭')),
            ),
          ],
        ),
      ),
    );
    if (action != 'delete' || !context.mounted) return;
    final confirmed = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            title: Text(tr('删除自动化规则？')),
            content: Text(tr('确定删除「{0}」吗？删除后将不再自动执行。', [rule.name])),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr('取消')),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.error,
                  foregroundColor: Theme.of(context).colorScheme.onError,
                ),
                onPressed: () => Navigator.pop(context, true),
                child: Text(tr('删除')),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed) return;
    await repository.delete(rule.id);
    ref.read(refreshProvider.notifier).state++;
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('已删除规则「{0}」', [rule.name]))),
      );
    }
  }
}

class _WeeklyRuleDialog extends StatefulWidget {
  const _WeeklyRuleDialog();

  @override
  State<_WeeklyRuleDialog> createState() => _WeeklyRuleDialogState();
}

class _WeeklyRuleDialogState extends State<_WeeklyRuleDialog> {
  final TextEditingController _name = TextEditingController(text: tr('每周复盘'));
  final TextEditingController _title = TextEditingController(text: tr('完成本周复盘'));
  int _weekday = DateTime.sunday;
  String? _nameError;
  String? _titleError;

  @override
  void dispose() {
    _name.dispose();
    _title.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    final title = _title.text.trim();
    setState(() {
      _nameError = name.isEmpty ? tr('请输入规则名称') : null;
      _titleError = title.isEmpty ? tr('请输入任务标题') : null;
    });
    if (name.isEmpty || title.isEmpty) return;
    Navigator.pop(
      context,
      AutomationRuleDraft(
        name: name,
        triggerType: 'WEEKLY',
        triggerJson: jsonEncode({'weekday': _weekday}),
        actionType: 'CREATE_TASK',
        actionJson: jsonEncode({'title': title}),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr('创建每周任务规则')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              decoration: InputDecoration(
                labelText: tr('规则名称'),
                errorText: _nameError,
              ),
              onChanged: (_) {
                if (_nameError != null) setState(() => _nameError = null);
              },
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _title,
              decoration: InputDecoration(
                labelText: tr('任务标题'),
                errorText: _titleError,
              ),
              onChanged: (_) {
                if (_titleError != null) setState(() => _titleError = null);
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: _weekday,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr('每周')),
              items: _weekdayItems,
              onChanged: (value) =>
                  setState(() => _weekday = value ?? _weekday),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('取消')),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(tr('创建')),
        ),
      ],
    );
  }
}

class _CourseRuleDialog extends StatefulWidget {
  const _CourseRuleDialog();

  @override
  State<_CourseRuleDialog> createState() => _CourseRuleDialogState();
}

class _CourseRuleDialogState extends State<_CourseRuleDialog> {
  final TextEditingController _name = TextEditingController(text: tr('课程结束后复习'));
  final TextEditingController _title = TextEditingController(text: tr('复习今天的课程'));
  int _weekday = DateTime.monday;
  TimeOfDay _time = const TimeOfDay(hour: 18, minute: 0);
  String? _nameError;
  String? _titleError;

  @override
  void dispose() {
    _name.dispose();
    _title.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    final title = _title.text.trim();
    setState(() {
      _nameError = name.isEmpty ? tr('请输入规则名称') : null;
      _titleError = title.isEmpty ? tr('请输入任务标题') : null;
    });
    if (name.isEmpty || title.isEmpty) return;
    Navigator.pop(
      context,
      AutomationRuleDraft(
        name: name,
        triggerType: 'COURSE_REVIEW',
        triggerJson: jsonEncode({
          'weekday': _weekday,
          'afterMinutes': _time.hour * 60 + _time.minute,
        }),
        actionType: 'CREATE_TASK',
        actionJson: jsonEncode({'title': title}),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final previewTitle = _title.text.trim().isEmpty ? tr('（未填写）') : _title.text.trim();
    return AlertDialog(
      title: Text(tr('课程复习规则')),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: _name,
            decoration: InputDecoration(
              labelText: tr('规则名称'),
              errorText: _nameError,
            ),
            onChanged: (_) {
              if (_nameError != null) setState(() => _nameError = null);
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _title,
            decoration: InputDecoration(
              labelText: tr('任务标题'),
              errorText: _titleError,
            ),
            onChanged: (_) => setState(() => _titleError = null),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            initialValue: _weekday,
            isExpanded: true,
            decoration: InputDecoration(labelText: tr('课程所在星期')),
            items: _weekdayItems,
            onChanged: (value) => setState(() => _weekday = value ?? _weekday),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('课程结束时间')),
            subtitle: Text(_time.format(context)),
            trailing: const Icon(Icons.schedule),
            onTap: () async {
              final picked = await showTimePicker(
                context: context,
                initialTime: _time,
              );
              if (picked != null && mounted) setState(() => _time = picked);
            },
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              tr('预览：每周{0} {1} 后创建“{2}”', [_weekdayLabel(_weekday), _time.format(context), previewTitle]),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ]),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('取消')),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(tr('创建')),
        ),
      ],
    );
  }
}

List<DropdownMenuItem<int>> get _weekdayItems => List.generate(
      7,
      (index) => DropdownMenuItem(
        value: index + 1,
        child: Text(tr('周{0}', [tr('一二三四五六日')[index]])),
      ),
    );

Map<String, dynamic> _safeJsonMap(String source) {
  try {
    final decoded = jsonDecode(source);
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) return decoded.map((k, v) => MapEntry('$k', v));
  } catch (_) {}
  return const {};
}

String _triggerLabel(String type, String source) {
  final trigger = _safeJsonMap(source);
  switch (type) {
    case 'WEEKLY':
      return tr('每周{0}', [_weekdayLabel(trigger['weekday'] as int?)]);
    case 'DAILY':
      return tr('每天首次检查');
    case 'COURSE_REVIEW':
      final minutes = trigger['afterMinutes'] as int? ?? 0;
      return tr('每周{0} {1} 后', [_weekdayLabel(trigger['weekday'] as int?), _clock(minutes)]);
    case 'ANNIVERSARY_BEFORE':
      return tr('纪念日前 {0} 天', [trigger['daysBefore'] ?? '?']);
    case 'LOW_STOCK':
      return tr('消耗品低于安全库存或用完时');
    case 'SUBSCRIPTION_BEFORE':
      return tr('订阅续费前 {0} 天内', [trigger['daysBefore'] ?? 3]);
    default:
      return type;
  }
}

String _actionLabel(String type, String source) {
  if (type == 'ROLLOVER_TASKS') return tr('顺延逾期未完成任务');
  if (type == 'ADD_TO_SHOPPING_LIST') return tr('加入「购物」清单');
  if (type != 'CREATE_TASK') return type;
  final map = _safeJsonMap(source);
  final title = map['title'];
  return title != null ? tr('创建任务“{0}”', [title]) : tr('创建任务');
}

String _weekdayLabel(int? value) =>
    value != null && value >= 1 && value <= 7 ? tr('一二三四五六日')[value - 1] : '?';

String _clock(int minutes) =>
    '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';
