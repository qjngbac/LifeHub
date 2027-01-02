import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/core/time/date_keys.dart';
import 'package:lifehub/features/review/data/review_repository.dart';
import 'package:lifehub/shared/ui/actionable_empty_state.dart';
import 'package:lifehub/l10n/app_localizations.dart';

enum _TrendMetric { focus, tasks, habits }

class ReviewsPage extends ConsumerStatefulWidget {
  const ReviewsPage({super.key});

  @override
  ConsumerState<ReviewsPage> createState() => _ReviewsPageState();
}

class _ReviewsPageState extends ConsumerState<ReviewsPage> {
  String _periodType = 'WEEK';
  _TrendMetric _trendMetric = _TrendMetric.focus;
  late DateTime _anchor = DateTime.now();
  final _wins = TextEditingController();
  final _blockers = TextEditingController();
  final _next = TextEditingController();
  String _savedWins = '';
  String _savedBlockers = '';
  String _savedNext = '';
  int _revision = 0;
  String? _loadedReflectionPeriod;

  @override
  void dispose() {
    _wins.dispose();
    _blockers.dispose();
    _next.dispose();
    super.dispose();
  }

  bool get _hasUnsavedChanges =>
      _wins.text != _savedWins ||
      _blockers.text != _savedBlockers ||
      _next.text != _savedNext;

  (DateTime, DateTime) _periodFor(String type, DateTime anchor) {
    final day = DateTime(anchor.year, anchor.month, anchor.day);
    if (type == 'MONTH') {
      final start = DateTime(day.year, day.month);
      return (start, DateTime(day.year, day.month + 1));
    }
    final start = day.subtract(Duration(days: day.weekday - 1));
    return (start, start.add(const Duration(days: 7)));
  }

  (DateTime, DateTime) get _period => _periodFor(_periodType, _anchor);

  bool get _isCurrentPeriod {
    final cur = _period;
    final nowPeriod = _periodFor(_periodType, DateTime.now());
    return cur.$1 == nowPeriod.$1 && cur.$2 == nowPeriod.$2;
  }

