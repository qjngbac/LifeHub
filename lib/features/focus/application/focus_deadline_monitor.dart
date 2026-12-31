import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/notifications/notification_service.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/focus/application/focus_clock.dart';
import 'package:lifehub/features/focus/data/focus_repository.dart';

final focusDeadlineMonitorProvider = Provider<FocusDeadlineMonitor>((ref) {
  final monitor = FocusDeadlineMonitor(
    FocusRepository(ref.watch(databaseProvider)),
  );
  ref.onDispose(monitor.dispose);
  return monitor;
});

class FocusDeadlineMonitor {
  FocusDeadlineMonitor(this._repository);

  final FocusRepository _repository;
  final _notifications = NotificationService.instance;
  Future<void> _work = Future.value();
  FocusSessionEntry? _previous;
  Timer? _timer;
  bool _disposed = false;

  Future<void> refresh() {
    _work = _work.then((_) => _reconcile()).catchError((Object error) {
      debugPrint('Focus deadline refresh failed: $error');
    });
    return _work;
  }

  Future<void> _reconcile() async {
    if (_disposed) return;
    final session = await _repository.active();
    if (_disposed) return;
    _timer?.cancel();
    final previous = _previous;
    _previous = session;

    if (session == null || session.mode == FocusMode.stopwatch) {
      if (previous != null && previous.mode == FocusMode.countdown) {
        final ended = await _repository.find(previous.id);
        // Android delivers the scheduled completion, even if Dart finishes first.
        final completedAtDeadline =
            previous.status == FocusStatus.running &&
            ended?.status == FocusStatus.finished &&
            ended?.endedAt ==
                FocusClock.deadline(previous).millisecondsSinceEpoch;
        if (!completedAtDeadline) await _cancelFocus();
      }
      return;
    }

    final transitioned =
        session.id != previous?.id || session.status != previous?.status;
    if (session.status == FocusStatus.paused) {
      if (transitioned) {
        await _cancelFocus();
        await _notifications.showFocus(
          plannedMinutes: session.plannedMinutes,
          paused: true,
        );
      }
      return;
    }

    if (previous != null &&
        previous.mode == FocusMode.countdown &&
        previous.id != session.id) {
      await _cancelFocus();
    }
    final deadline = FocusClock.deadline(session);
    final now = DateTime.now();
    if (!deadline.isAfter(now)) {
      await _repository.finishIfDue(session.id, now: now);
      return;
    }
    _timer = Timer(deadline.difference(now), refresh);
    await _notifications.scheduleFocusCompletion(
      plannedMinutes: session.plannedMinutes,
      deadline: deadline,
    );
    if (transitioned && deadline.isAfter(DateTime.now())) {
      await _notifications.showFocus(
        plannedMinutes: session.plannedMinutes,
        paused: false,
      );
    }
  }

  Future<void> _cancelFocus() async {
    try {
      await _notifications.cancelFocus();
    } catch (error) {
      debugPrint('Previous focus alarm cancellation failed: $error');
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
  }
}
