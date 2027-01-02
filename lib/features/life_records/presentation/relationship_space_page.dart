import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/core/time/date_keys.dart';
import 'package:lifehub/features/life_records/data/anniversary_repository.dart';
import 'package:lifehub/features/life_records/data/cycle_repository.dart';
import 'package:lifehub/features/life_records/data/life_event_repository.dart';
import 'package:lifehub/features/life_records/data/mood_repository.dart';
import 'package:lifehub/features/life_records/data/relationship_repository.dart';
import 'package:lifehub/features/life_records/domain/mood_catalog.dart';
import 'package:lifehub/features/life_records/presentation/life_month_calendar.dart';
import 'package:lifehub/features/life_records/presentation/life_record_dialogs.dart';
import 'package:lifehub/shared/ui/actionable_empty_state.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class RelationshipSpacePage extends ConsumerStatefulWidget {
  const RelationshipSpacePage({super.key});

  @override
  ConsumerState<RelationshipSpacePage> createState() =>
      _RelationshipSpacePageState();
}

class _RelationshipSpacePageState extends ConsumerState<RelationshipSpacePage> {
  String? selectedRelationshipId;
  bool _hasActiveProfile = false;
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime selectedDate = DateTime(
    DateTime.now().year,
    DateTime.now().month,
    DateTime.now().day,
  );
  int revision = 0;

