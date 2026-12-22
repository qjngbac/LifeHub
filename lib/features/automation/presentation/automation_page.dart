import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
              await AutomationEngine(ref.read(databaseProvider))
                  .runDue(DateTime.now());
              ref.read(refreshProvider.notifier).state++;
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
      body: FutureBuilder(
        future: repository.list(),
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final rules = snapshot.data!;
          if (rules.isEmpty) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.auto_awesome_outlined, size: 64),
                  SizedBox(height: 16),
                  Text(tr('还没有自动化规则')),
                  SizedBox(height: 8),
                  Text(tr('这里只支持可预览、可关闭的本地规则，不执行任意脚本。')),
                ],
              ),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
            itemCount: rules.length,
            itemBuilder: (context, index) {
              final rule = rules[index];
              return Card(
                child: InkWell(
                  onTap: () => _preview(context, rule),
                  child: SwitchListTile(
                    value: rule.enabled,
                    title: Text(rule.name),
                    subtitle: Text(
                      '${_triggerLabel(rule.triggerType, rule.triggerJson)} → ${_actionLabel(rule.actionType, rule.actionJson)}',
                    ),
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
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(tr('选择规则模板')),
              subtitle: Text(tr('创建前可以确认触发条件和结果')),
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
    );
    if (!context.mounted || template == null) return;
    switch (template) {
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

  Future<void> _createWeekly(
    BuildContext context,
    WidgetRef ref,
    AutomationRepository repository,
  ) async {
    final name = TextEditingController(text: tr('每周复盘'));
    final title = TextEditingController(text: tr('完成本周复盘'));
    var weekday = DateTime.sunday;
    final confirmed = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => StatefulBuilder(
            builder: (context, setState) => AlertDialog(
              title: Text(tr('创建每周任务规则')),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: name,
                    decoration: InputDecoration(labelText: tr('规则名称')),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: title,
                    decoration: InputDecoration(labelText: tr('任务标题')),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    initialValue: weekday,
                    decoration: InputDecoration(labelText: tr('每周')),
                    items: List.generate(
                      7,
                      (index) => DropdownMenuItem(
                        value: index + 1,
                        child: Text(tr('周{0}', [tr('一二三四五六日')[index]])),
                      ),
                    ),
                    onChanged: (value) =>
                        setState(() => weekday = value ?? weekday),
                  ),
                ],
              ),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: Text(tr('取消'))),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: Text(tr('创建'))),
              ],
            ),
          ),
        ) ??
        false;
    if (confirmed &&
        name.text.trim().isNotEmpty &&
        title.text.trim().isNotEmpty) {
      await repository.create(AutomationRuleDraft(
        name: name.text,
        triggerType: 'WEEKLY',
        triggerJson: jsonEncode({'weekday': weekday}),
        actionType: 'CREATE_TASK',
        actionJson: jsonEncode({'title': title.text.trim()}),
      ));
      ref.read(refreshProvider.notifier).state++;
    }
    name.dispose();
    title.dispose();
  }

  Future<void> _createCourse(
    BuildContext context,
    WidgetRef ref,
    AutomationRepository repository,
  ) async {
    final name = TextEditingController(text: tr('课程结束后复习'));
    final title = TextEditingController(text: tr('复习今天的课程'));
    var weekday = DateTime.monday;
    var time = const TimeOfDay(hour: 18, minute: 0);
    final confirmed = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (dialogContext) => StatefulBuilder(
            builder: (context, setState) => AlertDialog(
              title: Text(tr('课程复习规则')),
              content: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextField(
                    controller: name,
                    decoration: InputDecoration(labelText: tr('规则名称')),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: title,
                    decoration: InputDecoration(labelText: tr('任务标题')),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    initialValue: weekday,
                    decoration: InputDecoration(labelText: tr('课程所在星期')),
                    items: _weekdays,
                    onChanged: (value) =>
                        setState(() => weekday = value ?? weekday),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(tr('课程结束时间')),
                    subtitle: Text(time.format(context)),
                    trailing: const Icon(Icons.schedule),
                    onTap: () async {
                      final picked = await showTimePicker(
                        context: context,
                        initialTime: time,
                      );
                      if (picked != null) setState(() => time = picked);
                    },
                  ),
                  Text(
                      tr('预览：每周{0} {1} 后创建“{2}”', [_weekday(weekday), time.format(context), title.text])),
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
    if (confirmed &&
        name.text.trim().isNotEmpty &&
        title.text.trim().isNotEmpty) {
      await repository.create(AutomationRuleDraft(
        name: name.text,
        triggerType: 'COURSE_REVIEW',
        triggerJson: jsonEncode({
          'weekday': weekday,
          'afterMinutes': time.hour * 60 + time.minute,
        }),
        actionType: 'CREATE_TASK',
        actionJson: jsonEncode({'title': title.text.trim()}),
      ));
      ref.read(refreshProvider.notifier).state++;
    }
    name.dispose();
    title.dispose();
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
              content: Column(mainAxisSize: MainAxisSize.min, children: [
                DropdownButtonFormField<String>(
                  initialValue: selected,
                  decoration: InputDecoration(labelText: tr('纪念日')),
                  items: values
                      .map((value) => DropdownMenuItem(
                            value: value.id,
                            child: Text(value.title),
                          ))
                      .toList(),
                  onChanged: (value) =>
                      setState(() => selected = value ?? selected),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  initialValue: days,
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
                      ),
                      title: Text(names[run.ruleId] ?? tr('已删除规则')),
                      subtitle: Text(
                          '${run.status} · ${DateTime.fromMillisecondsSinceEpoch(run.executedAt, isUtc: true).toLocal()}'),
                    ),
                ],
              ),
      ),
    );
  }

  void _preview(BuildContext context, dynamic rule) {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Text(rule.name as String),
        content: Text(
            tr('{0}\n→ {1}\n\n同一规则在同一天最多成功执行一次，可随时关闭。', [_triggerLabel(rule.triggerType as String, rule.triggerJson as String), _actionLabel(rule.actionType as String, rule.actionJson as String)])),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: Text(tr('关闭'))),
        ],
      ),
    );
  }

  static List<DropdownMenuItem<int>> get _weekdays => List.generate(
        7,
        (index) => DropdownMenuItem(
            value: index + 1, child: Text(tr('周{0}', [tr('一二三四五六日')[index]]))),
      );
}

String _triggerLabel(String type, String source) {
  final value = jsonDecode(source);
  final trigger = value is Map ? value : const {};
  switch (type) {
    case 'WEEKLY':
      return tr('每周{0}', [_weekday(trigger['weekday'] as int?)]);
    case 'DAILY':
      return tr('每天首次检查');
    case 'COURSE_REVIEW':
      final minutes = trigger['afterMinutes'] as int? ?? 0;
      return tr('每周{0} {1} 后', [_weekday(trigger['weekday'] as int?), _clock(minutes)]);
    case 'ANNIVERSARY_BEFORE':
      return tr('纪念日前 {0} 天', [trigger['daysBefore'] ?? '?']);
    default:
      return type;
  }
}

String _actionLabel(String type, String source) {
  if (type == 'ROLLOVER_TASKS') return tr('顺延逾期未完成任务');
  if (type != 'CREATE_TASK') return type;
  final value = jsonDecode(source);
  return value is Map ? tr('创建任务“{0}”', [value['title']]) : tr('创建任务');
}

String _weekday(int? value) =>
    value != null && value >= 1 && value <= 7 ? tr('一二三四五六日')[value - 1] : '?';

String _clock(int minutes) =>
    '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';
