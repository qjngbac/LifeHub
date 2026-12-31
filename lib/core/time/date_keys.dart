abstract final class DateKeys {
  static int toLocalDateKey(DateTime value) {
    return value.year * 10000 + value.month * 100 + value.day;
  }

  static DateTime fromLocalDateKey(int key) {
    final year = key ~/ 10000;
    final month = (key ~/ 100) % 100;
    final day = key % 100;
    final value = DateTime(year, month, day);
    if (toLocalDateKey(value) != key) {
      throw FormatException('Invalid local date key: $key');
    }
    return value;
  }

  static int? semesterWeek(
    DateTime date,
    DateTime semesterStart,
    DateTime semesterEnd,
  ) {
    final target = DateTime(date.year, date.month, date.day);
    final start = DateTime(
      semesterStart.year,
      semesterStart.month,
      semesterStart.day,
    );
    final end = DateTime(
      semesterEnd.year,
      semesterEnd.month,
      semesterEnd.day,
    );
    if (end.isBefore(start)) {
      throw ArgumentError('Semester end must not be before its start.');
    }
    if (target.isBefore(start) || target.isAfter(end)) {
      return null;
    }
    return target.difference(start).inDays ~/ 7 + 1;
  }

  static Set<int> parseWeekSet(String source, {required int totalWeeks}) {
    if (totalWeeks < 1) {
      throw ArgumentError.value(totalWeeks, 'totalWeeks');
    }
    if (source.trim().isEmpty) {
      throw const FormatException('Week set cannot be empty.');
    }

    final result = <int>{};
    for (final rawPart in source.split(',')) {
      final part = rawPart.trim();
      final bounds = part.split('-');
      if (bounds.length == 1) {
        result.add(_parseWeek(bounds.single, totalWeeks));
        continue;
      }
      if (bounds.length != 2) {
        throw FormatException('Invalid week segment: $part');
      }
      final start = _parseWeek(bounds.first, totalWeeks);
      final end = _parseWeek(bounds.last, totalWeeks);
      if (start > end) {
        throw FormatException('Invalid descending week range: $part');
      }
      result.addAll(Iterable<int>.generate(end - start + 1, (i) => start + i));
    }
    return result;
  }

  /// 容错解析已存库的周次字符串：当学期总周数被调小时，裁剪掉超出 1..totalWeeks 的周次，
  /// 避免整张课程表或日历投影因历史周次越界而崩溃。
  static Set<int> parseWeekSetClamped(String source, {required int totalWeeks}) {
    if (totalWeeks < 1 || source.trim().isEmpty) return const <int>{};
    final result = <int>{};
    for (final rawPart in source.split(',')) {
      final part = rawPart.trim();
      if (part.isEmpty) continue;
      final bounds = part.split('-');
      if (bounds.length == 1) {
        final w = int.tryParse(bounds.single.trim());
        if (w != null && w >= 1 && w <= totalWeeks) result.add(w);
        continue;
      }
      if (bounds.length == 2) {
        final start = int.tryParse(bounds.first.trim());
        final end = int.tryParse(bounds.last.trim());
        if (start != null && end != null && start <= end) {
          final lo = start < 1 ? 1 : start;
          final hi = end > totalWeeks ? totalWeeks : end;
          for (var w = lo; w <= hi; w++) {
            result.add(w);
          }
        }
      }
    }
    return result;
  }

  /// 将周次集合折叠为紧凑人类可读区间，例如 `1–16`、`1–15（单周）`、`1–4、8–12`。
  static String formatWeekSetSummary(Set<int> weeks) {
    if (weeks.isEmpty) return '';
    final sorted = weeks.toList()..sort();
    if (sorted.length >= 3) {
      final allOdd = sorted.every((w) => w.isOdd);
      final allEven = sorted.every((w) => w.isEven);
      if (allOdd || allEven) {
        var stepTwo = true;
        for (var i = 1; i < sorted.length; i++) {
          if (sorted[i] - sorted[i - 1] != 2) {
            stepTwo = false;
            break;
          }
        }
        if (stepTwo) {
          return '${sorted.first}–${sorted.last}（${allOdd ? '单周' : '双周'}）';
        }
      }
    }
    final ranges = <String>[];
    var start = sorted.first;
    var prev = sorted.first;
    for (var i = 1; i < sorted.length; i++) {
      final cur = sorted[i];
      if (cur == prev + 1) {
        prev = cur;
      } else {
        ranges.add(start == prev ? '$start' : '$start–$prev');
        start = cur;
        prev = cur;
      }
    }
    ranges.add(start == prev ? '$start' : '$start–$prev');
    return ranges.join('、');
  }

  static int _parseWeek(String source, int totalWeeks) {
    final week = int.tryParse(source.trim());
    if (week == null || week < 1 || week > totalWeeks) {
      throw FormatException('Invalid week: $source');
    }
    return week;
  }
}
