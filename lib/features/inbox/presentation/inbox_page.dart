import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/notifications/notification_actions.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/finance/application/bill_csv_parser.dart';
import 'package:lifehub/features/finance/presentation/bill_import_preview_page.dart';
import 'package:lifehub/features/inbox/data/inbox_repository.dart';
import 'package:lifehub/features/list/data/list_repository.dart';
import 'package:lifehub/shared/ui/actionable_empty_state.dart';
import 'package:lifehub/shared/ui/keyboard_safe_form_dialog.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class InboxPage extends ConsumerStatefulWidget {
  const InboxPage({super.key});

  @override
  ConsumerState<InboxPage> createState() => _InboxPageState();
}

class _InboxPageState extends ConsumerState<InboxPage> {
  String state = InboxState.newItem;
  String _query = '';
  final _searchController = TextEditingController();
  final _quickController = TextEditingController();
  final _quickFocusNode = FocusNode();

  @override
  void dispose() {
    _searchController.dispose();
    _quickController.dispose();
    _quickFocusNode.dispose();
    super.dispose();
  }

  Future<void> _submitQuick(InboxRepository repository) async {
    final text = _quickController.text.trim();
    if (text.isEmpty) return;
    _quickController.clear();
    HapticFeedback.lightImpact();
    await repository.capture(text);
    final switched = state != InboxState.newItem;
    if (switched && mounted) {
      setState(() => state = InboxState.newItem);
    }
    _refresh();
    if (switched && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(tr('已存入「未处理」灵感库')),
            duration: Duration(milliseconds: 1600),
          ),
        );
    }
  }

  Future<({List<InboxItemEntry> items, Map<String, int> counts})> _loadData(
    InboxRepository repository,
  ) async {
    final items = await repository.list(state: state, query: _query);
    final counts = await repository.countByState(query: _query);
    return (items: items, counts: counts);
  }

  @override
  Widget build(BuildContext context) {
    final globalRefresh = ref.watch(refreshProvider);
    final repository = InboxRepository(ref.read(databaseProvider));
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('灵感库')),
        actions: [
          IconButton(
            tooltip: tr('记录长灵感'),
            icon: const Icon(Icons.edit_note_rounded, size: 26),
            onPressed: () => _capture(context, repository),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          padding: EdgeInsets.fromLTRB(
            16,
            8,
            16,
            8 + MediaQuery.of(context).viewInsets.bottom,
          ),
          decoration: BoxDecoration(
            color: scheme.surface,
            border: Border(
              top: BorderSide(
                color: scheme.outlineVariant.withValues(alpha: 0.45),
                width: 0.8,
              ),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _quickController,
                  focusNode: _quickFocusNode,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _submitQuick(repository),
                  decoration: InputDecoration(
                    hintText: tr('记录随时闪现的灵感火花（回车即存）…'),
                    hintStyle: TextStyle(
                      fontSize: 14,
                      color: scheme.outline,
                    ),
                    isDense: true,
                    filled: true,
                    fillColor:
                        scheme.surfaceContainerHighest.withValues(alpha: 0.5),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                icon: const Icon(Icons.arrow_upward_rounded, size: 20),
                onPressed: () => _submitQuick(repository),
                tooltip: tr('存入灵感'),
              ),
            ],
          ),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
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
              hintText: tr('搜索灵感内容'),
              leading: const Icon(Icons.search),
              trailing: [
                if (_query.isNotEmpty)
                  IconButton(
                    tooltip: tr('清空搜索'),
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () {
                      _searchController.clear();
                      setState(() => _query = '');
                    },
                  ),
              ],
              onChanged: (value) => setState(() => _query = value),
            ),
          ),
          Expanded(
            child: FutureBuilder<
                ({List<InboxItemEntry> items, Map<String, int> counts})>(
              key: ValueKey('$globalRefresh-$state-$_query'),
              future: _loadData(repository),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(tr('灵感加载失败，请重试')),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: _refresh,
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
                final items = snapshot.data!.items;
                final counts = snapshot.data!.counts;

                return Column(
                  children: [
                    _buildStateBar(counts),
                    Expanded(
                      child: items.isEmpty
                          ? _buildEmptyState(repository)
                          : ListView.builder(
                              padding:
                                  const EdgeInsets.fromLTRB(16, 8, 16, 24),
                              itemCount: items.length,
                              itemBuilder: (context, index) =>
                                  _buildInboxCard(
                                context,
                                repository,
                                items[index],
                              ),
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

  Widget _buildStateBar(Map<String, int> counts) {
    final tabs = [
      (InboxState.newItem, tr('未处理')),
      (InboxState.later, tr('稍后')),
      (InboxState.processed, tr('已整理')),
      (InboxState.archived, tr('已归档')),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
      child: Align(
        alignment: Alignment.centerLeft,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final tab in tabs) ...[
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    showCheckmark: false,
                    label: Text(
                      '${tab.$2} ${counts[tab.$1] ?? 0}',
                      style: const TextStyle(
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    selected: state == tab.$1,
                    onSelected: (_) => setState(() => state = tab.$1),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(InboxRepository repository) {
    if (_query.trim().isNotEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.search_off_rounded,
                size: 52,
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
              const SizedBox(height: 12),
              Text(
                tr('当前分类下没有匹配“{0}”的灵感', [_query]),
                textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).colorScheme.outline),
              ),
              const SizedBox(height: 14),
              FilledButton.tonalIcon(
                onPressed: () {
                  _searchController.clear();
                  setState(() => _query = '');
                },
                icon: const Icon(Icons.close, size: 16),
                label: Text(tr('清空搜索')),
              ),
            ],
          ),
        ),
      );
    }
    return ActionableEmptyState(
      icon: Icons.lightbulb_outline_rounded,
      title: state == InboxState.newItem ? tr('灵感库空空如也') : tr('当前分类下暂无内容'),
      message: state == InboxState.newItem
          ? tr('在下方直接输入，随时随手捕捉火花，稍后再分类整理。')
          : tr('点击顶部「未处理」查看待整理灵感，或记录一条新灵感。'),
      actionLabel: state == InboxState.newItem ? tr('记录一条长灵感') : tr('回到未处理'),
      onAction: state == InboxState.newItem
          ? () => _capture(context, repository)
          : () => setState(() => state = InboxState.newItem),
    );
  }

  Widget _buildInboxCard(
    BuildContext context,
    InboxRepository repository,
    InboxItemEntry item,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final canOrganize =
        state == InboxState.newItem || state == InboxState.later;
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: scheme.outlineVariant.withValues(alpha: 0.45),
          width: 0.8,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 头部元信息条（窄屏大字号自动折行，绝不溢出）
            SizedBox(
              width: double.infinity,
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.schedule_rounded,
                        size: 13,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        _formatTime(item.createdAt),
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.primary,
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          '· ${_sourceLabel(item.sourceType)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.outline,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (state == InboxState.processed)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        _convertedLabel(item.convertedType),
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            // 内容区域（轻触可复制）
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () {
                Clipboard.setData(ClipboardData(text: item.content));
                HapticFeedback.selectionClick();
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(
                      content: Text(tr('已复制灵感内容到剪贴板')),
                      duration: Duration(milliseconds: 1400),
                    ),
                  );
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  item.content,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    height: 1.45,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            // 底部操作栏
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (canOrganize)
                  FilledButton.tonalIcon(
                    onPressed: () => _organize(context, repository, item),
                    icon: const Icon(Icons.auto_awesome_rounded, size: 16),
                    label: Text(tr('整理为…')),
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                  ),
                const SizedBox(width: 4),
                PopupMenuButton<String>(
                  tooltip: tr('更多操作'),
                  icon: const Icon(Icons.more_vert_rounded, size: 20),
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'edit',
                      child: Row(
                        children: [
                          Icon(Icons.edit_outlined, size: 18),
                          SizedBox(width: 8),
                          Text(tr('修改内容')),
                        ],
                      ),
                    ),
                    if (state != InboxState.newItem)
                      PopupMenuItem(
                        value: 'new',
                        child: Row(
                          children: [
                            Icon(Icons.undo_rounded, size: 18),
                            SizedBox(width: 8),
                            Text(tr('恢复到未处理')),
                          ],
                        ),
                      ),
                    if (state != InboxState.later &&
                        state != InboxState.processed)
                      PopupMenuItem(
                        value: 'later',
                        child: Row(
                          children: [
                            Icon(Icons.alarm_rounded, size: 18),
                            SizedBox(width: 8),
                            Text(tr('稍后处理')),
                          ],
                        ),
                      ),
                    if (state != InboxState.archived)
                      PopupMenuItem(
                        value: 'archive',
                        child: Row(
                          children: [
                            Icon(Icons.archive_outlined, size: 18),
                            SizedBox(width: 8),
                            Text(tr('归档')),
                          ],
                        ),
                      ),
                    const PopupMenuDivider(),
                    PopupMenuItem(
                      value: 'delete',
                      child: Row(
                        children: [
                          Icon(
                            Icons.delete_outline,
                            size: 18,
                            color: scheme.error,
                          ),
                          const SizedBox(width: 8),
                          Text(tr('删除'), style: TextStyle(color: scheme.error)),
                        ],
                      ),
                    ),
                  ],
                  onSelected: (action) async {
                    if (action == 'delete') {
                      await _confirmAndDelete(context, repository, item);
                      return;
                    }
                    if (action == 'edit') {
                      await _editContent(context, repository, item);
                      return;
                    }
                    await repository.setState(
                      item.id,
                      switch (action) {
                        'new' => InboxState.newItem,
                        'later' => InboxState.later,
                        'archive' => InboxState.archived,
                        _ => state,
                      },
                    );
                    _refresh();
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _refresh() => ref.read(refreshProvider.notifier).state++;

  Future<void> _confirmAndDelete(
    BuildContext context,
    InboxRepository repository,
    InboxItemEntry item,
  ) async {
    final scheme = Theme.of(context).colorScheme;
    final preview = item.content.length > 50
        ? '${item.content.substring(0, 50)}...'
        : item.content;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('删除灵感')),
        content: Text(tr('确定删除这条灵感内容吗？\n\n"{0}"', [preview])),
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
    );
    if (confirmed == true) {
      await repository.delete(item.id);
      _refresh();
      if (context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(tr('已删除该灵感')),
              action: SnackBarAction(
                label: tr('撤销'),
                onPressed: () async {
                  await repository.restore(item.id);
                  _refresh();
                },
              ),
            ),
          );
      }
    }
  }

  Future<void> _editContent(
    BuildContext context,
    InboxRepository repository,
    InboxItemEntry item,
  ) async {
    final result = await showDialog<({bool deleted, String? content})>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _InboxTextDialog(
        title: tr('修改灵感内容'),
        initialText: item.content,
        hintText: tr('编辑灵感内容'),
        allowDelete: true,
      ),
    );
    if (result == null) return;
    if (result.deleted) {
      if (context.mounted) {
        await _confirmAndDelete(context, repository, item);
      }
      return;
    }
    final next = result.content?.trim() ?? '';
    if (next.isEmpty) return;
    await repository.updateContent(item.id, next);
    _refresh();
  }

  Future<void> _organize(
    BuildContext context,
    InboxRepository repository,
    InboxItemEntry item,
  ) async {
    final hasTimeKeyword = RegExp(
      r'今天|明天|后天|周[一二三四五六日天1-7]|点|时|分|月|日|号|\d{1,2}[:：]\d{2}',
    ).hasMatch(item.content);
    final lower = item.content.toLowerCase();
    final isFilePath = lower.endsWith('.xlsx') ||
        lower.endsWith('.csv') ||
        lower.endsWith('.tsv') ||
        lower.endsWith('.zip');
    final hasBillKeyword = item.content.contains('微信支付账单') ||
        item.content.contains('支付宝交易') ||
        isFilePath ||
        (item.content.contains('交易单号') && item.content.contains('金额'));
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Wrap(children: [
          ListTile(
            title: Text(tr('把这条灵感整理为…')),
            subtitle: Text(tr('原文会保留在“已整理”中')),
          ),
          if (hasBillKeyword)
            ListTile(
              leading: Icon(
                Icons.receipt_long_outlined,
                color: Theme.of(context).colorScheme.primary,
              ),
              title: Text(tr('财务流水（检测到账单数据，推荐）')),
              onTap: () => Navigator.pop(context, 'finance'),
            ),
          ListTile(
            leading: const Icon(Icons.task_alt_outlined),
            title: Text(hasTimeKeyword ? tr('任务（检测到时间，推荐）') : tr('任务')),
            onTap: () => Navigator.pop(context, 'task'),
          ),
          ListTile(
            leading: const Icon(Icons.checklist_outlined),
            title: Text(tr('清单项')),
            onTap: () => Navigator.pop(context, 'list'),
          ),
          ListTile(
            leading: const Icon(Icons.auto_stories_outlined),
            title: Text(hasTimeKeyword ? tr('每日事件（检测到时间，推荐）') : tr('每日事件')),
            onTap: () => Navigator.pop(context, 'event'),
          ),
          ListTile(
            leading: const Icon(Icons.bookmark_outline),
            title: Text(tr('资料')),
            onTap: () => Navigator.pop(context, 'saved'),
          ),
          ListTile(
            leading: const Icon(Icons.inventory_2_outlined),
            title: Text(tr('仅标记已整理')),
            onTap: () => Navigator.pop(context, 'retain'),
          ),
          ListTile(
            leading: const Icon(Icons.close),
            title: Text(tr('取消')),
            onTap: () => Navigator.pop(context),
          ),
        ]),
      ),
    );
    if (action == null) return;
    switch (action) {
      case 'finance':
        List<ParsedBillItem> items = [];
        if (isFilePath) {
          final maybeFile = File(item.content.trim());
          if (await maybeFile.exists()) {
            final fileName = maybeFile.uri.pathSegments.isNotEmpty
                ? maybeFile.uri.pathSegments.last
                : maybeFile.path;
            final bytes = await maybeFile.readAsBytes();
            items = BillCsvParser.parseBytes(bytes, fileName: fileName);
          }
        }
        if (items.isEmpty) {
          items = BillCsvParser.parse(item.content);
        }
        if (items.isEmpty) {
          if (context.mounted) {
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(content: Text(tr('未能在内容中解析到有效账单流水'))),
              );
          }
          return;
        }
        if (!context.mounted) return;
        final imported = await Navigator.push<bool>(
          context,
          MaterialPageRoute(
            builder: (_) => BillImportPreviewPage(rawItems: items),
          ),
        );
        if (imported != true) return;
        await repository.retain(item.id);
      case 'task':
        await repository.convertToTask(item.id);
        await refreshReminders(ref);
      case 'saved':
        await repository.convertToSavedItem(item.id);
      case 'retain':
        await repository.retain(item.id);
      case 'event':
        if (!context.mounted) return;
        final date = await showDatePicker(
          context: context,
          initialDate: DateTime.now(),
          firstDate: DateTime(2000),
          lastDate: DateTime(2100),
        );
        if (date == null) return;
        await repository.convertToDailyEvent(item.id, date);
        await refreshReminders(ref);
      case 'list':
        if (!context.mounted) return;
        final listId = await _chooseList(context);
        if (listId == null) return;
        await repository.convertToListItem(item.id, listId);
    }
    if (!context.mounted) return;
    _refresh();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(tr('已整理，原文保留在已整理分类'))),
      );
  }

  Future<String?> _chooseList(BuildContext context) async {
    final lists = await ListRepository(ref.read(databaseProvider)).lists();
    if (!context.mounted) return null;
    if (lists.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(tr('请先创建一个清单'))));
      return null;
    }
    String selected = lists.first.id;
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: Text(tr('选择清单')),
          content: DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: selected,
            items: lists
                .map((list) => DropdownMenuItem(
                      value: list.id,
                      child: Text(
                        list.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ))
                .toList(),
            onChanged: (value) {
              if (value != null) setLocal(() => selected = value);
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('取消')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, selected),
              child: Text(tr('确认')),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _capture(
    BuildContext context,
    InboxRepository repository,
  ) async {
    final result = await showDialog<({bool deleted, String? content})>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _InboxTextDialog(
        title: tr('记录灵感'),
        hintText: tr('记录脑海中的灵感火花，稍后再整理'),
      ),
    );
    final value = result?.content?.trim() ?? '';
    if (value.isEmpty) return;
    await repository.capture(value);
    if (state != InboxState.newItem && mounted) {
      setState(() => state = InboxState.newItem);
    }
    _refresh();
  }
}

