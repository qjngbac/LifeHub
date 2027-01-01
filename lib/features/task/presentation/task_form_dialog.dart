import 'package:flutter/material.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/features/task/data/task_repository.dart';
import 'package:lifehub/shared/ui/keyboard_safe_form_dialog.dart';
import 'package:lifehub/l10n/app_localizations.dart';

const String taskRepeatDaily = 'FREQ=DAILY;INTERVAL=1';
const String taskRepeatWeekly = 'FREQ=WEEKLY;INTERVAL=1';

String? normalizeTaskRepeatRule(String? rule) {
  if (rule == null || rule.trim().isEmpty) return null;
  final upper = rule.trim().toUpperCase();
  if (upper == 'DAILY' || upper == taskRepeatDaily) return taskRepeatDaily;
  if (upper == 'WEEKLY' || upper == taskRepeatWeekly) return taskRepeatWeekly;
  return rule.trim();
}

String taskRepeatLabel(String? rule) {
  final normalized = normalizeTaskRepeatRule(rule);
  if (normalized == null) return tr('不重复');
  if (normalized == taskRepeatDaily) return tr('每天');
  if (normalized == taskRepeatWeekly) return tr('每周');
  return tr('重复');
}

Widget taskChoiceGroup(BuildContext context, List<Widget> choices) {
  final minimumWidth = 24 + MediaQuery.textScalerOf(context).scale(13) * 3.2;
  return LayoutBuilder(
    builder: (context, constraints) {
      final columns = (constraints.maxWidth - 18) / 4 >= minimumWidth
          ? 4
          : (constraints.maxWidth - 6) / 2 >= minimumWidth
          ? 2
          : 1;
      final width = (constraints.maxWidth - (columns - 1) * 6) / columns;
      return Wrap(
        spacing: 6,
        runSpacing: 6,
        children: choices
            .map((choice) => SizedBox(width: width, child: choice))
            .toList(),
      );
    },
  );
}