  @override
  Widget build(BuildContext context) {
    ref.watch(refreshProvider);
    final database = ref.watch(databaseProvider);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final now = DateTime.now();
    final isCurrentMonth = month.year == now.year && month.month == now.month;

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('关系空间')),
        actions: [
          IconButton(
            tooltip: tr('回到今天'),
            icon: const Icon(Icons.today_outlined),
            onPressed: () {
              final today = DateTime.now();
              setState(() {
                month = DateTime(today.year, today.month);
                selectedDate = DateTime(today.year, today.month, today.day);
              });
            },
          ),
          IconButton(
            tooltip: tr('添加关系档案'),
            onPressed: () => _editProfile(database, null),
            icon: const Icon(Icons.person_add_alt_1_outlined),
          ),
        ],
      ),
      floatingActionButton: _hasActiveProfile
          ? FloatingActionButton.extended(
              onPressed: () => _chooseAdd(database),
              icon: const Icon(Icons.add),
              label: Text(tr('记录')),
            )
          : null,
      body: FutureBuilder<_RelationshipPageData>(
        key: ValueKey(
          '$selectedRelationshipId-${month.year}-${month.month}-$revision',
        ),
        future: _load(database),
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
                    Text(tr('加载失败：{0}', [snapshot.error]), textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton.tonal(
                      onPressed: _refresh,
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
          final data = snapshot.data!;
          _syncLoadedSelection(data);
          if (data.profiles.isEmpty) return _empty(database);
          final profile = data.profile!;
          final selectedKey = DateKeys.toLocalDateKey(selectedDate);
          final mood = data.moods[selectedKey];
          final events = data.events
              .where((value) => value.localDate == selectedKey)
              .toList();
          final cycles = data.cycles
              .where((value) =>
                  CycleRepository(database).containsDate(value, selectedDate))
              .toList();
          final anniversaries = data.anniversaries
              .where((value) => _occursOn(value, selectedDate))
              .toList();

          final roseAccent =
              isDark ? const Color(0xFFF472B6) : const Color(0xFFDB2777);
          final eventAccent =
              isDark ? const Color(0xFF93C5FD) : const Color(0xFF1D4ED8);
          final anniAccent =
              isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309);

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
            children: [
              if (data.profiles.length > 1) ...[
                SizedBox(
                  height: 36,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: data.profiles.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, idx) {
                      final p = data.profiles[idx];
                      final isSel = p.id == profile.id;
                      return ChoiceChip(
                        showCheckmark: false,
                        visualDensity: VisualDensity.compact,
                        selected: isSel,
                        label: Text(
                          p.nickname?.trim().isNotEmpty == true
                              ? '${p.name} · ${p.nickname!.trim()}'
                              : p.name,
                          style: const TextStyle(fontSize: 12),
                        ),
                        onSelected: (_) => setState(() {
                          selectedRelationshipId = p.id;
                          revision++;
                        }),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 8),
              ],
              _buildProfileCard(
                context,
                theme,
                colorScheme,
                isDark,
                roseAccent,
                database,
                profile,
                data.allCycles,
                now,
              ),
              const SizedBox(height: 10),
              _MonthSelectorBar(
                month: month,
                showReturnCurrentMonth: !isCurrentMonth,
                onReturnCurrentMonth: () {
                  final today = DateTime.now();
                  setState(() {
                    month = DateTime(today.year, today.month);
                    selectedDate = DateTime(today.year, today.month, today.day);
                  });
                },
                onPrevious: () => _setMonth(-1),
                onNext: () => _setMonth(1),
                onPickDate: _chooseDate,
              ),
              const SizedBox(height: 8),
              GestureDetector(
                behavior: HitTestBehavior.translucent,
                onHorizontalDragEnd: (details) {
                  final velocity = details.primaryVelocity ?? 0;
                  if (velocity < -120) {
                    _setMonth(1);
                  } else if (velocity > 120) {
                    _setMonth(-1);
                  }
                },
                child: Card(
                  elevation: 0,
                  margin: EdgeInsets.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: BorderSide(
                      color: colorScheme.outlineVariant.withValues(
                        alpha: isDark ? 0.45 : 0.6,
                      ),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 12),
                    child: LifeMonthCalendar(
                      month: month,
                      selectedDate: selectedDate,
                      showLegend: true,
                      onSelected: (value) => setState(() {
                        selectedDate = value;
                        if (value.year != month.year ||
                            value.month != month.month) {
                          month = DateTime(value.year, value.month);
                        }
                      }),
                      moodEmojis: {
                        for (final entry in data.moods.entries)
                          entry.key: MoodCatalog.emoji(entry.value.moodCode),
                      },
                      moodColors: {
                        for (final entry in data.moods.entries)
                          entry.key: MoodCatalog.color(entry.value.moodCode),
                      },
                      eventDates:
                          data.events.map((value) => value.localDate).toSet(),
                      cycleDates: data.cycleDateKeys,
                      anniversaryDates: data.anniversaryDateKeys,
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
                child: Row(
                  children: [
                    Icon(
                      Icons.event_note_outlined,
                      size: 18,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _selectedDayTitle(selectedDate, now),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              _buildMoodCard(
                context,
                theme,
                colorScheme,
                isDark,
                database,
                profile.id,
                mood,
              ),
              if (cycles.isNotEmpty)
                Card(
                  elevation: 0,
                  margin: const EdgeInsets.only(top: 8),
                  color: roseAccent.withValues(alpha: isDark ? 0.14 : 0.12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                      color: roseAccent.withValues(
                        alpha: isDark ? 0.36 : 0.42,
                      ),
                    ),
                  ),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 4,
                    ),
                    leading: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: roseAccent.withValues(
                          alpha: isDark ? 0.22 : 0.18,
                        ),
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.water_drop_outlined,
                        color: roseAccent,
                        size: 20,
                      ),
                    ),
                    title: Text(
                      tr('生理期记录'),
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(_cycleSubtitle(cycles.first)),
                    trailing: PopupMenuButton<String>(
                      onSelected: (action) async {
                        if (action == 'edit') {
                          await _editCycle(database, profile.id, cycles.first);
                        } else if (action == 'delete') {
                          await _deleteCycle(database, cycles.first);
                        }
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: 'edit',
                          child: Text(tr('编辑 / 补结束日')),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          child: Text(
                            tr('删除'),
                            style: TextStyle(color: colorScheme.error),
                          ),
                        ),
                      ],
                    ),
                    onTap: () => _editCycle(database, profile.id, cycles.first),
                  ),
                ),
              ...events.map(
                (value) => Card(
                  elevation: 0,
                  margin: const EdgeInsets.only(top: 8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                      color: colorScheme.outlineVariant.withValues(
                        alpha: isDark ? 0.45 : 0.6,
                      ),
                    ),
                  ),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 4,
                    ),
                    leading: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: eventAccent.withValues(
                          alpha: isDark ? 0.18 : 0.13,
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.auto_stories_outlined,
                        color: eventAccent,
                        size: 20,
                      ),
                    ),
                    title: Text(
                      value.title,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(_eventSubtitle(value)),
                    trailing: PopupMenuButton<String>(
                      onSelected: (action) {
                        if (action == 'edit') {
                          _editEvent(database, profile.id, value);
                        } else {
                          _deleteEvent(database, value);
                        }
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(value: 'edit', child: Text(tr('修改'))),
                        PopupMenuItem(
                          value: 'delete',
                          child: Text(
                            tr('删除'),
                            style: TextStyle(color: colorScheme.error),
                          ),
                        ),
                      ],
                    ),
                    onTap: () => _editEvent(database, profile.id, value),
                  ),
                ),
              ),
              ...anniversaries.map(
                (value) => Card(
                  elevation: 0,
                  margin: const EdgeInsets.only(top: 8),
                  color: anniAccent.withValues(alpha: isDark ? 0.12 : 0.10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                      color: anniAccent.withValues(
                        alpha: isDark ? 0.36 : 0.42,
                      ),
                    ),
                  ),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 4,
                    ),
                    leading: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: anniAccent.withValues(
                          alpha: isDark ? 0.22 : 0.18,
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.celebration_outlined,
                        color: anniAccent,
                        size: 20,
                      ),
                    ),
                    title: Text(
                      value.title,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(value.repeatYearly ? tr('每年重复纪念') : tr('重要日期记录')),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildProfileCard(
    BuildContext context,
    ThemeData theme,
    ColorScheme colorScheme,
    bool isDark,
    Color roseAccent,
    AppDatabase database,
    RelationshipProfileEntry profile,
    List<CycleRecordEntry> allCycles,
    DateTime now,
  ) {
    final careBanner = _cycleCareBanner(
      context,
      database,
      allCycles,
      roseAccent,
      isDark,
    );
    final birthdayText = profile.birthday == null
        ? null
        : _birthdayCountdownText(profile.birthday!, now);

    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: roseAccent.withValues(alpha: isDark ? 0.34 : 0.28),
        ),
      ),
      color: roseAccent.withValues(alpha: isDark ? 0.12 : 0.08),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: roseAccent.withValues(alpha: isDark ? 0.22 : 0.16),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: roseAccent.withValues(alpha: 0.4),
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Icon(Icons.favorite, color: roseAccent, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            profile.name,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          if (profile.nickname?.trim().isNotEmpty == true)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: colorScheme.surfaceContainerHighest
                                    .withValues(alpha: 0.8),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                profile.nickname!.trim(),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                        ],
                      ),
                      if (profile.startDate != null) ...[
                        const SizedBox(height: 6),
                        _companionshipWidget(
                          context,
                          profile.startDate!,
                          roseAccent,
                          isDark,
                        ),
                      ],
                      if (birthdayText != null) ...[
                        const SizedBox(height: 4),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 1),
                              child: Icon(
                                Icons.cake_outlined,
                                size: 14,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                birthdayText,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: tr('档案操作'),
                  onSelected: (action) {
                    if (action == 'edit') {
                      _editProfile(database, profile);
                    } else {
                      _archiveProfile(database, profile);
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(value: 'edit', child: Text(tr('修改档案'))),
                    PopupMenuItem(value: 'archive', child: Text(tr('归档档案'))),
                  ],
                ),
              ],
            ),
            if (careBanner != null) ...[
              const SizedBox(height: 10),
              careBanner,
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildMoodCard(
    BuildContext context,
    ThemeData theme,
    ColorScheme colorScheme,
    bool isDark,
    AppDatabase database,
    String relationshipId,
    MoodLogEntry? mood,
  ) {
    const quickCodes = [
      MoodCatalog.happy,
      MoodCatalog.calm,
      MoodCatalog.hopeful,
      MoodCatalog.tired,
      MoodCatalog.sad,
    ];
    final cardBg = mood == null
        ? colorScheme.surface
        : MoodCatalog.color(mood.moodCode).withValues(
            alpha: isDark ? 0.16 : 0.22,
          );
    final borderColor = mood == null
        ? colorScheme.outlineVariant.withValues(alpha: isDark ? 0.45 : 0.6)
        : MoodCatalog.color(mood.moodCode).withValues(
            alpha: isDark ? 0.45 : 0.65,
          );

    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: cardBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: borderColor),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  mood == null ? '😶' : MoodCatalog.emoji(mood.moodCode),
                  style: const TextStyle(fontSize: 28),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        mood == null
                            ? tr('对方心情（暂未记录）')
                            : tr('{0} · 强度 {1}/5', [MoodCatalog.label(mood.moodCode), mood.intensity]),
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (mood?.note?.trim().isNotEmpty == true) ...[
                        const SizedBox(height: 2),
                        Text(
                          mood!.note!.trim(),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: () => _recordMood(database, relationshipId, mood),
                  icon: Icon(
                    mood == null ? Icons.edit_note : Icons.edit,
                    size: 16,
                  ),
                  label: Text(
                    mood == null ? tr('写备注') : tr('修改'),
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                if (mood != null)
                  IconButton(
                    tooltip: tr('删除心情'),
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      Icons.delete_outline,
                      size: 18,
                      color: colorScheme.error,
                    ),
                    onPressed: () async {
                      final ok = await _confirm(tr('删除这条心情记录？'), tr('删除'));
                      if (!ok) return;
                      await MoodRepository(database).delete(mood.id);
                      _refresh();
                    },
                  ),
              ],
            ),
            if (mood == null) ...[
              const SizedBox(height: 8),
              Divider(
                height: 1,
                color: colorScheme.outlineVariant.withValues(alpha: 0.45),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  for (var i = 0; i < quickCodes.length; i++) ...[
                    if (i > 0) const SizedBox(width: 6),
                    Expanded(
                      child: Builder(
                        builder: (_) {
                          final opt = MoodCatalog.option(quickCodes[i]);
                          return InkWell(
                            key: ValueKey('rel-quick-mood-${opt.code}'),
                            borderRadius: BorderRadius.circular(12),
                            onTap: () =>
                                _quickSaveMood(database, relationshipId, opt),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                vertical: 6,
                                horizontal: 2,
                              ),
                              decoration: BoxDecoration(
                                color: opt.color.withValues(
                                  alpha: isDark ? 0.16 : 0.22,
                                ),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    opt.emoji,
                                    style: const TextStyle(fontSize: 20),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    opt.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _empty(AppDatabase database) => ActionableEmptyState(
        icon: Icons.favorite_outline,
        title: tr('还没有关系档案'),
        message: tr('先建立一个关系档案，再记录每天的心情、共同事件、生理周期与纪念日。'),
        actionLabel: tr('建立关系档案'),
        onAction: () => _editProfile(database, null),
      );

  void _syncLoadedSelection(_RelationshipPageData data) {
    final nextHasProfile = data.profiles.isNotEmpty && data.profile != null;
    final nextId = data.profile?.id;
    if (_hasActiveProfile != nextHasProfile || selectedRelationshipId != nextId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {
          _hasActiveProfile = nextHasProfile;
          selectedRelationshipId = nextId;
        });
      });
    }
  }

  Future<_RelationshipPageData> _load(AppDatabase database) async {
    final profiles = await RelationshipRepository(database).list();
    if (profiles.isEmpty) {
      return const _RelationshipPageData(profiles: []);
    }
    var profile = profiles.first;
    if (selectedRelationshipId != null) {
      profile = profiles
              .where((value) => value.id == selectedRelationshipId)
              .firstOrNull ??
          profiles.first;
    }
    final first = DateTime(month.year, month.month);
    // 覆盖 42 格日历网格的完整起止时间，让跨月溢出的前后月日期也能完整显示心情与事件
    final gridStart = first.subtract(Duration(days: first.weekday - 1));
    final gridEnd = gridStart.add(const Duration(days: 41));
    final cycleRepo = CycleRepository(database);
    final moods = await MoodRepository(database)
        .listRange(gridStart, gridEnd, relationshipId: profile.id);
    final events = await LifeEventRepository(database)
        .listRange(gridStart, gridEnd, relationshipId: profile.id);
    final cycles = await cycleRepo.forRange(profile.id, gridStart, gridEnd);
    final allCycles = await cycleRepo.listForRelationship(profile.id);
    final anniversaries =
        await AnniversaryRepository(database).list(relationshipId: profile.id);
    final cycleKeys = <int>{};
    for (var date = gridStart;
        !date.isAfter(gridEnd);
        date = date.add(const Duration(days: 1))) {
      if (cycles.any((value) => cycleRepo.containsDate(value, date))) {
        cycleKeys.add(DateKeys.toLocalDateKey(date));
      }
    }
    final annivKeys = <int>{};
    for (var date = gridStart;
        !date.isAfter(gridEnd);
        date = date.add(const Duration(days: 1))) {
      if (anniversaries.any((value) => _occursOn(value, date))) {
        annivKeys.add(DateKeys.toLocalDateKey(date));
      }
    }
    return _RelationshipPageData(
      profiles: profiles,
      profile: profile,
      moods: {for (final value in moods) value.localDate: value},
      events: events,
      cycles: cycles,
      allCycles: allCycles,
      anniversaries: anniversaries,
      cycleDateKeys: cycleKeys,
      anniversaryDateKeys: annivKeys,
    );
  }

  Future<void> _chooseAdd(AppDatabase database) async {
    final relationshipId = selectedRelationshipId;
    if (relationshipId == null) return;
    final choice = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Text(tr('记录 {0}月{1}日', [selectedDate.month, selectedDate.day])),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _AddTile(
              icon: Icons.emoji_emotions_outlined,
              title: tr('心情'),
              value: 'mood',
            ),
            _AddTile(
              icon: Icons.auto_stories_outlined,
              title: tr('共同事件'),
              value: 'event',
            ),
            _AddTile(
              icon: Icons.water_drop_outlined,
              title: tr('生理期日期'),
              value: 'cycle',
            ),
            _AddTile(
              icon: Icons.celebration_outlined,
              title: tr('纪念日'),
              value: 'anniversary',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('取消')),
          ),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'mood':
        await _recordMood(
          database,
          relationshipId,
          await MoodRepository(database).forDate(
            selectedDate,
            relationshipId: relationshipId,
          ),
        );
      case 'event':
        await _editEvent(database, relationshipId, null);
      case 'cycle':
        final draft = await showCycleDialog(
          context,
          relationshipId: relationshipId,
          selectedDate: selectedDate,
        );
        if (draft != null) await CycleRepository(database).create(draft);
      case 'anniversary':
        final draft = await showAnniversaryDialog(
          context,
          relationshipId: relationshipId,
          initialDate: selectedDate,
        );
        if (draft != null) await AnniversaryRepository(database).create(draft);
    }
    _refresh();
  }

  Future<void> _recordMood(
    AppDatabase database,
    String relationshipId,
    MoodLogEntry? current,
  ) async {
    final draft = await showMoodRecordDialog(
      context,
      date: selectedDate,
      relationshipId: relationshipId,
      current: current,
    );
    if (draft != null) await MoodRepository(database).save(draft);
    _refresh();
  }

  Future<void> _quickSaveMood(
    AppDatabase database,
    String relationshipId,
    MoodOption option,
  ) async {
    await MoodRepository(database).save(
      MoodDraft(
        date: selectedDate,
        moodCode: option.code,
        intensity: 3,
        relationshipId: relationshipId,
      ),
    );
    _refresh();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(tr('已记录对方心情为 {0} {1}', [option.emoji, option.label])),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _editEvent(
    AppDatabase database,
    String relationshipId,
    LifeEventEntry? current,
  ) async {
    final draft = await showLifeEventDialog(
      context,
      date: selectedDate,
      relationshipId: relationshipId,
      current: current,
    );
    if (draft == null) return;
    final repository = LifeEventRepository(database);
    current == null
        ? await repository.create(draft)
        : await repository.update(current.id, draft);
    _refresh();
  }

  Future<void> _editCycle(
    AppDatabase database,
    String relationshipId,
    CycleRecordEntry current,
  ) async {
    final draft = await showCycleDialog(
      context,
      relationshipId: relationshipId,
      selectedDate: selectedDate,
      current: current,
    );
    if (draft == null) return;
    await CycleRepository(database).update(current.id, draft);
    _refresh();
  }

  Future<void> _editProfile(
    AppDatabase database,
    RelationshipProfileEntry? current,
  ) async {
    final draft = await showRelationshipDialog(context, current: current);
    if (draft == null) return;
    final repository = RelationshipRepository(database);
    final saved = current == null
        ? await repository.create(draft)
        : await repository.update(current.id, draft);
    selectedRelationshipId = saved.id;
    _refresh();
  }

  Future<void> _archiveProfile(
    AppDatabase database,
    RelationshipProfileEntry value,
  ) async {
    final confirmed = await _confirm(tr('归档“{0}”的关系档案？', [value.name]), tr('归档'));
    if (!confirmed) return;
    await RelationshipRepository(database).archive(value.id);
    selectedRelationshipId = null;
    _refresh();
  }

  Future<void> _deleteEvent(AppDatabase database, LifeEventEntry value) async {
    if (!await _confirm(tr('删除“{0}”？', [value.title]), tr('删除'))) return;
    await LifeEventRepository(database).delete(value.id);
    _refresh();
  }

  Future<void> _deleteCycle(
    AppDatabase database,
    CycleRecordEntry value,
  ) async {
    if (!await _confirm(tr('删除这段生理期记录？'), tr('删除'))) return;
    await CycleRepository(database).delete(value.id);
    _refresh();
  }

  Future<bool> _confirm(String title, String action) async {
    final isDelete = action == '删除' || action == tr('删除');
    final errorColor = Theme.of(context).colorScheme.error;
    final onErrorColor = Theme.of(context).colorScheme.onError;
    return await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            title: Text(title),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr('取消')),
              ),
              FilledButton(
                style: isDelete
                    ? FilledButton.styleFrom(
                        backgroundColor: errorColor,
                        foregroundColor: onErrorColor,
                      )
                    : null,
                onPressed: () => Navigator.pop(context, true),
                child: Text(action),
              ),
            ],
          ),
        ) ??
        false;
  }

  void _setMonth(int offset) => setState(() {
        month = DateTime(month.year, month.month + offset);
        selectedDate = DateTime(month.year, month.month, 1);
      });

  Future<void> _chooseDate() async {
    final value = await showDatePicker(
      context: context,
      initialDate: selectedDate,
      firstDate: DateTime(1900),
      lastDate: DateTime(2200),
      barrierDismissible: false,
    );
    if (value != null) {
      setState(() {
        selectedDate = value;
        month = DateTime(value.year, value.month);
      });
    }
  }

  void _refresh() {
    if (mounted) setState(() => revision++);
  }
}