  Future<bool> _confirmDiscardIfNeeded() async {
    if (!_hasUnsavedChanges) return true;
    final discard = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            title: Text(tr('放弃未保存的复盘内容？')),
            content: Text(tr('当前周期有尚未保存的复盘文字，切换后将丢失未保存的修改。')),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(tr('继续编辑')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(tr('放弃修改')),
              ),
            ],
          ),
        ) ??
        false;
    return discard;
  }

  Future<void> _move(int direction) async {
    if (!await _confirmDiscardIfNeeded()) return;
    if (!mounted) return;
    setState(() {
      _anchor = _periodType == 'MONTH'
          ? DateTime(_anchor.year, _anchor.month + direction)
          : _anchor.add(Duration(days: 7 * direction));
      _clearReflection();
    });
  }

  Future<void> _switchPeriodType(String nextType) async {
    if (nextType == _periodType) return;
    if (!await _confirmDiscardIfNeeded()) return;
    if (!mounted) return;
    setState(() {
      _periodType = nextType;
      _anchor = DateTime.now();
      _clearReflection();
    });
  }

  Future<void> _jumpToPeriod(String type, DateTime anchor) async {
    if (!await _confirmDiscardIfNeeded()) return;
    if (!mounted) return;
    setState(() {
      _periodType = type;
      _anchor = anchor;
      _clearReflection();
    });
  }

  void _clearReflection() {
    _loadedReflectionPeriod = null;
    _wins.clear();
    _blockers.clear();
    _next.clear();
    _savedWins = '';
    _savedBlockers = '';
    _savedNext = '';
  }

  void _fillAutoSummary(ReviewSummary current, ReviewSummary? previous) {
    final generated = ReviewRepository.buildAutoSummary(
      periodType: _periodType,
      current: current,
      previous: previous,
    );
    final existing = _wins.text.trim();
    _wins.text = existing.isEmpty ? generated : '$existing\n$generated';
    _wins.selection = TextSelection.collapsed(offset: _wins.text.length);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(tr('已将本期事实汇总填入「做得好的事」'))),
      );
  }

  Future<
      ({
        ReviewSummary summary,
        ReviewSummary? previous,
        List<ReviewPeriodPoint> trend,
        List<ReviewEntry> history,
      })> _loadData(
    ReviewRepository repository,
    DateTime start,
    DateTime end,
  ) async {
    final type = _periodType;
    final key = '$type:${start.toIso8601String()}:${end.toIso8601String()}';
    final trend = await repository.trendSeries(type, start, count: 4);
    final summary = trend.last.summary;
    final previous = trend.length >= 2 ? trend[trend.length - 2].summary : null;
    final history = await repository.list();
    if (_loadedReflectionPeriod != key) {
      final saved = await repository.forPeriod(type, start, end);
      final current = _period;
      if (mounted &&
          type == _periodType &&
          current.$1 == start &&
          current.$2 == end) {
        final w = saved?.wins ?? '';
        final b = saved?.blockers ?? '';
        final n = saved?.nextPriorities ?? '';
        _wins.text = w;
        _blockers.text = b;
        _next.text = n;
        _savedWins = w;
        _savedBlockers = b;
        _savedNext = n;
        _loadedReflectionPeriod = key;
      }
    }
    return (
      summary: summary,
      previous: previous,
      trend: trend,
      history: history,
    );
  }

  @override
  Widget build(BuildContext context) {
    final globalRefresh = ref.watch(refreshProvider);
    final database = ref.read(databaseProvider);
    final repository = ReviewRepository(database);
    final (start, end) = _period;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('复盘')),
        actions: [
          IconButton(
            tooltip: tr('历史复盘'),
            onPressed: () => _showHistory(context, repository),
            icon: const Icon(Icons.history),
          ),
        ],
      ),
      body: FutureBuilder<
          ({
            ReviewSummary summary,
            ReviewSummary? previous,
            List<ReviewPeriodPoint> trend,
            List<ReviewEntry> history,
          })>(
        key: ValueKey(
          '$globalRefresh:$_revision:$_periodType:${start.toIso8601String()}',
        ),
        future: _loadData(repository, start, end),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(tr('复盘数据加载失败')),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => setState(() => _revision++),
                    icon: const Icon(Icons.refresh),
                    label: Text(tr('重试')),
                  ),
                ],
              ),
            );
          }
          if (snapshot.connectionState != ConnectionState.done ||
              !snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final summary = snapshot.data!.summary;
          final previous = snapshot.data!.previous;
          final trend = snapshot.data!.trend;
          final history = snapshot.data!.history;
          final latest = history.take(2).toList();

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: 'WEEK', label: Text(tr('周复盘'))),
                  ButtonSegment(value: 'MONTH', label: Text(tr('月复盘'))),
                ],
                selected: {_periodType},
                onSelectionChanged: (value) => _switchPeriodType(value.single),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  IconButton(
                    tooltip: tr('上一期'),
                    onPressed: () => _move(-1),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        _periodLabel(_periodType, start, end),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                  if (!_isCurrentPeriod)
                    TextButton(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: () =>
                          _jumpToPeriod(_periodType, DateTime.now()),
                      child: Text(tr('本期')),
                    ),
                  IconButton(
                    tooltip: tr('下一期'),
                    onPressed: () => _move(1),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _SummaryGrid(summary: summary, previous: previous),
              const SizedBox(height: 12),
              _ReviewTrendCard(
                points: trend,
                metric: _trendMetric,
                onSelectMetric: (value) =>
                    setState(() => _trendMetric = value),
              ),
              const SizedBox(height: 16),
              Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(
                    color: scheme.outlineVariant.withValues(alpha: 0.55),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.edit_note_outlined, size: 22),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              tr('写下这一期'),
                              style: theme.textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.bold),
                            ),
                          ),
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 8),
                            ),
                            onPressed: () =>
                                _fillAutoSummary(summary, previous),
                            icon: const Icon(Icons.auto_awesome_outlined,
                                size: 16),
                            label: Text(tr('一键汇总')),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        tr('记录本阶段心得与成长，沉淀在离线本地数据库。'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: _wins,
                        minLines: 2,
                        maxLines: 4,
                        decoration: InputDecoration(
                          labelText: tr('做得好的事'),
                          hintText: tr('完成了什么，有哪些收获？'),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _blockers,
                        minLines: 2,
                        maxLines: 4,
                        decoration: InputDecoration(
                          labelText: tr('阻碍与反思'),
                          hintText: tr('哪些事阻碍了计划？'),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _next,
                        minLines: 2,
                        maxLines: 4,
                        decoration: InputDecoration(
                          labelText: tr('下一期优先项'),
                          hintText: tr('最重要的三件事是什么？'),
                        ),
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: () =>
                              _save(repository, summary, start, end),
                          icon: const Icon(Icons.save_outlined),
                          label: Text(tr('保存复盘')),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (latest.isNotEmpty) ...[
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Text(
                        tr('最近复盘记录'),
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      TextButton(
                        onPressed: () => _showHistory(context, repository),
                        child: Text(tr('全部历史')),
                      ),
                    ],
                  ),
                ),
                for (final item in latest)
                  Card(
                    elevation: 0,
                    margin: const EdgeInsets.only(bottom: 8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: scheme.outlineVariant.withValues(alpha: 0.5),
                      ),
                    ),
                    child: ListTile(
                      leading: Icon(
                        item.periodType == 'MONTH'
                            ? Icons.calendar_month_outlined
                            : Icons.date_range_outlined,
                        color: scheme.primary,
                      ),
                      title: Text(item.periodType == 'MONTH' ? tr('月复盘') : tr('周复盘')),
                      subtitle: Text(
                        _formatStoredPeriod(item),
                        style: const TextStyle(
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      trailing: const Icon(Icons.chevron_right, size: 20),
                      onTap: () =>
                          _showReviewDetail(context, repository, item),
                    ),
                  ),
              ],
              const SizedBox(height: 12),
              Text(
                tr('统计只描述本地记录到的事实，不代表效率评价、医学判断或因果结论。'),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.outline,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  String _periodLabel(String type, DateTime start, DateTime end) {
    if (type == 'MONTH') return DateFormat(tr('yyyy 年 M 月')).format(start);
    final inclusiveEnd = end.subtract(const Duration(days: 1));
    return '${DateFormat('yyyy-MM-dd').format(start)} — '
        '${DateFormat('MM-dd').format(inclusiveEnd)}';
  }

  String _formatStoredPeriod(ReviewEntry review) {
    final start = DateKeys.fromLocalDateKey(review.startDate);
    final end = DateKeys.fromLocalDateKey(review.endDate);
    return _periodLabel(review.periodType, start, end);
  }

  Future<void> _save(
    ReviewRepository repository,
    ReviewSummary summary,
    DateTime start,
    DateTime end,
  ) async {
    await repository.save(ReviewDraft(
      periodType: _periodType,
      start: start,
      end: end,
      summary: summary,
      wins: _wins.text,
      blockers: _blockers.text,
      nextPriorities: _next.text,
    ));
    if (!mounted) return;
    _savedWins = _wins.text;
    _savedBlockers = _blockers.text;
    _savedNext = _next.text;
    setState(() => _revision++);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(tr('复盘已保存，可在右上角历史中查看'))),
      );
  }

  Future<void> _showHistory(
    BuildContext context,
    ReviewRepository repository,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(sheetContext).height * .72,
            child: FutureBuilder<List<ReviewEntry>>(
              future: repository.list(),
              builder: (sheetContext, snap) {
                if (!snap.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final reviews = snap.data!;
                if (reviews.isEmpty) {
                  return ActionableEmptyState(
                    icon: Icons.history_toggle_off_rounded,
                    title: tr('还没有保存过复盘'),
                    message: tr('在主页面填写心得并点击「保存复盘」，历史沉淀会自动汇总到这里。'),
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Text(
                        tr('历史复盘 ({0})', [reviews.length]),
                        style: Theme.of(sheetContext)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ),
                    Expanded(
                      child: ListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                        itemCount: reviews.length,
                        itemBuilder: (context, index) {
                          final review = reviews[index];
                          return Card(
                            elevation: 0,
                            margin: const EdgeInsets.only(bottom: 8),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: BorderSide(
                                color: Theme.of(context)
                                    .colorScheme
                                    .outlineVariant
                                    .withValues(alpha: 0.45),
                              ),
                            ),
                            child: ListTile(
                              leading: Icon(
                                review.periodType == 'MONTH'
                                    ? Icons.calendar_month_outlined
                                    : Icons.date_range_outlined,
                              ),
                              title: Text(
                                review.periodType == 'MONTH' ? tr('月复盘') : tr('周复盘'),
                              ),
                              subtitle: Text(
                                _formatStoredPeriod(review),
                                style: const TextStyle(
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () async {
                                await _showReviewDetail(
                                  sheetContext,
                                  repository,
                                  review,
                                  onDeleted: () => setSheetState(() {}),
                                  onJump: () {
                                    Navigator.pop(sheetContext);
                                    _jumpToPeriod(
                                      review.periodType,
                                      DateKeys.fromLocalDateKey(
                                        review.startDate,
                                      ),
                                    );
                                  },
                                );
                              },
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showReviewDetail(
    BuildContext context,
    ReviewRepository repository,
    ReviewEntry review, {
    VoidCallback? onDeleted,
    VoidCallback? onJump,
  }) async {
    Map<String, dynamic> summary;
    try {
      final decoded = jsonDecode(review.summaryJson);
      summary = decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    } on Object {
      summary = <String, dynamic>{};
    }
    final scheme = Theme.of(context).colorScheme;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          '${review.periodType == 'MONTH' ? '月复盘' : '周复盘'} · ${_formatStoredPeriod(review)}',
        ),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _MiniStatChip(tr('完成任务'), '${summary['completedTasks'] ?? 0}'),
                  _MiniStatChip(tr('习惯打卡'), '${summary['habitCheckIns'] ?? 0}'),
                  _MiniStatChip(tr('专注'), tr('{0} 分钟', [summary['focusMinutes'] ?? 0])),
                  _MiniStatChip(tr('进行中目标'), '${summary['activeGoals'] ?? 0}'),
                  _MiniStatChip(tr('心情记录'), '${summary['moodDays'] ?? 0}'),
                  _MiniStatChip(tr('每日事件'), '${summary['lifeEvents'] ?? 0}'),
                ],
              ),
              _Reflection(tr('做得好的事'), review.wins),
              _Reflection(tr('阻碍与反思'), review.blockers),
              _Reflection(tr('下一期优先项'), review.nextPriorities),
            ],
          ),
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(foregroundColor: scheme.error),
            onPressed: () async {
              final ok = await showDialog<bool>(
                    context: dialogContext,
                    builder: (confirmCtx) => AlertDialog(
                      title: Text(tr('删除这条复盘？')),
                      content: Text(
                        tr('确定删除「{0}」的复盘记录吗？', [_formatStoredPeriod(review)]),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(confirmCtx, false),
                          child: Text(tr('取消')),
                        ),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: scheme.error,
                            foregroundColor: scheme.onError,
                          ),
                          onPressed: () => Navigator.pop(confirmCtx, true),
                          child: Text(tr('删除')),
                        ),
                      ],
                    ),
                  ) ??
                  false;
              if (!ok) return;
              await repository.delete(review.id);
              if (dialogContext.mounted) Navigator.pop(dialogContext);
              if (mounted) {
                setState(() {
                  _loadedReflectionPeriod = null;
                  _revision++;
                });
              }
              onDeleted?.call();
            },
            child: Text(tr('删除')),
          ),
          if (onJump != null)
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext);
                onJump();
              },
              child: Text(tr('编辑此期')),
            ),
          FilledButton.tonal(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(tr('关闭')),
          ),
        ],
      ),
    );
  }
}

