import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/notifications/notification_actions.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/core/time/date_keys.dart';
import 'package:lifehub/features/attachment/presentation/attachment_panel.dart';
import 'package:lifehub/features/credentials/data/credential_repository.dart';
import 'package:lifehub/shared/ui/actionable_empty_state.dart';
import 'package:lifehub/shared/ui/keyboard_safe_form_dialog.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class CredentialsPage extends ConsumerStatefulWidget {
  const CredentialsPage({super.key});
  @override
  ConsumerState<CredentialsPage> createState() => _CredentialsPageState();
}

class _CredentialsPageState extends ConsumerState<CredentialsPage> {
  int revision = 0;
  String? selectedHolder;

  @override
  Widget build(BuildContext context) {
    final globalRefresh = ref.watch(refreshProvider);
    final repository = CredentialRepository(ref.read(databaseProvider));
    return Scaffold(
      appBar: AppBar(title: Text(tr('证件到期提醒'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(repository),
        icon: const Icon(Icons.add),
        label: Text(tr('证件')),
      ),
      body: FutureBuilder<List<CredentialRecordEntry>>(
        key: ValueKey('$revision:$globalRefresh'),
        future: repository.list(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.error_outline,
                    size: 44,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  const SizedBox(height: 12),
                  Text(tr('证件记录加载失败')),
                  const SizedBox(height: 12),
                  FilledButton.tonal(
                    onPressed: () => setState(() => revision++),
                    child: Text(tr('重新加载')),
                  ),
                ],
              ),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final allItems = snapshot.data!;
          if (allItems.isEmpty) {
            return ActionableEmptyState(
              icon: Icons.badge_outlined,
              title: tr('还没有证件记录'),
              message: tr('只建议填写名称和号码提示，不保存完整证件号；设置到期日期后将使用本机系统通知提醒。'),
              actionLabel: tr('添加第一份证件'),
              onAction: () => _edit(repository),
            );
          }

          final holders =
              allItems
                  .map((e) => e.holder?.trim())
                  .where((h) => h != null && h.isNotEmpty)
                  .cast<String>()
                  .toSet()
                  .toList()
                ..sort();

          final effectiveHolder =
              selectedHolder != null && holders.contains(selectedHolder)
              ? selectedHolder
              : null;
          if (selectedHolder != null && effectiveHolder == null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && selectedHolder != null) {
                setState(() => selectedHolder = null);
              }
            });
          }

          final items = effectiveHolder == null
              ? allItems
              : allItems
                    .where((e) => e.holder?.trim() == effectiveHolder)
                    .toList();

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
            children: [
              Card(
                child: ExpansionTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.all(Radius.circular(20)),
                  ),
                  collapsedShape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.all(Radius.circular(20)),
                  ),
                  dense: true,
                  tilePadding: EdgeInsets.symmetric(horizontal: 12),
                  leading: Icon(Icons.shield_outlined, size: 20),
                  title: Text(
                    tr('仅记录尾号，使用本机提醒'),
                    style: TextStyle(fontSize: 12.5),
                  ),
                  childrenPadding: EdgeInsets.fromLTRB(12, 0, 12, 12),
                  children: [
                    Text(
                      tr('号码字段用于“尾号 1234”等提示，请勿填写完整证件号码。到期提醒使用本地系统通知。'),
                    ),
                  ],
                ),
              ),
              if (holders.isNotEmpty) ...[
                const SizedBox(height: 6),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      FilterChip(
                        showCheckmark: false,
                        label: Text(tr('全部持有人')),
                        selected: effectiveHolder == null,
                        onSelected: (_) =>
                            setState(() => selectedHolder = null),
                      ),
                      for (final h in holders) ...[
                        const SizedBox(width: 8),
                        FilterChip(
                          showCheckmark: false,
                          label: Text(h),
                          selected: effectiveHolder == h,
                          onSelected: (_) => setState(() => selectedHolder = h),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 8),
              ],
              for (final value in items)
                Card(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => _CredentialDetail(recordId: value.id),
                        ),
                      );
                      if (mounted) setState(() => revision++);
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .primaryContainer
                                      .withValues(alpha: 0.5),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(
                                  Icons.badge_outlined,
                                  size: 21,
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  value.name,
                                  style: Theme.of(context).textTheme.titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w600),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(
                                Icons.chevron_right,
                                size: 20,
                                color: Theme.of(context).colorScheme.outline,
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _credentialSubtitle(value),
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 10,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              _expiryBadge(context, value),
                              if (value.holder?.isNotEmpty == true)
                                Text(
                                  tr('持有人 {0}', [value.holder]),
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              if (value.numberHint?.isNotEmpty == true)
                                Text(
                                  value.numberHint!,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _edit(CredentialRepository repository) async {
    final draft = await _credentialForm(context);
    if (draft == null) return;
    await repository.create(draft);
    ref.read(refreshProvider.notifier).state++;
    await refreshReminders(ref);
    if (mounted) setState(() => revision++);
  }
}

Widget _expiryBadge(BuildContext context, CredentialRecordEntry value) {
  final colors = Theme.of(context).colorScheme;
  final isDark = Theme.of(context).brightness == Brightness.dark;

  if (value.expiryDate == null) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        tr('长期/未设'),
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: colors.onSurfaceVariant,
        ),
      ),
    );
  }

  final expiry = DateKeys.fromLocalDateKey(value.expiryDate!);
  final today = DateTime.now();
  final days = DateTime(expiry.year, expiry.month, expiry.day)
      .difference(DateTime(today.year, today.month, today.day))
      .inDays;
  // 预警窗口联动用户设置的提前提醒天数（关闭或设为 0 时默认按 30 天内预警）
  final warnWindow = value.reminderDays > 0 ? value.reminderDays : 30;

  if (days < 0) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        tr('已过期 {0} 天', [-days]),
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.bold,
          color: colors.onErrorContainer,
        ),
      ),
    );
  } else if (days <= warnWindow) {
    final accent = isDark ? const Color(0xFFFDBA74) : const Color(0xFFC2410C);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: (isDark ? const Color(0xFFEA580C) : Colors.orange).withValues(
          alpha: isDark ? 0.24 : 0.18,
        ),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        days == 0 ? tr('今天到期') : tr('{0} 天后到期', [days]),
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.bold,
          color: accent,
        ),
      ),
    );
  } else {
    final accent = isDark ? const Color(0xFF6EE7B7) : const Color(0xFF15803D);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: (isDark ? const Color(0xFF10B981) : Colors.green).withValues(
          alpha: isDark ? 0.2 : 0.14,
        ),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        tr('还有 {0} 天', [days]),
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: accent,
        ),
      ),
    );
  }
}

