import 'package:flutter/material.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/features/reading/data/reading_repository.dart';
import 'package:lifehub/features/reading/domain/reading_models.dart';
import 'package:lifehub/shared/ui/keyboard_safe_form_dialog.dart';
import 'package:lifehub/l10n/app_localizations.dart';

Future<ReadingDraft?> showReadingForm(
  BuildContext context, {
  ReadingItemEntry? current,
}) {
  return showDialog<ReadingDraft>(
    context: context,
    barrierDismissible: false,
    builder: (context) => ReadingFormDialog(current: current),
  );
}

/// 独立生命周期安全的阅读进度微调弹窗（列表页与详情页共用，避免控制器泄漏）。
Future<int?> showReadingProgressDialog(
  BuildContext context, {
  required ReadingItemEntry item,
  String? titlePrefix,
}) {
  return showDialog<int>(
    context: context,
    builder: (ctx) => _ReadingProgressDialog(
      item: item,
      titlePrefix: titlePrefix ?? tr('更新'),
    ),
  );
}

class _ReadingProgressDialog extends StatefulWidget {
  const _ReadingProgressDialog({
    required this.item,
    required this.titlePrefix,
  });

  final ReadingItemEntry item;
  final String titlePrefix;

  @override
  State<_ReadingProgressDialog> createState() => _ReadingProgressDialogState();
}

class _ReadingProgressDialogState extends State<_ReadingProgressDialog> {
  late final TextEditingController _ctrl;
  String? _errorText;

  int? get _effectiveTotal => widget.item.progressUnit == 'PERCENT'
      ? (widget.item.totalProgress ?? 100)
      : widget.item.totalProgress;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: '${widget.item.currentProgress}');
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final unit = readingUnitLabel(widget.item.progressUnit);
    final val = int.tryParse(_ctrl.text.trim());
    if (val == null || val < 0) {
      setState(() => _errorText = tr('请输入大于或等于 0 的有效数字'));
      return;
    }
    final total = _effectiveTotal;
    if (total != null && total > 0 && val > total) {
      setState(
        () => _errorText = tr('输入进度 ({0}) 不能超过全书总数 ({1} {2})', [val, total, unit]),
      );
      return;
    }
    Navigator.pop(context, val);
  }

  @override
  Widget build(BuildContext context) {
    final unit = readingUnitLabel(widget.item.progressUnit);
    final total = _effectiveTotal;
    return AlertDialog(
      title: Text(tr('{0}《{1}》进度', [widget.titlePrefix, widget.item.title])),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (total != null && total > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                tr('全书共 {0} {1}', [total, unit]),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
            ),
          TextField(
            controller: _ctrl,
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: tr('当前已读进度'),
              border: const OutlineInputBorder(),
              suffixText: unit,
              errorText: _errorText,
            ),
            onSubmitted: (_) => _submit(),
            onChanged: (_) {
              if (_errorText != null) {
                setState(() => _errorText = null);
              }
            },
          ),
          if (total != null && total > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: TextButton.icon(
                icon: const Icon(Icons.check_circle_outline, size: 16),
                label: Text(tr('设为已读完 ({0} {1})', [total, unit])),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                ),
                onPressed: () {
                  _ctrl.text = '$total';
                  setState(() => _errorText = null);
                },
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('取消')),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(tr('保存')),
        ),
      ],
    );
  }
}

class ReadingFormDialog extends StatefulWidget {
  const ReadingFormDialog({super.key, this.current});

  final ReadingItemEntry? current;

  @override
  State<ReadingFormDialog> createState() => _ReadingFormDialogState();
}

class _ReadingFormDialogState extends State<ReadingFormDialog> {
  late final TextEditingController _title;
  late final TextEditingController _author;
  late final TextEditingController _currentProgress;
  late final TextEditingController _totalProgress;
  late final TextEditingController _ratingController;
  late final TextEditingController _notes;

  late ReadingType _type;
  late ReadingUnit _unit;
  late ReadingStatus _status;
  String? _error;

  @override
  void initState() {
    super.initState();
    final current = widget.current;
    _title = TextEditingController(text: current?.title);
    _author = TextEditingController(text: current?.author);
    _currentProgress = TextEditingController(
      text: current != null && current.currentProgress > 0
          ? current.currentProgress.toString()
          : '',
    );
    _totalProgress =
        TextEditingController(text: current?.totalProgress?.toString() ?? '');
    _ratingController = TextEditingController(
      text: current?.rating != null ? current!.rating.toString() : '',
    );
    _notes = TextEditingController(text: current?.notes);

    _type = current == null
        ? ReadingType.novel
        : ReadingType.values.firstWhere(
            (value) => value.name.toUpperCase() == current.readingType,
            orElse: () => ReadingType.novel,
          );

    _unit = current == null
        ? ReadingUnit.chapter
        : ReadingUnit.values.firstWhere(
            (value) => value.name.toUpperCase() == current.progressUnit,
            orElse: () => ReadingUnit.chapter,
          );

    _status = current == null
        ? ReadingStatus.reading
        : ReadingStatus.values.firstWhere(
            (value) => value.dbValue == current.status,
            orElse: () => ReadingStatus.reading,
          );
  }