class _RelationshipPageData {
  const _RelationshipPageData({
    required this.profiles,
    this.profile,
    this.moods = const {},
    this.events = const [],
    this.cycles = const [],
    this.allCycles = const [],
    this.anniversaries = const [],
    this.cycleDateKeys = const {},
    this.anniversaryDateKeys = const {},
  });

  final List<RelationshipProfileEntry> profiles;
  final RelationshipProfileEntry? profile;
  final Map<int, MoodLogEntry> moods;
  final List<LifeEventEntry> events;
  final List<CycleRecordEntry> cycles;
  final List<CycleRecordEntry> allCycles;
  final List<AnniversaryEntry> anniversaries;
  final Set<int> cycleDateKeys;
  final Set<int> anniversaryDateKeys;
}

class _MonthSelectorBar extends StatelessWidget {
  const _MonthSelectorBar({
    required this.month,
    required this.showReturnCurrentMonth,
    required this.onReturnCurrentMonth,
    required this.onPrevious,
    required this.onNext,
    required this.onPickDate,
  });

  final DateTime month;
  final bool showReturnCurrentMonth;
  final VoidCallback onReturnCurrentMonth;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onPickDate;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Row(
        children: [
          IconButton(
            tooltip: tr('上个月'),
            visualDensity: VisualDensity.compact,
            onPressed: onPrevious,
            icon: const Icon(Icons.chevron_left),
          ),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  TextButton(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: onPickDate,
                    child: Text(
                      tr('{0}年{1}月', [month.year, month.month]),
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ),
                  if (showReturnCurrentMonth) ...[
                    const SizedBox(width: 6),
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      labelPadding: const EdgeInsets.symmetric(horizontal: 8),
                      label: Text(tr('回本月'), style: TextStyle(fontSize: 11)),
                      onPressed: onReturnCurrentMonth,
                    ),
                  ],
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: tr('下个月'),
            visualDensity: VisualDensity.compact,
            onPressed: onNext,
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    );
  }
}

