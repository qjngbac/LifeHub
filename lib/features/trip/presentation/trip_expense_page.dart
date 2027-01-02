import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/core/time/date_keys.dart';
import 'package:lifehub/features/attachment/presentation/attachment_panel.dart';
import 'package:lifehub/features/trip/data/trip_expense_repository.dart';
import 'package:lifehub/features/trip/data/trip_repository.dart';
import 'package:lifehub/shared/ui/keyboard_safe_form_dialog.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class TripExpensePage extends ConsumerWidget {
  const TripExpensePage({required this.tripId, super.key});
  final String tripId;

  Future<
      ({
        List<TripExpenseEntry> items,
        Map<String, int> totals,
        Map<String, Map<String, int>> payers,
      })> _loadAll(TripExpenseRepository repository) async {
    final items = await repository.list(tripId);
    final totals = <String, int>{};
    final payers = <String, Map<String, int>>{};
    for (final expense in items) {
      totals.update(
        expense.currency,
        (value) => value + expense.amountCents,
        ifAbsent: () => expense.amountCents,
      );
      final payer = expense.payer?.trim().isNotEmpty == true
          ? expense.payer!.trim()
          : tr('未填写');
      final byPayer = payers.putIfAbsent(expense.currency, () => {});
      byPayer.update(
        payer,
        (value) => value + expense.amountCents,
        ifAbsent: () => expense.amountCents,
      );
    }
    return (items: items, totals: totals, payers: payers);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final globalRefresh = ref.watch(refreshProvider);
    final repository = TripExpenseRepository(ref.read(databaseProvider));
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: Text(tr('旅行账单'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(context, ref, repository),
        icon: const Icon(Icons.add),
        label: Text(tr('记一笔')),
      ),
      body: FutureBuilder<
          ({
            List<TripExpenseEntry> items,
            Map<String, int> totals,
            Map<String, Map<String, int>> payers,
          })>(
        key: ValueKey('$tripId-$globalRefresh'),
        future: _loadAll(repository),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(tr('账单加载失败')),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => ref.read(refreshProvider.notifier).state++,
                    icon: const Icon(Icons.refresh),
                    label: Text(tr('重试')),
                  ),
                ],
              ),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final data = snapshot.data!;
          final values = data.items;

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
            children: [
              Card(
                elevation: 0,
                margin: const EdgeInsets.only(bottom: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(
                    color: scheme.outlineVariant.withValues(alpha: 0.5),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('合计'),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (data.totals.isEmpty)
                        Text(tr('暂无花费'))
                      else
                        for (final entry in data.totals.entries)
                          Text(
                            '${entry.key} ${(entry.value / 100).toStringAsFixed(2)}',
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: scheme.primary,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                      const SizedBox(height: 4),
                      Text(
                        tr('不同币种分开统计，不做隐式汇率换算。'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      if (data.payers.isNotEmpty) ...[
                        const Divider(height: 24),
                        Text(
                          tr('按付款人'),
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 6),
                        for (final currency in data.payers.entries)
                          for (final payer in currency.value.entries)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Text(
                                '${payer.key}：${currency.key} ${(payer.value / 100).toStringAsFixed(2)}',
                                style: const TextStyle(
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                      ],
                    ],
                  ),
                ),
              ),
              if (values.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(32),
                  child: Center(
                    child: Text(
                      tr('还没有记录花费'),
                      style: TextStyle(color: scheme.outline),
                    ),
                  ),
                )
              else
                for (final expense in values)
                  Card(
                    elevation: 0,
                    margin: const EdgeInsets.only(bottom: 8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                        color: scheme.outlineVariant.withValues(alpha: 0.45),
                      ),
                    ),
                    child: ListTile(
                      title: Text(
                        expense.title,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        '${_category(expense.category)} · ${_date(expense.expenseDate)}'
                        '${expense.payer == null ? '' : ' · ${expense.payer}'}',
                        style: const TextStyle(
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      trailing: Text(
                        '${expense.currency} ${(expense.amountCents / 100).toStringAsFixed(2)}',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: scheme.primary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      onTap: () =>
                          _expenseDetail(context, ref, repository, expense),
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }

  void _expenseDetail(
    BuildContext context,
    WidgetRef ref,
    TripExpenseRepository repository,
    TripExpenseEntry expense,
  ) {
    final scheme = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      expense.title,
                      style: Theme.of(sheetContext)
                          .textTheme
                          .titleLarge
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                  ),
                  IconButton(
                    tooltip: tr('编辑花费'),
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () {
                      Navigator.pop(sheetContext);
                      _openForm(context, ref, repository, current: expense);
                    },
                  ),
                  IconButton(
                    tooltip: tr('删除花费'),
                    icon: Icon(Icons.delete_outline, color: scheme.error),
                    onPressed: () async {
                      final confirmed = await showDialog<bool>(
                            context: sheetContext,
                            barrierDismissible: false,
                            builder: (ctx) => AlertDialog(
                              title: Text(tr('删除这条花费？')),
                              content: Text(tr('确定删除「{0}」吗？', [expense.title])),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx, false),
                                  child: Text(tr('取消')),
                                ),
                                FilledButton(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: scheme.error,
                                    foregroundColor: scheme.onError,
                                  ),
                                  onPressed: () => Navigator.pop(ctx, true),
                                  child: Text(tr('删除')),
                                ),
                              ],
                            ),
                          ) ??
                          false;
                      if (!confirmed) return;
                      await repository.delete(expense.id);
                      ref.read(refreshProvider.notifier).state++;
                      if (sheetContext.mounted) Navigator.pop(sheetContext);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '${expense.currency} ${(expense.amountCents / 100).toStringAsFixed(2)}',
                style: Theme.of(sheetContext).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: scheme.primary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                '${_category(expense.category)} · ${_date(expense.expenseDate)}'
                '${expense.payer?.trim().isNotEmpty == true ? ' · 付款人：${expense.payer}' : ''}',
              ),
              if (expense.notes?.trim().isNotEmpty == true) ...[
                const SizedBox(height: 8),
                Text(tr('备注：{0}', [expense.notes!])),
              ],
              const SizedBox(height: 12),
              AttachmentPanel(
                entityType: 'TRIP_EXPENSE',
                entityId: expense.id,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openForm(
    BuildContext context,
    WidgetRef ref,
    TripExpenseRepository repository, {
    TripExpenseEntry? current,
  }) async {
    final trip = await TripRepository(ref.read(databaseProvider)).get(tripId);
    if (!context.mounted) return;
    final draft = await showDialog<TripExpenseDraft>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _TripExpenseDialog(trip: trip, current: current),
    );
    if (draft == null) return;
    if (current == null) {
      await repository.create(draft);
    } else {
      await repository.update(current.id, draft);
    }
    ref.read(refreshProvider.notifier).state++;
  }
}

class _TripExpenseDialog extends StatefulWidget {
  const _TripExpenseDialog({required this.trip, this.current});
  final TripProfileEntry trip;
  final TripExpenseEntry? current;

  @override
  State<_TripExpenseDialog> createState() => _TripExpenseDialogState();
}

class _TripExpenseDialogState extends State<_TripExpenseDialog> {
  late final TextEditingController _title;
  late final TextEditingController _amount;
  late final TextEditingController _payer;
  late final TextEditingController _notes;
  late DateTime _date;
  late String _category;
  late String _currency;
  String? _error;

  static Map<String, String> get _currencies => {
    'CNY': tr('人民币（CNY）'),
    'USD': tr('美元（USD）'),
    'EUR': tr('欧元（EUR）'),
    'JPY': tr('日元（JPY）'),
  };

  @override
  void initState() {
    super.initState();
    final cur = widget.current;
    _title = TextEditingController(text: cur?.title ?? '');
    _amount = TextEditingController(
      text: cur == null ? '' : (cur.amountCents / 100).toStringAsFixed(2),
    );
    _payer = TextEditingController(text: cur?.payer ?? '');
    _notes = TextEditingController(text: cur?.notes ?? '');
    final start = DateKeys.fromLocalDateKey(widget.trip.startDate);
    final end = DateKeys.fromLocalDateKey(widget.trip.endDate);
    var initialDate =
        cur == null ? start : DateKeys.fromLocalDateKey(cur.expenseDate);
    if (initialDate.isBefore(start)) initialDate = start;
    if (initialDate.isAfter(end)) initialDate = end;
    _date = initialDate;
    _category = cur?.category ?? TripExpenseCategory.other;
    _currency = _currencies.containsKey(cur?.currency) ? cur!.currency : 'CNY';
  }

  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    _payer.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmedTitle = _title.text.trim();
    if (trimmedTitle.isEmpty) {
      setState(() => _error = tr('请输入花费项目名称'));
      return;
    }
    final parsed = double.tryParse(_amount.text.trim());
    if (parsed == null || parsed <= 0) {
      setState(() => _error = tr('请输入大于 0 的有效金额'));
      return;
    }
    final cents = (parsed * 100).round();
    if (cents <= 0) {
      setState(() => _error = tr('请输入大于 0 的有效金额'));
      return;
    }
    final payer = _payer.text.trim();
    final notes = _notes.text.trim();
    Navigator.pop(
      context,
      TripExpenseDraft(
        tripId: widget.trip.id,
        title: trimmedTitle,
        amountCents: cents,
        currency: _currency,
        expenseDate: _date,
        category: _category,
        payer: payer.isEmpty ? null : payer,
        notes: notes.isEmpty ? null : notes,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.current != null;
    final start = DateKeys.fromLocalDateKey(widget.trip.startDate);
    final end = DateKeys.fromLocalDateKey(widget.trip.endDate);
    return KeyboardSafeFormDialog(
      title: Text(isEdit ? tr('编辑花费') : tr('记录花费')),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _title,
            autofocus: !isEdit,
            decoration: InputDecoration(labelText: tr('项目')),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: tr('金额')),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _currency,
            decoration: InputDecoration(labelText: tr('币种')),
            items: _currencies.entries
                .map(
                  (entry) => DropdownMenuItem(
                    value: entry.key,
                    child: Text(entry.value),
                  ),
                )
                .toList(),
            onChanged: (value) {
              if (value != null) setState(() => _currency = value);
            },
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _category,
            decoration: InputDecoration(labelText: tr('分类')),
            items: TripExpenseCategory.values
                .map(
                  (value) => DropdownMenuItem(
                    value: value,
                    child: Text(_categoryName(value)),
                  ),
                )
                .toList(),
            onChanged: (value) {
              if (value != null) setState(() => _category = value);
            },
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _payer,
            decoration: InputDecoration(labelText: tr('付款人（可选）')),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _notes,
            decoration: InputDecoration(labelText: tr('备注（可选）')),
          ),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('日期')),
            subtitle: Text(DateFormat('yyyy-MM-dd').format(_date)),
            trailing: const Icon(Icons.calendar_today_outlined, size: 18),
            onTap: () async {
              final value = await showDatePicker(
                context: context,
                firstDate: start,
                lastDate: end,
                initialDate: _date,
              );
              if (value != null) setState(() => _date = value);
            },
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('取消')),
        ),
        FilledButton(onPressed: _submit, child: Text(tr('保存'))),
      ],
    );
  }
}

String _date(int key) =>
    DateFormat('MM-dd').format(DateKeys.fromLocalDateKey(key));

String _category(String value) => _categoryName(value);

String _categoryName(String value) => switch (value) {
      TripExpenseCategory.transport => tr('交通'),
      TripExpenseCategory.lodging => tr('住宿'),
      TripExpenseCategory.food => tr('餐饮'),
      TripExpenseCategory.ticket => tr('门票'),
      TripExpenseCategory.shopping => tr('购物'),
      _ => tr('其他'),
    };