class _InboxTextDialog extends StatefulWidget {
  const _InboxTextDialog({
    required this.title,
    required this.hintText,
    this.initialText,
    this.allowDelete = false,
  });

  final String title;
  final String hintText;
  final String? initialText;
  final bool allowDelete;

  @override
  State<_InboxTextDialog> createState() => _InboxTextDialogState();
}

class _InboxTextDialogState extends State<_InboxTextDialog> {
  late final TextEditingController _controller;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialText ?? '');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final trimmed = _controller.text.trim();
    if (trimmed.isEmpty) {
      setState(() => _errorText = tr('请输入灵感内容'));
      return;
    }
    Navigator.pop(context, (deleted: false, content: trimmed));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return KeyboardSafeFormDialog(
      title: Text(widget.title),
      body: TextField(
        controller: _controller,
        autofocus: true,
        maxLines: 5,
        decoration: InputDecoration(
          hintText: widget.hintText,
          errorText: _errorText,
        ),
        onChanged: (_) {
          if (_errorText != null) setState(() => _errorText = null);
        },
      ),
      actions: [
        if (widget.allowDelete)
          TextButton.icon(
            onPressed: () =>
                Navigator.pop(context, (deleted: true, content: null)),
            icon: Icon(Icons.delete_outline, size: 18, color: scheme.error),
            label: Text(tr('删除'), style: TextStyle(color: scheme.error)),
          ),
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

String _sourceLabel(String value) => switch (value) {
      'ANDROID_SHARE' => tr('来自 Android 分享'),
      'MANUAL' => tr('手工记录'),
      _ => value,
    };

String _convertedLabel(String? value) => switch (value) {
      'TASK' => tr('已转为任务'),
      'LIST_ITEM' => tr('已转为清单项'),
      'LIFE_EVENT' => tr('已转为每日事件'),
      'SAVED_ITEM' => tr('已存入资料库'),
      'RETAINED' => tr('已保留'),
      _ => tr('已处理'),
    };

String _formatTime(int epochMillis) {
  final dt = DateTime.fromMillisecondsSinceEpoch(epochMillis);
  final now = DateTime.now();
  final diff = now.difference(dt);
  if (diff.inSeconds < 60) {
    return tr('刚刚');
  } else if (diff.inMinutes < 60) {
    return tr('{0}分钟前', [diff.inMinutes]);
  } else if (diff.inHours < 24 && dt.day == now.day) {
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return tr('今天 {0}:{1}', [hh, mm]);
  } else if (diff.inDays <= 1 &&
      dt.day == now.subtract(const Duration(days: 1)).day) {
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return tr('昨天 {0}:{1}', [hh, mm]);
  } else if (dt.year == now.year) {
    return tr('{0}月{1}日', [dt.month, dt.day]);
  } else {
    return '${dt.year}.${dt.month.toString().padLeft(2, '0')}.${dt.day.toString().padLeft(2, '0')}';
  }
}