class _AddTile extends StatelessWidget {
  const _AddTile({
    required this.icon,
    required this.title,
    required this.value,
  });

  final IconData icon;
  final String title;
  final String value;

  @override
  Widget build(BuildContext context) => ListTile(
        leading: CircleAvatar(child: Icon(icon)),
        title: Text(title),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.pop(context, value),
      );
}

String _selectedDayTitle(DateTime date, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final yesterday = today.subtract(const Duration(days: 1));
  final weekDays = [tr('周一'), tr('周二'), tr('周三'), tr('周四'), tr('周五'), tr('周六'), tr('周日')];
  final suffix = date == today
      ? tr(' · 今天')
      : (date == yesterday ? tr(' · 昨天') : ' · ${weekDays[date.weekday - 1]}');
  return tr('{0}月{1}日{2} · 共同记录', [date.month, date.day, suffix]);
}

String _eventSubtitle(LifeEventEntry value) {
  final parts = <String>[];
  if (value.timeMinutes != null) {
    parts.add(
      '${(value.timeMinutes! ~/ 60).toString().padLeft(2, '0')}:'
      '${(value.timeMinutes! % 60).toString().padLeft(2, '0')}',
    );
  }
  if (value.note?.trim().isNotEmpty == true) parts.add(value.note!.trim());
  return parts.isEmpty ? tr('共同事件') : parts.join(' · ');
}

