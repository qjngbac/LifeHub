import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/notifications/notification_actions.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/event/data/event_repository.dart';
import 'package:lifehub/features/event/presentation/event_form.dart';
import 'package:lifehub/features/habit/data/habit_repository.dart';
import 'package:lifehub/features/list/data/list_repository.dart';
import 'package:lifehub/features/library/data/saved_item_repository.dart';
import 'package:lifehub/features/project/data/project_repository.dart';
import 'package:lifehub/features/project/presentation/project_form.dart';
import 'package:lifehub/features/task/data/task_repository.dart';
import 'package:lifehub/shared/ui/keyboard_safe_form_dialog.dart';
import 'package:lifehub/l10n/app_localizations.dart';

Future<String?> promptText(
  BuildContext context, {
  required String title,
  required String label,
  String? initial,
  int? maxLines = 1,
  String? hintText,
}) async {
  final controller = TextEditingController(text: initial);
  final isMultiline = maxLines == null || maxLines > 1;
  final value = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (context) => KeyboardSafeFormDialog(
      title: Text(title),
      body: TextField(
        controller: controller,
        autofocus: true,
        maxLength: isMultiline ? 2000 : 500,
        maxLines: maxLines,
        decoration: InputDecoration(labelText: label, hintText: hintText),
        onSubmitted: isMultiline
            ? null
            : (value) {
          if (value.trim().isNotEmpty) Navigator.pop(context, value.trim());
        },
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('取消')),
        ),
        FilledButton(
          onPressed: () {
            if (controller.text.trim().isNotEmpty) {
              Navigator.pop(context, controller.text.trim());
            }
          },
          child: Text(tr('保存')),
        ),
      ],
    ),
  );
  controller.dispose();
  return value;
}

Future<void> createTaskDialog(
  BuildContext context,
  WidgetRef ref, {
  DateTime? dueOn,
}) async {
  final initial = dueOn ?? DateTime.now();
  final title = TextEditingController();
  var date = DateTime(initial.year, initial.month, initial.day);
  var timed = false;
  var startTime = const TimeOfDay(hour: 9, minute: 0);
  var endTime = const TimeOfDay(hour: 10, minute: 0);
  final draft = await showDialog<TaskDraft>(
    context: context,
    barrierDismissible: false,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => KeyboardSafeFormDialog(
        title: Text(tr('新建任务')),
        body: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: title,
            autofocus: true,
            maxLength: 500,
            decoration: InputDecoration(labelText: tr('任务标题')),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.calendar_today_outlined),
            title: Text(tr('日期')),
            subtitle: Text('${date.year}-${date.month}-${date.day}'),
            onTap: () async {
              final selected = await showDatePicker(
                context: context,
                initialDate: date,
                firstDate: DateTime(2020),
                lastDate: DateTime(2100),
                barrierDismissible: false,
              );
              if (selected != null) setState(() => date = selected);
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('设置时间段')),
            subtitle: Text(tr('不设置时间时，默认在当天完成')),
            value: timed,
            onChanged: (value) => setState(() => timed = value),
          ),
          if (timed)
            Row(children: [
              Expanded(
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('开始')),
                  subtitle: Text(startTime.format(context)),
                  onTap: () async {
                    final value = await showTimePicker(
                      context: context,
                      initialTime: startTime,
                      barrierDismissible: false,
                    );
                    if (value != null) setState(() => startTime = value);
                  },
                ),
              ),
              Expanded(
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('结束')),
                  subtitle: Text(endTime.format(context)),
                  onTap: () async {
                    final value = await showTimePicker(
                      context: context,
                      initialTime: endTime,
                      barrierDismissible: false,
                    );
                    if (value != null) setState(() => endTime = value);
                  },
                ),
              ),
            ]),
        ]),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('取消')),
          ),
          FilledButton(
            onPressed: () {
              if (title.text.trim().isEmpty) return;
              final start = timed
                  ? DateTime(date.year, date.month, date.day, startTime.hour,
                      startTime.minute)
                  : null;
              final end = timed
                  ? DateTime(date.year, date.month, date.day, endTime.hour,
                      endTime.minute)
                  : DateTime(date.year, date.month, date.day, 23, 59);
              if (start != null && !end.isAfter(start)) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(tr('结束时间必须晚于开始时间'))),
                );
                return;
              }
              Navigator.pop(
                context,
                TaskDraft(
                  title: title.text.trim(),
                  startAt: start,
                  dueAt: end,
                ),
              );
            },
            child: Text(tr('保存')),
          ),
        ],
      ),
    ),
  );
  title.dispose();
  if (draft == null) return;
  await TaskRepository(ref.read(databaseProvider)).create(draft);
  ref.read(refreshProvider.notifier).state++;
  await refreshReminders(ref);
  if (context.mounted) _success(context, tr('任务已创建'));
}

