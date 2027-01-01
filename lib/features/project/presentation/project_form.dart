import 'package:flutter/material.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/features/project/data/project_repository.dart';
import 'package:lifehub/shared/ui/keyboard_safe_form_dialog.dart';
import 'package:lifehub/l10n/app_localizations.dart';

const List<String> projectColorPalette = [
  '#4F46E5', // 经典靛青
  '#0EA5E9', // 天空之蓝
  '#10B981', // 翡翠深绿
  '#F59E0B', // 琥珀暖黄
  '#F43F5E', // 玫瑰绯红
  '#8B5CF6', // 梦幻紫罗兰
  '#14B8A6', // 沧浪青碧
  '#F97316', // 活力暖橙
];

Color parseProjectColor(
  String? hex, [
  Color fallback = const Color(0xFF4F46E5),
]) {
  if (hex == null || hex.trim().isEmpty) return fallback;
  final clean = hex.trim().replaceAll('#', '');
  if (clean.length == 6) {
    final parsed = int.tryParse('FF$clean', radix: 16);
    if (parsed != null) return Color(parsed);
  } else if (clean.length == 8) {
    final parsed = int.tryParse(clean, radix: 16);
    if (parsed != null) return Color(parsed);
  }
  return fallback;
}

/// 暗黑模式下自动提亮低明度项目主题色，保证图标与文字可读性。
Color adaptiveProjectColor(Color base, Brightness brightness) {
  if (brightness != Brightness.dark) return base;
  final hsl = HSLColor.fromColor(base);
  if (hsl.lightness < 0.66) {
    return hsl
        .withLightness(0.68)
        .withSaturation((hsl.saturation * 0.95).clamp(0.45, 0.85))
        .toColor();
  }
  return base;
}

Future<ProjectDraft?> showProjectForm(
  BuildContext context, {
  ProjectEntry? current,
}) {
  return showDialog<ProjectDraft>(
    context: context,
    barrierDismissible: false,
    builder: (context) => _ProjectFormDialog(current: current),
  );
}

class _ProjectFormDialog extends StatefulWidget {
  const _ProjectFormDialog({this.current});

  final ProjectEntry? current;

  @override
  State<_ProjectFormDialog> createState() => _ProjectFormDialogState();
}

class _ProjectFormDialogState extends State<_ProjectFormDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _descController;
  late String _selectedColor;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.current?.name);
    _descController = TextEditingController(text: widget.current?.description);
    _selectedColor = widget.current?.color ?? '#4F46E5';
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    super.dispose();
  }

  void _save() {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = tr('请输入项目名称'));
      return;
    }
    Navigator.pop(
      context,
      ProjectDraft(
        name: name,
        description: _descController.text.trim().isEmpty
            ? null
            : _descController.text.trim(),
        color: _selectedColor,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return KeyboardSafeFormDialog(
      title: Text(widget.current == null ? tr('新建项目') : tr('编辑项目')),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _nameController,
            autofocus: widget.current == null,
            decoration: InputDecoration(
              labelText: tr('项目名称 *'),
              hintText: tr('如 2026 生活重构与健康计划'),
              prefixIcon: Icon(Icons.folder_outlined),
            ),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _descController,
            maxLines: 2,
            decoration: InputDecoration(
              labelText: tr('愿景与目标描述（可选）'),
              hintText: tr('简要描述该项目期望达成的愿景…'),
              prefixIcon: Icon(Icons.description_outlined),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            tr('项目主题色'),
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: projectColorPalette.map((hex) {
              final color = parseProjectColor(hex);
              final isSelected =
                  _selectedColor.toUpperCase() == hex.toUpperCase();
              return InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => setState(() => _selectedColor = hex),
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isSelected
                          ? theme.colorScheme.onSurface
                          : Colors.transparent,
                      width: isSelected ? 2.5 : 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: color.withValues(alpha: 0.3),
                        blurRadius: 4,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: isSelected
                      ? const Icon(
                          Icons.check_rounded,
                          size: 20,
                          color: Colors.white,
                        )
                      : null,
                ),
              );
            }).toList(),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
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