  @override
  void dispose() {
    _title.dispose();
    _author.dispose();
    _currentProgress.dispose();
    _totalProgress.dispose();
    _ratingController.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _selectUnit(ReadingUnit nextUnit) {
    setState(() {
      _unit = nextUnit;
      if (nextUnit == ReadingUnit.percent &&
          _totalProgress.text.trim().isEmpty) {
        _totalProgress.text = '100';
      }
      _error = null;
    });
  }

  void _save() {
    final name = _title.text.trim();
    final currentText = _currentProgress.text.trim();
    final totalText = _totalProgress.text.trim();
    final currentValue = currentText.isEmpty ? 0 : int.tryParse(currentText);
    var totalValue = totalText.isEmpty ? null : int.tryParse(totalText);

    double? ratingValue;
    if (_ratingController.text.trim().isNotEmpty) {
      ratingValue = double.tryParse(_ratingController.text.trim());
      if (ratingValue == null || ratingValue < 0 || ratingValue > 10) {
        setState(() => _error = tr('评分必须在 0 到 10 之间'));
        return;
      }
    }

    String? problem;
    if (name.isEmpty) {
      problem = tr('请填写读物标题');
    } else if (currentValue == null || currentValue < 0) {
      problem = tr('当前进度必须是非负整数');
    } else if (totalText.isNotEmpty &&
        (totalValue == null || totalValue < 0)) {
      problem = tr('总进度必须是非负整数');
    } else if (_unit == ReadingUnit.percent && currentValue > 100) {
      problem = tr('百分比当前进度不能超过 100%');
    } else if (_unit == ReadingUnit.percent &&
        totalValue != null &&
        totalValue > 100) {
      problem = tr('百分比总进度不能超过 100%');
    } else {
      if (_unit == ReadingUnit.percent) {
        totalValue ??= 100;
      }
      if (totalValue != null && currentValue > totalValue) {
        problem = tr('当前进度不能超过总进度');
      }
    }

    if (problem != null) {
      setState(() => _error = problem);
      return;
    }

    Navigator.pop(
      context,
      ReadingDraft(
        title: name,
        author: _author.text.trim().isEmpty ? null : _author.text.trim(),
        readingType: _type,
        progressUnit: _unit,
        currentProgress: currentValue!,
        totalProgress: totalValue,
        status: _status,
        rating: ratingValue,
        notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
        coverPath: widget.current?.coverPath,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return KeyboardSafeFormDialog(
      title: Text(widget.current == null ? tr('添加读物') : tr('编辑读物')),
      body: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _title,
              autofocus: widget.current == null,
              decoration: InputDecoration(
                labelText: tr('读物标题 *'),
                hintText: tr('如 三体、百年孤独'),
                prefixIcon: Icon(Icons.book_outlined),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _author,
              decoration: InputDecoration(
                labelText: tr('作者（可选）'),
                hintText: tr('如 刘慈欣'),
                prefixIcon: Icon(Icons.person_outline),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              tr('读物类型'),
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _buildTypeButton(
                    theme,
                    ReadingType.book,
                    _type == ReadingType.book,
                    () => setState(() => _type = ReadingType.book),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildTypeButton(
                    theme,
                    ReadingType.novel,
                    _type == ReadingType.novel,
                    () => setState(() => _type = ReadingType.novel),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildTypeButton(
                    theme,
                    ReadingType.comic,
                    _type == ReadingType.comic,
                    () => setState(() => _type = ReadingType.comic),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _buildTypeButton(
                    theme,
                    ReadingType.paper,
                    _type == ReadingType.paper,
                    () => setState(() => _type = ReadingType.paper),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildTypeButton(
                    theme,
                    ReadingType.other,
                    _type == ReadingType.other,
                    () => setState(() => _type = ReadingType.other),
                  ),
                ),
                const SizedBox(width: 8),
                const Spacer(),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              tr('进度单位'),
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _buildSimpleButton(
                    theme,
                    tr('页'),
                    _unit == ReadingUnit.page,
                    () => _selectUnit(ReadingUnit.page),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildSimpleButton(
                    theme,
                    tr('章'),
                    _unit == ReadingUnit.chapter,
                    () => _selectUnit(ReadingUnit.chapter),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildSimpleButton(
                    theme,
                    '%',
                    _unit == ReadingUnit.percent,
                    () => _selectUnit(ReadingUnit.percent),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _currentProgress,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: tr('当前进度'),
                      hintText: '0',
                      suffixText: readingUnitLabel(_unit.name.toUpperCase()),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _totalProgress,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: tr('全书总数'),
                      hintText: _unit == ReadingUnit.percent ? '100' : tr('选填'),
                      suffixText: readingUnitLabel(_unit.name.toUpperCase()),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              tr('阅读状态'),
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _buildSimpleButton(
                    theme,
                    tr('想读'),
                    _status == ReadingStatus.planned,
                    () => setState(() => _status = ReadingStatus.planned),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildSimpleButton(
                    theme,
                    tr('在读'),
                    _status == ReadingStatus.reading,
                    () => setState(() => _status = ReadingStatus.reading),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildSimpleButton(
                    theme,
                    tr('已读完'),
                    _status == ReadingStatus.completed,
                    () => setState(() => _status = ReadingStatus.completed),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _buildSimpleButton(
                    theme,
                    tr('搁置'),
                    _status == ReadingStatus.paused,
                    () => setState(() => _status = ReadingStatus.paused),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildSimpleButton(
                    theme,
                    tr('弃读'),
                    _status == ReadingStatus.dropped,
                    () => setState(() => _status = ReadingStatus.dropped),
                  ),
                ),
                const SizedBox(width: 8),
                const Spacer(),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _ratingController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: tr('评分（0 - 10分，可选）'),
                hintText: tr('如 9.0'),
                prefixIcon: Icon(Icons.star_outline_rounded),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _notes,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: tr('读书感想与备注（可选）'),
                hintText: tr('记录金句、摘录或个人书评…'),
                prefixIcon: Icon(Icons.edit_note_outlined),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: TextStyle(
                    color: theme.colorScheme.error,
                    fontWeight: FontWeight.w500,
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

Color readingTypeColor(ReadingType t, Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  return switch (t) {
    ReadingType.book =>
      isDark ? const Color(0xFF818CF8) : const Color(0xFF4F46E5),
    ReadingType.novel =>
      isDark ? const Color(0xFFC084FC) : const Color(0xFF7C3AED),
    ReadingType.comic =>
      isDark ? const Color(0xFFFB923C) : const Color(0xFFEA580C),
    ReadingType.paper =>
      isDark ? const Color(0xFF2DD4BF) : const Color(0xFF0D9488),
    ReadingType.other =>
      isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569),
  };
}

String readingTypeLabel(ReadingType value) => switch (value) {
      ReadingType.book => tr('图书'),
      ReadingType.novel => tr('小说'),
      ReadingType.comic => tr('漫画'),
      ReadingType.paper => tr('论文'),
      ReadingType.other => tr('其他'),
    };

IconData readingTypeIcon(ReadingType value) => switch (value) {
      ReadingType.book => Icons.menu_book_rounded,
      ReadingType.novel => Icons.auto_stories_rounded,
      ReadingType.comic => Icons.photo_library_rounded,
      ReadingType.paper => Icons.description_rounded,
      ReadingType.other => Icons.bookmark_rounded,
    };

String readingUnitLabel(String value) => switch (value) {
      'PAGE' => tr('页'),
      'CHAPTER' => tr('章'),
      'PERCENT' => '%',
      _ => value,
    };

String readingStatusLabel(String status) => switch (status) {
      'PLANNED' => tr('想读'),
      'READING' => tr('在读'),
      'PAUSED' => tr('搁置'),
      'COMPLETED' => tr('已读完'),
      'DROPPED' => tr('弃读'),
      _ => status,
    };

Widget _buildTypeButton(
  ThemeData theme,
  ReadingType t,
  bool isSelected,
  VoidCallback onTap,
) {
  final colorScheme = theme.colorScheme;
  final fg = isSelected
      ? colorScheme.onPrimaryContainer
      : colorScheme.onSurface;
  return Material(
    color: isSelected
        ? colorScheme.primaryContainer
        : colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
    borderRadius: BorderRadius.circular(10),
    child: InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected
                ? colorScheme.primary.withValues(alpha: 0.65)
                : colorScheme.outlineVariant.withValues(alpha: 0.5),
            width: isSelected ? 1.2 : 0.8,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              readingTypeIcon(t),
              size: 16,
              color: isSelected ? fg : colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                readingTypeLabel(t),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                  color: fg,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Widget _buildSimpleButton(
  ThemeData theme,
  String label,
  bool isSelected,
  VoidCallback onTap,
) {
  final colorScheme = theme.colorScheme;
  final fg = isSelected
      ? colorScheme.onPrimaryContainer
      : colorScheme.onSurface;
  return Material(
    color: isSelected
        ? colorScheme.primaryContainer
        : colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
    borderRadius: BorderRadius.circular(10),
    child: InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected
                ? colorScheme.primary.withValues(alpha: 0.65)
                : colorScheme.outlineVariant.withValues(alpha: 0.5),
            width: isSelected ? 1.2 : 0.8,
          ),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13,
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
            color: fg,
          ),
        ),
      ),
    ),
  );
}
