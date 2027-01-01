import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/notifications/notification_service.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/parcel/data/parcel_repository.dart';
import 'package:lifehub/features/parcel/domain/parcel_text_parser.dart';
import 'package:lifehub/features/parcel/presentation/parcel_detail_page.dart';
import 'package:lifehub/features/parcel/presentation/parcel_form_style.dart';
import 'package:lifehub/shared/ui/actionable_empty_state.dart';
import 'package:lifehub/shared/ui/keyboard_safe_form_dialog.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class ParcelsPage extends ConsumerStatefulWidget {
  const ParcelsPage({super.key});
  @override
  ConsumerState<ParcelsPage> createState() => _ParcelsPageState();
}

class _ParcelsPageState extends ConsumerState<ParcelsPage> {
  final TextEditingController _searchController = TextEditingController();
  var revision = 0;
  var query = '';
  var statusFilter = 'ALL';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _notifyRefresh() {
    ref.read(refreshProvider.notifier).state++;
    if (mounted) setState(() => revision++);
  }

  @override
  Widget build(BuildContext context) {
    final globalRefresh = ref.watch(refreshProvider);
    final repository = ParcelRepository(ref.read(databaseProvider));
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('快递与取件')),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _add(repository),
        icon: const Icon(Icons.add),
        label: Text(tr('快递')),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: SearchBar(
              controller: _searchController,
              elevation: const WidgetStatePropertyAll(0),
              backgroundColor: WidgetStatePropertyAll(
                scheme.surfaceContainerHighest.withValues(alpha: 0.45),
              ),
              side: WidgetStatePropertyAll(
                BorderSide(
                  color: scheme.outlineVariant.withValues(alpha: 0.55),
                  width: 0.8,
                ),
              ),
              hintText: tr('搜索物品、单号或取件码'),
              leading: const Icon(Icons.search),
              trailing: [
                if (query.isNotEmpty)
                  IconButton(
                    tooltip: tr('清空搜索'),
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () {
                      _searchController.clear();
                      setState(() => query = '');
                    },
                  ),
              ],
              onChanged: (value) => setState(() => query = value),
            ),
          ),
          Expanded(
            child: FutureBuilder<List<ParcelEntry>>(
              key: ValueKey('$revision:$globalRefresh:$query'),
              future: repository.search(query),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(tr('加载快递记录失败')),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: () => setState(() => revision++),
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
                int statusPriority(String status) => switch (status) {
                      'READY' => 0,
                      'IN_TRANSIT' => 1,
                      'COLLECTED' => 2,
                      'RETURNED' => 3,
                      _ => 4,
                    };
                final allRows = List<ParcelEntry>.from(snapshot.data!)
                  ..sort((a, b) {
                    final pa = statusPriority(a.status);
                    final pb = statusPriority(b.status);
                    if (pa != pb) return pa.compareTo(pb);
                    // 同为待取件时，有截止时间者优先且按最紧急（已超时/即将到期）升序
                    if (a.status == 'READY' && b.status == 'READY') {
                      final da = a.pickupDeadline;
                      final db = b.pickupDeadline;
                      if (da != null && db != null && da != db) {
                        return da.compareTo(db);
                      }
                      if (da != null && db == null) return -1;
                      if (da == null && db != null) return 1;
                    }
                    return b.updatedAt.compareTo(a.updatedAt);
                  });
                final rows = statusFilter == 'ALL'
                    ? allRows
                    : allRows
                        .where((row) => row.status == statusFilter)
                        .toList();
                final readyRows = allRows
                    .where((row) => row.status == ParcelStatus.ready.dbValue)
                    .toList();
                final readyCount = readyRows.length;
                final isSearching = query.trim().isNotEmpty;

                return Column(
                  children: [
                    _buildFilterBar(allRows),
                    const SizedBox(height: 6),
                    if ((statusFilter == 'ALL' || statusFilter == 'READY') &&
                        readyCount > 0)
                      Container(
                        margin: const EdgeInsets.fromLTRB(16, 2, 16, 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: scheme.primary.withValues(alpha: 0.25),
                            width: 0.9,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.inventory_2_outlined,
                              size: 20,
                              color: scheme.primary,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                isSearching
                                    ? tr('当前匹配 {0} 个待取件包裹', [readyCount])
                                    : tr('有 {0} 个包裹等待取件', [readyCount]),
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: scheme.primary,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 8),
                              ),
                              onPressed: () => _markCollectedBatch(
                                repository,
                                readyRows,
                                isSearching: isSearching,
                              ),
                              child: Text(isSearching ? tr('标记当前已取') : tr('全部已取')),
                            ),
                          ],
                        ),
                      ),
                    Expanded(
                      child: rows.isEmpty
                          ? _EmptyState(
                              nothingAtAll: allRows.isEmpty && !isSearching,
                              isSearching: isSearching,
                              filter: statusFilter,
                              onClearFilter: () {
                                _searchController.clear();
                                setState(() {
                                  query = '';
                                  statusFilter = 'ALL';
                                });
                              },
                              onAdd: () => _add(repository),
                            )
                          : ListView(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 88),
                              children: [
                                for (final row in rows)
                                  _buildCard(repository, row),
                              ],
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterBar(List<ParcelEntry> allRows) {
    final counts = {
      'ALL': allRows.length,
      'READY':
          allRows.where((r) => r.status == ParcelStatus.ready.dbValue).length,
      'IN_TRANSIT': allRows
          .where((r) => r.status == ParcelStatus.inTransit.dbValue)
          .length,
      'COLLECTED': allRows
          .where((r) => r.status == ParcelStatus.collected.dbValue)
          .length,
      'RETURNED': allRows
          .where((r) => r.status == ParcelStatus.returned.dbValue)
          .length,
    };

    final filters = [
      ('ALL', tr('全部')),
      ('READY', tr('待取件')),
      ('IN_TRANSIT', tr('运输中')),
      ('COLLECTED', tr('已取件')),
      ('RETURNED', tr('已退回')),
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          for (final entry in filters) ...[
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                showCheckmark: false,
                label: Text('${entry.$2} ${counts[entry.$1] ?? 0}'),
                selected: statusFilter == entry.$1,
                onSelected: (_) => setState(() => statusFilter = entry.$1),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCard(ParcelRepository repository, ParcelEntry row) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final hint = pickupDeadlineHint(
      status: row.status,
      pickupDeadline: row.pickupDeadline,
      arrivedAt: row.arrivedAt,
      now: DateTime.now(),
    );
    final carrier = (row.carrier ?? '').trim();
    final notes = (row.notes ?? '').trim();
    final tracking = (row.trackingNumber ?? '').trim();
    final isReady = row.status == ParcelStatus.ready.dbValue;
    final isCollected = row.status == ParcelStatus.collected.dbValue;
    final isReturned = row.status == ParcelStatus.returned.dbValue;
    final actionable = row.status == ParcelStatus.inTransit.dbValue || isReady;

    final collectedColor =
        isDark ? const Color(0xFF34D399) : const Color(0xFF059669);
    final statusColor = isReady
        ? scheme.primary
        : isCollected
            ? collectedColor
            : isReturned
                ? scheme.error
                : scheme.primary;

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 5),
      elevation: 0,
      color: isReady
          ? scheme.primaryContainer.withValues(alpha: isDark ? 0.14 : 0.12)
          : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isReady
              ? scheme.primary.withValues(alpha: 0.4)
              : scheme.outlineVariant.withValues(alpha: 0.45),
          width: isReady ? 1.1 : 0.8,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ParcelDetailPage(parcelId: row.id),
            ),
          );
          if (mounted) setState(() => revision++);
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      isReady
                          ? Icons.markunread_mailbox_outlined
                          : isCollected
                              ? Icons.check_circle_outline
                              : isReturned
                                  ? Icons.undo_outlined
                                  : Icons.local_shipping_outlined,
                      size: 20,
                      color: statusColor,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          row.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            height: 1.25,
                          ),
                        ),
                        if (hint != null) ...[
                          const SizedBox(height: 4),
                          ParcelStatusBadge(text: hint.text, tone: hint.tone),
                        ],
                        if (carrier.isNotEmpty || tracking.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              if (carrier.isNotEmpty)
                                Flexible(
                                  child: Text(
                                    carrier,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      fontWeight: FontWeight.w600,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              if (carrier.isNotEmpty && tracking.isNotEmpty)
                                Text(
                                  ' · ',
                                  style: TextStyle(
                                    color: scheme.outlineVariant,
                                  ),
                                ),
                              if (tracking.isNotEmpty)
                                Expanded(
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(4),
                                    onTap: () {
                                      Clipboard.setData(
                                        ClipboardData(text: tracking),
                                      );
                                      ScaffoldMessenger.of(context)
                                        ..hideCurrentSnackBar()
                                        ..showSnackBar(
                                          SnackBar(
                                            content: Text(tr('已复制单号: {0}', [tracking])),
                                            duration:
                                                const Duration(seconds: 1),
                                          ),
                                        );
                                    },
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Flexible(
                                          child: Text(
                                            tracking,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.bodySmall
                                                ?.copyWith(
                                              color: scheme.outline,
                                              fontFeatures: const [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        Icon(
                                          Icons.copy,
                                          size: 11,
                                          color: scheme.outline,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (actionable)
                    FilledButton.tonal(
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      onPressed: () async {
                        await repository.advance(row.id);
                        await NotificationService.instance
                            .rebuildFuture(ref.read(databaseProvider));
                        _notifyRefresh();
                      },
                      child: Text(
                        row.status == ParcelStatus.inTransit.dbValue
                            ? tr('已到件')
                            : tr('取件'),
                      ),
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: ParcelStatusBadge(
                        text: parcelStatusLabel(row.status),
                        tone: isReturned ? 2 : 0,
                      ),
                    ),
                ],
              ),
              if (row.pickupCode?.isNotEmpty == true) ...[
                const SizedBox(height: 8),
                _pickupCodeChip(code: row.pickupCode!, isReady: isReady),
              ],
              if (notes.isNotEmpty) ...[
                const SizedBox(height: 6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.place_outlined,
                      size: 14,
                      color: scheme.outline,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        notes,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.outline,
                          height: 1.3,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _pickupCodeChip({required String code, required bool isReady}) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () {
        Clipboard.setData(ClipboardData(text: code));
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(tr('已复制取件码: {0}', [code])),
              duration: const Duration(seconds: 1),
            ),
          );
      },
      child: Container(
        constraints: const BoxConstraints(maxWidth: double.infinity),
        padding: EdgeInsets.symmetric(
          horizontal: isReady ? 12 : 8,
          vertical: isReady ? 8 : 5,
        ),
        decoration: BoxDecoration(
          color: isReady
              ? scheme.primaryContainer
              : scheme.surfaceContainerHighest.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(10),
          border: isReady
              ? Border.all(
                  color: scheme.primary.withValues(alpha: 0.35),
                  width: 1,
                )
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.qr_code_2,
              size: isReady ? 19 : 15,
              color: isReady ? scheme.primary : scheme.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Text(
              tr('取件码'),
              style: TextStyle(
                fontSize: isReady ? 12 : 11,
                fontWeight: FontWeight.w600,
                color: isReady ? scheme.primary : scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                code,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: isReady ? 17 : 13,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.0,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: isReady
                      ? scheme.onPrimaryContainer
                      : scheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              Icons.copy,
              size: isReady ? 14 : 12,
              color: isReady ? scheme.primary : scheme.outline,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _markCollectedBatch(
    ParcelRepository repository,
    List<ParcelEntry> targets, {
    required bool isSearching,
  }) async {
    final count = targets.length;
    final confirm = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(isSearching ? tr('标记当前匹配已取') : tr('全部标记已取')),
        content: Text(
          isSearching
              ? tr('确定将当前搜索命中的 {0} 个待取件包裹标记为“已取件”吗？', [count])
              : tr('确定将当前全部 {0} 个待取件包裹标记为“已取件”吗？', [count]),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('取消')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('确定')),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    if (isSearching) {
      await repository.markIdsCollected(targets.map((e) => e.id));
    } else {
      await repository.markAllCollected();
    }
    await NotificationService.instance
        .rebuildFuture(ref.read(databaseProvider));
    _notifyRefresh();
  }

  Future<void> _add(ParcelRepository repository) async {
    final draft = await showParcelForm(context);
    if (draft == null) return;
    await repository.create(draft);
    await NotificationService.instance
        .rebuildFuture(ref.read(databaseProvider));
    if (!mounted) return;
    _notifyRefresh();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(tr('已添加「{0}」', [draft.title]))));
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.nothingAtAll,
    required this.isSearching,
    required this.filter,
    required this.onClearFilter,
    required this.onAdd,
  });

  final bool nothingAtAll;
  final bool isSearching;
  final String filter;
  final VoidCallback onClearFilter;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (nothingAtAll) {
      return ActionableEmptyState(
        icon: Icons.local_shipping_outlined,
        title: tr('还没有快递记录'),
        message: tr('添加后可按“运输中 → 待取件 → 已取件”更新状态'),
        actionLabel: tr('立即添加'),
        onAction: onAdd,
      );
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.filter_alt_off_outlined,
              size: 56,
              color: theme.colorScheme.outlineVariant,
            ),
            const SizedBox(height: 14),
            Text(tr('没有相关的快递记录'), style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(
              isSearching
                  ? tr('没有匹配当前关键词的快递')
                  : (filter == 'READY' ? tr('当前没有待取件的包裹') : tr('换个筛选条件看看')),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.outline,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.tonalIcon(
              onPressed: onClearFilter,
              icon: const Icon(Icons.visibility_outlined),
              label: Text(tr('查看全部')),
            ),
          ],
        ),
      ),
    );
  }
}

Future<ParcelDraft?> showParcelForm(
  BuildContext context, {
  ParcelEntry? current,
}) {
  return showDialog<ParcelDraft>(
    context: context,
    barrierDismissible: false,
    builder: (context) => _ParcelFormDialog(current: current),
  );
}

/// 独立 StatefulWidget 对话框，确保所有 TextEditingController 严格在 dispose() 中释放。
class _ParcelFormDialog extends StatefulWidget {
  const _ParcelFormDialog({this.current});

  final ParcelEntry? current;

  @override
  State<_ParcelFormDialog> createState() => _ParcelFormDialogState();
}

class _ParcelFormDialogState extends State<_ParcelFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _title;
  late final TextEditingController _info;
  late final TextEditingController _code;
  late final TextEditingController _carrier;
  late final TextEditingController _tracking;
  late ParcelStatus _status;
  DateTime? _deadline;
  String? _deadlineError;

  @override
  void initState() {
    super.initState();
    final current = widget.current;
    _title = TextEditingController(text: current?.title);
    _info = TextEditingController(text: current?.notes);
    _code = TextEditingController(text: current?.pickupCode);
    _carrier = TextEditingController(text: current?.carrier);
    _tracking = TextEditingController(text: current?.trackingNumber);
    _status = current == null
        ? ParcelStatus.inTransit
        : ParcelStatus.values.firstWhere(
            (value) => value.dbValue == current.status,
            orElse: () => ParcelStatus.inTransit,
          );
    _deadline = current?.pickupDeadline == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(current!.pickupDeadline!);
  }

  @override
  void dispose() {
    _title.dispose();
    _info.dispose();
    _code.dispose();
    _carrier.dispose();
    _tracking.dispose();
    super.dispose();
  }

  Future<void> _pasteFromClipboard() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (!mounted) return;
    if (text == null || text.trim().isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(tr('剪贴板中没有内容'))));
      return;
    }
    final parsed = ParcelTextParser.parse(text);
    final hasFound = parsed.pickupCode != null ||
        parsed.trackingNumber != null ||
        parsed.carrier != null;
    setState(() {
      if (parsed.pickupCode != null) {
        _code.text = parsed.pickupCode!;
        _status = ParcelStatus.ready;
      }
      if (parsed.trackingNumber != null) {
        _tracking.text = parsed.trackingNumber!;
      }
      if (parsed.carrier != null && _carrier.text.trim().isEmpty) {
        _carrier.text = parsed.carrier!;
      }
      if (_title.text.trim().isEmpty) {
        _title.text = tr('{0}快递', [parsed.carrier ?? tr('包裹')]);
      }
      if (parsed.station != null && _info.text.trim().isEmpty) {
        _info.text = parsed.station!;
      } else if (_info.text.trim().isEmpty) {
        _info.text = text.trim();
      }
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            hasFound
                ? tr('已自动识别：{0}{1}', [parsed.carrier ?? tr('快递'), parsed.pickupCode != null ? tr(' · 取件码 {0}', [parsed.pickupCode]) : ''])
                : tr('已将剪贴板内容填入备注'),
          ),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  void _save() {
    if (_formKey.currentState?.validate() != true) return;
    final current = widget.current;
    final existingArrival = current?.arrivedAt == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(current!.arrivedAt!);
    if (existingArrival != null &&
        _deadline != null &&
        _deadline!.isBefore(existingArrival)) {
      setState(() => _deadlineError = tr('取件截止时间不能早于包裹到达时间'));
      return;
    }

    Navigator.pop(
      context,
      ParcelDraft(
        title: _title.text,
        carrier: _carrier.text,
        trackingNumber: _tracking.text,
        pickupCode: _code.text,
        notes: _info.text,
        status: _status,
        expectedAt: current?.expectedAt == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(current!.expectedAt!),
        arrivedAt: existingArrival,
        pickupDeadline: _deadline,
        locationId: current?.locationId,
        sensitive: current?.sensitive ?? false,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.current;
    return KeyboardSafeFormDialog(
      title: Text(current == null ? tr('添加快递') : tr('编辑快递')),
      body: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            OutlinedButton.icon(
              onPressed: _pasteFromClipboard,
              icon: const Icon(Icons.content_paste),
              label: Text(tr('从剪贴板智能识别取件码 / 单号')),
            ),
            ParcelSectionLabel(tr('物品')),
            TextFormField(
              controller: _title,
              autofocus: current == null,
              decoration: parcelFieldDecoration(context, label: tr('物品名称')),
              validator: (value) =>
                  (value ?? '').trim().isEmpty ? tr('请输入物品名称') : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _info,
              minLines: 1,
              maxLines: null,
              decoration: parcelFieldDecoration(
                context,
                label: tr('物品信息 / 驿站地址'),
                hint: tr('选填，例如“顺丰到付”或“北门菜鸟驿站”'),
              ),
            ),
            ParcelSectionLabel(tr('物流')),
            TextFormField(
              controller: _carrier,
              decoration: parcelFieldDecoration(
                context,
                label: tr('快递公司 / 驿站'),
                hint: tr('选填，例如 顺丰 / 菜鸟驿站 / 丰巢'),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _tracking,
              decoration: parcelFieldDecoration(
                context,
                label: tr('快递单号'),
                hint: tr('选填，查件投诉会用到'),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _code,
              decoration: parcelFieldDecoration(
                context,
                label: tr('取件码'),
                hint: tr('选填，例如 3-2-104 或 882910'),
              ),
            ),
            ParcelSectionLabel(tr('状态与期限')),
            DropdownButtonFormField<ParcelStatus>(
              initialValue: _status,
              decoration: parcelFieldDecoration(context, label: tr('状态')),
              items: [
                DropdownMenuItem(
                  value: ParcelStatus.inTransit,
                  child: Text(tr('运输中')),
                ),
                DropdownMenuItem(
                  value: ParcelStatus.ready,
                  child: Text(tr('待取件')),
                ),
                DropdownMenuItem(
                  value: ParcelStatus.collected,
                  child: Text(tr('已取件')),
                ),
                DropdownMenuItem(
                  value: ParcelStatus.returned,
                  child: Text(tr('已退回')),
                ),
              ],
              onChanged: (value) =>
                  setState(() => _status = value ?? _status),
            ),
            const SizedBox(height: 12),
            ParcelDeadlineField(
              label: tr('取件截止（可选）'),
              value: _deadline,
              onChanged: (value) => setState(() {
                _deadline = value;
                _deadlineError = null;
              }),
            ),
            if (_deadlineError != null)
              Padding(
                padding: const EdgeInsets.only(top: 6, left: 4),
                child: Text(
                  _deadlineError!,
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('取消')),
        ),
        FilledButton(
          onPressed: _save,
          child: Text(tr('保存')),
        ),
      ],
    );
  }
}

String parcelStatusLabel(String value) => _status(value);
String _status(String value) => switch (value) {
      'IN_TRANSIT' => tr('运输中'),
      'READY' => tr('待取件'),
      'COLLECTED' => tr('已取件'),
      'RETURNED' => tr('已退回'),
      _ => tr('已归档')
    };
