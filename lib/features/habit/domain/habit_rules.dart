import 'package:lifehub/l10n/app_localizations.dart';
abstract final class HabitRules {
  static String label(String rule) {
    if (rule == 'DAILY') return tr('每天');
    if (rule == 'WEEKDAYS') return tr('工作日');
    if (rule.startsWith('WEEKLY_X:')) {
      return tr('每周 {0} 次', [weeklyTarget(rule)]);
    }
    if (rule.startsWith('WEEKDAY_SET:')) {
      final days = _weekdaySet(rule).toList()..sort();
      if (days.length == 2 && days[0] == 6 && days[1] == 7) {
        return tr('休息日（周六、周日）');
      }
      final names = <int, String>{
        1: tr('一'),
        2: tr('二'),
        3: tr('三'),
        4: tr('四'),
        5: tr('五'),
        6: tr('六'),
        7: tr('日'),
      };
      return tr('每周{0}', [days.map((day) => names[day]).join('、')]);
    }
    throw FormatException('Unsupported habit schedule: $rule');
  }

  static bool isScheduled(String rule, DateTime date) {
    if (rule == 'DAILY') return true;
    if (rule == 'WEEKDAYS') return date.weekday <= DateTime.friday;
    if (rule.startsWith('WEEKLY_X:')) {
      weeklyTarget(rule);
      return true;
    }
    if (rule.startsWith('WEEKDAY_SET:')) {
      return _weekdaySet(rule).contains(date.weekday);
    }
    throw FormatException('Unsupported habit schedule: $rule');
  }

  static int weeklyTarget(String rule) {
    if (rule == 'DAILY') return 7;
    if (rule == 'WEEKDAYS') return 5;
    if (rule.startsWith('WEEKLY_X:')) {
      final value = int.tryParse(rule.substring('WEEKLY_X:'.length));
      if (value == null || value < 1 || value > 7) {
        throw FormatException('Invalid weekly habit target: $rule');
      }
      return value;
    }
    if (rule.startsWith('WEEKDAY_SET:')) return _weekdaySet(rule).length;
    throw FormatException('Unsupported habit schedule: $rule');
  }

  static Set<int> _weekdaySet(String rule) {
    final values = rule.substring('WEEKDAY_SET:'.length).split(',');
    final result = <int>{};
    for (final source in values) {
      final value = int.tryParse(source.trim());
      if (value == null || value < 1 || value > 7) {
        throw FormatException('Invalid weekday in habit schedule: $rule');
      }
      result.add(value);
    }
    if (result.isEmpty) throw const FormatException('Empty habit weekday set.');
    return result;
  }
}
