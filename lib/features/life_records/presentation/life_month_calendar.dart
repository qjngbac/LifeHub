import 'package:flutter/material.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class LifeMonthCalendar extends StatelessWidget {
  const LifeMonthCalendar({
    super.key,
    required this.month,
    required this.selectedDate,
    required this.onSelected,
    this.moodEmojis = const {},
    this.moodColors = const {},
    this.eventDates = const {},
    this.cycleDates = const {},
    this.anniversaryDates = const {},
    this.showLegend = false,
  });

  final DateTime month;
  final DateTime selectedDate;
  final ValueChanged<DateTime> onSelected;
  final Map<int, String> moodEmojis;
  final Map<int, Color> moodColors;
  final Set<int> eventDates;
  final Set<int> cycleDates;
  final Set<int> anniversaryDates;
  final bool showLegend;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final textScale =
        MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.5);
    final cellHeight = (64.0 * textScale).clamp(64.0, 92.0);
    final first = DateTime(month.year, month.month);
    final gridStart = first.subtract(Duration(days: first.weekday - 1));
    final today = DateTime.now();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      [tr('一'), tr('二'), tr('三'), tr('四'), tr('五'), tr('六'), tr('日')][i],
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: i >= 5
                            ? colorScheme.primary.withValues(
                                alpha: isDark ? 0.85 : 0.78,
                              )
                            : colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final cellWidth = constraints.maxWidth / 7;
            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: 42,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7,
                childAspectRatio: cellWidth / cellHeight,
              ),
              itemBuilder: (context, index) {
                final date = gridStart.add(Duration(days: index));
                final key = _key(date);
                final inMonth =
                    date.month == month.month && date.year == month.year;
                final selected = _sameDay(date, selectedDate);
                final isToday = _sameDay(date, today);
                final emoji = moodEmojis[key];
                final moodColor = moodColors[key];

                Color bgColor = Colors.transparent;
                if (selected) {
                  bgColor = colorScheme.primaryContainer.withValues(
                    alpha: isDark ? 0.72 : 0.92,
                  );
                } else if (isToday) {
                  bgColor = colorScheme.secondaryContainer.withValues(
                    alpha: isDark ? 0.45 : 0.55,
                  );
                } else if (moodColor != null) {
                  bgColor = moodColor.withValues(
                    alpha: inMonth
                        ? (isDark ? 0.24 : 0.38)
                        : (isDark ? 0.10 : 0.14),
                  );
                }

                Border? border;
                if (selected) {
                  border = Border.all(color: colorScheme.primary, width: 1.4);
                } else if (isToday) {
                  border = Border.all(
                    color: colorScheme.secondary.withValues(alpha: 0.75),
                  );
                } else if (moodColor != null && inMonth) {
                  border = Border.all(
                    color: moodColor.withValues(alpha: isDark ? 0.48 : 0.65),
                    width: 0.8,
                  );
                }

                final hasCycle = cycleDates.contains(key);
                final hasEvent = eventDates.contains(key);
                final hasAnniversary = anniversaryDates.contains(key);

                return Semantics(
                  button: true,
                  selected: selected,
                  label: tr('{0}年{1}月{2}日', [date.year, date.month, date.day]),
                  child: InkWell(
                    key: ValueKey('life-day-$key'),
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => onSelected(date),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      margin: const EdgeInsets.all(2),
                      padding: const EdgeInsets.symmetric(
                        vertical: 3,
                        horizontal: 2,
                      ),
                      decoration: BoxDecoration(
                        color: bgColor,
                        borderRadius: BorderRadius.circular(14),
                        border: border,
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '${date.day}',
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.15,
                              color: inMonth
                                  ? (selected
                                      ? colorScheme.onPrimaryContainer
                                      : colorScheme.onSurface)
                                  : colorScheme.onSurfaceVariant.withValues(
                                      alpha: isDark ? 0.36 : 0.45,
                                    ),
                              fontWeight: selected || isToday
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                          if (emoji != null)
                            Opacity(
                              opacity: inMonth ? 1.0 : 0.45,
                              child: Text(
                                emoji,
                                maxLines: 1,
                                style: const TextStyle(
                                  fontSize: 16,
                                  height: 1.1,
                                ),
                              ),
                            )
                          else
                            const SizedBox(height: 14),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (hasCycle)
                                _Marker(
                                  color: isDark
                                      ? const Color(0xFFF472B6)
                                      : const Color(0xFFE11D48),
                                ),
                              if (hasEvent)
                                _Marker(
                                  color: isDark
                                      ? const Color(0xFF93C5FD)
                                      : const Color(0xFF2563EB),
                                ),
                              if (hasAnniversary)
                                _Marker(
                                  color: isDark
                                      ? const Color(0xFFFBBF24)
                                      : const Color(0xFFD97706),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            );
          },
        ),
        if (showLegend) ...[
          const SizedBox(height: 8),
          Divider(
            height: 1,
            color: colorScheme.outlineVariant.withValues(alpha: 0.45),
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 14,
            runSpacing: 4,
            children: [
              _LegendItem(
                color: isDark ? const Color(0xFFF472B6) : const Color(0xFFE11D48),
                label: tr('生理周期'),
              ),
              _LegendItem(
                color: isDark ? const Color(0xFF93C5FD) : const Color(0xFF2563EB),
                label: tr('共同/当天事件'),
              ),
              _LegendItem(
                color: isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706),
                label: tr('纪念日'),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Marker(color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 11,
                ),
          ),
        ],
      );
}

class _Marker extends StatelessWidget {
  const _Marker({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        width: 5,
        height: 5,
        margin: const EdgeInsets.symmetric(horizontal: 1),
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      );
}

int _key(DateTime value) => value.year * 10000 + value.month * 100 + value.day;

bool _sameDay(DateTime left, DateTime right) =>
    left.year == right.year &&
    left.month == right.month &&
    left.day == right.day;
