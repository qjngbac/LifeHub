import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/attachment/presentation/attachment_panel.dart';
import 'package:lifehub/features/location/data/location_repository.dart';
import 'package:lifehub/features/relations/domain/related_entity.dart';
import 'package:lifehub/features/relations/presentation/entity_relations_panel.dart';
import 'package:lifehub/shared/ui/actionable_empty_state.dart';
import 'package:lifehub/shared/ui/keyboard_safe_form_dialog.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class LocationsPage extends ConsumerStatefulWidget {
  const LocationsPage({super.key});

  @override
  ConsumerState<LocationsPage> createState() => _LocationsPageState();
}

class _LocationsPageState extends ConsumerState<LocationsPage> {
  String _filterType = 'ALL';
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final globalRefresh = ref.watch(refreshProvider);
    final repository = LocationRepository(ref.read(databaseProvider));
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final brightness = theme.brightness;
    final query = _searchController.text.trim();

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('地点')),
        actions: [
          IconButton(
            tooltip: tr('已归档地点'),
            icon: const Icon(Icons.inventory_2_outlined),
            onPressed: () => _showArchivedLocations(context, repository),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(context, repository),
        icon: const Icon(Icons.add_location_alt_outlined),
        label: Text(tr('添加地点')),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: SearchBar(
              controller: _searchController,
              elevation: const WidgetStatePropertyAll(0),
              backgroundColor: WidgetStatePropertyAll(
                scheme.surfaceContainerHighest.withValues(alpha: 0.48),
              ),
              hintText: tr('搜索地点名称、地址或备注...'),
              leading: const Icon(Icons.search, size: 20),
              trailing: query.isEmpty
                  ? null
                  : [
                      IconButton(
                        tooltip: tr('清空搜索'),
                        icon: const Icon(Icons.clear, size: 18),
                        onPressed: () {
                          _searchController.clear();
                          setState(() {});
                        },
                      ),
                    ],
              onChanged: (_) => setState(() {}),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
            child: Row(
              children: [
                for (final type in ['ALL', ...LocationType.values]) ...[
                  ChoiceChip(
                    showCheckmark: false,
                    label: Text(type == 'ALL' ? tr('全部') : _typeLabel(type)),
                    selected: _filterType == type,
                    onSelected: (selected) {
                      if (selected) setState(() => _filterType = type);
                    },
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<List<LocationEntry>>(
              key: ValueKey('$globalRefresh:$query'),
              future:
                  query.isEmpty ? repository.list() : repository.search(query),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(tr('地点加载失败')),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: () =>
                              ref.read(refreshProvider.notifier).state++,
                          icon: const Icon(Icons.refresh),
                          label: Text(tr('重试')),
                        ),
                      ],
                    ),
                  );
                }
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                final allValues = snapshot.data ?? const <LocationEntry>[];
                final values = _filterType == 'ALL'
                    ? allValues
                    : allValues
                        .where((loc) => loc.locationType == _filterType)
                        .toList();

                if (values.isEmpty) {
                  final isFiltered = query.isNotEmpty || _filterType != 'ALL';
                  return ActionableEmptyState(
                    icon: Icons.location_off_outlined,
                    title: isFiltered ? tr('没有匹配的地点') : tr('暂无地点'),
                    message: isFiltered
                        ? tr('可尝试清空关键词或切换分类筛选。')
                        : tr('点击右下角按钮添加常用地址、景点与餐厅，支持剪贴板智能识别。'),
                    actionLabel: isFiltered ? tr('清空筛选') : tr('立即添加'),
                    onAction: isFiltered
                        ? () {
                            _searchController.clear();
                            setState(() => _filterType = 'ALL');
                          }
                        : () => _openForm(context, repository),
                  );
                }
                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 100),
                  itemCount: values.length,
                  itemBuilder: (context, index) {
                    final location = values[index];
                    final accent =
                        _typeColor(location.locationType, brightness);
                    return Card(
                      elevation: 0,
                      margin: const EdgeInsets.only(bottom: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(
                          color: scheme.outlineVariant.withValues(alpha: 0.5),
                          width: 0.8,
                        ),
                      ),
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        leading: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            _typeIcon(location.locationType),
                            color: accent,
                            size: 21,
                          ),
                        ),
                        title: Text(
                          location.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (location.address != null &&
                                location.address!.trim().isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: Icon(
                                      Icons.place_outlined,
                                      size: 13,
                                      color: scheme.outline,
                                    ),
                                  ),
                                  const SizedBox(width: 3),
                                  Expanded(
                                    child: Text(
                                      location.address!,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                            const SizedBox(height: 5),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: accent.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    _typeLabel(location.locationType),
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: accent,
                                    ),
                                  ),
                                ),
                                if (location.notes != null &&
                                    location.notes!.trim().isNotEmpty)
                                  Text(
                                    location.notes!.trim(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: scheme.outline,
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                _LocationDetailPage(locationId: location.id),
                          ),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (location.address != null &&
                                location.address!.trim().isNotEmpty)
                              IconButton(
                                icon: const Icon(Icons.copy_outlined, size: 18),
                                tooltip: tr('复制地址'),
                                onPressed: () {
                                  Clipboard.setData(
                                    ClipboardData(text: location.address!),
                                  );
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(tr('地址已复制到剪贴板')),
                                    ),
                                  );
                                },
                              ),
                            PopupMenuButton<String>(
                              tooltip: tr('地点操作'),
                              onSelected: (value) async {
                                if (value == 'edit') {
                                  await _openForm(
                                    context,
                                    repository,
                                    current: location,
                                  );
                                } else if (value == 'archive') {
                                  await repository.archive(location.id);
                                  ref.read(refreshProvider.notifier).state++;
                                } else if (value == 'delete') {
                                  await _confirmDeleteLocation(
                                    context,
                                    ref,
                                    repository,
                                    location,
                                  );
                                }
                              },
                              itemBuilder: (_) => [
                                PopupMenuItem(
                                  value: 'edit',
                                  child: Text(tr('编辑')),
                                ),
                                PopupMenuItem(
                                  value: 'archive',
                                  child: Text(tr('归档')),
                                ),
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
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openForm(
    BuildContext context,
    LocationRepository repository, {
    LocationEntry? current,
  }) async {
    final draft = await showLocationFormDialog(context, current: current);
    if (draft == null) return;
    if (current == null) {
      await repository.create(draft);
    } else {
      await repository.update(current.id, draft);
    }
    ref.read(refreshProvider.notifier).state++;
  }

  Future<void> _showArchivedLocations(
    BuildContext context,
    LocationRepository repository,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => SafeArea(
          child: FutureBuilder<List<LocationEntry>>(
            future: repository.list(archived: true),
            builder: (sheetContext, snap) {
              final archived = snap.data ?? const <LocationEntry>[];
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                    child: Text(
                      tr('已归档地点 ({0})', [archived.length]),
                      style: Theme.of(sheetContext)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                  ),
                  if (!snap.hasData)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (archived.isEmpty)
                    Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: Text(tr('暂无已归档的地点'))),
                    )
                  else
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: archived.length,
                        itemBuilder: (context, index) {
                          final item = archived[index];
                          return ListTile(
                            leading: Icon(_typeIcon(item.locationType)),
                            title: Text(
                              item.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: item.address != null
                                ? Text(
                                    item.address!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  )
                                : null,
                            trailing: FilledButton.tonal(
                              child: Text(tr('恢复')),
                              onPressed: () async {
                                await repository.restore(item.id);
                                ref.read(refreshProvider.notifier).state++;
                                setSheetState(() {});
                              },
                            ),
                          );
                        },
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _LocationDetailPage extends ConsumerWidget {
  const _LocationDetailPage({required this.locationId});
  final String locationId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final globalRefresh = ref.watch(refreshProvider);
    final repository = LocationRepository(ref.read(databaseProvider));
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return FutureBuilder<LocationEntry>(
      key: ValueKey('$locationId-$globalRefresh'),
      future: repository.get(locationId),
      builder: (context, snapshot) {
        if (snapshot.hasError ||
            (snapshot.connectionState == ConnectionState.done &&
                (!snapshot.hasData || snapshot.data!.deletedAt != null))) {
          return Scaffold(
            appBar: AppBar(title: Text(tr('地点详情'))),
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    snapshot.hasError ? tr('加载失败，记录可能不存在或已删除') : tr('记录不存在或已删除'),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => ref.read(refreshProvider.notifier).state++,
                    icon: const Icon(Icons.refresh),
                    label: Text(tr('重试')),
                  ),
                ],
              ),
            ),
          );
        }
        if (!snapshot.hasData) {
          return Scaffold(
            appBar: AppBar(title: Text(tr('地点详情'))),
            body: const Center(child: CircularProgressIndicator()),
          );
        }
        final location = snapshot.data!;
        final accent = _typeColor(location.locationType, theme.brightness);

        return Scaffold(
          appBar: AppBar(
            title: Text(location.name),
            actions: [
              IconButton(
                tooltip: tr('编辑地点'),
                icon: const Icon(Icons.edit_outlined),
                onPressed: () async {
                  final draft =
                      await showLocationFormDialog(context, current: location);
                  if (draft == null) return;
                  await repository.update(location.id, draft);
                  ref.read(refreshProvider.notifier).state++;
                },
              ),
              PopupMenuButton<String>(
                tooltip: tr('更多操作'),
                onSelected: (action) async {
                  if (action == 'archive') {
                    await repository.archive(location.id);
                    ref.read(refreshProvider.notifier).state++;
                    if (context.mounted) Navigator.pop(context);
                  } else if (action == 'restore') {
                    await repository.restore(location.id);
                    ref.read(refreshProvider.notifier).state++;
                  } else if (action == 'delete') {
                    final deleted = await _confirmDeleteLocation(
                      context,
                      ref,
                      repository,
                      location,
                    );
                    if (deleted && context.mounted) {
                      Navigator.pop(context);
                    }
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: location.status == 'ARCHIVED' ? 'restore' : 'archive',
                    child: Text(
                      location.status == 'ARCHIVED' ? tr('恢复地点') : tr('归档地点'),
                    ),
                  ),
                  const PopupMenuDivider(),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text(tr('删除地点'), style: TextStyle(color: scheme.error)),
                  ),
                ],
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(
                    color: scheme.outlineVariant.withValues(alpha: 0.45),
                  ),
                ),
                child: Column(
                  children: [
                    ListTile(
                      leading: Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          _typeIcon(location.locationType),
                          color: accent,
                          size: 20,
                        ),
                      ),
                      title: Text(tr('类型')),
                      subtitle: Text(_typeLabel(location.locationType)),
                    ),
                    if (location.address != null)
                      ListTile(
                        title: Text(tr('地址')),
                        subtitle: SelectableText(location.address!),
                        trailing: IconButton(
                          tooltip: tr('复制地址'),
                          icon: const Icon(Icons.copy_outlined, size: 18),
                          onPressed: () {
                            Clipboard.setData(
                              ClipboardData(text: location.address!),
                            );
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(tr('地址已复制到剪贴板'))),
                            );
                          },
                        ),
                      ),
                    if (location.latitude != null)
                      ListTile(
                        title: Text(tr('坐标')),
                        subtitle: SelectableText(
                          '${location.latitude}, ${location.longitude}',
                          style: const TextStyle(
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    if (location.notes != null)
                      ListTile(
                        title: Text(tr('备注')),
                        subtitle: Text(location.notes!),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              EntityRelationsPanel(
                entity: EntityReference(type: 'LOCATION', id: location.id),
              ),
              const SizedBox(height: 12),
              AttachmentPanel(entityType: 'LOCATION', entityId: location.id),
            ],
          ),
        );
      },
    );
  }
}

Future<bool> _confirmDeleteLocation(
  BuildContext context,
  WidgetRef ref,
  LocationRepository repository,
  LocationEntry location,
) async {
  final scheme = Theme.of(context).colorScheme;
  final confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: Text(tr('删除地点？')),
          content: Text(tr('确定删除「{0}」吗？可在回收站中恢复。', [location.name])),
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
  if (!confirmed) return false;
  await repository.delete(location.id);
  ref.read(refreshProvider.notifier).state++;
  return true;
}

Future<LocationDraft?> showLocationFormDialog(
  BuildContext context, {
  LocationEntry? current,
}) {
  return showDialog<LocationDraft>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _LocationFormDialog(current: current),
  );
}

class _LocationFormDialog extends StatefulWidget {
  const _LocationFormDialog({this.current});
  final LocationEntry? current;

  @override
  State<_LocationFormDialog> createState() => _LocationFormDialogState();
}

class _LocationFormDialogState extends State<_LocationFormDialog> {
  late final TextEditingController _name;
  late final TextEditingController _address;
  late final TextEditingController _notes;
  late final TextEditingController _sharedText;
  late String _type;
  String? _nameError;

  @override
  void initState() {
    super.initState();
    final current = widget.current;
    _name = TextEditingController(text: current?.name ?? '');
    _address = TextEditingController(text: current?.address ?? '');
    _notes = TextEditingController(text: current?.notes ?? '');
    _sharedText = TextEditingController();
    _type = current?.locationType ?? LocationType.place;
  }

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _notes.dispose();
    _sharedText.dispose();
    super.dispose();
  }

  Future<void> _fillFromSharedText() async {
    var source = _sharedText.text;
    if (source.trim().isEmpty) {
      source = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
      if (!mounted) return;
      if (source.trim().isNotEmpty) {
        _sharedText.text = source;
      }
    }
    final lines = source
        .split(RegExp(r'[\r\n]+'))
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .toList();
    if (lines.isEmpty) return;
    setState(() {
      if (_name.text.trim().isEmpty) {
        _name.text = lines.first;
        _nameError = null;
      }
      if (_address.text.trim().isEmpty && lines.length > 1) {
        _address.text = lines.skip(1).join(' ');
      }
    });
  }

  void _submit() {
    final trimmedName = _name.text.trim();
    if (trimmedName.isEmpty) {
      setState(() => _nameError = tr('请输入地点名称'));
      return;
    }
    final trimmedAddress = _address.text.trim();
    final trimmedNotes = _notes.text.trim();
    Navigator.pop(
      context,
      LocationDraft(
        name: trimmedName,
        locationType: _type,
        address: trimmedAddress.isEmpty ? null : trimmedAddress,
        latitude: widget.current?.latitude,
        longitude: widget.current?.longitude,
        notes: trimmedNotes.isEmpty ? null : trimmedNotes,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.current != null;
    final scheme = Theme.of(context).colorScheme;
    return KeyboardSafeFormDialog(
      title: Text(isEdit ? tr('编辑地点') : tr('添加地点')),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!isEdit)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: scheme.primaryContainer.withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: scheme.primary.withValues(alpha: 0.18),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.auto_awesome, size: 16, color: scheme.primary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          tr('智能文本识别'),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: scheme.primary,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                        onPressed: _fillFromSharedText,
                        icon: const Icon(
                          Icons.content_paste_go_outlined,
                          size: 16,
                        ),
                        label: Text(
                          tr('从文本填充'),
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                  TextField(
                    controller: _sharedText,
                    minLines: 1,
                    maxLines: 3,
                    decoration: InputDecoration(
                      isDense: true,
                      labelText: tr('粘贴分享文本（可选）'),
                      hintText: tr('例如地图或聊天中复制的地点名称和地址'),
                    ),
                  ),
                ],
              ),
            ),
          TextField(
            controller: _name,
            autofocus: !isEdit,
            decoration: InputDecoration(
              labelText: tr('名称'),
              errorText: _nameError,
            ),
            onChanged: (_) {
              if (_nameError != null) setState(() => _nameError = null);
            },
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _type,
            decoration: InputDecoration(labelText: tr('类型')),
            items: LocationType.values
                .map(
                  (value) => DropdownMenuItem(
                    value: value,
                    child: Text(_typeLabel(value)),
                  ),
                )
                .toList(),
            onChanged: (value) {
              if (value != null) setState(() => _type = value);
            },
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _address,
            decoration: InputDecoration(labelText: tr('地址')),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _notes,
            decoration: InputDecoration(labelText: tr('备注')),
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

String _typeLabel(String value) => switch (value) {
      LocationType.home => tr('住所'),
      LocationType.school => tr('学校'),
      LocationType.work => tr('工作地'),
      LocationType.scenic => tr('景点'),
      LocationType.restaurant => tr('餐厅'),
      LocationType.transport => tr('交通'),
      _ => tr('地点'),
    };

IconData _typeIcon(String value) => switch (value) {
      LocationType.home => Icons.home_outlined,
      LocationType.school => Icons.school_outlined,
      LocationType.work => Icons.work_outline,
      LocationType.scenic => Icons.landscape_outlined,
      LocationType.restaurant => Icons.restaurant_outlined,
      LocationType.transport => Icons.directions_subway_outlined,
      _ => Icons.place_outlined,
    };

Color _typeColor(String value, Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  return switch (value) {
    LocationType.home =>
      isDark ? const Color(0xFFFB923C) : const Color(0xFFEA580C),
    LocationType.school =>
      isDark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB),
    LocationType.work =>
      isDark ? const Color(0xFF818CF8) : const Color(0xFF4F46E5),
    LocationType.scenic =>
      isDark ? const Color(0xFF2DD4BF) : const Color(0xFF0D9488),
    LocationType.restaurant =>
      isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706),
    LocationType.transport =>
      isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7),
    _ => isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569),
  };
}
