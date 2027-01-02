import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/core/security/app_lock.dart';
import 'package:lifehub/core/settings/app_settings.dart';
import 'package:lifehub/shared/ui/app_lock_dialogs.dart';
import 'package:lifehub/features/goal/presentation/goal_detail_page.dart';
import 'package:lifehub/features/project/presentation/projects_page.dart';
import 'package:lifehub/features/relations/data/relation_repository.dart';
import 'package:lifehub/features/relations/domain/related_entity.dart';
import 'package:lifehub/features/search/data/search_repository.dart';
import 'package:lifehub/features/search/presentation/entity_detail_page.dart';
import 'package:lifehub/l10n/app_localizations.dart';

List<(String, String)> get kRelationFilterTypes => <(String, String)>[
  (tr('全部'), 'ALL'),
  (tr('任务'), 'TASK'),
  (tr('目标'), 'GOAL'),
  (tr('项目'), 'PROJECT'),
  (tr('日程'), 'EVENT'),
  (tr('课程'), 'COURSE'),
  (tr('地点'), 'LOCATION'),
  (tr('旅行'), 'TRIP'),
  (tr('资料'), 'SAVED_ITEM'),
  (tr('证件'), 'CREDENTIAL'),
  (tr('快递'), 'PARCEL'),
  (tr('物资'), 'HOUSEHOLD'),
  (tr('收支'), 'FINANCE'),
  (tr('阅读'), 'READING'),
  (tr('维护'), 'MAINTENANCE'),
  (tr('订阅'), 'SUBSCRIPTION'),
];

class EntityRelationsPanel extends ConsumerStatefulWidget {
  const EntityRelationsPanel({
    super.key,
    required this.entity,
    this.compact = false,
  });

  final EntityReference entity;
  final bool compact;

  @override
  ConsumerState<EntityRelationsPanel> createState() =>
      _EntityRelationsPanelState();
}

class _EntityRelationsPanelState extends ConsumerState<EntityRelationsPanel> {
  int revision = 0;