class _ReviewTrendCard extends StatelessWidget {
  const _ReviewTrendCard({
    required this.points,
    required this.metric,
    required this.onSelectMetric,
  });

  final List<ReviewPeriodPoint> points;
  final _TrendMetric metric;
  final ValueChanged<_TrendMetric> onSelectMetric;

  int _valueFor(ReviewSummary s) => switch (metric) {
        _TrendMetric.focus => s.focusMinutes,
        _TrendMetric.tasks => s.completedTasks,
        _TrendMetric.habits => s.habitCheckIns,
      };

  String _unitLabel() => switch (metric) {
        _TrendMetric.focus => tr('分钟'),
        _TrendMetric.tasks => tr('项'),
        _TrendMetric.habits => tr('次'),
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final values = points.map((p) => _valueFor(p.summary)).toList();
    final maxVal = values.fold<int>(0, math.max);

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: scheme.outlineVariant.withValues(alpha: 0.55),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Text(
                  tr('近 {0} 期趋势（{1}）', [points.length, _unitLabel()]),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    ChoiceChip(
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      label: Text(tr('专注')),
                      selected: metric == _TrendMetric.focus,
                      onSelected: (_) => onSelectMetric(_TrendMetric.focus),
                    ),
                    ChoiceChip(
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      label: Text(tr('任务')),
                      selected: metric == _TrendMetric.tasks,
                      onSelected: (_) => onSelectMetric(_TrendMetric.tasks),
                    ),
                    ChoiceChip(
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      label: Text(tr('习惯')),
                      selected: metric == _TrendMetric.habits,
                      onSelected: (_) => onSelectMetric(_TrendMetric.habits),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 104,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < points.length; i++)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                '${values[i]}',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontWeight: i == points.length - 1
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: i == points.length - 1
                                      ? scheme.primary
                                      : scheme.onSurfaceVariant,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Expanded(
                              child: Align(
                                alignment: Alignment.bottomCenter,
                                child: FractionallySizedBox(
                                  heightFactor: maxVal == 0
                                      ? 0.08
                                      : (values[i] / maxVal).clamp(0.08, 1.0),
                                  widthFactor: 0.56,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: i == points.length - 1
                                          ? scheme.primary
                                          : scheme.primary
                                              .withValues(alpha: 0.28),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                points[i].label,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: i == points.length - 1
                                      ? scheme.onSurface
                                      : scheme.onSurfaceVariant,
                                  fontWeight: i == points.length - 1
                                      ? FontWeight.w600
                                      : FontWeight.normal,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniStatChip extends StatelessWidget {
  const _MiniStatChip(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        '$label $value',
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
      ),
    );
  }
}

class _SummaryGrid extends StatelessWidget {
  const _SummaryGrid({required this.summary, this.previous});
  final ReviewSummary summary;
  final ReviewSummary? previous;

  static String? _deltaText(int current, int? prev) {
    if (prev == null || (current == 0 && prev == 0)) return null;
    final diff = current - prev;
    if (diff == 0) return tr('持平');
    return diff > 0 ? '+$diff' : '$diff';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scale = MediaQuery.textScalerOf(context).scale(1.0);
    final extent = (82.0 * scale.clamp(1.0, 1.5)).clamp(82.0, 124.0);
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: 6,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        mainAxisExtent: extent,
      ),
      itemBuilder: (context, index) {
        final specs = [
          (
            tr('完成任务'),
            summary.completedTasks.toString(),
            Icons.task_alt,
            isDark ? const Color(0xFF60A5FA) : const Color(0xFF1E88E5),
            _deltaText(summary.completedTasks, previous?.completedTasks),
          ),
          (
            tr('习惯打卡'),
            summary.habitCheckIns.toString(),
            Icons.repeat,
            isDark ? const Color(0xFF34D399) : const Color(0xFF2E7D32),
            _deltaText(summary.habitCheckIns, previous?.habitCheckIns),
          ),
          (
            tr('专注时间'),
            tr('{0} 分钟', [summary.focusMinutes]),
            Icons.timer_outlined,
            isDark ? const Color(0xFFA78BFA) : const Color(0xFF6D28D9),
            _deltaText(summary.focusMinutes, previous?.focusMinutes),
          ),
          (
            tr('进行中目标'),
            summary.activeGoals.toString(),
            Icons.flag_outlined,
            isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706),
            null,
          ),
          (
            tr('心情记录'),
            summary.moodDays.toString(),
            Icons.emoji_emotions_outlined,
            isDark ? const Color(0xFFF472B6) : const Color(0xFFDB2777),
            _deltaText(summary.moodDays, previous?.moodDays),
          ),
          (
            tr('每日事件'),
            summary.lifeEvents.toString(),
            Icons.auto_stories_outlined,
            isDark ? const Color(0xFF2DD4BF) : const Color(0xFF0D9488),
            _deltaText(summary.lifeEvents, previous?.lifeEvents),
          ),
        ];
        final item = specs[index];
        return _Metric(item.$1, item.$2, item.$3, item.$4, delta: item.$5);
      },
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric(
    this.label,
    this.value,
    this.icon,
    this.color, {
    this.delta,
  });
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final String? delta;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: color.withValues(alpha: 0.1),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: color.withValues(alpha: 0.28), width: 0.8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.16),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: color, size: 18),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      value,
                      maxLines: 1,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: color,
                            fontFeatures: const [
                              FontFeature.tabularFigures(),
                            ],
                          ),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      if (delta != null) ...[
                        const SizedBox(width: 4),
                        Text(
                          delta!,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: delta!.startsWith('+')
                                ? color
                                : scheme.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Reflection extends StatelessWidget {
  const _Reflection(this.title, this.value);
  final String title;
  final String? value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 4),
            Text(value?.trim().isNotEmpty == true ? value! : tr('未填写')),
          ],
        ),
      );
}
