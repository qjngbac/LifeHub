import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lifehub/core/notifications/notification_actions.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/core/time/date_keys.dart';
import 'package:lifehub/features/calendar/domain/ics_codec.dart';
import 'package:lifehub/features/event/data/event_repository.dart';

EventDraft buildImportedEventDraft(CalendarExchangeItem item) {
  final localStart = item.start.toLocal();
  final localEnd = item.end.toLocal();
  return EventDraft(
    title: item.title,
    start: localStart,
    end: localEnd,
    allDay: item.allDay,
    localDate: item.allDay ? DateKeys.toLocalDateKey(localStart) : null,
    location: item.location,
    notes: item.notes,
  );
}

String formatExchangePreviewTime(CalendarExchangeItem item) {
  final localStart = item.start.toLocal();
  final localEnd = item.end.toLocal();
  if (item.allDay) {
    final startDay = DateTime(localStart.year, localStart.month, localStart.day);
    final inclusiveEnd = DateTime(localEnd.year, localEnd.month, localEnd.day)
        .subtract(const Duration(days: 1));
    final startText = DateFormat('yyyy-MM-dd').format(startDay);
    if (!inclusiveEnd.isAfter(startDay)) {
      return '$startText · 全天';
    }
    return '$startText 至 ${DateFormat('yyyy-MM-dd').format(inclusiveEnd)} · 全天';
  }
  final sameDay = localStart.year == localEnd.year &&
      localStart.month == localEnd.month &&
      localStart.day == localEnd.day;
  if (sameDay) {
    return '${DateFormat('yyyy-MM-dd HH:mm').format(localStart)}–${DateFormat('HH:mm').format(localEnd)}';
  }
  return '${DateFormat('yyyy-MM-dd HH:mm').format(localStart)} – ${DateFormat('yyyy-MM-dd HH:mm').format(localEnd)}';
}

class CalendarExchangePage extends ConsumerWidget {
  const CalendarExchangePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        appBar: AppBar(title: const Text('日历导入导出')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            const Card(
              child: ListTile(
                leading: Icon(Icons.visibility_outlined),
                title: Text('始终先预览'),
                subtitle: Text('导入不会静默覆盖数据；不支持的重复规则会明确提示。'),
              ),
            ),
            Card(
              child: ListTile(
                leading: const Icon(Icons.file_download_outlined),
                title: const Text('导入 ICS 文件'),
                subtitle: const Text('预览标题、时间与警告后再确认'),
                onTap: () => _import(context, ref),
              ),
            ),
            Card(
              child: ListTile(
                leading: const Icon(Icons.file_upload_outlined),
                title: const Text('导出未来一年日程'),
                subtitle: const Text('周期与心情等隐私数据不会进入普通日历'),
                onTap: () => _export(context, ref),
              ),
            ),
          ],
        ),
      );

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['ics'],
        withData: false,
      );
      if (picked == null || picked.files.isEmpty) return;
      final file = picked.files.first;
      if (file.size > IcsCodec.maxImportBytes || file.path == null) {
        throw const FormatException('ICS 文件过大或无法读取');
      }
      final source = await File(file.path!).readAsString();
      final result = IcsCodec.decode(source);
      if (!context.mounted) return;
      final confirmed = await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (context) => AlertDialog(
              title: Text('预览 ${result.items.length} 项日程'),
              content: SizedBox(
                width: double.maxFinite,
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    ...result.warnings.map(
                      (warning) => ListTile(
                        leading: Icon(
                          Icons.warning_amber_outlined,
                          color: Theme.of(context).colorScheme.tertiary,
                        ),
                        title: Text(warning),
                      ),
                    ),
                    ...result.items.take(20).map(
                          (item) => ListTile(
                            title: Text(item.title),
                            subtitle: Text(formatExchangePreviewTime(item)),
                          ),
                        ),
                    if (result.items.length > 20)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        child: Text(
                          '仅预览前 20 项，确认后将导入全部 ${result.items.length} 项。',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: result.items.isEmpty
                      ? null
                      : () => Navigator.pop(context, true),
                  child: const Text('确认导入'),
                ),
              ],
            ),
          ) ??
          false;
      if (!confirmed) return;
      final repository = EventRepository(ref.read(databaseProvider));
      for (final item in result.items) {
        await repository.create(buildImportedEventDraft(item));
      }
      ref.read(refreshProvider.notifier).state++;
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已导入 ${result.items.length} 项')),
        );
      }
      await refreshReminders(ref);
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('ICS 文件无法解析')));
      }
    }
  }

  Future<void> _export(BuildContext context, WidgetRef ref) async {
    try {
      final now = DateTime.now();
      final occurrences = await EventRepository(ref.read(databaseProvider))
          .occurrencesWindow(now, now.add(const Duration(days: 366)));
      final items = occurrences
          .map((occurrence) => CalendarExchangeItem(
                uid: occurrence.id,
                title: occurrence.event.title,
                start: occurrence.start,
                end: occurrence.end,
                allDay: occurrence.event.allDay,
                location: occurrence.event.location,
                notes: occurrence.event.notes,
              ))
          .toList();
      if (items.length > IcsCodec.maxImportItems) {
        throw const FormatException('日历日程数量超过导入容量，请改用完整备份。');
      }
      final bytes = Uint8List.fromList(utf8.encode(IcsCodec.encode(items)));
      if (bytes.length > IcsCodec.maxImportBytes) {
        throw const FormatException('日历文件超过导入容量，请改用完整备份。');
      }
      final path = await FilePicker.platform.saveFile(
        dialogTitle: '导出 LifeHub 日历',
        fileName: 'lifehub_calendar.ics',
        type: FileType.custom,
        allowedExtensions: const ['ics'],
        bytes: bytes,
      );
      if (path != null && context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('日历已导出')));
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is FormatException ? error.message : '日历导出失败',
            ),
          ),
        );
      }
    }
  }
}