  @override
  Widget build(BuildContext context) {
    final globalRefresh = ref.watch(refreshProvider);
    final lock = ref.watch(appLockProvider);
    final privacyMode =
        ref.watch(appSettingsProvider.select((s) => s.privacyMode));
    final includeSensitive = !(lock.configured && !lock.isUnlocked) && !privacyMode;
    final repository = RelationRepository(ref.read(databaseProvider));
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final brightness = theme.brightness;

    return FutureBuilder<List<EntityRelation>>(
      key: ValueKey(
        '$globalRefresh:$revision:$includeSensitive:${widget.entity.key}',
      ),
      future: repository.relationsFor(
        widget.entity,
        includeSensitive: includeSensitive,
      ),
      builder: (context, snapshot) {
        final relations = snapshot.data ?? const <EntityRelation>[];
        return Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: scheme.outlineVariant.withValues(alpha: 0.4),
              width: 1,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: scheme.primary.withValues(alpha: 0.12),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.hub_outlined,
                            size: 18,
                            color: scheme.primary,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tr('双向关联网络'),
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              relations.isEmpty
                                  ? tr('未建立关联')
                                  : tr('已连接 {0} 个相关实体', [relations.length]),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                                fontSize: 11,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      onPressed: () => _add(repository),
                      icon: const Icon(Icons.add_link, size: 16),
                      label: Text(tr('添加关联')),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (snapshot.connectionState == ConnectionState.waiting)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(child: LinearProgressIndicator()),
                  )
                else if (relations.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color:
                          scheme.surfaceContainerHighest.withValues(alpha: 0.3),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      children: [
                        Icon(
                          Icons.link_off_outlined,
                          size: 32,
                          color: scheme.outline,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          tr('暂无双向关联'),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          tr('点击上方“添加关联”，可与任务、目标、日程、地点或资料建立网状连接'),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  ...relations.map((relation) {
                    final color = typeColor(
                      relation.entity.reference.type,
                      brightness,
                    );
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Material(
                        color: scheme.surfaceContainerHighest
                            .withValues(alpha: 0.35),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(
                            color:
                                scheme.outlineVariant.withValues(alpha: 0.35),
                            width: 0.8,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                        dense: widget.compact,
                        contentPadding: const EdgeInsets.fromLTRB(10, 4, 6, 4),
                        leading: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(
                            entityIcon(relation.entity.reference.type),
                            size: 18,
                            color: color,
                          ),
                        ),
                        title: Text(
                          relation.entity.title,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 6,
                            runSpacing: 2,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: color.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  typeName(relation.entity.reference.type),
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: color,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: scheme.primary.withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  relationTypeName(relation.relationType),
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: scheme.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (relation.note != null &&
                                  relation.note!.trim().isNotEmpty)
                                Text(
                                  relation.note!.trim(),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontSize: 11,
                                    color: scheme.outline,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                            ],
                          ),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: tr('解除关联'),
                              icon: const Icon(Icons.link_off, size: 20),
                              onPressed: () async {
                                final confirmed = await showDialog<bool>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    title: Text(tr('解除关联')),
                                    content: Text(
                                      tr('确定要解除与“{0}”的双向关联吗？', [relation.entity.title]),
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(ctx, false),
                                        child: Text(tr('取消')),
                                      ),
                                      FilledButton(
                                        onPressed: () =>
                                            Navigator.pop(ctx, true),
                                        child: Text(tr('解除')),
                                      ),
                                    ],
                                  ),
                                );
                                if (confirmed == true) {
                                  await repository.unlink(
                                    widget.entity,
                                    relation.entity.reference,
                                  );
                                  ref.read(refreshProvider.notifier).state++;
                                  if (mounted) setState(() => revision++);
                                }
                              },
                            ),
                            Icon(
                              Icons.chevron_right,
                              size: 18,
                              color: scheme.outline,
                            ),
                          ],
                        ),
                        onTap: () => _navigateToDetail(context, relation.entity),
                      ),
                    ),
                    );
                  }),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _navigateToDetail(
    BuildContext context,
    RelatedEntity entity,
  ) async {
    final lock = ref.read(appLockProvider);
    if (lock.configured && !lock.isUnlocked) {
      final repo = RelationRepository(ref.read(databaseProvider));
      if (await repo.isSensitiveEntity(entity.reference)) {
        if (!context.mounted) return;
        final allowed = await ensureAppUnlocked(
          context,
          ref,
          title: tr('查看敏感关联内容'),
        );
        if (!allowed || !context.mounted) return;
      }
    }
    if (!context.mounted) return;
    final type = entity.reference.type.toUpperCase();
    final id = entity.reference.id;
    if (type == 'GOAL') {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => GoalDetailPage(goalId: id)),
      );
      return;
    }
    if (type == 'PROJECT') {
      final database = ref.read(databaseProvider);
      final project = await (database.select(database.projects)
            ..where((p) => p.id.equals(id)))
          .getSingleOrNull();
      if (project != null && context.mounted) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => ProjectDetailPage(project: project),
          ),
        );
        return;
      }
    }
    if (context.mounted) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => EntityDetailPage(
            result: SearchResult(
              type: entity.reference.type,
              id: entity.reference.id,
              title: entity.title,
            ),
          ),
        ),
      );
    }
  }

  Future<void> _add(RelationRepository repository) async {
    final result = await showModalBottomSheet<
        ({RelatedEntity entity, String relationType, String? note})>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        final lock = ref.read(appLockProvider);
        final privacyMode = ref.read(appSettingsProvider).privacyMode;
        return _AddRelationSheet(
          repository: repository,
          currentEntity: widget.entity,
          includeSensitive:
              !(lock.configured && !lock.isUnlocked) && !privacyMode,
        );
      },
    );

    if (result != null) {
      await repository.link(
        widget.entity,
        result.entity.reference,
        relationType: result.relationType,
        note: result.note,
      );
      ref.read(refreshProvider.notifier).state++;
      if (mounted) setState(() => revision++);
    }
  }
}

/// 底部防溢出自适应关联面板（实时走仓储检索，避免超出 30 条搜不到）
class _AddRelationSheet extends StatefulWidget {
  const _AddRelationSheet({
    required this.repository,
    required this.currentEntity,
    this.includeSensitive = true,
  });

  final RelationRepository repository;
  final EntityReference currentEntity;
  final bool includeSensitive;

  @override
  State<_AddRelationSheet> createState() => _AddRelationSheetState();
}

