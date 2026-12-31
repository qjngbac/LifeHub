abstract final class Recurrence {
  static List<DateTime> expandStarts({
    required DateTime sourceStart,
    required String? rule,
    required DateTime windowStart,
    required DateTime windowEnd,
  }) {
    if (!windowEnd.isAfter(windowStart)) {
      throw ArgumentError('Window end must be after its start.');
    }
    if (rule == null || rule.trim().isEmpty) {
      return sourceStart.isBefore(windowEnd) &&
              !sourceStart.isBefore(windowStart)
          ? [sourceStart]
          : const [];
    }

    final fields = <String, String>{};
    for (final raw in rule.split(';')) {
      final segment = raw.trim();
      if (segment.isEmpty) continue;
      final parts = segment.split('=');
      if (parts.length != 2) {
        throw FormatException('Invalid recurrence segment: $segment');
      }
      fields[parts.first.trim().toUpperCase()] = parts.last.trim().toUpperCase();
    }
    final freq = fields['FREQ'];
    if (freq != 'DAILY' &&
        freq != 'WEEKLY' &&
        freq != 'MONTHLY' &&
        freq != 'YEARLY') {
      throw const FormatException('Unsupported recurrence frequency.');
    }
    final interval = int.tryParse(fields['INTERVAL'] ?? '1');
    if (interval == null || interval < 1) {
      throw const FormatException('Invalid recurrence interval.');
    }

    int? maxCount;
    if (fields.containsKey('COUNT')) {
      maxCount = int.tryParse(fields['COUNT']!);
      if (maxCount == null || maxCount < 1) {
        throw const FormatException('Invalid recurrence count.');
      }
    }

    DateTime? until;
    if (fields.containsKey('UNTIL')) {
      until = _parseUntil(fields['UNTIL']!, isUtc: sourceStart.isUtc);
      if (until == null) {
        throw const FormatException('Invalid recurrence until.');
      }
    }

    final result = <DateTime>[];
    if (freq == 'DAILY' || freq == 'WEEKLY') {
      final step = freq == 'DAILY'
          ? Duration(days: interval)
          : Duration(days: 7 * interval);
      var occurrence = sourceStart;
      var produced = 0;
      if (occurrence.isBefore(windowStart)) {
        final elapsed = windowStart.difference(occurrence).inSeconds;
        final steps = elapsed ~/ step.inSeconds;
        occurrence = occurrence.add(step * steps);
        produced += steps;
        while (occurrence.isBefore(windowStart)) {
          occurrence = occurrence.add(step);
          produced++;
        }
      }
      while (occurrence.isBefore(windowEnd)) {
        if (until != null && occurrence.isAfter(until)) break;
        if (maxCount != null && produced >= maxCount) break;
        result.add(occurrence);
        occurrence = occurrence.add(step);
        produced++;
        if (result.length > 10000) {
          throw StateError('Recurrence expansion exceeded safe limit.');
        }
      }
      return result;
    }

    // MONTHLY or YEARLY
    var stepIndex = 0;
    while (true) {
      if (maxCount != null && stepIndex >= maxCount) break;
      final occurrence = freq == 'MONTHLY'
          ? _addMonths(sourceStart, stepIndex * interval)
          : _addMonths(sourceStart, stepIndex * interval * 12);
      if (!occurrence.isBefore(windowEnd)) break;
      if (until != null && occurrence.isAfter(until)) break;
      if (!occurrence.isBefore(windowStart)) {
        result.add(occurrence);
        if (result.length > 10000) {
          throw StateError('Recurrence expansion exceeded safe limit.');
        }
      }
      stepIndex++;
      if (stepIndex > 20000) {
        throw StateError('Recurrence expansion exceeded safe limit.');
      }
    }
    return result;
  }

  static DateTime _addMonths(DateTime base, int monthsToAdd) {
    final totalMonths = (base.year * 12 + (base.month - 1)) + monthsToAdd;
    final targetYear = totalMonths ~/ 12;
    final targetMonth = (totalMonths % 12) + 1;
    final lastDay = DateTime(targetYear, targetMonth + 1, 0).day;
    final targetDay = base.day > lastDay ? lastDay : base.day;
    return base.isUtc
        ? DateTime.utc(
            targetYear,
            targetMonth,
            targetDay,
            base.hour,
            base.minute,
            base.second,
            base.millisecond,
            base.microsecond,
          )
        : DateTime(
            targetYear,
            targetMonth,
            targetDay,
            base.hour,
            base.minute,
            base.second,
            base.millisecond,
            base.microsecond,
          );
  }

  static DateTime? _parseUntil(String raw, {required bool isUtc}) {
    final clean = raw.trim().toUpperCase();
    final dateOnly = RegExp(r'^(\d{4})(\d{2})(\d{2})$').firstMatch(clean);
    if (dateOnly != null) {
      final y = int.parse(dateOnly.group(1)!);
      final m = int.parse(dateOnly.group(2)!);
      final d = int.parse(dateOnly.group(3)!);
      return isUtc
          ? DateTime.utc(y, m, d, 23, 59, 59, 999)
          : DateTime(y, m, d, 23, 59, 59, 999);
    }
    final dateTime =
        RegExp(r'^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})(Z?)$')
            .firstMatch(clean);
    if (dateTime != null) {
      final y = int.parse(dateTime.group(1)!);
      final m = int.parse(dateTime.group(2)!);
      final d = int.parse(dateTime.group(3)!);
      final hh = int.parse(dateTime.group(4)!);
      final mm = int.parse(dateTime.group(5)!);
      final ss = int.parse(dateTime.group(6)!);
      final utcFlag = dateTime.group(7) == 'Z';
      final parsed = utcFlag
          ? DateTime.utc(y, m, d, hh, mm, ss)
          : DateTime(y, m, d, hh, mm, ss);
      return isUtc ? parsed.toUtc() : parsed.toLocal();
    }
    return null;
  }
}