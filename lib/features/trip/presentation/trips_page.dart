import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/notifications/notification_actions.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/core/time/date_keys.dart';
import 'package:lifehub/features/trip/data/trip_repository.dart';
import 'package:lifehub/features/trip/presentation/trip_detail_page.dart';
import 'package:lifehub/shared/ui/actionable_empty_state.dart';
import 'package:lifehub/shared/ui/keyboard_safe_form_dialog.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class TripsPage extends ConsumerStatefulWidget {
  const TripsPage({super.key});

  @override
  ConsumerState<TripsPage> createState() => _TripsPageState();
}

class _TripsPageState extends ConsumerState<TripsPage> {
  String status = 'PLANNING';

  @override
  Widget build(BuildContext context) {
    final globalRefresh = ref.watch(refreshProvider);
    final repository = TripRepository(ref.read(databaseProvider));
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final doneGreen =
        isDark ? const Color(0xFF34D399) : const Color(0xFF059669);
    final activeTeal =
        isDark ? const Color(0xFF2DD4BF) : const Color(0xFF0D9488);

    return Scaffold(
      appBar: AppBar(title: Text(tr('旅行'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(context, repository),
        icon: const Icon(Icons.add),
        label: Text(tr('创建旅行')),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<String>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: 'PLANNING', label: Text(tr('计划中'))),
                ButtonSegment(value: 'COMPLETED', label: Text(tr('已完成'))),
                ButtonSegment(value: 'ARCHIVED', label: Text(tr('已归档'))),
              ],
              selected: {status},
              onSelectionChanged: (value) =>
                  setState(() => status = value.single),
            ),
          ),
        ),
        Expanded(
          child: FutureBuilder<List<TripOverview>>(
            key: ValueKey('$globalRefresh:$status'),
            future: repository.loadOverviewList(statuses: {status}),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(tr('旅行数据加载失败')),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _refresh,
                        icon: const Icon(Icons.refresh),
                        label: Text(tr('重试')),
                      ),
                    ],
                  ),
                );
              }
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              final overviews = snapshot.data ?? const <TripOverview>[];
              if (overviews.isEmpty) {
                return ActionableEmptyState(
                  icon: Icons.flight_takeoff_outlined,
                  title: status == 'PLANNING'
                      ? tr('暂无旅行计划')
                      : status == 'COMPLETED'
                          ? tr('还没有完成的旅行')
                          : tr('还没有归档的旅行'),
                  message: tr('将行前任务、每日行程、随身清单与花费账单全景聚合。'),
                  actionLabel: status == 'PLANNING' ? tr('开启新旅程') : null,
                  onAction: status == 'PLANNING'
                      ? () => _openForm(context, repository)
                      : null,
                );
              }
              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 100),
                children: [
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer.withValues(alpha: 0.25),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: scheme.primary.withValues(alpha: 0.16),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.info_outline,
                          size: 16,
                          color: scheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            tr('旅行是项目聚合：任务、日程、清单和花费深度联动，不重复存储。'),
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  for (final overview in overviews)
                    _buildTripCard(
                      context: context,
                      repository: repository,
                      overview: overview,
                      doneGreen: doneGreen,
                      activeTeal: activeTeal,
                    ),
                ],
              );
            },
          ),
        ),
      ]),
    );
  }

  Widget _buildTripCard({
    required BuildContext context,
    required TripRepository repository,
    required TripOverview overview,
    required Color doneGreen,
    required Color activeTeal,
  }) {
    final trip = overview.trip;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final tasksCount = overview.tasks.length;
    final doneTasks = overview.tasks.where((t) => t.status == 'DONE').length;
    final eventsCount = overview.events.length + overview.lifeEvents.length;
    final listsCount = overview.lists.length;
    final placesCount = overview.locations.length;
    final expensesCount = overview.expenses.length;
    final totalDays = DateKeys.fromLocalDateKey(trip.endDate)
            .difference(DateKeys.fromLocalDateKey(trip.startDate))
            .inDays +
        1;
    final accent = trip.status == 'COMPLETED' ? doneGreen : activeTeal;

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: scheme.outlineVariant.withValues(alpha: 0.5),
          width: 0.8,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => TripDetailPage(tripId: trip.id),
            ),
          );
          _refresh();
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 6, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      trip.status == 'COMPLETED'
                          ? Icons.verified_outlined
                          : Icons.luggage_outlined,
                      color: accent,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          overview.project.name,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              tr('{0} - {1} · 共 {2} 天', [_date(trip.startDate), _date(trip.endDate), totalDays]),
                              style: TextStyle(
                                fontSize: 12,
                                color: scheme.onSurfaceVariant,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            _tripStatusBadge(context, trip),
                          ],
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: tr('旅行操作'),
                    padding: EdgeInsets.zero,
                    iconSize: 20,
                    itemBuilder: (_) => [
                      PopupMenuItem(value: 'edit', child: Text(tr('编辑旅行'))),
                      if (trip.status == 'PLANNING')
                        PopupMenuItem(
                          value: 'complete',
                          child: Text(tr('标记完成')),
                        ),
                      if (trip.status == 'ARCHIVED')
                        PopupMenuItem(
                          value: 'restore',
                          child: Text(tr('恢复到计划中')),
                        )
                      else
                        PopupMenuItem(
                          value: 'archive',
                          child: Text(tr('归档')),
                        ),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text(tr('删除'), style: TextStyle(color: scheme.error)),
                      ),
                    ],
                    onSelected: (action) =>
                        _tripAction(repository, overview, action),
                  ),
                ],
              ),
              if (tasksCount > 0 ||
                  eventsCount > 0 ||
                  listsCount > 0 ||
                  placesCount > 0 ||
                  expensesCount > 0) ...[
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (tasksCount > 0)
                        _metricPill(
                          Icons.check_circle_outline,
                          tr('任务 {0}/{1}', [doneTasks, tasksCount]),
                          doneTasks == tasksCount
                              ? doneGreen
                              : (isDark
                                  ? const Color(0xFF60A5FA)
                                  : const Color(0xFF2563EB)),
                        ),
                      if (eventsCount > 0)
                        _metricPill(
                          Icons.calendar_today_outlined,
                          tr('行程 {0} 项', [eventsCount]),
                          isDark
                              ? const Color(0xFFA78BFA)
                              : const Color(0xFF7C3AED),
                        ),
                      if (listsCount > 0)
                        _metricPill(
                          Icons.checklist_outlined,
                          tr('清单 {0} 个', [listsCount]),
                          isDark
                              ? const Color(0xFF38BDF8)
                              : const Color(0xFF0284C7),
                        ),
                      if (placesCount > 0)
                        _metricPill(
                          Icons.place_outlined,
                          tr('地点 {0} 处', [placesCount]),
                          isDark
                              ? const Color(0xFFFB923C)
                              : const Color(0xFFEA580C),
                        ),
                      if (expensesCount > 0)
                        _metricPill(
                          Icons.payments_outlined,
                          tr('账单 {0} 笔', [expensesCount]),
                          activeTeal,
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _refresh() => ref.read(refreshProvider.notifier).state++;

  Widget _tripStatusBadge(BuildContext context, TripProfileEntry trip) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final green = isDark ? const Color(0xFF34D399) : const Color(0xFF059669);
    final orange = isDark ? const Color(0xFFFB923C) : const Color(0xFFEA580C);
    final teal = isDark ? const Color(0xFF2DD4BF) : const Color(0xFF0D9488);
    final slate = theme.colorScheme.outline;

    Widget pill(String label, Color color) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: color,
              fontWeight: FontWeight.bold,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        );

    if (trip.status == 'COMPLETED') return pill(tr('已完成'), green);
    if (trip.status == 'ARCHIVED') return pill(tr('已归档'), slate);

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final start = DateKeys.fromLocalDateKey(trip.startDate);
    final end = DateKeys.fromLocalDateKey(trip.endDate);

    if (today.isBefore(start)) {
      final diff = start.difference(today).inDays;
      return pill(tr('还有 {0} 天出发', [diff]), orange);
    } else if (!today.isAfter(end)) {
      final currentDay = today.difference(start).inDays + 1;
      final totalDays = end.difference(start).inDays + 1;
      return pill(
        currentDay == 1 ? tr('今天出发 ({0}/{1}天)', [currentDay, totalDays]) : tr('旅途中 ({0}/{1}天)', [currentDay, totalDays]),
        teal,
      );
    } else {
      return pill(tr('待总结'), slate);
    }
  }

  Future<void> _tripAction(
    TripRepository repository,
    TripOverview overview,
    String action,
  ) async {
    final trip = overview.trip;
    switch (action) {
      case 'edit':
        await _openForm(context, repository, existing: overview);
        return;
      case 'complete':
        await repository.complete(trip.id);
      case 'archive':
        await repository.archive(trip.id);
      case 'restore':
        await repository.restore(trip.id);
      case 'delete':
        final scheme = Theme.of(context).colorScheme;
        final choice = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            title: Text(tr('删除旅行')),
            content: Text(
              tr('可以只删除旅行聚合，保留原项目与任务；也可以同时删除项目。'),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(tr('取消')),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr('保留项目')),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: scheme.error,
                  foregroundColor: scheme.onError,
                ),
                onPressed: () => Navigator.pop(context, true),
                child: Text(tr('同时删除项目')),
              ),
            ],
          ),
        );
        if (choice == null) return;
        await repository.delete(trip.id, deleteProject: choice);
    }
    _refresh();
    await refreshReminders(ref);
  }

  Future<void> _openForm(
    BuildContext context,
    TripRepository repository, {
    TripOverview? existing,
  }) async {
    final result = await showTripFormDialog(context, existing: existing);
    if (result == null) return;
    if (existing == null) {
      final trip = await repository.create(result.draft);
      await repository.applyTemplate(trip.id, result.template);
    } else {
      await repository.update(existing.trip.id, result.draft);
    }
    _refresh();
    await refreshReminders(ref);
  }
}