String _cycleSubtitle(CycleRecordEntry cycle) {
  final start = DateKeys.fromLocalDateKey(cycle.startDate);
  final startLabel = '${start.month}/${start.day}';
  if (cycle.endDate == null) {
    return tr('{0} 起 · 进行中（可点按补录结束日）', [startLabel]);
  }
  final end = DateKeys.fromLocalDateKey(cycle.endDate!);
  final endLabel = '${end.month}/${end.day}';
  final note = cycle.note?.trim().isNotEmpty == true ? ' · ${cycle.note!.trim()}' : '';
  return '$startLabel – $endLabel$note';
}

String _birthdayCountdownText(int birthdayKey, DateTime now) {
  final source = DateKeys.fromLocalDateKey(birthdayKey);
  final today = DateTime(now.year, now.month, now.day);
  final dayThisYear =
      source.day.clamp(1, DateTime(today.year, source.month + 1, 0).day);
  var next = DateTime(today.year, source.month, dayThisYear);
  if (next.isBefore(today)) {
    final dayNextYear =
        source.day.clamp(1, DateTime(today.year + 1, source.month + 1, 0).day);
    next = DateTime(today.year + 1, source.month, dayNextYear);
  }
  final diff = next.difference(today).inDays;
  final dateText = tr('{0}月{1}日', [source.month, source.day]);
  if (diff == 0) return tr('生日 {0} · 就是今天', [dateText]);
  return tr('生日 {0} · 还有 {1} 天', [dateText, diff]);
}

