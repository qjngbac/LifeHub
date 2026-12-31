import 'package:flutter/material.dart';

/// 在 `<360px` 窄屏与高字号缩放下保护 Material 3 `showDatePicker` 不发生溢出。
Future<DateTime?> showNarrowSafeDatePicker({
  required BuildContext context,
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
  bool barrierDismissible = false,
}) {
  return showDatePicker(
    context: context,
    initialDate: initialDate,
    firstDate: firstDate,
    lastDate: lastDate,
    barrierDismissible: barrierDismissible,
    builder: (dialogContext, child) {
      if (child == null) return const SizedBox.shrink();
      final media = MediaQuery.of(dialogContext);
      if (media.size.width >= 360) return child;
      const safeWidth = 360.0;
      final clampedScale =
          media.textScaler.scale(1).clamp(0.85, 1.0).toDouble();
      return MediaQuery(
        data: media.copyWith(
          size: Size(safeWidth, media.size.height),
          textScaler: TextScaler.linear(clampedScale),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: SizedBox(
            width: safeWidth,
            height: media.size.height,
            child: child,
          ),
        ),
      );
    },
  );
}
