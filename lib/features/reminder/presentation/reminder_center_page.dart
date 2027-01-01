import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/core/notifications/notification_service.dart';
import 'package:lifehub/features/reminder/data/reminder_repository.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class ReminderCenterPage extends ConsumerStatefulWidget {
  const ReminderCenterPage({super.key});

  @override
  ConsumerState<ReminderCenterPage> createState() => _ReminderCenterPageState();
}

class _ReminderCenterPageState extends ConsumerState<ReminderCenterPage> {
  @override
  Widget build(BuildContext context) {
    ref.watch(refreshProvider);
    final repository = ReminderRepository(
      ref.read(databaseProvider),
      notifications: NotificationService.instance,
    );
    return Scaffold(
      appBar: AppBar(title: Text(tr('提醒中心'))),
      body: FutureBuilder<List<ReminderView>>(
        future: repository.listWindow(now: DateTime.now()),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.error_outline, size: 48),
                  const SizedBox(height: 12),
                  Text(tr('提醒加载失败')),
                  const SizedBox(height: 12),
                  FilledButton.tonal(
                    onPressed: _refresh,
                    child: Text(tr('重试')),
                  ),
                ],
              ),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final reminders = snapshot.data!;
          if (reminders.isEmpty) {
            return const _EmptyReminders();
          }
          final past = reminders.where((item) => item.pastDue).toList();
          final future = reminders.where((item) => !item.pastDue).toList();
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              Card(
                child: ListTile(
                  leading: Icon(Icons.notifications_active_outlined),
                  title: Text(tr('未来 7 天提醒')),
                  subtitle: Text(tr('系统权限可在上一级“通知权限与提醒”中检查')),
                ),
              ),
              if (past.isNotEmpty) ...[
                _SectionTitle(tr('过去的提醒')),
                ...past.map(
                  (item) => _ReminderTile(
                    item: item,
                    repository: repository,
                    onChanged: _refresh,
                  ),
                ),
              ],
              if (future.isNotEmpty) ...[
                _SectionTitle(tr('即将提醒')),
                ...future.map(
                  (item) => _ReminderTile(
                    item: item,
                    repository: repository,
                    onChanged: _refresh,
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  void _refresh() => ref.read(refreshProvider.notifier).state++;
}

class _EmptyReminders extends StatelessWidget {
  const _EmptyReminders();

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.all(24),
        children: [
          SizedBox(height: 80),
          Icon(Icons.notifications_none, size: 64),
          SizedBox(height: 16),
          Text(tr('未来 7 天没有提醒'), textAlign: TextAlign.center),
          SizedBox(height: 8),
          Text(tr('为任务、日程、课程、习惯或纪念日设置时间后会显示在这里。'), textAlign: TextAlign.center),
        ],
      );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
        child: Text(text, style: Theme.of(context).textTheme.titleMedium),
      );
}

class _ReminderTile extends StatelessWidget {
  const _ReminderTile({
    required this.item,
    required this.repository,
    required this.onChanged,
  });

  final ReminderView item;
  final ReminderRepository repository;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final local = item.triggerAt.toLocal();
    final initial =
        item.typeLabel.isEmpty ? tr('提') : item.typeLabel.substring(0, 1);
    return Card(
      child: ListTile(
        leading: CircleAvatar(child: Text(initial)),
        title: Text(item.title),
        subtitle: Text(
          '${item.typeLabel} · ${DateFormat('MM-dd HH:mm').format(local)}',
        ),
        trailing: PopupMenuButton<String>(
          tooltip: tr('提醒操作'),
          itemBuilder: (_) => [
            PopupMenuItem(value: 'snooze', child: Text(tr('20 分钟后提醒'))),
            PopupMenuItem(value: 'disable', child: Text(tr('关闭这条提醒'))),
          ],
          onSelected: (value) async {
            try {
              if (value == 'snooze') {
                await repository.snooze(
                  item.id,
                  DateTime.now().toUtc().add(const Duration(minutes: 20)),
                );
              } else {
                await repository.setEnabled(item.id, false);
              }
              onChanged();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      value == 'snooze' ? tr('已延后 20 分钟提醒') : tr('已关闭该提醒'),
                    ),
                  ),
                );
              }
            } catch (_) {
              onChanged();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(tr('提醒状态已变化，已自动刷新列表'))),
                );
              }
            }
          },
        ),
      ),
    );
  }
}
