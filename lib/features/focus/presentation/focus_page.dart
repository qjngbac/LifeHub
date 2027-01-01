import 'dart:async';

import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/focus/application/focus_clock.dart';
import 'package:lifehub/features/focus/application/focus_controller.dart';
import 'package:lifehub/features/focus/application/focus_deadline_monitor.dart';
import 'package:lifehub/features/focus/application/white_noise_service.dart';
import 'package:lifehub/features/focus/data/focus_repository.dart';
import 'package:lifehub/shared/ui/keyboard_safe_form_dialog.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class FocusPage extends ConsumerStatefulWidget {
  const FocusPage({super.key});

  @override
  ConsumerState<FocusPage> createState() => _FocusPageState();
}

class _FocusPageState extends ConsumerState<FocusPage>
    with WidgetsBindingObserver {
  int selectedMinutes = 45;
  String selectedMode = FocusMode.countdown;
  String? selectedEntityType;
  String? selectedEntityId;
  String? selectedEntityTitle;
  bool _starting = false;
  Timer? _ticker;
  late final FocusRepository _repository;
  late final FocusController _controller;
  late final FocusDeadlineMonitor _deadlineMonitor;
  late Future<FocusSessionEntry?> _activeFuture;
  bool _checkingDue = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _repository = FocusRepository(ref.read(databaseProvider));
    _controller = FocusController(_repository);
    _deadlineMonitor = ref.read(focusDeadlineMonitorProvider);
    _activeFuture = _controller.load();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _reload();
    }
  }

  Future<void> _onTick() async {
    if (!mounted || _checkingDue) return;
    final current = _controller.session;
    // 就绪页或暂停态下不空转重绘
    if (current == null || current.status != FocusStatus.running) return;
    _checkingDue = true;
    try {
      final wasBreak = FocusNoteTag.isBreak(current);
      final completed = await _controller.tick(DateTime.now());
      if (!mounted) return;
      if (completed) {
        setState(() => _activeFuture = Future.value(null));
        ref.read(refreshProvider.notifier).state++;
        if (WhiteNoiseService.instance.currentSoundId != null) {
          await WhiteNoiseService.instance.pause();
        }
        if (mounted) {
          _showCompletionDialog(wasBreak: wasBreak);
        }
      } else {
        setState(() {});
      }
    } finally {
      _checkingDue = false;
    }
  }

  void _reload() {
    _refreshDeadline();
    if (!mounted) return;
    setState(() {
      _activeFuture = _controller.load();
    });
    ref.read(refreshProvider.notifier).state++;
  }

  void _refreshDeadline() => unawaited(_deadlineMonitor.refresh());

  Future<String?> _resolveEntityTitle(FocusSessionEntry session) async {
    final type = session.entityType;
    final id = session.entityId;
    if (type == null || id == null) return null;
    final db = ref.read(databaseProvider);
    if (type == 'TASK') {
      final row = await (db.select(db.tasks)..where((r) => r.id.equals(id)))
          .getSingleOrNull();
      return row == null ? null : tr('任务：{0}', [row.title]);
    }
    if (type == 'GOAL') {
      final row = await (db.select(db.goals)..where((r) => r.id.equals(id)))
          .getSingleOrNull();
      return row == null ? null : tr('目标：{0}', [row.name]);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(refreshProvider);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final pausedColor =
        isDark ? const Color(0xFFFB923C) : const Color(0xFFEA580C);
    final breakColor =
        isDark ? const Color(0xFF34D399) : const Color(0xFF059669);

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('专注与计时')),
        actions: [
          IconButton(
            tooltip: tr('刷新计时'),
            onPressed: _reload,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: FutureBuilder<FocusSessionEntry?>(
        future: _activeFuture,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            return _ready(_repository);
          }
          final session = snapshot.data!;
          final elapsed = FocusClock.elapsed(session, DateTime.now());
          final isStopwatch = session.mode == FocusMode.stopwatch;
          final isBreak = FocusNoteTag.isBreak(session);
          final remaining = Duration(minutes: session.plannedMinutes) - elapsed;
          final display = isStopwatch
              ? elapsed
              : (remaining.isNegative ? Duration.zero : remaining);
          final progress = isStopwatch
              ? ((elapsed.inSeconds % 60) / 60.0)
              : (session.plannedMinutes <= 0
                  ? 0.0
                  : (1.0 -
                          (remaining.inSeconds / (session.plannedMinutes * 60)))
                      .clamp(0.0, 1.0));
          final activeColor = session.status == FocusStatus.paused
              ? pausedColor
              : (isBreak ? breakColor : scheme.primary);

          return ListView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            children: [
              if (session.entityId != null)
                FutureBuilder<String?>(
                  future: _resolveEntityTitle(session),
                  builder: (context, entitySnap) {
                    final label = entitySnap.data;
                    if (label == null) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.secondaryContainer
                                .withValues(alpha: 0.65),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.link_rounded,
                                size: 14,
                                color: scheme.onSecondaryContainer,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    color: scheme.onSecondaryContainer,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              const SizedBox(height: 8),
              Center(
                child: SizedBox(
                  width: 220,
                  height: 220,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox(
                        width: 220,
                        height: 220,
                        child: CircularProgressIndicator(
                          value: progress,
                          strokeWidth: 8,
                          backgroundColor: scheme.surfaceContainerHighest,
                          valueColor: AlwaysStoppedAnimation<Color>(activeColor),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 22),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              session.status == FocusStatus.paused
                                  ? Icons.pause_circle_outline
                                  : isBreak
                                      ? Icons.coffee_outlined
                                      : (isStopwatch
                                          ? Icons.timer_outlined
                                          : Icons.hourglass_bottom_outlined),
                              size: 30,
                              color: activeColor,
                            ),
                            const SizedBox(height: 6),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                _duration(display),
                                textAlign: TextAlign.center,
                                style: theme.textTheme.headlineLarge?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: activeColor.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                session.status == FocusStatus.paused
                                    ? tr('已暂停')
                                    : isBreak
                                        ? tr('休息放松中')
                                        : (isStopwatch ? tr('正向计时中') : tr('专注进行中')),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: activeColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                isStopwatch
                    ? tr('正向计时·已经过 {0}', [_duration(elapsed)])
                    : isBreak
                        ? tr('小憩倒计时·已休息 {0} 分钟', [elapsed.inMinutes])
                        : tr('专注倒计时·已专注 {0} 分钟', [elapsed.inMinutes]),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 20),
              if (session.status == FocusStatus.paused)
                FilledButton.icon(
                  onPressed: () async {
                    await _controller.resume();
                    _reload();
                  },
                  icon: const Icon(Icons.play_arrow),
                  label: Text(tr('继续')),
                )
              else
                FilledButton.icon(
                  onPressed: () async {
                    await _controller.pause();
                    _reload();
                  },
                  icon: const Icon(Icons.pause),
                  label: Text(tr('暂停')),
                ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                icon: const Icon(Icons.fullscreen),
                label: Text(tr('全屏沉浸大时钟')),
                onPressed: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => FullscreenClockPage(
                        session: session,
                        repository: _repository,
                        controller: _controller,
                        onSessionChanged: _refreshDeadline,
                      ),
                    ),
                  );
                  _reload();
                },
              ),
              const SizedBox(height: 16),
              _WhiteNoiseCard(onStateChanged: () => setState(() {})),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => _finishSession(session, elapsed),
                child: Text(isBreak ? tr('结束休息') : tr('结束并保存')),
              ),
              TextButton(
                onPressed: () => _confirmDiscard(session),
                child: Text(
                  tr('放弃记录'),
                  style: TextStyle(color: scheme.error),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _finishSession(
    FocusSessionEntry session,
    Duration elapsed,
  ) async {
    final isBreak = FocusNoteTag.isBreak(session);
    if (!isBreak && elapsed.inMinutes == 0 && mounted) {
      final proceed = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text(tr('专注不足 1 分钟')),
              content: Text(tr('当前专注时长不足 1 分钟，结束保存将记为 0 分钟。确定结束吗？')),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: Text(tr('继续专注')),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(tr('仍要保存')),
                ),
              ],
            ),
          ) ??
          false;
      if (!proceed) return;
    }
    await _repository.finish(session.id);
    if (WhiteNoiseService.instance.currentSoundId != null) {
      await WhiteNoiseService.instance.stop();
    }
    _reload();
  }

  Future<void> _confirmDiscard(FocusSessionEntry session) async {
    final scheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            title: Text(tr('放弃本次计时？')),
            content: Text(tr('放弃后本次计时不会被计入统计与复盘。')),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(tr('继续计时')),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: scheme.error,
                  foregroundColor: scheme.onError,
                ),
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(tr('放弃记录')),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed) return;
    await _repository.discard(session.id);
    if (WhiteNoiseService.instance.currentSoundId != null) {
      await WhiteNoiseService.instance.stop();
    }
    _reload();
  }

  Widget _ready(FocusRepository repository) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final presets = <int>[
      25,
      45,
      60,
      if (!const {25, 45, 60}.contains(selectedMinutes)) selectedMinutes,
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      children: [
        FutureBuilder<
            ({
              int todayMinutes,
              int todaySessions,
              List<FocusSessionEntry> recentSessions,
            })>(
          future: repository.todayStats(),
          builder: (context, statsSnap) {
            final stats = statsSnap.data;
            if (stats == null || stats.todaySessions == 0) {
              return const SizedBox.shrink();
            }
            return Container(
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: scheme.outlineVariant.withValues(alpha: 0.45),
                  width: 0.8,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.local_fire_department_outlined,
                    size: 18,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr('今日已有效专注 {0} 分钟 · {1} 次', [stats.todayMinutes, stats.todaySessions]),
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        Center(
          child: Icon(
            Icons.self_improvement_outlined,
            size: 46,
            color: scheme.primary,
          ),
        ),
        const SizedBox(height: 14),
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(
              value: FocusMode.countdown,
              label: Text(tr('专注倒计时')),
            ),
            ButtonSegment(
              value: FocusMode.stopwatch,
              label: Text(tr('正向计时')),
            ),
          ],
          selected: {selectedMode},
          onSelectionChanged: (value) =>
              setState(() => selectedMode = value.single),
        ),
        const SizedBox(height: 18),
        Text(
          selectedMode == FocusMode.stopwatch ? tr('从 00:00 开始计时') : tr('选择计划时长'),
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 12),
        if (selectedMode == FocusMode.countdown) ...[
          Center(
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                for (final minutes in presets)
                  ChoiceChip(
                    showCheckmark: false,
                    label: Text(
                      tr('{0}分钟', [minutes]),
                      style: const TextStyle(
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    selected: selectedMinutes == minutes,
                    onSelected: (_) =>
                        setState(() => selectedMinutes = minutes),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _chooseCustomMinutes,
            icon: const Icon(Icons.tune),
            label: Text(tr('自定义专注时间')),
          ),
        ] else
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(
                color: scheme.outlineVariant.withValues(alpha: 0.45),
                width: 0.8,
              ),
            ),
            child: Padding(
              padding: EdgeInsets.all(12),
              child: Row(
                children: [
                  Icon(Icons.info_outline),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(tr('适合不确定结束时间的学习或工作，可暂停、继续并保存实际时长。')),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _chooseEntity,
          icon: const Icon(Icons.link),
          label: Text(
            selectedEntityTitle == null
                ? tr('关联任务或目标（可选）')
                : tr('已关联：{0}', [selectedEntityTitle]),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: _starting
              ? null
              : () async {
                  setState(() => _starting = true);
                  try {
                    await repository.start(
                      FocusDraft(
                        plannedMinutes: selectedMode == FocusMode.stopwatch
                            ? 0
                            : selectedMinutes,
                        mode: selectedMode,
                        entityType: selectedEntityType,
                        entityId: selectedEntityId,
                      ),
                    );
                    _reload();
                  } finally {
                    if (mounted) setState(() => _starting = false);
                  }
                },
          icon: const Icon(Icons.play_arrow),
          label: Text(selectedMode == FocusMode.stopwatch ? tr('开始计时') : tr('开始专注')),
        ),
        const SizedBox(height: 16),
        _WhiteNoiseCard(onStateChanged: () => setState(() {})),
        const SizedBox(height: 12),
        Text(
          tr('专注和计时状态保存在本机。切到后台或重新打开应用后仍可继续。'),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(color: scheme.outline),
        ),
      ],
    );
  }

  Future<void> _chooseCustomMinutes() async {
    final value = await showDialog<int>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CustomMinutesDialog(initialMinutes: selectedMinutes),
    );
    if (value != null && mounted) setState(() => selectedMinutes = value);
  }

  Future<void> _chooseEntity() async {
    final database = ref.read(databaseProvider);
    final tasks = await (database.select(database.tasks)
          ..where((row) =>
              row.deletedAt.isNull() &
              row.status.isNotIn(['DONE', 'CANCELED', 'ARCHIVED'])))
        .get();
    final goals = await (database.select(database.goals)
          ..where(
              (row) => row.deletedAt.isNull() & row.status.equals('ACTIVE')))
        .get();
    if (!mounted) return;
    final choice = await showModalBottomSheet<(String?, String?, String?)>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              leading: const Icon(Icons.link_off),
              title: Text(tr('不关联')),
              onTap: () => Navigator.pop(context, (null, null, null)),
            ),
            ...tasks.map(
              (task) => ListTile(
                leading: const Icon(Icons.check_circle_outline),
                title: Text(task.title),
                subtitle: Text(tr('任务')),
                onTap: () =>
                    Navigator.pop(context, ('TASK', task.id, task.title)),
              ),
            ),
            ...goals.map(
              (goal) => ListTile(
                leading: const Icon(Icons.flag_outlined),
                title: Text(goal.name),
                subtitle: Text(tr('目标')),
                onTap: () =>
                    Navigator.pop(context, ('GOAL', goal.id, goal.name)),
              ),
            ),
          ],
        ),
      ),
    );
    if (choice == null) return;
    setState(() {
      selectedEntityType = choice.$1;
      selectedEntityId = choice.$2;
      selectedEntityTitle = choice.$3;
    });
  }

  Future<void> _showCompletionDialog({required bool wasBreak}) async {
    if (!mounted) return;
    if (wasBreak) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('休息结束')),
          content: Text(tr('小憩时间到了，准备好开始新一轮专注了吗？')),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(tr('好的')),
            ),
          ],
        ),
      );
      return;
    }
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(tr('专注完成！')),
        content: Text(tr('已完成本次专注，已记入今日专注统计。要开始一段不计入专注时长的休息吗？')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('结束')),
          ),
          FilledButton.tonal(
            onPressed: () async {
              Navigator.pop(ctx);
              await _startBreak(5);
            },
            child: Text(tr('5 分钟小憩')),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await _startBreak(15);
            },
            child: Text(tr('15 分钟长休')),
          ),
        ],
      ),
    );
  }

  Future<void> _startBreak(int minutes) async {
    try {
      await _repository.start(
        FocusDraft(
          plannedMinutes: minutes,
          mode: FocusMode.countdown,
          note: FocusNoteTag.breakSession,
        ),
      );
      _reload();
    } catch (_) {}
  }
}

