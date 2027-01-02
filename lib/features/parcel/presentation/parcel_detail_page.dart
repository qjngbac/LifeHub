import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/notifications/notification_service.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/parcel/data/parcel_repository.dart';
import 'package:lifehub/features/parcel/presentation/parcel_form_style.dart';
import 'package:lifehub/features/parcel/presentation/parcels_page.dart';
import 'package:lifehub/features/relations/domain/related_entity.dart';
import 'package:lifehub/features/relations/presentation/entity_relations_panel.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class ParcelDetailPage extends ConsumerStatefulWidget {
  const ParcelDetailPage({super.key, required this.parcelId});
  final String parcelId;
  @override
  ConsumerState<ParcelDetailPage> createState() => _ParcelDetailPageState();
}

class _ParcelDetailPageState extends ConsumerState<ParcelDetailPage> {
  int revision = 0;

  void _notifyRefresh() {
    ref.read(refreshProvider.notifier).state++;
    if (mounted) setState(() => revision++);
  }

  @override
  Widget build(BuildContext context) {
    final globalRefresh = ref.watch(refreshProvider);
    final repository = ParcelRepository(ref.read(databaseProvider));
    return FutureBuilder<ParcelEntry>(
      key: ValueKey('$revision-$globalRefresh'),
      future: repository.get(widget.parcelId),
      builder: (context, snapshot) {
        final parcel = snapshot.data;
        if (snapshot.hasError ||
            (snapshot.connectionState == ConnectionState.done &&
                (parcel == null || parcel.deletedAt != null))) {
          return Scaffold(
            appBar: AppBar(title: Text(tr('快递详情'))),
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    snapshot.hasError ? tr('加载失败，记录可能不存在或已删除') : tr('记录不存在或已删除'),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => setState(() => revision++),
                    icon: const Icon(Icons.refresh),
                    label: Text(tr('重试')),
                  ),
                ],
              ),
            ),
          );
        }
        if (parcel == null) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final isDark = theme.brightness == Brightness.dark;
        final now = DateTime.now();
        final hint = pickupDeadlineHint(
          status: parcel.status,
          pickupDeadline: parcel.pickupDeadline,
          arrivedAt: parcel.arrivedAt,
          now: now,
        );
        final canAdvance = parcel.status == ParcelStatus.inTransit.dbValue ||
            parcel.status == ParcelStatus.ready.dbValue;
        final canRevertToReady =
            parcel.status == ParcelStatus.collected.dbValue ||
                parcel.status == ParcelStatus.returned.dbValue;
        final hasDetailInfo = (parcel.pickupCode?.isNotEmpty == true) ||
            (parcel.trackingNumber?.isNotEmpty == true) ||
            (parcel.carrier?.isNotEmpty == true) ||
            (parcel.notes?.isNotEmpty == true) ||
            parcel.pickupDeadline != null ||
            parcel.arrivedAt != null;

        final collectedColor =
            isDark ? const Color(0xFF34D399) : const Color(0xFF059669);
        final statusColor = parcel.status == ParcelStatus.collected.dbValue
            ? collectedColor
            : parcel.status == ParcelStatus.returned.dbValue
                ? scheme.error
                : scheme.primary;

        return Scaffold(
          appBar: AppBar(
            title: Text(parcel.title),
            actions: [
              IconButton(
                tooltip: tr('编辑'),
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => _action(repository, parcel, 'edit'),
              ),
              PopupMenuButton<String>(
                onSelected: (value) => _action(repository, parcel, value),
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'edit', child: Text(tr('编辑'))),
                  if (canRevertToReady)
                    PopupMenuItem(
                      value: 'revert_ready',
                      child: Text(tr('撤回为待取件')),
                    ),
                  if (parcel.status != ParcelStatus.returned.dbValue)
                    PopupMenuItem(value: 'return', child: Text(tr('标记退回'))),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text(
                      tr('删除'),
                      style: TextStyle(color: scheme.error),
                    ),
                  ),
                ],
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // ① 状态 + 倒计时 + 主操作
              Card(
                elevation: 0,
                margin: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(
                    color: scheme.outlineVariant.withValues(alpha: 0.45),
                    width: 0.8,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 10,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                parcel.status == ParcelStatus.ready.dbValue
                                    ? Icons.markunread_mailbox_outlined
                                    : parcel.status ==
                                            ParcelStatus.collected.dbValue
                                        ? Icons.check_circle_outline
                                        : parcel.status ==
                                                ParcelStatus.returned.dbValue
                                            ? Icons.undo_outlined
                                            : Icons.local_shipping_outlined,
                                color: statusColor,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                parcelStatusLabel(parcel.status),
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                          if (hint != null)
                            ParcelStatusBadge(text: hint.text, tone: hint.tone),
                        ],
                      ),
                      if (canAdvance) ...[
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: () async {
                              await repository.advance(parcel.id);
                              await NotificationService.instance.rebuildFuture(
                                ref.read(databaseProvider),
                              );
                              _notifyRefresh();
                            },
                            icon: const Icon(Icons.arrow_forward),
                            label: Text(
                              parcel.status == ParcelStatus.inTransit.dbValue
                                  ? tr('到达取件点')
                                  : tr('标记已取件'),
                            ),
                          ),
                        ),
                      ] else if (canRevertToReady) ...[
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: () =>
                                _action(repository, parcel, 'revert_ready'),
                            icon: const Icon(Icons.restore, size: 18),
                            label: Text(tr('撤回为待取件')),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              // ② 明细：仅当有明细时展示，避免空壳卡片
              if (hasDetailInfo) ...[
                Card(
                  elevation: 0,
                  margin: EdgeInsets.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                      color: scheme.outlineVariant.withValues(alpha: 0.45),
                      width: 0.8,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr('取件信息'),
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 6),
                        if (parcel.pickupCode?.isNotEmpty == true)
                          _CopyRow(
                            icon: Icons.qr_code_2,
                            label: tr('取件码'),
                            value: parcel.pickupCode!,
                            emphasize: true,
                          ),
                        if (parcel.trackingNumber?.isNotEmpty == true)
                          _CopyRow(
                            icon: Icons.confirmation_number_outlined,
                            label: tr('快递单号'),
                            value: parcel.trackingNumber!,
                          ),
                        if (parcel.carrier?.isNotEmpty == true)
                          _InfoRow(
                            icon: Icons.local_shipping_outlined,
                            label: tr('快递公司'),
                            value: parcel.carrier!,
                          ),
                        if (parcel.notes?.isNotEmpty == true)
                          _InfoRow(
                            icon: Icons.notes_outlined,
                            label: tr('物品信息'),
                            value: parcel.notes!,
                          ),
                        if (parcel.pickupDeadline != null)
                          _InfoRow(
                            icon: Icons.event_outlined,
                            label: tr('取件截止'),
                            value: DateFormat('yyyy-MM-dd HH:mm').format(
                              DateTime.fromMillisecondsSinceEpoch(
                                parcel.pickupDeadline!,
                              ),
                            ),
                          ),
                        if (parcel.arrivedAt != null)
                          _InfoRow(
                            icon: Icons.login_outlined,
                            label: tr('到达时间'),
                            value: DateFormat('yyyy-MM-dd HH:mm').format(
                              DateTime.fromMillisecondsSinceEpoch(
                                parcel.arrivedAt!,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              EntityRelationsPanel(
                entity: EntityReference(type: 'PARCEL', id: parcel.id),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _action(
    ParcelRepository repository,
    ParcelEntry parcel,
    String action,
  ) async {
    if (action == 'edit') {
      final draft = await showParcelForm(context, current: parcel);
      if (draft != null) {
        await repository.update(parcel.id, draft);
        await NotificationService.instance
            .rebuildFuture(ref.read(databaseProvider));
        _notifyRefresh();
      }
      return;
    }
    if (action == 'revert_ready') {
      await repository.markReady(parcel.id);
      await NotificationService.instance
          .rebuildFuture(ref.read(databaseProvider));
      _notifyRefresh();
      return;
    }
    if (action == 'return') {
      await repository.markReturned(parcel.id);
      await NotificationService.instance
          .rebuildFuture(ref.read(databaseProvider));
      _notifyRefresh();
      return;
    }
    final scheme = Theme.of(context).colorScheme;
    final yes = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            title: Text(tr('删除这条快递记录？')),
            content: Text(tr('确定删除「{0}」吗？删除后将不再出现在快递列表与提醒中。', [parcel.title])),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr('取消')),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: scheme.error,
                  foregroundColor: scheme.onError,
                ),
                onPressed: () => Navigator.pop(context, true),
                child: Text(tr('删除')),
              ),
            ],
          ),
        ) ??
        false;
    if (!yes) return;
    await repository.delete(parcel.id);
    await NotificationService.instance
        .rebuildFuture(ref.read(databaseProvider));
    ref.read(refreshProvider.notifier).state++;
    if (mounted) Navigator.pop(context);
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              icon,
              size: 17,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 68),
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 可一键复制的关键信息（取件码 / 单号）。
class _CopyRow extends StatelessWidget {
  const _CopyRow({
    required this.icon,
    required this.label,
    required this.value,
    this.emphasize = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool emphasize;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              icon,
              size: 17,
              color: emphasize ? theme.colorScheme.primary : null,
            ),
          ),
          const SizedBox(width: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 68),
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: SelectableText(
              value,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: emphasize ? FontWeight.bold : null,
                letterSpacing: emphasize ? 0.6 : null,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          IconButton(
            tooltip: tr('复制{0}', [label]),
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.copy_outlined, size: 16),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: value));
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(SnackBar(content: Text(tr('已复制{0}', [label]))));
            },
          ),
        ],
      ),
    );
  }
}