class _AddRelationSheetState extends State<_AddRelationSheet> {
  final _searchCtrl = TextEditingController();
  String selectedType = 'ALL';
  RelatedEntity? pickedEntity;
  String relationType = 'RELATED';
  final noteController = TextEditingController();
  late Future<List<RelatedEntity>> _candidatesFuture;

  @override
  void initState() {
    super.initState();
    _reloadCandidates();
  }

  void _reloadCandidates() {
    _candidatesFuture = widget.repository
        .candidates(
          query: _searchCtrl.text,
          type: selectedType,
          includeSensitive: widget.includeSensitive,
        )
        .then(
          (list) => list
              .where((value) => value.reference.key != widget.currentEntity.key)
              .toList(),
        );
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final brightness = theme.brightness;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final maxH = MediaQuery.of(context).size.height * 0.78;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxH),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: scheme.outlineVariant,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    pickedEntity == null ? tr('选择要关联的内容') : tr('配置关联关系'),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (pickedEntity != null)
                    TextButton(
                      onPressed: () => setState(() => pickedEntity = null),
                      child: Text(tr('重选实体')),
                    )
                  else
                    IconButton(
                      tooltip: tr('关闭'),
                      icon: const Icon(Icons.close, size: 20),
                      onPressed: () => Navigator.pop(context),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              if (pickedEntity == null) ...[
                TextField(
                  controller: _searchCtrl,
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: _searchCtrl.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: tr('清空'),
                            icon: const Icon(Icons.clear, size: 18),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(_reloadCandidates);
                            },
                          ),
                    hintText: tr('搜索标题...'),
                    isDense: true,
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onChanged: (_) => setState(_reloadCandidates),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final (label, val) in kRelationFilterTypes)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            showCheckmark: false,
                            label: Text(
                              label,
                              style: const TextStyle(fontSize: 12),
                            ),
                            selected: selectedType == val,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) => setState(() {
                              selectedType = val;
                              _reloadCandidates();
                            }),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: FutureBuilder<List<RelatedEntity>>(
                    future: _candidatesFuture,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting &&
                          !snapshot.hasData) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      final filtered = snapshot.data ?? const <RelatedEntity>[];
                      if (filtered.isEmpty) {
                        return Center(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Text(tr('没有找到可关联的内容')),
                          ),
                        );
                      }
                      return ListView.separated(
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final item = filtered[index];
                          final color =
                              typeColor(item.reference.type, brightness);
                          return ListTile(
                            dense: true,
                            contentPadding:
                                const EdgeInsets.symmetric(horizontal: 4),
                            leading: Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: color.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Icon(
                                entityIcon(item.reference.type),
                                size: 16,
                                color: color,
                              ),
                            ),
                            title: Text(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w500),
                            ),
                            subtitle: Text(
                              typeName(item.reference.type),
                              style: TextStyle(fontSize: 11, color: color),
                            ),
                            trailing: const Icon(Icons.chevron_right, size: 18),
                            onTap: () => setState(() => pickedEntity = item),
                          );
                        },
                      );
                    },
                  ),
                ),
              ] else ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color:
                        scheme.surfaceContainerHighest.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        entityIcon(pickedEntity!.reference.type),
                        color:
                            typeColor(pickedEntity!.reference.type, brightness),
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          pickedEntity!.title,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        typeName(pickedEntity!.reference.type),
                        style: TextStyle(
                          fontSize: 11,
                          color: typeColor(
                            pickedEntity!.reference.type,
                            brightness,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  tr('关联关系类型'),
                  style: theme.textTheme.bodySmall
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final (label, val) in [
                      (tr('相关'), 'RELATED'),
                      (tr('依赖于'), 'DEPENDS_ON'),
                      (tr('属于'), 'BELONGS_TO'),
                      (tr('包含'), 'PARENT_OF'),
                      (tr('参考依据'), 'REFERENCE'),
                    ])
                      ChoiceChip(
                        showCheckmark: false,
                        label: Text(label),
                        selected: relationType == val,
                        onSelected: (_) => setState(() => relationType = val),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: noteController,
                  decoration: InputDecoration(
                    labelText: tr('关联备注说明（可选）'),
                    hintText: tr('如：核心前置依据、参考资料等'),
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () {
                      Navigator.pop(
                        context,
                        (
                          entity: pickedEntity!,
                          relationType: relationType,
                          note: noteController.text.trim().isEmpty
                              ? null
                              : noteController.text.trim(),
                        ),
                      );
                    },
                    icon: const Icon(Icons.check),
                    label: Text(tr('确认建立关联')),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

Color typeColor(String type, [Brightness brightness = Brightness.light]) {
  final isDark = brightness == Brightness.dark;
  return switch (type.toUpperCase()) {
    'TASK' => isDark ? const Color(0xFF60A5FA) : const Color(0xFF1976D2),
    'GOAL' => isDark ? const Color(0xFFFB923C) : const Color(0xFFE65100),
    'PROJECT' => isDark ? const Color(0xFFC084FC) : const Color(0xFF6A1B9A),
    'EVENT' => isDark ? const Color(0xFF2DD4BF) : const Color(0xFF00897B),
    'COURSE' => isDark ? const Color(0xFF38BDF8) : const Color(0xFF0288D1),
    'LOCATION' => isDark ? const Color(0xFFF472B6) : const Color(0xFFC2185B),
    'SAVED_ITEM' => isDark ? const Color(0xFFD6A884) : const Color(0xFF5D4037),
    'TRIP' => isDark ? const Color(0xFF22D3EE) : const Color(0xFF0097A7),
    'HOUSEHOLD' => isDark ? const Color(0xFF94A3B8) : const Color(0xFF455A64),
    'FINANCE' => isDark ? const Color(0xFF34D399) : const Color(0xFF2E7D32),
    'CREDENTIAL' => isDark ? const Color(0xFFA78BFA) : const Color(0xFF512DA8),
    'SUBSCRIPTION' => isDark ? const Color(0xFFFBBF24) : const Color(0xFFF57C00),
    'MAINTENANCE' => isDark ? const Color(0xFFE879F9) : const Color(0xFF7B1FA2),
    'READING' => isDark ? const Color(0xFF4ADE80) : const Color(0xFF388E3C),
    'PARCEL' => isDark ? const Color(0xFFF87171) : const Color(0xFFD84315),
    _ => isDark ? const Color(0xFF94A3B8) : const Color(0xFF546E7A),
  };
}

IconData entityIcon(String type) => switch (type.toUpperCase()) {
      'TASK' => Icons.check_circle_outline,
      'GOAL' => Icons.flag_outlined,
      'PROJECT' => Icons.folder_outlined,
      'TRIP' => Icons.luggage_outlined,
      'LOCATION' => Icons.place_outlined,
      'SAVED_ITEM' => Icons.bookmark_outline,
      'HOUSEHOLD' => Icons.inventory_2_outlined,
      'FINANCE' => Icons.receipt_long_outlined,
      'CREDENTIAL' => Icons.badge_outlined,
      'EVENT' => Icons.event_outlined,
      'COURSE' => Icons.school_outlined,
      'SUBSCRIPTION' => Icons.autorenew,
      'MAINTENANCE' => Icons.home_repair_service_outlined,
      'READING' => Icons.menu_book_outlined,
      'PARCEL' => Icons.local_shipping_outlined,
      _ => Icons.link,
    };

String typeName(String type) => switch (type.toUpperCase()) {
      'TASK' => tr('任务'),
      'GOAL' => tr('目标'),
      'PROJECT' => tr('项目'),
      'TRIP' => tr('旅行'),
      'LOCATION' => tr('地点'),
      'SAVED_ITEM' => tr('资料'),
      'HOUSEHOLD' => tr('家庭物品'),
      'FINANCE' => tr('收支记录'),
      'CREDENTIAL' => tr('证件'),
      'EVENT' => tr('日程'),
      'COURSE' => tr('课程'),
      'SUBSCRIPTION' => tr('订阅'),
      'MAINTENANCE' => tr('维护计划'),
      'READING' => tr('阅读进度'),
      'PARCEL' => tr('快递'),
      _ => type,
    };

String relationTypeName(String type) => switch (type.toUpperCase()) {
      'DEPENDS_ON' => tr('依赖于'),
      'BELONGS_TO' => tr('属于'),
      'PARENT_OF' => tr('包含'),
      'REFERENCE' => tr('参考依据'),
      'BLOCKED_BY' => tr('阻塞于'),
      'RELATED' => tr('相关'),
      _ => type,
    };
