import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/core/time/date_keys.dart';
import 'package:lifehub/features/life_records/data/anniversary_repository.dart';
import 'package:lifehub/features/life_records/data/life_event_repository.dart';
import 'package:lifehub/features/life_records/data/mood_repository.dart';
import 'package:lifehub/features/life_records/domain/mood_catalog.dart';
import 'package:lifehub/features/life_records/presentation/life_month_calendar.dart';
import 'package:lifehub/features/life_records/presentation/life_record_dialogs.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class MoodCalendarPage extends ConsumerStatefulWidget {
  const MoodCalendarPage({super.key});

  @override
  ConsumerState<MoodCalendarPage> createState() => _MoodCalendarPageState();
}

class _MoodCalendarPageState extends ConsumerState<MoodCalendarPage> {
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
        title: Text(tr('心情日历')),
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
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _chooseAdd(database),
        icon: const Icon(Icons.add),
        label: Text(tr('记录')),
      ),
      body: FutureBuilder<_MoodCalendarData>(
        key: ValueKey('${month.year}-${month.month}-$revision'),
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
          final selectedKey = DateKeys.toLocalDateKey(selectedDate);
          final mood = data.moods[selectedKey];
          final events = data.events
              .where((value) => value.localDate == selectedKey)
              .toList();
          final anniversaries = data.anniversaries
              .where((value) => _occursOn(value, selectedDate))
              .toList();
          final monthMoods = data.moods.values.where((m) {
            final d = DateKeys.fromLocalDateKey(m.localDate);
            return d.year == month.year && d.month == month.month;
          }).toList();

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
            children: [
              _MonthHeader(
                month: month,
                showReturnCurrentMonth: !isCurrentMonth,
                onReturnCurrentMonth: () {
                  final today = DateTime.now();
                  setState(() {
                    month = DateTime(today.year, today.month);
                    selectedDate = DateTime(today.year, today.month, today.day);
                  });
                },
                previous: () => _setMonth(-1),
                next: () => _setMonth(1),
                choose: _chooseMonth,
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
                        if (value.month != month.month ||
                            value.year != month.year) {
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
                      anniversaryDates: data.anniversaryDateKeys,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              _buildMonthlyMoodInsightCard(
                context,
                theme,
                colorScheme,
                isDark,
                monthMoods,
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _selectedDayTitle(selectedDate, now),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: () => _editEvent(database, null),
                    icon: const Icon(Icons.add_task_outlined, size: 16),
                    label: Text(tr('记事件'), style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (mood == null)
                _buildQuickMoodCard(
                  context,
                  theme,
                  colorScheme,
                  isDark,
                  database,
                  selectedKey == DateKeys.toLocalDateKey(now),
                )
              else
                _buildRecordedMoodCard(
                  context,
                  theme,
                  colorScheme,
                  isDark,
                  database,
                  mood,
                ),
              if (events.isNotEmpty) ...[
                _SectionTitle(title: tr('当天事件')),
                ...events.map((value) {
                  final eventAccent = isDark
                      ? const Color(0xFF93C5FD)
                      : const Color(0xFF1D4ED8);
                  return Card(
                    elevation: 0,
                    margin: const EdgeInsets.only(bottom: 8),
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
                        onSelected: (action) =>
                            _eventAction(database, value, action),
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
                      onTap: () => _editEvent(database, value),
                    ),
                  );
                }),
              ],
              if (anniversaries.isNotEmpty) ...[
                _SectionTitle(title: tr('纪念日')),
                ...anniversaries.map((value) {
                  final anniAccent = isDark
                      ? const Color(0xFFFBBF24)
                      : const Color(0xFFB45309);
                  return Card(
                    elevation: 0,
                    margin: const EdgeInsets.only(bottom: 8),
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
                            alpha: isDark ? 0.18 : 0.14,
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
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(value.repeatYearly ? tr('每年重复') : tr('仅此一次')),
                    ),
                  );
                }),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _buildMonthlyMoodInsightCard(
    BuildContext context,
    ThemeData theme,
    ColorScheme colorScheme,
    bool isDark,
    List<MoodLogEntry> monthMoods,
  ) {
    final freq = <String, int>{};
    for (final m in monthMoods) {
      freq[m.moodCode] = (freq[m.moodCode] ?? 0) + 1;
    }
    final sortedEntries = freq.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(
            alpha: isDark ? 0.45 : 0.55,
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.insights_rounded, size: 18, color: colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _monthSummaryText(monthMoods, sortedEntries),
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
            if (monthMoods.isNotEmpty) ...[
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: Row(
                  children: [
                    for (final entry in sortedEntries)
                      Expanded(
                        flex: entry.value,
                        child: Container(
                          height: 7,
                          color: MoodCatalog.color(entry.key).withValues(
                            alpha: isDark ? 0.78 : 0.92,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final entry in sortedEntries.take(4))
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: MoodCatalog.color(entry.key).withValues(
                          alpha: isDark ? 0.22 : 0.28,
                        ),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        tr('{0} {1} {2}天', [MoodCatalog.emoji(entry.key), MoodCatalog.label(entry.key), entry.value]),
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildQuickMoodCard(
    BuildContext context,
    ThemeData theme,
    ColorScheme colorScheme,
    bool isDark,
    AppDatabase database,
    bool isToday,
  ) {
    final quickOptions = <MoodOption>[
      MoodOption(
        code: MoodCatalog.happy,
        label: tr('开心'),
        emoji: '😊',
        color: Color(0xFFFFD166),
      ),
      MoodOption(
        code: MoodCatalog.calm,
        label: tr('平静'),
        emoji: '😌',
        color: Color(0xFFA8DADC),
      ),
      MoodOption(
        code: MoodCatalog.tired,
        label: tr('疲惫'),
        emoji: '😫',
        color: Color(0xFFB8C0D9),
      ),
      MoodOption(
        code: MoodCatalog.low,
        label: tr('低落'),
        emoji: '😔',
        color: Color(0xFFB8B8D1),
      ),
      MoodOption(
        code: MoodCatalog.irritated,
        label: tr('烦躁'),
        emoji: '😣',
        color: Color(0xFFF4A6A6),
      ),
    ];

    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(
            alpha: isDark ? 0.45 : 0.6,
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    isToday ? tr('今日心情极速速记') : tr('当天心情极速速记'),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: () => _recordMood(database, null),
                  child: Text(tr('详细记录'), style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                for (var i = 0; i < quickOptions.length; i++) ...[
                  if (i > 0) const SizedBox(width: 6),
                  Expanded(
                    child: InkWell(
                      key: ValueKey('quick-mood-${quickOptions[i].code}'),
                      borderRadius: BorderRadius.circular(14),
                      onTap: () async {
                        try {
                          await MoodRepository(database).save(
                            MoodDraft(
                              date: selectedDate,
                              moodCode: quickOptions[i].code,
                              intensity: 3,
                            ),
                          );
                          _refresh();
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                tr('已记录为 {0} {1}，点击可修改', [quickOptions[i].emoji, quickOptions[i].label]),
                              ),
                              duration: const Duration(seconds: 2),
                            ),
                          );
                        } catch (e) {
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(tr('记录失败：{0}', [e]))),
                          );
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          vertical: 8,
                          horizontal: 2,
                        ),
                        decoration: BoxDecoration(
                          color: quickOptions[i].color.withValues(
                            alpha: isDark ? 0.16 : 0.24,
                          ),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: quickOptions[i].color.withValues(
                              alpha: isDark ? 0.34 : 0.5,
                            ),
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              quickOptions[i].emoji,
                              style: const TextStyle(fontSize: 22),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              quickOptions[i].label,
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
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecordedMoodCard(
    BuildContext context,
    ThemeData theme,
    ColorScheme colorScheme,
    bool isDark,
    AppDatabase database,
    MoodLogEntry mood,
  ) {
    final moodAccent = MoodCatalog.color(mood.moodCode);
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: moodAccent.withValues(alpha: isDark ? 0.16 : 0.22),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: moodAccent.withValues(alpha: isDark ? 0.45 : 0.65),
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => _recordMood(database, mood),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: moodAccent.withValues(alpha: isDark ? 0.28 : 0.42),
                  borderRadius: BorderRadius.circular(14),
                ),
                alignment: Alignment.center,
                child: Text(
                  MoodCatalog.emoji(mood.moodCode),
                  style: const TextStyle(fontSize: 26),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('{0} · 强度 {1}/5', [MoodCatalog.label(mood.moodCode), mood.intensity]),
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        for (var level = 1; level <= 5; level++)
                          Container(
                            width: 14,
                            height: 5,
                            margin: const EdgeInsets.only(right: 3),
                            decoration: BoxDecoration(
                              color: level <= mood.intensity
                                  ? colorScheme.primary
                                  : colorScheme.outlineVariant.withValues(
                                      alpha: 0.5,
                                    ),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                      ],
                    ),
                    if (mood.note?.trim().isNotEmpty == true) ...[
                      const SizedBox(height: 6),
                      Text(
                        mood.note!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                tooltip: tr('编辑心情'),
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.edit_outlined, size: 18, color: colorScheme.primary),
                onPressed: () => _recordMood(database, mood),
              ),
              IconButton(
                tooltip: tr('删除心情'),
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.delete_outline, size: 18, color: colorScheme.error),
                onPressed: () async {
                  final confirmed = await _confirmDelete(
                    tr('删除{0}月{1}日的心情记录？', [selectedDate.month, selectedDate.day]),
                  );
                  if (!confirmed) return;
                  await MoodRepository(database).delete(mood.id);
                  _refresh();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _selectedDayTitle(DateTime date, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final weekDays = [tr('周一'), tr('周二'), tr('周三'), tr('周四'), tr('周五'), tr('周六'), tr('周日')];
    final suffix = date == today
        ? tr(' · 今天')
        : (date == yesterday ? tr(' · 昨天') : ' · ${weekDays[date.weekday - 1]}');
    return tr('{0}月{1}日{2}', [date.month, date.day, suffix]);
  }

  String _monthSummaryText(
    List<MoodLogEntry> monthMoods,
    List<MapEntry<String, int>> sortedEntries,
  ) {
    if (monthMoods.isEmpty) return tr('本月还没有记录心情，点选日期或下方表情即可开始');
    final top = sortedEntries.first;
    return tr('本月已记录 {0} 天 · 最常感受：{1} {2} ({3}次)', [monthMoods.length, MoodCatalog.emoji(top.key), MoodCatalog.label(top.key), top.value]);
  }

  Future<_MoodCalendarData> _load(AppDatabase database) async {
    final first = DateTime(month.year, month.month);
    // 覆盖 42 格日历网格的完整起止时间，让跨月溢出的非本月日期也能完整显示心情、事件与纪念日
    final gridStart = first.subtract(Duration(days: first.weekday - 1));
    final gridEnd = gridStart.add(const Duration(days: 41));
    final moods = await MoodRepository(database).listRange(gridStart, gridEnd);
    final events = await LifeEventRepository(database).listRange(gridStart, gridEnd);
    final anniversaries = await AnniversaryRepository(database).list();
    final annivKeys = <int>{};
    for (var date = gridStart;
        !date.isAfter(gridEnd);
        date = date.add(const Duration(days: 1))) {
      if (anniversaries.any((value) => _occursOn(value, date))) {
        annivKeys.add(DateKeys.toLocalDateKey(date));
      }
    }
    return _MoodCalendarData(
      moods: {for (final value in moods) value.localDate: value},
      events: events,
      anniversaries: anniversaries,
      anniversaryDateKeys: annivKeys,
    );
  }

  Future<void> _chooseAdd(AppDatabase database) async {
    final choice = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Text(tr('记录 {0}月{1}日', [selectedDate.month, selectedDate.day])),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const CircleAvatar(child: Text('😊')),
              title: Text(tr('心情')),
              subtitle: Text(tr('每天记录一个主要心情')),
              onTap: () => Navigator.pop(context, 'mood'),
            ),
            ListTile(
              leading: const CircleAvatar(
                child: Icon(Icons.auto_stories_outlined),
              ),
              title: Text(tr('当天事件')),
              subtitle: Text(tr('记录已经发生的生活片段')),
              onTap: () => Navigator.pop(context, 'event'),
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
    if (choice == 'mood') {
      await _recordMood(
        database,
        await MoodRepository(database).forDate(selectedDate),
      );
    } else {
      await _editEvent(database, null);
    }
  }

  Future<void> _recordMood(AppDatabase database, MoodLogEntry? current) async {
    final draft = await showMoodRecordDialog(
      context,
      date: selectedDate,
      current: current,
    );
    if (draft == null) return;
    await MoodRepository(database).save(draft);
    _refresh();
  }

  Future<void> _editEvent(
    AppDatabase database,
    LifeEventEntry? current,
  ) async {
    final draft = await showLifeEventDialog(
      context,
      date: selectedDate,
      current: current,
    );
    if (draft == null) return;
    final repository = LifeEventRepository(database);
    if (current == null) {
      await repository.create(draft);
    } else {
      await repository.update(current.id, draft);
    }
    _refresh();
  }

  Future<void> _eventAction(
    AppDatabase database,
    LifeEventEntry value,
    String action,
  ) async {
    if (action == 'edit') return _editEvent(database, value);
    final confirmed = await _confirmDelete(tr('删除“{0}”？', [value.title]));
    if (!confirmed) return;
    await LifeEventRepository(database).delete(value.id);
    _refresh();
  }

  Future<bool> _confirmDelete(String title) async {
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
                style: FilledButton.styleFrom(
                  backgroundColor: errorColor,
                  foregroundColor: onErrorColor,
                ),
                onPressed: () => Navigator.pop(context, true),
                child: Text(tr('删除')),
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

  Future<void> _chooseMonth() async {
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

class _MoodCalendarData {
  const _MoodCalendarData({
    required this.moods,
    required this.events,
    required this.anniversaries,
    required this.anniversaryDateKeys,
  });

  final Map<int, MoodLogEntry> moods;
  final List<LifeEventEntry> events;
  final List<AnniversaryEntry> anniversaries;
  final Set<int> anniversaryDateKeys;
}

class _MonthHeader extends StatelessWidget {
  const _MonthHeader({
    required this.month,
    required this.previous,
    required this.next,
    required this.choose,
    required this.showReturnCurrentMonth,
    required this.onReturnCurrentMonth,
  });

  final DateTime month;
  final VoidCallback previous;
  final VoidCallback next;
  final VoidCallback choose;
  final bool showReturnCurrentMonth;
  final VoidCallback onReturnCurrentMonth;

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
            onPressed: previous,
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
                    onPressed: choose,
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
            onPressed: next,
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
        child: Text(
          title,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
        ),
      );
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
  return parts.isEmpty ? tr('当天记录') : parts.join(' · ');
}

bool _occursOn(AnniversaryEntry value, DateTime date) =>
    AnniversaryRepository.occursOn(value, date);