class _CustomMinutesDialog extends StatefulWidget {
  const _CustomMinutesDialog({required this.initialMinutes});
  final int initialMinutes;

  @override
  State<_CustomMinutesDialog> createState() => _CustomMinutesDialogState();
}

class _CustomMinutesDialogState extends State<_CustomMinutesDialog> {
  late final TextEditingController _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: '${widget.initialMinutes}');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final minutes = int.tryParse(_controller.text.trim());
    if (minutes == null || minutes < 1 || minutes > 1440) {
      setState(() => _error = tr('请输入 1 至 1440 之间的整数分钟'));
      return;
    }
    Navigator.pop(context, minutes);
  }

  @override
  Widget build(BuildContext context) {
    return KeyboardSafeFormDialog(
      title: Text(tr('自定义专注时间')),
      body: TextField(
        controller: _controller,
        autofocus: true,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: tr('分钟'),
          helperText: tr('1–1440 分钟'),
          errorText: _error,
        ),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('取消')),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(tr('确定')),
        ),
      ],
    );
  }
}

class _WhiteNoiseCard extends StatelessWidget {
  const _WhiteNoiseCard({required this.onStateChanged});
  final VoidCallback onStateChanged;

  @override
  Widget build(BuildContext context) {
    final service = WhiteNoiseService.instance;
    final currentId = service.currentSoundId;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final playingColor =
        isDark ? const Color(0xFF34D399) : const Color(0xFF059669);

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: scheme.outlineVariant.withValues(alpha: 0.45),
          width: 0.8,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.graphic_eq, size: 20),
                const SizedBox(width: 8),
                Text(
                  tr('背景白噪音'),
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const Spacer(),
                if (currentId != null)
                  Text(
                    service.isPlaying ? tr('播放中') : tr('已暂停'),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: service.isPlaying ? playingColor : scheme.outline,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  ChoiceChip(
                    showCheckmark: false,
                    label: Text(tr('无声')),
                    selected: currentId == null,
                    onSelected: (selected) async {
                      if (selected) {
                        await service.stop();
                        onStateChanged();
                      }
                    },
                  ),
                  const SizedBox(width: 8),
                  for (final item in WhiteNoiseService.available) ...[
                    ChoiceChip(
                      showCheckmark: false,
                      avatar: Icon(
                        item.id == 'rain'
                            ? Icons.water_drop_outlined
                            : item.id == 'campfire'
                                ? Icons.local_fire_department_outlined
                                : item.id == 'waves'
                                    ? Icons.waves_outlined
                                    : Icons.forest_outlined,
                        size: 16,
                      ),
                      label: Text(item.name),
                      selected: currentId == item.id,
                      onSelected: (selected) async {
                        if (selected) {
                          await service.play(item.id);
                        } else {
                          await service.stop();
                        }
                        onStateChanged();
                      },
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
            if (service.lastError != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  service.lastError!,
                  style: TextStyle(color: scheme.error),
                ),
              ),
            if (currentId != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(Icons.volume_down, size: 16, color: scheme.outline),
                  Expanded(
                    child: Slider(
                      value: service.volume,
                      min: 0.0,
                      max: 1.0,
                      onChanged: (v) async {
                        await service.setVolume(v);
                        onStateChanged();
                      },
                    ),
                  ),
                  Icon(Icons.volume_up, size: 16, color: scheme.outline),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class FullscreenClockPage extends StatefulWidget {
  const FullscreenClockPage({
    super.key,
    required this.session,
    required this.repository,
    required this.controller,
    this.onSessionChanged,
  });

  final FocusSessionEntry session;
  final FocusRepository repository;
  final FocusController controller;
  final VoidCallback? onSessionChanged;

  @override
  State<FullscreenClockPage> createState() => _FullscreenClockPageState();
}

class _FullscreenClockPageState extends State<FullscreenClockPage> {
  Timer? _ticker;
  late FocusSessionEntry _session;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _session = widget.session;
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
  }

  Future<void> _onTick() async {
    if (!mounted || _checking) return;
    _checking = true;
    try {
      if (_session.status == FocusStatus.running) {
        final completed = await widget.controller.tick(DateTime.now());
        if (completed) {
          widget.onSessionChanged?.call();
          if (WhiteNoiseService.instance.currentSoundId != null) {
            await WhiteNoiseService.instance.pause();
          }
          final finished = await widget.repository.find(_session.id);
          if (!mounted) return;
          if (finished != null) {
            setState(() => _session = finished);
          }
          return;
        }
      }
      final updated = await widget.repository.find(_session.id);
      if (!mounted) return;
      if (updated == null) {
        Navigator.pop(context);
        return;
      }
      setState(() => _session = updated);
    } finally {
      _checking = false;
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final elapsed = FocusClock.elapsed(_session, DateTime.now());
    final isStopwatch = _session.mode == FocusMode.stopwatch;
    final isFinished = _session.status == FocusStatus.finished;
    final remaining = Duration(minutes: _session.plannedMinutes) - elapsed;
    final display = isStopwatch
        ? elapsed
        : (remaining.isNegative ? Duration.zero : remaining);

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            Positioned(
              top: 16,
              left: 16,
              child: IconButton(
                tooltip: tr('退出全屏'),
                icon: const Icon(
                  Icons.fullscreen_exit,
                  color: Colors.white70,
                  size: 28,
                ),
                onPressed: () => Navigator.pop(context),
              ),
            ),
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        _duration(display),
                        style: const TextStyle(
                          fontSize: 80,
                          fontWeight: FontWeight.w200,
                          color: Colors.white,
                          letterSpacing: 2,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      isFinished
                          ? tr('计时已完成')
                          : isStopwatch
                              ? (_session.status == FocusStatus.paused
                                  ? tr('正向计时 · 已暂停')
                                  : tr('正向计时中'))
                              : (_session.status == FocusStatus.paused
                                  ? tr('已暂停')
                                  : (FocusNoteTag.isBreak(_session)
                                      ? tr('休息倒计时')
                                      : tr('专注倒计时'))),
                      style: const TextStyle(
                        fontSize: 16,
                        color: Colors.white60,
                      ),
                    ),
                    const SizedBox(height: 36),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (isFinished)
                          FilledButton.icon(
                            onPressed: () => Navigator.pop(context),
                            icon: const Icon(Icons.check),
                            label: Text(tr('返回')),
                          )
                        else if (_session.status == FocusStatus.paused)
                          IconButton.filled(
                            iconSize: 32,
                            icon: const Icon(Icons.play_arrow),
                            onPressed: () async {
                              final updated = await widget.controller.resume();
                              widget.onSessionChanged?.call();
                              if (mounted) setState(() => _session = updated);
                            },
                          )
                        else if (_session.status == FocusStatus.running)
                          IconButton.filledTonal(
                            iconSize: 32,
                            icon: const Icon(Icons.pause),
                            onPressed: () async {
                              final updated = await widget.controller.pause();
                              widget.onSessionChanged?.call();
                              if (mounted) setState(() => _session = updated);
                            },
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _duration(Duration value) {
  final hours = value.inHours;
  final minutes = value.inMinutes.remainder(60).toString().padLeft(2, '0');
  final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
}
