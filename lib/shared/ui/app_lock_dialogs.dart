import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lifehub/core/security/app_lock.dart';
import 'package:lifehub/shared/ui/keyboard_safe_form_dialog.dart';
import 'package:lifehub/l10n/app_localizations.dart';

/// 查看私密内容前的统一门禁。
///
/// 未设置二级密码 → 直接放行（此时私密标记还没有密码可保护）；
/// 已解锁（窗口内）→ 放行；否则要求输入二级密码，最多重试 3 次。
/// 返回 true 表示现在可以查看。
Future<bool> ensureAppUnlocked(
  BuildContext context,
  WidgetRef ref, {
  String? title,
}) async {
  final lock = ref.read(appLockProvider);
  if (!lock.configured) return true;
  if (lock.isUnlocked) return true;
  return showPinPrompt(context, ref, title: title ?? tr('查看私密内容'));
}

/// 弹出二级密码输入框；验证通过返回 true，并刷新解锁窗口。
Future<bool> showPinPrompt(
  BuildContext context,
  WidgetRef ref, {
  String? title,
}) async {
  var hint = '';
  for (var attempt = 0; attempt < 3; attempt++) {
    if (!context.mounted) return false;
    final pin = await _requestText(
      context,
      title: title ?? tr('输入二级密码'),
      label: tr('二级密码'),
      helper: tr('用于查看私密便签等内容'),
      errorText: hint.isEmpty ? null : hint,
    );
    if (pin == null) return false;
    final ok = await ref.read(appLockProvider.notifier).verify(pin);
    if (ok) return true;
    hint = tr('二级密码不正确，请重试');
  }
  if (context.mounted) {
    _toast(context, tr('连续 3 次二级密码不正确，请稍后重试'));
  }
  return false;
}

/// 设置 / 修改二级密码（在设置页调用）。
/// 返回是否设置成功。
Future<bool> changeAppPin(BuildContext context, WidgetRef ref) async {
  final service = ref.read(appLockServiceProvider);
  final hadPin = service.isConfigured;

  String? currentPin;
  if (hadPin) {
    if (!context.mounted) return false;
    currentPin = await _requestText(
      context,
      title: tr('输入当前二级密码'),
      label: tr('当前二级密码'),
      helper: tr('修改前需要先验证身份'),
    );
    if (currentPin == null) return false;
    final ok = await service.verify(currentPin);
    if (!ok) {
      if (context.mounted) {
        _toast(context, tr('当前二级密码不正确'));
      }
      return false;
    }
  }

  if (!context.mounted) return false;
  final first = await _requestText(
    context,
    title: hadPin ? tr('设置新的二级密码') : tr('设置二级密码'),
    label: tr('新二级密码（4-16 位）'),
    helper: tr('忘记密码只能清除这层锁，私密内容不会丢失'),
  );
  if (first == null) return false;
  if (first.length < AppLockService.minLength ||
      first.length > AppLockService.maxLength) {
    if (context.mounted) {
      _toast(context, tr('二级密码需要 4-16 位字符'));
    }
    return false;
  }
  if (!context.mounted) return false;
  final second = await _requestText(
    context,
    title: tr('再输入一次确认'),
    label: tr('再次输入新二级密码'),
  );
  if (second == null) return false;
  if (second != first) {
    if (context.mounted) {
      _toast(context, tr('两次输入不一致'));
    }
    return false;
  }

  if (!context.mounted) return false;
  await ref.read(appLockProvider.notifier).setPin(first);
  if (context.mounted) {
    _toast(context, hadPin ? tr('二级密码已更新') : tr('二级密码已开启'));
  }
  return true;
}

/// 关闭二级密码（需要先验证当前密码）。
Future<bool> disableAppPin(BuildContext context, WidgetRef ref) async {
  final service = ref.read(appLockServiceProvider);
  if (!service.isConfigured) return true;
  if (!context.mounted) return false;
  final pin = await _requestText(
    context,
    title: tr('关闭二级密码'),
    label: tr('当前二级密码'),
    helper: tr('关闭后私密便签将不再受保护'),
  );
  if (pin == null) return false;
  final ok = await service.verify(pin);
  if (!ok) {
    if (context.mounted) {
      _toast(context, tr('二级密码不正确'));
    }
    return false;
  }
  await ref.read(appLockProvider.notifier).clearPin();
  if (context.mounted) {
    _toast(context, tr('二级密码已关闭'));
  }
  return true;
}

Future<String?> _requestText(
  BuildContext context, {
  required String title,
  required String label,
  String? helper,
  String? errorText,
}) {
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => _PinPromptDialog(
      title: title,
      label: label,
      helper: helper,
      initialErrorText: errorText,
    ),
  );
}

class _PinPromptDialog extends StatefulWidget {
  const _PinPromptDialog({
    required this.title,
    required this.label,
    this.helper,
    this.initialErrorText,
  });

  final String title;
  final String label;
  final String? helper;
  final String? initialErrorText;

  @override
  State<_PinPromptDialog> createState() => _PinPromptDialogState();
}

class _PinPromptDialogState extends State<_PinPromptDialog> {
  final TextEditingController _controller = TextEditingController();
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _errorText = widget.initialErrorText;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _controller.text.trim();
    if (trimmed.isEmpty) {
      setState(() => _errorText = tr('请输入{0}', [widget.label]));
      return;
    }
    Navigator.pop(context, trimmed);
  }

  @override
  Widget build(BuildContext context) {
    return KeyboardSafeFormDialog(
      title: Text(widget.title),
      body: TextField(
        controller: _controller,
        autofocus: true,
        obscureText: true,
        autocorrect: false,
        enableSuggestions: false,
        keyboardType: TextInputType.visiblePassword,
        maxLength: AppLockService.maxLength,
        inputFormatters: [FilteringTextInputFormatter.singleLineFormatter],
        decoration: InputDecoration(
          labelText: widget.label,
          helperText: widget.helper,
          errorText: _errorText,
          counterText: '',
        ),
        onChanged: (_) {
          if (_errorText != null) setState(() => _errorText = null);
        },
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('取消')),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(tr('确定')),
        ),
      ],
    );
  }
}

void _toast(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}