int _daysTogether(int startKey) {
  final start = DateKeys.fromLocalDateKey(startKey);
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  return today.difference(start).inDays + 1;
}

bool _occursOn(AnniversaryEntry value, DateTime date) =>
    AnniversaryRepository.occursOn(value, date);

Widget _companionshipWidget(
  BuildContext context,
  int startDateKey,
  Color roseAccent,
  bool isDark,
) {
  final days = _daysTogether(startDateKey);
  const milestones = [
    100,
    200,
    365,
    500,
    520,
    1000,
    1314,
    1500,
    2000,
    2500,
    3000,
    5000,
    10000,
  ];
  int? nextMilestone;
  for (final m in milestones) {
    if (m > days) {
      nextMilestone = m;
      break;
    }
  }
  return Wrap(
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 8,
    runSpacing: 4,
    children: [
      Text(
        tr('已经相伴 {0} 天', [days]),
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
      ),
      if (nextMilestone != null)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: roseAccent.withValues(alpha: isDark ? 0.22 : 0.15),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            tr('距 {0} 天还有 {1} 天', [nextMilestone, nextMilestone - days]),
            style: TextStyle(
              fontSize: 11,
              color: roseAccent,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
    ],
  );
}

Widget? _cycleCareBanner(
  BuildContext context,
  AppDatabase database,
  List<CycleRecordEntry> cycles,
  Color roseAccent,
  bool isDark,
) {
  if (cycles.isEmpty) return null;
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final repo = CycleRepository(database);
  final inCycle = cycles.any((c) => repo.containsDate(c, today));
  if (inCycle) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: roseAccent.withValues(alpha: isDark ? 0.20 : 0.14),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(Icons.water_drop, size: 16, color: roseAccent),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              tr('当前处于生理周期关怀期，请多给予温暖与陪伴'),
              style: TextStyle(
                fontSize: 12,
                color: roseAccent,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  final sorted = [...cycles]
    ..sort((a, b) => b.startDate.compareTo(a.startDate));
  final latest = sorted.first;
  final latestStart = DateKeys.fromLocalDateKey(latest.startDate);
  final estimatedNext = latestStart.add(const Duration(days: 28));
  if (estimatedNext.isAfter(today)) {
    final diff = estimatedNext.difference(today).inDays;
    if (diff <= 7) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: roseAccent.withValues(alpha: isDark ? 0.16 : 0.12),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Icon(Icons.favorite, size: 16, color: roseAccent),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                tr('预计生理期约 {0} 天后到来，多准备温水、避免受凉哦', [diff]),
                style: TextStyle(
                  fontSize: 12,
                  color: roseAccent,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      );
    }
  }
  return null;
}