Future<void> editTaskDialog(
  BuildContext context,
  WidgetRef ref,
  TaskEntry task,
) async {
  final repository = TaskRepository(ref.read(databaseProvider));
  final title = TextEditingController(text: task.title);
  final storedEnd = task.dueAt == null
      ? DateTime.now()
      : DateTime.fromMillisecondsSinceEpoch(task.dueAt!, isUtc: true).toLocal();
  final storedStart = task.startAt == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(task.startAt!, isUtc: true)
          .toLocal();
  var date = DateTime(storedEnd.year, storedEnd.month, storedEnd.day);
  var timed = storedStart != null;
  var startTime = TimeOfDay.fromDateTime(
      storedStart ?? DateTime(date.year, date.month, date.day, 9));
  var endTime = TimeOfDay.fromDateTime(storedEnd);
  final draft = await showDialog<TaskDraft>(
    context: context,
    barrierDismissible: false,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => KeyboardSafeFormDialog(
        title: Text(tr('编辑任务')),
        body: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: title,
            autofocus: true,
            maxLength: 500,
            decoration: InputDecoration(labelText: tr('任务标题')),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.calendar_today_outlined),
            title: Text(tr('日期')),
            subtitle: Text('${date.year}-${date.month}-${date.day}'),
            onTap: () async {
              final selected = await showDatePicker(
                context: context,
                initialDate: date,
                firstDate: DateTime(2020),
                lastDate: DateTime(2100),
                barrierDismissible: false,
              );
              if (selected != null) setState(() => date = selected);
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('设置时间段')),
            value: timed,
            onChanged: (value) => setState(() => timed = value),
          ),
          if (timed)
            Row(children: [
              Expanded(
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('开始')),
                  subtitle: Text(startTime.format(context)),
                  onTap: () async {
                    final value = await showTimePicker(
                      context: context,
                      initialTime: startTime,
                      barrierDismissible: false,
                    );
                    if (value != null) setState(() => startTime = value);
                  },
                ),
              ),
              Expanded(
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('结束')),
                  subtitle: Text(endTime.format(context)),
                  onTap: () async {
                    final value = await showTimePicker(
                      context: context,
                      initialTime: endTime,
                      barrierDismissible: false,
                    );
                    if (value != null) setState(() => endTime = value);
                  },
                ),
              ),
            ]),
        ]),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('取消')),
          ),
          FilledButton(
            onPressed: () {
              if (title.text.trim().isEmpty) return;
              final start = timed
                  ? DateTime(date.year, date.month, date.day, startTime.hour,
                      startTime.minute)
                  : null;
              final end = timed
                  ? DateTime(date.year, date.month, date.day, endTime.hour,
                      endTime.minute)
                  : DateTime(date.year, date.month, date.day, 23, 59);
              if (start != null && !end.isAfter(start)) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(tr('结束时间必须晚于开始时间'))),
                );
                return;
              }
              Navigator.pop(
                context,
                TaskDraft(
                  title: title.text.trim(),
                  description: task.description,
                  category: task.category,
                  priority: task.priority,
                  startAt: start,
                  dueAt: end,
                  projectId: task.projectId,
                  parentTaskId: task.parentTaskId,
                  repeatRule: task.repeatRule,
                ),
              );
            },
            child: Text(tr('保存')),
          ),
        ],
      ),
    ),
  );
  title.dispose();
  if (draft == null) return;
  await repository.update(task.id, draft);
  ref.read(refreshProvider.notifier).state++;
  await refreshReminders(ref);
}