class _CredentialDetail extends ConsumerStatefulWidget {
  const _CredentialDetail({required this.recordId});
  final String recordId;
  @override
  ConsumerState<_CredentialDetail> createState() => _CredentialDetailState();
}

class _CredentialDetailState extends ConsumerState<_CredentialDetail> {
  int revision = 0;

  @override
  Widget build(BuildContext context) {
    final globalRefresh = ref.watch(refreshProvider);
    final repository = CredentialRepository(ref.read(databaseProvider));
    return FutureBuilder<CredentialRecordEntry>(
      key: ValueKey('$revision:$globalRefresh'),
      future: repository.get(widget.recordId),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Scaffold(
            appBar: AppBar(title: Text(tr('证件详情'))),
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.error_outline,
                    size: 44,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  const SizedBox(height: 12),
                  Text(tr('该证件记录不存在或已删除')),
                  const SizedBox(height: 12),
                  FilledButton.tonal(
                    onPressed: () => Navigator.pop(context),
                    child: Text(tr('返回')),
                  ),
                ],
              ),
            ),
          );
        }
        final value = snapshot.data;
        if (value == null) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        final reminderDate = repository.reminderDate(value);
        final reminderSubtitle = _reminderDescription(value, reminderDate);

        return Scaffold(
          appBar: AppBar(
            title: Text(value.name),
            actions: [
              IconButton(
                tooltip: tr('编辑'),
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => _action(repository, value, 'edit'),
              ),
              IconButton(
                tooltip: tr('删除'),
                icon: Icon(
                  Icons.delete_outline,
                  color: Theme.of(context).colorScheme.error,
                ),
                onPressed: () => _action(repository, value, 'delete'),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // 顶部状态概览卡
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: Theme.of(
                            context,
                          ).colorScheme.primaryContainer.withValues(alpha: 0.6),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(
                          Icons.badge_outlined,
                          size: 24,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              value.name,
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                _expiryBadge(context, value),
                                Text(
                                  _credentialSubtitle(value),
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.onSurfaceVariant,
                                      ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Card(
                child: Column(
                  children: [
                    if (value.holder?.isNotEmpty == true)
                      ListTile(
                        title: Text(tr('持有人')),
                        subtitle: Text(value.holder!),
                      ),
                    ListTile(
                      title: Text(tr('号码提示')),
                      subtitle: Text(value.numberHint ?? tr('未填写')),
                    ),
                    if (value.issuedDate != null)
                      ListTile(
                        title: Text(tr('签发日期')),
                        subtitle: Text(
                          DateFormat(tr('yyyy年M月d日')).format(
                            DateKeys.fromLocalDateKey(value.issuedDate!),
                          ),
                        ),
                      ),
                    ListTile(
                      title: Text(tr('到期日期')),
                      subtitle: Text(
                        value.expiryDate == null
                            ? tr('未设置')
                            : DateFormat(tr('yyyy年M月d日')).format(
                                DateKeys.fromLocalDateKey(value.expiryDate!),
                              ),
                      ),
                    ),
                    if (value.expiryDate != null)
                      ListTile(
                        title: Text(tr('系统提醒')),
                        subtitle: Text(reminderSubtitle),
                      ),
                    if (value.notes != null && value.notes!.isNotEmpty)
                      ListTile(
                        title: Text(tr('备注')),
                        subtitle: Text(value.notes!),
                      ),
                  ],
                ),
              ),
              AttachmentPanel(
                entityType: 'CREDENTIAL',
                entityId: value.id,
                sensitive: value.sensitive,
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _action(
    CredentialRepository repository,
    CredentialRecordEntry record,
    String action,
  ) async {
    if (action == 'edit') {
      final draft = await _credentialForm(context, current: record);
      if (draft == null) return;
      await repository.update(record.id, draft);
      ref.read(refreshProvider.notifier).state++;
      await refreshReminders(ref);
      if (mounted) setState(() => revision++);
      return;
    }
    final yes =
        await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            title: Text(tr('删除“{0}”？', [record.name])),
            content: Text(tr('对应的到期系统通知也会取消。')),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr('取消')),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.error,
                ),
                onPressed: () => Navigator.pop(context, true),
                child: Text(tr('删除')),
              ),
            ],
          ),
        ) ??
        false;
    if (!yes) return;
    await repository.delete(record.id);
    ref.read(refreshProvider.notifier).state++;
    await refreshReminders(ref);
    if (mounted) Navigator.pop(context);
  }
}

