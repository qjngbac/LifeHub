import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lifehub/core/backup/backup_service.dart';
import 'package:lifehub/core/backup/encrypted_backup_codec.dart';
import 'package:lifehub/core/backup/automatic_backup_service.dart';
import 'package:lifehub/core/backup/background_backup_scheduler.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/notifications/notification_service.dart';
import 'package:lifehub/core/notifications/reminder_operation_queue.dart';
import 'package:lifehub/features/focus/application/focus_deadline_monitor.dart';
import 'package:lifehub/core/platform/widget_snapshot_service.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/core/security/app_lock.dart';
import 'package:lifehub/core/settings/app_settings.dart';
import 'package:lifehub/features/data_health/presentation/data_health_page.dart';
import 'package:lifehub/features/automation/presentation/automation_page.dart';
import 'package:lifehub/features/calendar/presentation/calendar_exchange_page.dart';
import 'package:lifehub/features/reminder/presentation/reminder_center_page.dart';
import 'package:lifehub/features/onboarding/presentation/onboarding_page.dart';
import 'package:lifehub/features/settings/presentation/app_lock_page.dart';
import 'package:lifehub/features/settings/presentation/appearance_settings_page.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class MyPage extends ConsumerWidget {
  const MyPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(refreshProvider);
    final settings = ref.watch(appSettingsProvider);
    final preferences = ref.watch(sharedPreferencesProvider);
    final backupService = preferences == null
        ? null
        : AutomaticBackupService(ref.read(databaseProvider), preferences);
    final backupFrequency =
        backupService?.frequency ?? BackupFrequency.disabled;
    return Scaffold(
      appBar: AppBar(title: Text(tr('我的'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Text(tr('生活模式'), style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(tr('可同时启用多个模式，只影响展示偏好，不改变历史数据。')),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: LifeMode.values
                  .map((mode) => SwitchListTile(
                        title: Text(tr('{0}模式', [mode.label])),
                        subtitle: Text(_modeDescription(mode)),
                        value: settings.modes.contains(mode),
                        onChanged: (value) => ref
                            .read(appSettingsProvider.notifier)
                            .toggleMode(mode, value),
                      ))
                  .toList(),
            ),
          ),
          const SizedBox(height: 20),
          Text(tr('外观'), style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Card(
            child: Column(children: [
              ListTile(
              key: const ValueKey('my_appearance_entry'),
              leading: const Icon(Icons.palette_outlined),
              title: Text(tr('外观与主题')),
              subtitle: Text(
                '${_themeLabel(settings.themeMode)} · ${settings.accent.label} · ${settings.cardStyle.label}',
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: settings.accent.seedColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  const Icon(Icons.chevron_right),
                ],
              ),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const AppearanceSettingsPage(),
                ),
              ),
              ),
              ListTile(
                leading: const Icon(Icons.language_outlined),
                title: Text(tr('语言')),
                subtitle: Text(settings.locale.languageCode == 'pt'
                    ? 'Português (Brasil)'
                    : tr('中文')),
                onTap: () => _chooseLanguage(context, ref, settings.locale),
              ),
            ]),
          ),
          const SizedBox(height: 20),
          Text(tr('提醒与引导'), style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Card(
            child: Column(children: [
              ListTile(
                leading: const Icon(Icons.notifications_outlined),
                title: Text(tr('通知权限与提醒')),
                subtitle: Text(tr('开启权限并重建未来 60 天提醒')),
                onTap: () => _enableNotifications(context, ref),
              ),
              ListTile(
                leading: const Icon(Icons.alarm_outlined),
                title: Text(tr('准点提醒')),
                subtitle: Text(tr('为用药、出发、比赛和专注结束启用系统精确闹钟')),
                onTap: () => _enableExactAlarms(context, ref),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.visibility_off_outlined),
                title: Text(tr('桌面组件与通知隐私')),
                subtitle: Text(tr('隐藏课程、日程和任务名称，只保留时间与数量')),
                value: settings.privacyMode,
                onChanged: (value) => _setPrivacyMode(context, ref, value),
              ),
              ListTile(
                leading: const Icon(Icons.notifications_active_outlined),
                title: Text(tr('提醒中心')),
                subtitle: Text(tr('查看未来提醒、错过提醒和关闭状态')),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const ReminderCenterPage(),
                  ),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.help_outline),
                title: Text(tr('使用引导')),
                subtitle: Text(tr('重新查看首页、日程、数据页、提醒和备份说明')),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => OnboardingPage(
                      onFinished: () async {
                        if (context.mounted) Navigator.pop(context);
                      },
                    ),
                  ),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 20),
          Text(tr('安全与隐私'), style: Theme.of(context).textTheme.titleMedium),
          Card(
            child: Column(children: [
              ListTile(
                leading: Icon(
                  ref.watch(appLockProvider).configured
                      ? Icons.lock
                      : Icons.lock_open_outlined,
                ),
                title: Text(tr('二级密码')),
                subtitle: Text(
                  ref.watch(appLockProvider).configured
                      ? tr('已开启 · 查看私密便签需验证')
                      : tr('未开启 · 查看私密便签暂无保护'),
                ),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const AppLockPage()),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 20),
          Text(tr('本地数据'), style: Theme.of(context).textTheme.titleMedium),
          Card(
            child: Column(children: [
              ListTile(
                leading: const Icon(Icons.backup_outlined),
                title: Text(tr('导出 JSON 备份')),
                subtitle: Text(tr('使用系统文件选择器保存到手机可见位置')),
                onTap: () => _export(context, ref),
              ),
              ListTile(
                leading: const Icon(Icons.enhanced_encryption_outlined),
                title: Text(tr('导出密码加密备份')),
                subtitle: Text(tr('保护心情、关系空间和附件；密码不会保存，丢失后无法恢复')),
                onTap: () => _exportEncrypted(context, ref),
              ),
              ListTile(
                leading: const Icon(Icons.file_open_outlined),
                title: Text(tr('导入 JSON 备份')),
                subtitle: Text(tr('导入前会先自动保存当前数据安全快照')),
                onTap: () => _importPicked(context, ref),
              ),
              ListTile(
                leading: const Icon(Icons.restore_outlined),
                title: Text(tr('恢复最近备份')),
                subtitle: Text(tr('恢复前会要求确认，导入失败不会覆盖现有数据')),
                onTap: () => _restore(context, ref),
              ),
              ListTile(
                leading: const Icon(Icons.health_and_safety_outlined),
                title: Text(tr('数据健康检查')),
                subtitle: Text(tr('检查孤立关联、无效时间和失效提醒')),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const DataHealthPage()),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.event_repeat_outlined),
                title: Text(tr('日历导入导出')),
                subtitle: Text(tr('使用 ICS 文件交换日程，导入前先预览')),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const CalendarExchangePage(),
                  ),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.auto_awesome_outlined),
                title: Text(tr('本地自动化')),
                subtitle: Text(tr('创建可预览、可关闭并有执行记录的规则')),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const AutomationPage()),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.schedule_outlined),
                title: Text(tr('自动本地备份')),
                subtitle: Text(backupService == null
                    ? tr('未配置')
                    : tr('{0} · 本机明文备份 · 保留 {1} 份', [_backupFrequencyLabel(backupFrequency), backupService.retention]) +
                        '${backupService.lastResult == null ? '' : ' · ${backupService.lastResult}'}'),
                onTap: () => _chooseBackupFrequency(context, ref),
              ),
              ListTile(
                leading: Icon(Icons.cloud_off_outlined),
                title: Text(tr('云同步')),
                subtitle: Text(tr('未启用 · 当前版本完全离线使用')),
              ),
            ]),
          ),
          const SizedBox(height: 20),
          Center(child: Text(tr('LifeHub V1.10.43 · Android · 本地优先'))),
        ],
      ),
    );
  }

  Future<void> _chooseLanguage(
      BuildContext context, WidgetRef ref, Locale current) async {
    final locale = await showDialog<Locale>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(tr('选择语言')),
        children: [
          RadioGroup<Locale>(
            groupValue: current,
            onChanged: (value) => Navigator.pop(context, value),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                RadioListTile<Locale>(
                  value: const Locale('zh', 'CN'),
                  title: Text(tr('中文')),
                ),
                const RadioListTile<Locale>(
                  value: Locale('pt', 'BR'),
                  title: Text('Português (Brasil)'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    if (locale != null) {
      await ref.read(appSettingsProvider.notifier).setLocale(locale);
      final database = ref.read(databaseProvider);
      try {
        await WidgetSnapshotService(database).refresh(preferences: ref.read(sharedPreferencesProvider));
      } on Object {
        // Best-effort refresh; widget snapshot will sync on next lifecycle update.
      }
      try {
        await ReminderOperationQueue.run(
          () => NotificationService.instance.rebuildFuture(database),
        );
      } on Object {
        // Best-effort rebuild; scheduled notifications will rebuild on next sync.
      }
    }
  }

  Future<void> _enableNotifications(BuildContext context, WidgetRef ref) async {
    try {
      final granted = await NotificationService.instance.requestPermission();
      if (!granted) {
        if (context.mounted) _message(context, tr('通知权限未开启，其他功能仍可正常使用'));
        return;
      }
      final count = await NotificationService.instance
          .rebuildFuture(ref.read(databaseProvider));
      if (context.mounted) _message(context, tr('已重建 {0} 条未来提醒', [count]));
    } catch (_) {
      if (context.mounted) _message(context, tr('提醒设置失败，请检查系统通知权限'));
    }
  }

  Future<void> _enableExactAlarms(BuildContext context, WidgetRef ref) async {
    try {
      final service = NotificationService.instance;
      final database = ref.read(databaseProvider);
      final granted = await service.requestExactAlarmPermission();
      if (granted) await service.rebuildFuture(database);
      if (context.mounted) {
        _message(context, granted ? tr('准点提醒已开启') : tr('未开启精确闹钟，将继续使用普通提醒'));
      }
    } catch (_) {
      if (context.mounted) _message(context, tr('无法更新准点提醒，请检查系统闹钟权限'));
    }
  }

  Future<void> _setPrivacyMode(
    BuildContext context,
    WidgetRef ref,
    bool enabled,
  ) async {
    await ref.read(appSettingsProvider.notifier).setPrivacyMode(enabled);
    final preferences = ref.read(sharedPreferencesProvider);
    try {
      await WidgetSnapshotService(ref.read(databaseProvider)).refresh(
        preferences: preferences,
      );
      await NotificationService.instance
          .rebuildFuture(ref.read(databaseProvider));
    } on Object {
      if (context.mounted) _message(context, tr('隐私设置已保存，系统提醒将在下次刷新时更新'));
    }
  }

  Future<void> _export(BuildContext context, WidgetRef ref) async {
    final includeFiles = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Text(tr('选择备份内容')),
        content: Text(tr('完整备份包含附件文件，体积更大；纯数据备份保留附件记录，但不复制附件文件。')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('取消')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('仅数据')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('完整备份')),
          ),
        ],
      ),
    );
    if (includeFiles == null) return;
    try {
      final saved = await BackupService(ref.read(databaseProvider))
          .exportWithPicker(includeAttachmentFiles: includeFiles);
      if (context.mounted && saved) _message(context, tr('备份已保存'));
    } catch (_) {
      if (context.mounted) _message(context, tr('备份导出失败，请检查存储空间'));
    }
  }

  Future<void> _exportEncrypted(BuildContext context, WidgetRef ref) async {
    final password = await _passwordDialog(context, confirm: true);
    if (password == null || !context.mounted) return;
    final includeFiles = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Text(tr('选择加密备份内容')),
        content: Text(tr('完整备份会把附件内容一并加密；仅数据备份不复制附件文件。')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: Text(tr('取消'))),
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('仅数据'))),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr('完整备份'))),
        ],
      ),
    );
    if (includeFiles == null) return;
    try {
      final saved = await BackupService(ref.read(databaseProvider))
          .exportEncryptedWithPicker(
        password,
        includeAttachmentFiles: includeFiles,
      );
      if (context.mounted && saved) _message(context, tr('加密备份已保存'));
    } catch (_) {
      if (context.mounted) _message(context, tr('加密备份导出失败'));
    }
  }

  Future<void> _importPicked(BuildContext context, WidgetRef ref) async {
    final database = ref.read(databaseProvider);
    final service = BackupService(database);
    final BackupImportResult result;
    final ImportMode mode;
    try {
      var source = await service.pickBackupText();
      if (source == null || !context.mounted) return;
      if (EncryptedBackupCodec.looksEncrypted(source)) {
        final password = await _passwordDialog(context);
        if (password == null) return;
        source = await EncryptedBackupCodec().decrypt(source, password);
      }
      if (!context.mounted) return;
      final inspection = service.inspectJson(source);
      final total = inspection.recordCounts.values.fold<int>(
        0,
        (sum, value) => sum + value,
      );
      final selectedMode = await showDialog<ImportMode>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: Text(tr('导入备份')),
          content: Text(
            tr('数据库版本 {0}，共 {1} 条记录。\n\n合并会保留本机独有数据；替换会先创建安全快照。', [inspection.schemaVersion, total]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(tr('取消'))),
            TextButton(
                onPressed: () => Navigator.pop(context, ImportMode.merge),
                child: Text(tr('合并导入'))),
            FilledButton(
                onPressed: () => Navigator.pop(context, ImportMode.replace),
                child: Text(tr('替换导入'))),
          ],
        ),
      );
      if (selectedMode == null) return;
      mode = selectedMode;
      if (mode == ImportMode.replace) await service.exportToFile();
      result = await service.importJson(source, mode: mode);
    } on EncryptedBackupException catch (error) {
      if (context.mounted) {
        _message(context, error.message);
      }
      return;
    } catch (_) {
      if (context.mounted) {
        _message(context, tr('备份无效，当前数据未被修改'));
      }
      return;
    }
    await _finishBackupRestore(
      context.mounted ? context : null,
      ref,
      database,
      result,
      mode == ImportMode.merge ? tr('备份合并完成') : tr('备份替换完成'),
    );
  }

  Future<String?> _passwordDialog(
    BuildContext context, {
    bool confirm = false,
  }) {
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _BackupPasswordDialog(confirm: confirm),
    );
  }

  Future<void> _restore(BuildContext context, WidgetRef ref) async {
    final database = ref.read(databaseProvider);
    final service = BackupService(database);
    late final List<File> files;
    try {
      files = await service.backupFiles();
    } catch (_) {
      if (context.mounted) _message(context, tr('无法读取备份目录'));
      return;
    }
    if (!context.mounted) return;
    if (files.isEmpty) {
      _message(context, tr('还没有可恢复的备份'));
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('恢复最近备份？')),
        content: Text(
            tr('将使用 {0} 替换当前本地数据。', [files.first.path.split(Platform.pathSeparator).last])),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('取消'))),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr('确认恢复'))),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await service.exportToFile();
    } catch (_) {
      // Best-effort pre-restore safety snapshot.
    }
    final BackupImportResult result;
    try {
      result = await service.importFile(files.first);
    } catch (_) {
      if (context.mounted) {
        _message(context, tr('备份无效，当前数据未被修改'));
      }
      return;
    }
    await _finishBackupRestore(
      context.mounted ? context : null,
      ref,
      database,
      result,
      tr('备份恢复完成'),
    );
  }

  Future<void> _finishBackupRestore(
    BuildContext? context,
    WidgetRef ref,
    AppDatabase database,
    BackupImportResult result,
    String message,
  ) async {
    if (context != null && context.mounted) {
      ref.read(refreshProvider.notifier).state++;
      await ref.read(focusDeadlineMonitorProvider).refresh();
    }
    final notifications = NotificationService.instance;
    var reminderRefreshFailed = false;
    await ReminderOperationQueue.run(() async {
      for (final id in result.obsoleteNotificationIds) {
        try {
          await notifications.cancelReminder(id);
        } catch (_) {
          reminderRefreshFailed = true;
        }
      }
      try {
        await notifications.rebuildFuture(database);
      } catch (_) {
        reminderRefreshFailed = true;
      }
    });
    if (context == null || !context.mounted) return;
    final warnings = [
      if (reminderRefreshFailed) tr('提醒刷新失败'),
      if (result.attachmentCleanupFailed) tr('旧附件清理失败'),
    ];
    _message(context, [message, ...warnings].join('，'));
  }

  Future<void> _chooseBackupFrequency(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final preferences = ref.read(sharedPreferencesProvider);
    if (preferences == null) return;
    final service =
        AutomaticBackupService(ref.read(databaseProvider), preferences);
    var frequency = service.frequency;
    var retention = service.retention;
    final selected = await showDialog<(BackupFrequency, int)>(
      context: context,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: Text(tr('自动本地备份')),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              RadioGroup<BackupFrequency>(
                groupValue: frequency,
                onChanged: (choice) {
                  if (choice != null) setLocal(() => frequency = choice);
                },
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: BackupFrequency.values
                      .map((value) => RadioListTile<BackupFrequency>(
                            value: value,
                            title: Text(_backupFrequencyLabel(value)),
                          ))
                      .toList(),
                ),
              ),
              DropdownButtonFormField<int>(
                initialValue: retention,
                decoration: InputDecoration(labelText: tr('保留备份数')),
                items: const [3, 5, 10, 15, 20, 30]
                    .map((value) => DropdownMenuItem(
                          value: value,
                          child: Text(tr('{0} 份', [value])),
                        ))
                    .toList(),
                onChanged: (value) =>
                    setLocal(() => retention = value ?? retention),
              ),
              const SizedBox(height: 8),
              Text(
                tr('自动备份以未加密 JSON 保存在应用私有目录，可能包含证件资料和附件。') +
                tr('如需加密副本，可在「本地数据」中选择「导出密码加密备份」。') +
                tr('\nAndroid 省电策略可能延后自动备份。'),
              ),
            ]),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('取消')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, (frequency, retention)),
              child: Text(tr('保存')),
            ),
          ],
        ),
      ),
    );
    if (selected == null) return;
    await service.setFrequency(selected.$1);
    await service.setRetention(selected.$2);
    ref.read(refreshProvider.notifier).state++;
    var schedulerFailed = false;
    try {
      await BackgroundBackupScheduler.sync(selected.$1);
    } on Object {
      schedulerFailed = true;
    }
    if (context.mounted) {
      _message(
        context,
        schedulerFailed ? tr('自动备份设置已保存，后台调度将在下次启动生效') : tr('自动备份设置已保存'),
      );
    }
  }

  void _message(BuildContext context, String value) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(value)));
}