Future<TaskDraft?> showTaskFormDialog(
  BuildContext context, {
  TaskEntry? current,
  String? projectId,
  String? parentTaskId,
  DateTime? initialDueOn,
}) async {
  final titleController = TextEditingController(text: current?.title ?? '');
  final descriptionController = TextEditingController(
    text: current?.description ?? '',
  );
  String? titleError;
  String? timeError;
  var category = current?.category ?? TaskCategory.life;
  var priority = current?.priority ?? 0;

  final currentDue = current?.dueAt == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(
          current!.dueAt!,
          isUtc: true,
        ).toLocal();
  final currentStart = current?.startAt == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(
          current!.startAt!,
          isUtc: true,
        ).toLocal();

  // 新建任务默认带今天（或指定的 initialDueOn）日期，方便首页时间轴展示；
  // 编辑已有无日期任务时保留“未设日期”状态，用户也可手动清除或添加日期。
  var hasDate = current == null ? true : (currentDue != null || currentStart != null);
  var date = currentDue ?? currentStart ?? initialDueOn ?? DateTime.now();
  var timed = currentStart != null;
  var startTime = TimeOfDay.fromDateTime(
    currentStart ?? DateTime(date.year, date.month, date.day, 9),
  );
  var endTime = TimeOfDay.fromDateTime(
    currentDue ?? DateTime(date.year, date.month, date.day, 10),
  );
  var repeatRule = normalizeTaskRepeatRule(current?.repeatRule);
  final customRepeatRule =
      repeatRule != null &&
          repeatRule != taskRepeatDaily &&
          repeatRule != taskRepeatWeekly
      ? repeatRule
      : null;

  final categoryChips = [
    (TaskCategory.life, tr('生活'), Icons.eco_outlined),
    (TaskCategory.study, tr('学习'), Icons.school_outlined),
    (TaskCategory.work, tr('工作'), Icons.work_outline),
    (TaskCategory.outdoor, tr('户外'), Icons.landscape_outlined),
  ];

  final priorityChips = [
    (1, tr('P1 紧急'), Color(0xFFDC2626)),
    (2, tr('P2 重要'), Color(0xFFEA580C)),
    (3, tr('P3 普通'), Color(0xFF2563EB)),
    (0, tr('P4 低优'), Color(0xFF64748B)),
  ];

  final weekdays = [tr('一'), tr('二'), tr('三'), tr('四'), tr('五'), tr('六'), tr('日')];

  final route = DialogRoute<TaskDraft>(
    context: context,
    barrierDismissible: false,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        final theme = Theme.of(context);
        final colors = theme.colorScheme;
        final weekday = weekdays[date.weekday - 1];
        final repeatOptions = <(String?, String)>[
          (null, tr('不重复')),
          (taskRepeatDaily, tr('每天')),
          (taskRepeatWeekly, tr('每周')),
          if (customRepeatRule != null) (customRepeatRule, tr('自定义')),
        ];

        return KeyboardSafeFormDialog(
          title: Text(current == null ? tr('新建任务') : tr('编辑任务')),
          body: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: titleController,
                autofocus: current == null,
                onChanged: (_) {
                  if (titleError != null) setState(() => titleError = null);
                },
                decoration: InputDecoration(
                  labelText: tr('任务标题'),
                  hintText: tr('写点要做的事情...'),
                  errorText: titleError,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: colors.outlineVariant),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: colors.outlineVariant),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: descriptionController,
                minLines: 1,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: tr('备注（选填）'),
                  hintText: tr('补充细节、步骤或注意事项...'),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: colors.outlineVariant),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: colors.outlineVariant),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                tr('分类'),
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              taskChoiceGroup(
                context,
                categoryChips.map((opt) {
                  final selected = category == opt.$1;
                  return ChoiceChip(
                    label: Text(opt.$2),
                    avatar: Icon(opt.$3, size: 14),
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                    labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    labelStyle: const TextStyle(fontSize: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    selected: selected,
                    onSelected: (val) {
                      if (val) setState(() => category = opt.$1);
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
              Text(
                tr('优先级'),
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              taskChoiceGroup(
                context,
                priorityChips.map((p) {
                  final selected = priority == p.$1;
                  final accent = theme.brightness == Brightness.dark
                      ? Color.lerp(p.$3, Colors.white, 0.3)!
                      : p.$3;
                  return ChoiceChip(
                    label: Text(
                      p.$2,
                      style: TextStyle(
                        fontWeight: selected
                            ? FontWeight.bold
                            : FontWeight.normal,
                        color: accent,
                        fontSize: 13,
                      ),
                    ),
                    selectedColor: accent.withValues(alpha: 0.13),
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                    labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    side: BorderSide(
                      color: selected ? accent : colors.outlineVariant,
                      width: selected ? 1.4 : 1,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    selected: selected,
                    onSelected: (val) {
                      if (val) setState(() => priority = p.$1);
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              InkWell(
                onTap: () async {
                  final selected = await showDatePicker(
                    context: context,
                    initialDate: date,
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2100),
                    barrierDismissible: false,
                  );
                  if (selected != null) {
                    setState(() {
                      date = selected;
                      hasDate = true;
                      timeError = null;
                    });
                  }
                },
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: colors.outlineVariant.withValues(alpha: 0.6),
                    ),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.calendar_today_outlined,
                        size: 18,
                        color: hasDate ? colors.primary : colors.outline,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(tr('日期'), style: theme.textTheme.labelSmall),
                            const SizedBox(height: 2),
                            Text(
                              hasDate
                                  ? tr('{0}-{1}-{2} 周{3}', [date.year, date.month.toString().padLeft(2, '0'), date.day.toString().padLeft(2, '0'), weekday])
                                  : tr('不设截止日期（点击设置）'),
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: hasDate
                                    ? FontWeight.w600
                                    : FontWeight.normal,
                                color: hasDate ? null : colors.outline,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (hasDate)
                        IconButton(
                          tooltip: tr('清除日期'),
                          visualDensity: VisualDensity.compact,
                          iconSize: 18,
                          color: colors.outline,
                          onPressed: () {
                            setState(() {
                              hasDate = false;
                              timed = false;
                              repeatRule = null;
                              timeError = null;
                            });
                          },
                          icon: const Icon(Icons.close),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Material(
                color: colors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(14),
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          tr('设置时间段'),
                          style: theme.textTheme.bodyMedium,
                        ),
                        subtitle: Text(
                          hasDate ? tr('默认当天 23:59 截止') : tr('开启后将自动启用日期'),
                          style: theme.textTheme.bodySmall,
                        ),
                        value: timed,
                        onChanged: (value) => setState(() {
                          timed = value;
                          if (value && !hasDate) hasDate = true;
                          timeError = null;
                        }),
                      ),
                      if (timed) ...[
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final minimumWidth =
                                60 + MediaQuery.textScalerOf(context).scale(13) * 4;
                            final columns =
                                (constraints.maxWidth - 8) / 2 >= minimumWidth
                                ? 2
                                : 1;
                            final width =
                                (constraints.maxWidth - (columns - 1) * 8) /
                                columns;
                            return Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                SizedBox(
                                  width: width,
                                  child: ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: const Icon(
                                      Icons.schedule_outlined,
                                      size: 20,
                                    ),
                                    title: Text(
                                      tr('开始时间'),
                                      style: TextStyle(fontSize: 13),
                                    ),
                                    subtitle: Text(
                                      startTime.format(context),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    onTap: () async {
                                      final value = await showTimePicker(
                                        context: context,
                                        initialTime: startTime,
                                        barrierDismissible: false,
                                      );
                                      if (value != null) {
                                        setState(() {
                                          startTime = value;
                                          timeError = null;
                                        });
                                      }
                                    },
                                  ),
                                ),
                                SizedBox(
                                  width: width,
                                  child: ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: const Icon(
                                      Icons.alarm_on_outlined,
                                      size: 20,
                                    ),
                                    title: Text(
                                      tr('结束时间'),
                                      style: TextStyle(fontSize: 13),
                                    ),
                                    subtitle: Text(
                                      endTime.format(context),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    onTap: () async {
                                      final value = await showTimePicker(
                                        context: context,
                                        initialTime: endTime,
                                        barrierDismissible: false,
                                      );
                                      if (value != null && context.mounted) {
                                        setState(() {
                                          endTime = value;
                                          timeError = null;
                                        });
                                      }
                                    },
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                        if (timeError != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text(
                              timeError!,
                              style: TextStyle(
                                color: colors.error,
                                fontSize: 12,
                              ),
                            ),
                          ),
                      ],
                      const SizedBox(height: 4),
                      Text(
                        tr('重复周期（完成后生成下一次）'),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: repeatOptions.map((opt) {
                          final selected = repeatRule == opt.$1;
                          return ChoiceChip(
                            label: Text(opt.$2),
                            showCheckmark: false,
                            visualDensity: VisualDensity.compact,
                            labelStyle: const TextStyle(fontSize: 12.5),
                            selected: selected,
                            onSelected: (val) {
                              if (!val) return;
                              setState(() {
                                repeatRule = opt.$1;
                                if (repeatRule != null && !hasDate) {
                                  hasDate = true;
                                }
                              });
                            },
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('取消')),
            ),
            FilledButton(
              onPressed: () {
                final title = titleController.text.trim();
                if (title.isEmpty) {
                  setState(() => titleError = tr('请输入任务标题'));
                  return;
                }
                final start = (hasDate && timed)
                    ? DateTime(
                        date.year,
                        date.month,
                        date.day,
                        startTime.hour,
                        startTime.minute,
                      )
                    : null;
                final due = !hasDate
                    ? null
                    : timed
                    ? DateTime(
                        date.year,
                        date.month,
                        date.day,
                        endTime.hour,
                        endTime.minute,
                      )
                    : DateTime(date.year, date.month, date.day, 23, 59);
                if (start != null && due != null && !due.isAfter(start)) {
                  setState(() => timeError = tr('结束时间必须晚于开始时间'));
                  return;
                }
                Navigator.pop(
                  context,
                  TaskDraft(
                    title: title,
                    description: descriptionController.text.trim().isEmpty
                        ? null
                        : descriptionController.text.trim(),
                    category: category,
                    priority: priority,
                    parentTaskId: parentTaskId ?? current?.parentTaskId,
                    projectId: current?.projectId ?? projectId,
                    startAt: start,
                    dueAt: due,
                    repeatRule: hasDate ? repeatRule : null,
                  ),
                );
              },
              child: Text(tr('保存')),
            ),
          ],
        );
      },
    ),
  );

  final draft = await Navigator.of(context, rootNavigator: true).push(route);
  await route.completed;
  titleController.dispose();
  descriptionController.dispose();
  return draft;
}