String _reminderDescription(
  CredentialRecordEntry value,
  DateTime? reminderDate,
) {
  if (value.reminderDays < 0) return tr('已关闭到期提醒');
  final lead = value.reminderDays == 0
      ? tr('到期当天提醒')
      : tr('提前 {0} 天提醒', [value.reminderDays]);
  if (reminderDate == null) return lead;
  return tr('{0}（预计 {1}）', [lead, DateFormat(tr('yyyy年M月d日')).format(reminderDate)]);
}

Future<CredentialDraft?> _credentialForm(
  BuildContext context, {
  CredentialRecordEntry? current,
}) async {
  final name = TextEditingController(text: current?.name);
  final hint = TextEditingController(text: current?.numberHint);
  final holder = TextEditingController(text: current?.holder);
  final notes = TextEditingController(text: current?.notes);
  final initialReminderDays =
      (current != null && current.reminderDays >= 0) ? current.reminderDays : 30;
  final days = TextEditingController(text: '$initialReminderDays');
  final issuedDate = current?.issuedDate == null
      ? null
      : DateKeys.fromLocalDateKey(current!.issuedDate!);
  DateTime? expiry = current?.expiryDate == null
      ? null
      : DateKeys.fromLocalDateKey(current!.expiryDate!);
  var reminderEnabled = current == null ? true : current.reminderDays >= 0;
  String? nameError;
  String? daysError;
  String? expiryError;

  final templates = [
    (tr('居民身份证'), 90, tr('身份证')),
    (tr('机动车驾驶证'), 90, tr('驾驶证')),
    (tr('普通护照'), 180, tr('护照')),
    (tr('往来港澳通行证'), 90, tr('港澳通行证')),
    (tr('居住证'), 30, tr('居住证')),
    (tr('社会保障卡'), 60, tr('社保卡')),
  ];

  const presetDays = [30, 60, 90, 180];

  final route = DialogRoute<CredentialDraft>(
    context: context,
    barrierDismissible: false,
    builder: (context) => StatefulBuilder(
      builder: (context, setDialogState) => KeyboardSafeFormDialog(
        title: Text(current == null ? tr('添加证件') : tr('编辑证件')),
        body: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('常用模板'), style: Theme.of(context).textTheme.labelMedium),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: templates
                  .map(
                    (t) => ChoiceChip(
                      label: Text(t.$3, style: const TextStyle(fontSize: 13)),
                      selected: name.text == t.$1,
                      visualDensity: VisualDensity.compact,
                      showCheckmark: false,
                      labelPadding: const EdgeInsets.symmetric(horizontal: 6),
                      onSelected: (selected) {
                        if (!selected) return;
                        setDialogState(() {
                          name.text = t.$1;
                          days.text = '${t.$2}';
                          reminderEnabled = true;
                          nameError = null;
                          daysError = null;
                        });
                      },
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 14),
            Text(tr('基本信息'), style: Theme.of(context).textTheme.labelMedium),
            const SizedBox(height: 8),
            TextField(
              controller: name,
              autofocus: current == null,
              onChanged: (_) => setDialogState(() => nameError = null),
              decoration: _credentialFieldDecoration(
                context,
                tr('证件名称'),
                hintText: tr('证件、服务或其他到期事项'),
                errorText: nameError,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: hint,
              decoration: _credentialFieldDecoration(
                context,
                tr('号码提示'),
                hintText: tr('如尾号 1234'),
              ).copyWith(helperText: tr('勿填写完整号码'), helperMaxLines: 2),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: holder,
              decoration: _credentialFieldDecoration(context, tr('持有人（可选）')),
            ),
            const SizedBox(height: 16),
            Text(tr('到期与提醒'), style: Theme.of(context).textTheme.labelMedium),
            const SizedBox(height: 8),
            Container(
              decoration: BoxDecoration(
                border: Border.all(
                  color: expiryError != null
                      ? Theme.of(context).colorScheme.error
                      : Theme.of(context).colorScheme.outlineVariant,
                ),
                borderRadius: BorderRadius.circular(14),
              ),
              child: ListTile(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 2,
                ),
                leading: Icon(
                  Icons.event_outlined,
                  size: 20,
                  color: Theme.of(context).colorScheme.primary,
                ),
                title: Text(tr('到期日期')),
                subtitle: Text(
                  expiry == null
                      ? tr('未设置')
                      : DateFormat('yyyy-MM-dd').format(expiry!),
                ),
                trailing: expiry == null
                    ? const Icon(Icons.chevron_right, size: 20)
                    : IconButton(
                        tooltip: tr('清除到期日期'),
                        onPressed: () => setDialogState(() {
                          expiry = null;
                          expiryError = null;
                        }),
                        icon: const Icon(Icons.clear),
                      ),
                onTap: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate:
                        expiry ?? DateTime.now().add(const Duration(days: 365)),
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2200),
                    barrierDismissible: false,
                  );
                  if (picked != null && context.mounted) {
                    setDialogState(() {
                      expiry = picked;
                      expiryError = null;
                    });
                  }
                },
              ),
            ),
            if (expiryError != null)
              Padding(
                padding: const EdgeInsets.only(top: 4, left: 4),
                child: Text(
                  expiryError!,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                    fontSize: 12,
                  ),
                ),
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                tr('到期前系统提醒'),
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              subtitle: Text(
                expiry == null ? tr('设置日期后可开启') : tr('通过本机通知提醒'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              value: reminderEnabled && expiry != null,
              onChanged: expiry == null
                  ? null
                  : (value) => setDialogState(() {
                      reminderEnabled = value;
                      daysError = null;
                    }),
            ),
            if (reminderEnabled && expiry != null) ...[
              TextField(
                controller: days,
                keyboardType: TextInputType.number,
                onChanged: (_) {
                  if (daysError != null) setDialogState(() => daysError = null);
                },
                decoration: _credentialFieldDecoration(
                  context,
                  tr('提前提醒'),
                  suffixText: tr('天'),
                  errorText: daysError,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final preset in presetDays)
                    ChoiceChip(
                      label: Text(
                        tr('{0} 天', [preset]),
                        style: const TextStyle(fontSize: 12),
                      ),
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      selected: days.text.trim() == '$preset',
                      onSelected: (selected) {
                        if (!selected) return;
                        setDialogState(() {
                          days.text = '$preset';
                          daysError = null;
                        });
                      },
                    ),
                ],
              ),
            ],
            const SizedBox(height: 10),
            TextField(
              controller: notes,
              maxLines: 2,
              decoration: _credentialFieldDecoration(context, tr('备注（可选）')),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('取消')),
          ),
          FilledButton(
            onPressed: () {
              if (name.text.trim().isEmpty) {
                setDialogState(() => nameError = tr('请输入证件名称'));
                return;
              }
              if (issuedDate != null &&
                  expiry != null &&
                  expiry!.isBefore(issuedDate)) {
                setDialogState(
                  () => expiryError = tr('到期日期不能早于签发日期'),
                );
                return;
              }
              int reminderDays = -1;
              if (reminderEnabled && expiry != null) {
                final parsed = int.tryParse(days.text.trim());
                if (parsed == null || parsed < 0 || parsed > 3650) {
                  setDialogState(() => daysError = tr('请输入 0–3650 的整数'));
                  return;
                }
                reminderDays = parsed;
              }
              Navigator.pop(
                context,
                CredentialDraft(
                  name: name.text,
                  credentialType: current?.credentialType ?? 'OTHER',
                  holder: holder.text,
                  numberHint: hint.text,
                  issuedDate: issuedDate,
                  expiryDate: expiry,
                  reminderDays: reminderDays,
                  notes: notes.text,
                  sensitive: current?.sensitive ?? true,
                ),
              );
            },
            child: Text(tr('保存')),
          ),
        ],
      ),
    ),
  );
  final result = await Navigator.of(context, rootNavigator: true).push(route);
  await route.completed;
  for (final controller in [name, hint, holder, notes, days]) {
    controller.dispose();
  }
  return result;
}

String _credentialSubtitle(CredentialRecordEntry value) {
  if (value.expiryDate == null) {
    return tr('未设置到期日期');
  }
  final expiry = DateKeys.fromLocalDateKey(value.expiryDate!);
  return tr('{0} 到期', [DateFormat('yyyy-MM-dd').format(expiry)]);
}

InputDecoration _credentialFieldDecoration(
  BuildContext context,
  String label, {
  String? hintText,
  String? errorText,
  String? suffixText,
}) {
  final border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
  );
  return InputDecoration(
    labelText: label,
    hintText: hintText,
    errorText: errorText,
    suffixText: suffixText,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    border: border,
    enabledBorder: border,
  );
}