Future<void> createProjectDialog(BuildContext context, WidgetRef ref) async {
  final draft = await showProjectForm(context);
  if (draft == null || !context.mounted) return;
  await ProjectRepository(ref.read(databaseProvider))
      .create(draft);
  ref.read(refreshProvider.notifier).state++;
  if (context.mounted) _success(context, tr('项目已创建'));
}

Future<void> createListDialog(BuildContext context, WidgetRef ref,
    {String? projectId}) async {
  final name = await promptText(context, title: tr('新建清单'), label: tr('清单名称'));
  if (name == null || !context.mounted) return;
  await ListRepository(ref.read(databaseProvider))
      .createList(name, projectId: projectId);
  ref.read(refreshProvider.notifier).state++;
  if (context.mounted) _success(context, tr('清单已创建'));
}

Future<void> createHabitDialog(BuildContext context, WidgetRef ref) async {
  final name = await promptText(context, title: tr('新建习惯'), label: tr('习惯名称'));
  if (name == null || !context.mounted) return;
  await HabitRepository(ref.read(databaseProvider))
      .create(HabitDraft(name: name));
  ref.read(refreshProvider.notifier).state++;
  if (context.mounted) _success(context, tr('习惯已创建'));
}

Future<void> createEventDialog(
  BuildContext context,
  WidgetRef ref, {
  DateTime? initialDate,
  String? projectId,
}) async {
  final draft = await showEventForm(
    context,
    initialDate: initialDate,
    projectId: projectId,
  );
  if (draft == null || !context.mounted) return;
  await EventRepository(ref.read(databaseProvider)).create(draft);
  ref.read(refreshProvider.notifier).state++;
  await refreshReminders(ref);
  if (context.mounted) _success(context, tr('日程已创建'));
}

void _success(BuildContext context, String text) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}

Future<void> showQuickCreateSheet(BuildContext context, WidgetRef ref) async {
  final selected = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isDismissible: false,
    enableDrag: false,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Text(tr('快速创建'), style: Theme.of(context).textTheme.titleLarge),
              const Spacer(),
              IconButton(
                tooltip: tr('取消'),
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close),
              ),
            ]),
            const SizedBox(height: 12),
            GridView.count(
              crossAxisCount: 3,
              childAspectRatio: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                _CreateChoice(
                    value: 'task',
                    icon: Icons.check_circle_outline,
                    label: tr('任务')),
                _CreateChoice(
                    value: 'event', icon: Icons.event_outlined, label: tr('日程')),
                _CreateChoice(
                    value: 'project', icon: Icons.folder_outlined, label: tr('项目')),
                _CreateChoice(
                    value: 'list', icon: Icons.checklist, label: tr('清单')),
                _CreateChoice(value: 'habit', icon: Icons.repeat, label: tr('习惯')),
                _CreateChoice(
                    value: 'saved',
                    icon: Icons.bookmark_add_outlined,
                    label: tr('收藏')),
              ],
            ),
          ],
        ),
      ),
    ),
  );
  if (!context.mounted) return;
  switch (selected) {
    case 'task':
      await createTaskDialog(context, ref);
      break;
    case 'event':
      await createEventDialog(context, ref);
      break;
    case 'project':
      await createProjectDialog(context, ref);
      break;
    case 'list':
      await createListDialog(context, ref);
      break;
    case 'habit':
      await createHabitDialog(context, ref);
      break;
    case 'saved':
      final value = await promptText(
        context,
        title: tr('快速收藏'),
        label: tr('笔记或链接'),
      );
      if (value == null) break;
      final isLink = Uri.tryParse(value)?.hasScheme == true;
      await SavedItemRepository(ref.read(databaseProvider)).create(
        SavedItemDraft(
          title: isLink ? Uri.parse(value).host : value,
          itemType: isLink ? SavedItemType.link : SavedItemType.note,
          content: value,
          sourceUri: isLink ? value : null,
        ),
      );
      ref.read(refreshProvider.notifier).state++;
      if (context.mounted) _success(context, tr('已保存到资料库'));
      break;
  }
}

class _CreateChoice extends StatelessWidget {
  const _CreateChoice({
    required this.value,
    required this.icon,
    required this.label,
  });
  final String value;
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.pop(context, value),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 28),
            const SizedBox(height: 4),
            Text(label),
          ],
        ),
      );
}
