import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lifehub/core/notifications/notification_actions.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/core/time/date_keys.dart';
import 'package:lifehub/features/attachment/presentation/attachment_panel.dart';
import 'package:lifehub/features/list/presentation/lists_page.dart';
import 'package:lifehub/features/relations/domain/related_entity.dart';
import 'package:lifehub/features/relations/presentation/entity_relations_panel.dart';
import 'package:lifehub/features/task/data/task_repository.dart';
import 'package:lifehub/features/trip/data/trip_repository.dart';
import 'package:lifehub/features/trip/presentation/trip_expense_page.dart';
import 'package:lifehub/features/trip/presentation/trips_page.dart';
import 'package:lifehub/shared/ui/keyboard_safe_form_dialog.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class TripDetailPage extends ConsumerWidget {
  const TripDetailPage({required this.tripId, super.key});
  final String tripId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final globalRefresh = ref.watch(refreshProvider);
    final db = ref.read(databaseProvider);
    final repository = TripRepository(db);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final doneGreen =
        isDark ? const Color(0xFF34D399) : const Color(0xFF059669);

    return FutureBuilder<TripOverview>(
      key: ValueKey('$tripId-$globalRefresh'),
      future: repository.overview(tripId),
      builder: (context, snapshot) {
        final value = snapshot.data;
        if (snapshot.hasError ||
            (snapshot.connectionState == ConnectionState.done &&
                (value == null || value.trip.deletedAt != null))) {
          return Scaffold(
            appBar: AppBar(title: Text(tr('旅行详情'))),
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    snapshot.hasError ? tr('加载失败，记录可能不存在或已删除') : tr('记录不存在或已删除'),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => ref.read(refreshProvider.notifier).state++,
                    icon: const Icon(Icons.refresh),
                    label: Text(tr('重试')),
                  ),
                ],
              ),
            ),
          );
        }
        final statusColor = value?.trip.status == 'COMPLETED'
            ? doneGreen
            : scheme.primary;

        return Scaffold(
          appBar: AppBar(
            title: Text(value?.project.name ?? tr('旅行详情')),
            actions: value == null
                ? null
                : [
                    IconButton(
                      tooltip: tr('编辑旅行'),
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () async {
                        final res = await showTripFormDialog(
                          context,
                          existing: value,
                        );
                        if (res == null) return;
                        await repository.update(value.trip.id, res.draft);
                        ref.read(refreshProvider.notifier).state++;
                        await refreshReminders(ref);
                      },
                    ),
                    PopupMenuButton<String>(
                      tooltip: tr('更多操作'),
                      onSelected: (action) async {
                        if (action == 'complete') {
                          await repository.complete(value.trip.id);
                        } else if (action == 'archive') {
                          await repository.archive(value.trip.id);
                        } else if (action == 'restore') {
                          await repository.restore(value.trip.id);
                        }
                        ref.read(refreshProvider.notifier).state++;
                      },
                      itemBuilder: (_) => [
                        if (value.trip.status == 'PLANNING')
                          PopupMenuItem(
                            value: 'complete',
                            child: Text(tr('标记完成')),
                          ),
                        if (value.trip.status == 'ARCHIVED')
                          PopupMenuItem(
                            value: 'restore',
                            child: Text(tr('恢复到计划中')),
                          )
                        else
                          PopupMenuItem(
                            value: 'archive',
                            child: Text(tr('归档旅行')),
                          ),
                      ],
                    ),
                  ],
          ),
          body: value == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Card(
                      elevation: 0,
                      margin: const EdgeInsets.only(bottom: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(
                          color: scheme.outlineVariant.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Icon(
                                    Icons.calendar_month_outlined,
                                    size: 20,
                                    color: scheme.primary,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '${_date(value.trip.startDate)} - ${_date(value.trip.endDate)}',
                                    style: theme.textTheme.titleMedium?.copyWith(
                                      fontWeight: FontWeight.bold,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: statusColor.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    _status(value.trip.status),
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: statusColor,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              tr('全景聚合 · {0} 个任务 · ', [value.tasks.length]) +
                              tr('{0} 个日程 · {1} 个清单 · {2} 处地点', [value.events.length + value.lifeEvents.length, value.lists.length, value.locations.length]),
                              style: TextStyle(
                                fontSize: 12,
                                color: scheme.onSurfaceVariant,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (value.trip.status == 'COMPLETED')
                      Card(
                        elevation: 0,
                        margin: const EdgeInsets.only(bottom: 12),
                        color: scheme.tertiaryContainer.withValues(alpha: 0.55),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: BorderSide(
                            color: scheme.tertiary.withValues(alpha: 0.35),
                          ),
                        ),
                        child: ListTile(
                          leading: const Icon(Icons.rate_review_outlined),
                          title: Text(tr('旅后复盘')),
                          subtitle: Text(
                            value.trip.notes?.trim().isNotEmpty == true
                                ? value.trip.notes!
                                : tr('记下此行的收获、遗憾和下次建议'),
                          ),
                          trailing: const Icon(Icons.edit_outlined),
                          onTap: () => _review(
                            context,
                            ref,
                            repository,
                            value.trip.notes,
                          ),
                        ),
                      ),
                    _Section(
                      title: tr('行前任务'),
                      icon: Icons.check_circle_outline,
                      onAdd: () => _chooseLink(
                        context,
                        ref,
                        repository,
                        'TASK',
                      ),
                      children: value.tasks.isEmpty
                          ? [Text(tr('可在任务模块中选择该旅行项目，或点右上角关联'))]
                          : value.tasks.map((task) {
                              final done = task.status == TaskStatus.done;
                              return ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Checkbox(
                                  value: done,
                                  onChanged: (checked) async {
                                    HapticFeedback.lightImpact();
                                    await TaskRepository(db).setStatus(
                                      task.id,
                                      checked == true
                                          ? TaskStatus.done
                                          : TaskStatus.todo,
                                    );
                                    ref.read(refreshProvider.notifier).state++;
                                    await refreshReminders(ref);
                                  },
                                ),
                                title: Text(
                                  task.title,
                                  style: done
                                      ? TextStyle(
                                          decoration:
                                              TextDecoration.lineThrough,
                                          color: scheme.outline,
                                        )
                                      : null,
                                ),
                              );
                            }).toList(),
                    ),
                    _Section(
                      title: tr('随身清单'),
                      icon: Icons.checklist_outlined,
                      children: value.lists.isEmpty
                          ? [Text(tr('暂无关联清单，可在清单模块关联到本旅行项目'))]
                          : value.lists
                              .map(
                                (list) => ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(
                                    Icons.inventory_2_outlined,
                                    size: 20,
                                    color: scheme.primary,
                                  ),
                                  title: Text(list.title),
                                  trailing:
                                      const Icon(Icons.chevron_right, size: 18),
                                  onTap: () async {
                                    await Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) =>
                                            ListDetailPage(list: list),
                                      ),
                                    );
                                    ref.read(refreshProvider.notifier).state++;
                                  },
                                ),
                              )
                              .toList(),
                    ),
                    _Section(
                      title: tr('按日期的行程'),
                      icon: Icons.event_note_outlined,
                      onAdd: () => _chooseLink(
                        context,
                        ref,
                        repository,
                        'EVENT',
                      ),
                      children: _datedItems(value),
                    ),
                    _Section(
                      title: tr('地点'),
                      icon: Icons.place_outlined,
                      onAdd: () => _chooseLink(
                        context,
                        ref,
                        repository,
                        'LOCATION',
                      ),
                      children: value.locations.isEmpty
                          ? [Text(tr('可从地点库关联景点、餐厅和交通点'))]
                          : value.locations
                              .map(
                                (place) => ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(place.name),
                                  subtitle: place.address == null
                                      ? null
                                      : Text(place.address!),
                                ),
                              )
                              .toList(),
                    ),
                    Card(
                      elevation: 0,
                      margin: const EdgeInsets.only(bottom: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(
                          color: scheme.outlineVariant.withValues(alpha: 0.5),
                        ),
                      ),
                      child: ListTile(
                        leading: const Icon(Icons.payments_outlined),
                        title: Text(tr('旅行账单')),
                        subtitle: Text(
                          tr('{0} 笔花费，不自动换算币种', [value.expenses.length]),
                          style: const TextStyle(
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => TripExpensePage(tripId: tripId),
                          ),
                        ),
                      ),
                    ),
                    EntityRelationsPanel(
                      entity: EntityReference(type: 'TRIP', id: tripId),
                    ),
                    const SizedBox(height: 12),
                    AttachmentPanel(entityType: 'TRIP', entityId: tripId),
                  ],
                ),
        );
      },
    );
  }

  List<Widget> _datedItems(TripOverview value) {
    final rows = <(DateTime, String, String)>[
      ...value.events.map((event) {
        final local =
            DateTime.fromMillisecondsSinceEpoch(event.startAt, isUtc: true)
                .toLocal();
        final sortAt = event.allDay
            ? DateTime(local.year, local.month, local.day)
            : local;
        return (
          sortAt,
          event.title,
          event.allDay ? tr('全天') : DateFormat.Hm().format(local),
        );
      }),
      ...value.lifeEvents.map((event) {
        final day = DateKeys.fromLocalDateKey(event.localDate);
        final sortAt = event.timeMinutes == null
            ? day
            : day.add(Duration(minutes: event.timeMinutes!));
        return (
          sortAt,
          event.title,
          event.timeMinutes == null
              ? tr('全天')
              : '${(event.timeMinutes! ~/ 60).toString().padLeft(2, '0')}:'
                  '${(event.timeMinutes! % 60).toString().padLeft(2, '0')}',
        );
      }),
    ]..sort((left, right) => left.$1.compareTo(right.$1));
    if (rows.isEmpty) return [Text(tr('还没有关联的行程'))];
    DateTime? lastDay;
    final widgets = <Widget>[];
    for (final row in rows) {
      final day = DateTime(row.$1.year, row.$1.month, row.$1.day);
      if (lastDay != day) {
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              DateFormat(tr('M月d日 EEEE'), AppLocalizations.dateLocale).format(day),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        );
        lastDay = day;
      }
      widgets.add(
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(row.$2),
          trailing: Text(
            row.$3,
            style: const TextStyle(
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
      );
    }
    return widgets;
  }

  Future<void> _chooseLink(
    BuildContext context,
    WidgetRef ref,
    TripRepository repository,
    String type,
  ) async {
    final candidates = await repository.linkCandidates(tripId, type);
    if (!context.mounted) return;
    final selected = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(tr('选择要关联的内容')),
              trailing: IconButton(
                tooltip: tr('关闭'),
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close),
              ),
            ),
            if (candidates.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                child: Text(
                  type == 'LOCATION' ? tr('没有可关联的地点，请先在地点模块添加') : tr('旅行日期范围内暂无可关联内容'),
                ),
              )
            else
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final candidate in candidates)
                      ListTile(
                        title: Text(candidate.title),
                        subtitle: candidate.subtitle == null
                            ? null
                            : Text(candidate.subtitle!),
                        onTap: () => Navigator.pop(context, candidate.id),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
    if (selected == null) return;
    await repository.link(tripId, type, selected);
    ref.read(refreshProvider.notifier).state++;
  }

  Future<void> _review(
    BuildContext context,
    WidgetRef ref,
    TripRepository repository,
    String? initial,
  ) async {
    final result = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PostTripReviewDialog(initial: initial),
    );
    if (result == null) return;
    await repository.savePostTripReview(tripId, result);
    ref.read(refreshProvider.notifier).state++;
  }
}