class _BackupPasswordDialog extends StatefulWidget {
  const _BackupPasswordDialog({required this.confirm});
  final bool confirm;

  @override
  State<_BackupPasswordDialog> createState() => _BackupPasswordDialogState();
}

class _BackupPasswordDialogState extends State<_BackupPasswordDialog> {
  final TextEditingController _password = TextEditingController();
  final TextEditingController _confirmation = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  void _submit() {
    if (_password.text.length < 8) {
      setState(() => _error = tr('密码至少需要 8 个字符'));
    } else if (widget.confirm && _password.text != _confirmation.text) {
      setState(() => _error = tr('两次密码不一致'));
    } else {
      Navigator.pop(context, _password.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.confirm ? tr('设置备份密码') : tr('输入备份密码')),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(tr('密码不会保存或上传。请自行妥善保管。')),
          TextField(
            controller: _password,
            autofocus: true,
            obscureText: true,
            decoration: InputDecoration(labelText: tr('密码（至少 8 个字符）')),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: widget.confirm ? null : (_) => _submit(),
          ),
          if (widget.confirm)
            TextField(
              controller: _confirmation,
              obscureText: true,
              decoration: InputDecoration(labelText: tr('再次输入密码')),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              onSubmitted: (_) => _submit(),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ]),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('取消')),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(widget.confirm ? tr('继续导出') : tr('解密')),
        ),
      ],
    );
  }
}

String _themeLabel(ThemeMode mode) => switch (mode) {
      ThemeMode.system => tr('跟随系统'),
      ThemeMode.light => tr('浅色'),
      ThemeMode.dark => tr('深色'),
    };
String _modeDescription(LifeMode mode) => switch (mode) {
      LifeMode.student => tr('突出课程与学习任务'),
      LifeMode.work => tr('突出项目与会议'),
      LifeMode.daily => tr('突出生活任务与习惯'),
      LifeMode.outdoor => tr('突出行程与装备清单'),
    };

String _backupFrequencyLabel(BackupFrequency value) => switch (value) {
      BackupFrequency.disabled => tr('关闭'),
      BackupFrequency.daily => tr('每天（应用启动时检查）'),
      BackupFrequency.weekly => tr('每周（应用启动时检查）'),
    };
