import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/core/time/time_zone_resolver.dart';
import 'package:lifehub/features/matches/application/match_import_service.dart';
import 'package:lifehub/features/matches/data/match_repository.dart';
import 'package:lifehub/features/matches/domain/match_models.dart';
import 'package:lifehub/features/matches/presentation/match_dialogs.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class MatchImportPreviewPage extends ConsumerStatefulWidget {
  const MatchImportPreviewPage({required this.preview, super.key});

  final MatchImportPreview preview;

  @override
  ConsumerState<MatchImportPreviewPage> createState() =>
      _MatchImportPreviewPageState();
}

class _MatchImportPreviewPageState
    extends ConsumerState<MatchImportPreviewPage> {
  late List<MatchImportPreviewRow> rows;

  @override
  void initState() {
    super.initState();
    rows = List.of(widget.preview.rows);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final selected = rows.where((row) => row.selected).length;
    final hasSelectedErrors = rows.any(
      (row) => row.selected && row.state == MatchPreviewState.invalid,
    );
    final allSelectableSelected =
        rows.isNotEmpty &&
        rows
            .where((row) => row.state != MatchPreviewState.invalid)
            .every((row) => row.selected);

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('导入预览')),
        actions: [
          TextButton(
            onPressed: selected == 0 || hasSelectedErrors ? null : _save,
            child: Text(tr('保存 {0} 条', [selected])),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
        children: [
          if (widget.preview.warnings.isNotEmpty)
            Card(
              elevation: 0,
              color: colorScheme.errorContainer.withValues(alpha: 0.7),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: colorScheme.error.withValues(alpha: 0.35),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 18,
                      color: colorScheme.onErrorContainer,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.preview.warnings.join('\n'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onErrorContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (rows.length > 1)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
              child: Row(
                children: [
                  Text(
                    tr('共识别 {0} 场 · 已选 {1} 场', [rows.length, selected]),
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () {
                      setState(() {
                        final target = !allSelectableSelected;
                        rows = [
                          for (final row in rows)
                            row.state == MatchPreviewState.invalid
                                ? row
                                : row.copyWith(selected: target),
                        ];
                      });
                    },
                    child: Text(allSelectableSelected ? tr('取消全选') : tr('全选可用')),
                  ),
                ],
              ),
            ),
          for (var index = 0; index < rows.length; index++)
            _PreviewCard(
              row: rows[index],
              onChanged: (value) => setState(() => rows[index] = value),
              onEdit: () => _edit(index),
              onRemove: () => setState(() => rows.removeAt(index)),
            ),
          if (rows.isEmpty)
            Padding(
              padding: EdgeInsets.all(40),
              child: Center(child: Text(tr('没有识别到可预览的比赛'))),
            ),
        ],
      ),
    );
  }

  Future<void> _save() async {
    final repository = MatchRepository(ref.read(databaseProvider));
    try {
      await MatchImportService().saveSelectedWithRepository(
        MatchImportPreview(rows: rows, warnings: widget.preview.warnings),
        repository,
      );
      if (mounted) Navigator.pop(context, true);
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  Future<void> _edit(int index) async {
    final current = rows[index];
    final draft = await showMatchDraftDialog(
      context,
      initial: current.draft,
      finished: current.draft.status == MatchStatuses.finished,
    );
    if (draft == null || !mounted) return;
    final issues = draft
        .validate(now: DateTime.now())
        .where((issue) => issue.severity == MatchIssueSeverity.error)
        .toList(growable: false);
    final duplicates = issues.isEmpty
        ? await MatchRepository(
            ref.read(databaseProvider),
          ).findPossibleDuplicates(draft)
        : const <MatchRecordEntry>[];
    if (!mounted) return;
    final duplicate = duplicates.isNotEmpty;
    setState(() {
      rows[index] = MatchImportPreviewRow(
        draft: draft,
        issues: issues,
        state: issues.isNotEmpty
            ? MatchPreviewState.invalid
            : duplicate
            ? MatchPreviewState.duplicate
            : MatchPreviewState.ready,
        possibleDuplicate: duplicate,
        existingId: duplicate ? duplicates.first.id : null,
        selected: !duplicate,
      );
    });
  }
}

class _PreviewCard extends StatelessWidget {
  const _PreviewCard({
    required this.row,
    required this.onChanged,
    required this.onEdit,
    required this.onRemove,
  });

  final MatchImportPreviewRow row;
  final ValueChanged<MatchImportPreviewRow> onChanged;
  final VoidCallback onEdit;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final draft = row.draft;
    final timezoneId = draft.timezoneId;
    final start =
        draft.startAt != null &&
            timezoneId != null &&
            TimeZoneResolver.isValid(timezoneId)
        ? TimeZoneResolver.atInstant(draft.startAt!, timezoneId)
        : null;
    final hasScore = draft.scoreA != null && draft.scoreB != null;
    final isInvalid = row.state == MatchPreviewState.invalid;
    final isFinished = draft.status == MatchStatuses.finished;

    final titleText = hasScore
        ? '${draft.participantA ?? '待填写'} ${draft.scoreA} : ${draft.scoreB} ${draft.participantB ?? '待填写'}'
        : '${draft.participantA ?? '待填写'} vs ${draft.participantB ?? '待填写'}';

    final metaParts = <String>[
      draft.sportType ?? tr('未填写运动'),
      if (draft.competition != null && draft.competition!.trim().isNotEmpty)
        draft.stageOrRound != null && draft.stageOrRound!.trim().isNotEmpty
            ? '${draft.competition} · ${draft.stageOrRound}'
            : draft.competition!
      else
        tr('未填写赛事'),
      if (start != null)
        '${DateFormat('yyyy-MM-dd HH:mm').format(start)} ($timezoneId)'
      else if (draft.matchDate != null)
        DateFormat('yyyy-MM-dd').format(draft.matchDate!),
      if (row.issues.isNotEmpty)
        row.issues.map((issue) => issue.message).join(' '),
      if (row.possibleDuplicate)
        row.selected ? tr('保存后更新已有比赛') : tr('可能已存在，默认跳过'),
    ];

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isInvalid
              ? colorScheme.error.withValues(alpha: 0.6)
              : colorScheme.outlineVariant.withValues(alpha: 0.55),
        ),
      ),
      child: Column(
        children: [
          CheckboxListTile(
            value: row.selected,
            onChanged: (value) =>
                onChanged(row.copyWith(selected: value ?? false)),
            title: Text(
              titleText,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                metaParts.join(' · '),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: isInvalid
                      ? colorScheme.error
                      : colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            secondary: row.possibleDuplicate
                ? Chip(
                    label: Text(tr('可能已存在'), style: TextStyle(fontSize: 11)),
                    visualDensity: VisualDensity.compact,
                  )
                : isFinished
                ? Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: (isDark
                              ? const Color(0xFF10B981)
                              : Colors.green)
                          .withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      tr('已完赛'),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? const Color(0xFF6EE7B7)
                            : const Color(0xFF15803D),
                      ),
                    ),
                  )
                : null,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton.icon(
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_outlined, size: 17),
                  label: Text(tr('编辑')),
                ),
                TextButton.icon(
                  onPressed: onRemove,
                  icon: const Icon(Icons.remove_circle_outline, size: 17),
                  label: Text(tr('移除')),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