class _PostTripReviewDialog extends StatefulWidget {
  const _PostTripReviewDialog({this.initial});
  final String? initial;

  @override
  State<_PostTripReviewDialog> createState() => _PostTripReviewDialogState();
}

class _PostTripReviewDialogState extends State<_PostTripReviewDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initial ?? '');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return KeyboardSafeFormDialog(
      title: Text(tr('旅后复盘')),
      body: TextField(
        controller: _controller,
        autofocus: true,
        minLines: 4,
        maxLines: 8,
        decoration: InputDecoration(
          hintText: tr('最喜欢什么？有什么遗憾？下次会怎样安排？'),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('取消')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text),
          child: Text(tr('保存')),
        ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.icon,
    required this.children,
    this.onAdd,
  });
  final String title;
  final IconData icon;
  final List<Widget> children;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 18, color: scheme.primary),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
              if (onAdd != null)
                IconButton(
                  tooltip: tr('关联已有内容'),
                  onPressed: onAdd,
                  icon: const Icon(Icons.add_link),
                ),
            ]),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    );
  }
}

String _status(String value) => switch (value) {
      'COMPLETED' => tr('已完成'),
      'ARCHIVED' => tr('已归档'),
      _ => tr('计划中'),
    };

String _date(int key) =>
    DateFormat(tr('yyyy年M月d日')).format(DateKeys.fromLocalDateKey(key));
