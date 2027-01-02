import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/notifications/notification_actions.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/event/data/event_repository.dart';
import 'package:lifehub/features/event/presentation/event_form.dart';
import 'package:lifehub/features/habit/data/habit_repository.dart';
import 'package:lifehub/features/library/data/saved_item_repository.dart';
import 'package:lifehub/features/list/data/list_repository.dart';
import 'package:lifehub/features/project/data/project_repository.dart';
import 'package:lifehub/features/project/presentation/project_form.dart';
import 'package:lifehub/features/task/data/task_repository.dart';
import 'package:lifehub/features/task/presentation/task_form_dialog.dart';
import 'package:lifehub/shared/ui/keyboard_safe_form_dialog.dart';
import 'package:lifehub/l10n/app_localizations.dart';

Future<String?> promptText(
  BuildContext context, {
  required String title,
  required String label,
  String? initial,
  int? maxLines = 1,
  String? hintText,
}) {
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (context) => _PromptTextDialog(
      title: title,
      label: label,
      initial: initial,
      maxLines: maxLines,
      hintText: hintText,
    ),
  );
}

class _PromptTextDialog extends StatefulWidget {
  const _PromptTextDialog({
    required this.title,
    required this.label,
    this.initial,
    this.maxLines = 1,
    this.hintText,
  });

  final String title;
  final String label;
  final String? initial;
  final int? maxLines;
  final String? hintText;

  @override
  State<_PromptTextDialog> createState() => _PromptTextDialogState();
}

class _PromptTextDialogState extends State<_PromptTextDialog> {
  late final TextEditingController _controller;
  String? _errorText;

  bool get _isMultiline => widget.maxLines == null || widget.maxLines! > 1;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initial);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _controller.text.trim();
    if (trimmed.isEmpty) {
      setState(() => _errorText = tr('请输入{0}', [widget.label]));
      return;
    }
    Navigator.pop(context, trimmed);
  }

  @override
  Widget build(BuildContext context) {
    return KeyboardSafeFormDialog(
      title: Text(widget.title),
      body: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: _isMultiline ? 2000 : 500,
        maxLines: widget.maxLines,
        decoration: InputDecoration(
          labelText: widget.label,
          hintText: widget.hintText,
          errorText: _errorText,
        ),
        onChanged: (_) {
          if (_errorText != null) setState(() => _errorText = null);
        },
        onSubmitted: _isMultiline ? null : (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('取消')),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(tr('保存')),
        ),
      ],
    );
  }
}

Future<void> createTaskDialog(
  BuildContext context,
  WidgetRef ref, {
  DateTime? dueOn,
  String? projectId,
}) async {
  final draft = await showTaskFormDialog(
    context,
    initialDueOn: dueOn,
    projectId: projectId,
  );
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
  final draft = await showTaskFormDialog(context, current: task);
  if (draft == null) return;
  await repository.update(task.id, draft);
  ref.read(refreshProvider.notifier).state++;
  await refreshReminders(ref);
}

Future<void> createProjectDialog(BuildContext context, WidgetRef ref) async {
  final draft = await showProjectForm(context);
  if (draft == null || !context.mounted) return;
  await ProjectRepository(ref.read(databaseProvider)).create(draft);
  ref.read(refreshProvider.notifier).state++;
  if (context.mounted) _success(context, tr('项目已创建'));
}

Future<void> createListDialog(
  BuildContext context,
  WidgetRef ref, {
  String? projectId,
}) async {
  final name = await promptText(context, title: tr('新建清单'), label: tr('清单名称'));
  if (name == null || !context.mounted) return;
  await ListRepository(
    ref.read(databaseProvider),
  ).createList(name, projectId: projectId);
  ref.read(refreshProvider.notifier).state++;
  if (context.mounted) _success(context, tr('清单已创建'));
}

Future<void> createHabitDialog(BuildContext context, WidgetRef ref) async {
  final name = await promptText(context, title: tr('新建习惯'), label: tr('习惯名称'));
  if (name == null || !context.mounted) return;
  await HabitRepository(
    ref.read(databaseProvider),
  ).create(HabitDraft(name: name));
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
            Row(
              children: [
                Text(tr('快速创建'), style: Theme.of(context).textTheme.titleLarge),
                const Spacer(),
                IconButton(
                  tooltip: tr('取消'),
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Builder(
              builder: (context) {
                final textScale = MediaQuery.textScalerOf(context)
                    .scale(1.0)
                    .clamp(1.0, 2.0);
                final tileHeight = (74.0 * textScale).clamp(74.0, 118.0);
                return GridView(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    mainAxisExtent: tileHeight,
                  ),
                  children: [
                    _CreateChoice(
                      value: 'task',
                      icon: Icons.check_circle_outline,
                      label: tr('任务'),
                    ),
                    _CreateChoice(
                      value: 'event',
                      icon: Icons.event_outlined,
                      label: tr('日程'),
                    ),
                    _CreateChoice(
                      value: 'project',
                      icon: Icons.folder_outlined,
                      label: tr('项目'),
                    ),
                    _CreateChoice(
                      value: 'list',
                      icon: Icons.checklist,
                      label: tr('清单'),
                    ),
                    _CreateChoice(
                      value: 'habit',
                      icon: Icons.repeat,
                      label: tr('习惯'),
                    ),
                    _CreateChoice(
                      value: 'saved',
                      icon: Icons.bookmark_add_outlined,
                      label: tr('收藏'),
                    ),
                  ],
                );
              },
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
      final parsedUri = Uri.tryParse(value);
      final isLink = parsedUri != null &&
          (parsedUri.scheme == 'http' || parsedUri.scheme == 'https') &&
          parsedUri.host.isNotEmpty;
      await SavedItemRepository(ref.read(databaseProvider)).create(
        SavedItemDraft(
          title: isLink ? parsedUri.host : value,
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
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 26, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      );
}