Future<({TripDraft draft, String template})?> showTripFormDialog(
  BuildContext context, {
  TripOverview? existing,
}) {
  return showDialog<({TripDraft draft, String template})>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _TripFormDialog(existing: existing),
  );
}

class _TripFormDialog extends StatefulWidget {
  const _TripFormDialog({this.existing});
  final TripOverview? existing;

  @override
  State<_TripFormDialog> createState() => _TripFormDialogState();
}

class _TripFormDialogState extends State<_TripFormDialog> {
  late final TextEditingController _name;
  late DateTime _start;
  late DateTime _end;
  String _template = 'CITY';
  String? _error;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _name = TextEditingController(text: existing?.project.name ?? '');
    _start = existing == null
        ? DateTime.now()
        : DateKeys.fromLocalDateKey(existing.trip.startDate);
    _end = existing == null
        ? DateTime.now().add(const Duration(days: 2))
        : DateKeys.fromLocalDateKey(existing.trip.endDate);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _name.text.trim();
    if (trimmed.isEmpty) {
      setState(() => _error = tr('请输入旅行名称'));
      return;
    }
    Navigator.pop(context, (
      draft: TripDraft(
        name: trimmed,
        startDate: _start,
        endDate: _end,
        description: widget.existing?.project.description,
        notes: widget.existing?.trip.notes,
        color: widget.existing?.project.color ?? '#8B79C6',
      ),
      template: _template,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
    return KeyboardSafeFormDialog(
      title: Text(isEdit ? tr('编辑旅行') : tr('创建旅行')),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _name,
            autofocus: !isEdit,
            decoration: InputDecoration(
              labelText: tr('旅行名称'),
              errorText: _error,
            ),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('开始日期')),
            subtitle: Text(DateFormat('yyyy-MM-dd').format(_start)),
            trailing: const Icon(Icons.calendar_today_outlined, size: 18),
            onTap: () async {
              final firstDate = _start.isBefore(DateTime(2020))
                  ? _start
                  : DateTime(2020);
              final value = await showDatePicker(
                context: context,
                firstDate: firstDate,
                lastDate: DateTime(2100),
                initialDate: _start,
              );
              if (value != null) {
                setState(() {
                  _start = value;
                  if (_end.isBefore(_start)) _end = _start;
                });
              }
            },
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('结束日期')),
            subtitle: Text(DateFormat('yyyy-MM-dd').format(_end)),
            trailing: const Icon(Icons.calendar_today_outlined, size: 18),
            onTap: () async {
              final value = await showDatePicker(
                context: context,
                firstDate: _start,
                lastDate: DateTime(2100),
                initialDate: _end.isBefore(_start) ? _start : _end,
              );
              if (value != null) setState(() => _end = value);
            },
          ),
          if (!isEdit) ...[
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _template,
              decoration: InputDecoration(labelText: tr('行前模板')),
              items: [
                DropdownMenuItem(value: 'CITY', child: Text(tr('城市旅行'))),
                DropdownMenuItem(value: 'OUTDOOR', child: Text(tr('户外出行'))),
                DropdownMenuItem(value: 'NONE', child: Text(tr('不使用模板'))),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _template = value);
              },
            ),
            const SizedBox(height: 8),
            Text(
              _templatePreview(_template),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('取消')),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(isEdit ? tr('保存') : tr('创建')),
        ),
      ],
    );
  }
}

String _templatePreview(String template) => switch (template) {
      'OUTDOOR' => tr('将创建户外装备清单，并添加天气、路线和紧急联系人准备任务。'),
      'CITY' => tr('将创建证件、充电器等装备清单，并添加交通与住宿确认任务。'),
      _ => tr('仅创建空白旅行项目。'),
    };

String _date(int key) =>
    DateFormat(tr('MM月d日')).format(DateKeys.fromLocalDateKey(key));

Widget _metricPill(IconData icon, String text, Color color) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: color.withValues(alpha: 0.24)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: color),
        const SizedBox(width: 4),
        Text(
          text,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: color,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ),
  );
}
