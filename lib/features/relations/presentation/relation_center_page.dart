import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/core/security/app_lock.dart';
import 'package:lifehub/core/settings/app_settings.dart';
import 'package:lifehub/features/relations/data/relation_repository.dart';
import 'package:lifehub/features/relations/domain/related_entity.dart';
import 'package:lifehub/features/relations/presentation/entity_relations_panel.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class RelationCenterPage extends ConsumerStatefulWidget {
  const RelationCenterPage({super.key, this.initialEntity});
  final EntityReference? initialEntity;

  @override
  ConsumerState<RelationCenterPage> createState() => _RelationCenterPageState();
}

class _RelationCenterPageState extends ConsumerState<RelationCenterPage> {
  EntityReference? selected;
  final _searchController = TextEditingController();
  String filterType = 'ALL';

  @override
  void initState() {
    super.initState();
    selected = widget.initialEntity;
  }

  @override
  void didUpdateWidget(covariant RelationCenterPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialEntity != oldWidget.initialEntity) {
      selected = widget.initialEntity;
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final globalRefresh = ref.watch(refreshProvider);
    final lock = ref.watch(appLockProvider);
    final privacyMode =
        ref.watch(appSettingsProvider.select((s) => s.privacyMode));
    final includeSensitive =
        !(lock.configured && !lock.isUnlocked) && !privacyMode;
    final repository = RelationRepository(ref.read(databaseProvider));
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final brightness = theme.brightness;
    final query = _searchController.text;
    final isSearching = query.trim().isNotEmpty || filterType != 'ALL';

    return PopScope(
      canPop: selected == null,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (selected != null) {
          setState(() => selected = null);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(selected != null ? tr('实体关联网络') : tr('统一关联中心')),
          leading: selected != null
              ? IconButton(
                  icon: const Icon(Icons.arrow_back),
                  tooltip: tr('返回关联总览'),
                  onPressed: () => setState(() => selected = null),
                )
              : null,
          actions: [
            if (selected != null)
              TextButton.icon(
                onPressed: () => setState(() => selected = null),
                icon: const Icon(Icons.clear_all),
                label: Text(tr('返回总览')),
              ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            if (selected != null) ...[
              _FocusedEntityHeader(
                key: ValueKey(
                  'header-$globalRefresh-$includeSensitive-${selected!.key}',
                ),
                reference: selected!,
                repository: repository,
                includeSensitive: includeSensitive,
                onClear: () => setState(() => selected = null),
              ),
              const SizedBox(height: 12),
              EntityRelationsPanel(
                key: ValueKey(selected!.key),
                entity: selected!,
              ),
            ] else ...[
              SearchBar(
                controller: _searchController,
                elevation: const WidgetStatePropertyAll(0),
                backgroundColor: WidgetStatePropertyAll(
                  scheme.surfaceContainerHighest.withValues(alpha: 0.48),
                ),
                hintText: tr('搜索任务、目标、项目、地点、旅行、证件等'),
                leading: const Icon(Icons.search),
                trailing: query.isNotEmpty
                    ? [
                        IconButton(
                          tooltip: tr('清空搜索'),
                          icon: const Icon(Icons.clear, size: 18),
                          onPressed: () {
                            _searchController.clear();
                            setState(() {});
                          },
                        ),
                      ]
                    : null,
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 10),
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
                          selected: filterType == val,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) => setState(() => filterType = val),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (isSearching)
                FutureBuilder<List<RelatedEntity>>(
                  key: ValueKey(
                    'search-$globalRefresh-$includeSensitive-$filterType-$query',
                  ),
                  future: repository.candidates(
                    query: query,
                    type: filterType,
                    includeSensitive: includeSensitive,
                  ),
                  builder: (context, snapshot) {
                    final candidates = snapshot.data ?? const <RelatedEntity>[];
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: Center(child: CircularProgressIndicator()),
                      );
                    }
                    if (candidates.isEmpty) {
                      return Container(
                        padding: const EdgeInsets.all(24),
                        alignment: Alignment.center,
                        child: Column(
                          children: [
                            Icon(
                              Icons.search_off,
                              size: 40,
                              color: scheme.outline,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              tr('未找到匹配的实体'),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 4,
                          ),
                          child: Text(
                            tr('匹配实体 ({0})，点击聚焦关联：', [candidates.length]),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.outline,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                        ...candidates.map((entity) {
                          final color =
                              typeColor(entity.reference.type, brightness);
                          return Card(
                            elevation: 0,
                            margin: const EdgeInsets.symmetric(vertical: 3),
                            color: scheme.surfaceContainerHighest
                                .withValues(alpha: 0.35),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: BorderSide(
                                color: scheme.outlineVariant
                                    .withValues(alpha: 0.35),
                                width: 0.8,
                              ),
                            ),
                            child: ListTile(
                              dense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 2,
                              ),
                              leading: Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: color.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Icon(
                                  entityIcon(entity.reference.type),
                                  size: 18,
                                  color: color,
                                ),
                              ),
                              title: Text(
                                entity.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                typeName(entity.reference.type),
                                style: TextStyle(fontSize: 11, color: color),
                              ),
                              trailing: Icon(
                                Icons.arrow_forward_ios,
                                size: 14,
                                color: scheme.outline,
                              ),
                              onTap: () =>
                                  setState(() => selected = entity.reference),
                            ),
                          );
                        }),
                      ],
                    );
                  },
                )
              else ...[
                _GlobalOverviewCard(
                  key: ValueKey('overview-$globalRefresh-$includeSensitive'),
                  repository: repository,
                  includeSensitive: includeSensitive,
                  onSelectHub: (ref) => setState(() => selected = ref),
                ),
                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Row(
                    children: [
                      Icon(
                        Icons.explore_outlined,
                        size: 18,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        tr('探索近期实体'),
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                FutureBuilder<List<RelatedEntity>>(
                  key: ValueKey('recent-$globalRefresh-$includeSensitive'),
                  future: repository.candidates(
                    includeSensitive: includeSensitive,
                  ),
                  builder: (context, snapshot) {
                    final list = snapshot.data ?? const <RelatedEntity>[];
                    if (list.isEmpty) {
                      return const SizedBox.shrink();
                    }
                    return Column(
                      children: [
                        for (final entity in list.take(6))
                          Builder(
                            builder: (context) {
                              final color =
                                  typeColor(entity.reference.type, brightness);
                              return Card(
                                elevation: 0,
                                margin: const EdgeInsets.symmetric(vertical: 3),
                                color: scheme.surfaceContainerHighest
                                    .withValues(alpha: 0.25),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  side: BorderSide(
                                    color: scheme.outlineVariant
                                        .withValues(alpha: 0.3),
                                    width: 0.8,
                                  ),
                                ),
                                child: ListTile(
                                  dense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 2,
                                  ),
                                  leading: Container(
                                    width: 32,
                                    height: 32,
                                    decoration: BoxDecoration(
                                      color: color.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Icon(
                                      entityIcon(entity.reference.type),
                                      size: 16,
                                      color: color,
                                    ),
                                  ),
                                  title: Text(
                                    entity.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w500,
                                      fontSize: 13,
                                    ),
                                  ),
                                  subtitle: Text(
                                    typeName(entity.reference.type),
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: color,
                                    ),
                                  ),
                                  trailing: Icon(
                                    Icons.hub_outlined,
                                    size: 16,
                                    color: scheme.outline,
                                  ),
                                  onTap: () => setState(
                                    () => selected = entity.reference,
                                  ),
                                ),
                              );
                            },
                          ),
                      ],
                    );
                  },
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

/// 聚焦实体的优雅头部卡片（解析真实标题，绝不展示机器码）
class _FocusedEntityHeader extends StatelessWidget {
  const _FocusedEntityHeader({
    super.key,
    required this.reference,
    required this.repository,
    this.includeSensitive = true,
    required this.onClear,
  });

  final EntityReference reference;
  final RelationRepository repository;
  final bool includeSensitive;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = typeColor(reference.type, theme.brightness);
    final typeStr = typeName(reference.type);

    return FutureBuilder<RelatedEntity?>(
      future: repository.resolveEntity(
        reference,
        includeSensitive: includeSensitive,
      ),
      builder: (context, snapshot) {
        final title = snapshot.data?.title ??
            (snapshot.connectionState == ConnectionState.waiting
                ? tr('加载中…')
                : tr('{0}（已删除或不可用）', [typeStr]));
        return Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: color.withValues(alpha: 0.3),
              width: 1.1,
            ),
          ),
          color: color.withValues(alpha: 0.08),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.16),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    entityIcon(reference.type),
                    color: color,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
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
                              color: color.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              typeStr,
                              style: TextStyle(
                                fontSize: 11,
                                color: color,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          Text(
                            tr('当前聚焦实体'),
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.outline,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                IconButton.filledTonal(
                  tooltip: tr('返回总览'),
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: onClear,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _GlobalOverviewCard extends StatelessWidget {
  const _GlobalOverviewCard({
    super.key,
    required this.repository,
    this.includeSensitive = true,
    required this.onSelectHub,
  });

  final RelationRepository repository;
  final bool includeSensitive;
  final ValueChanged<EntityReference> onSelectHub;

  @override
  Widget build(BuildContext context) => FutureBuilder<RelationOverviewStats>(
        future: repository.getOverviewStats(
          includeSensitive: includeSensitive,
        ),
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              ),
            );
          }
          final stats = snapshot.data!;
          final theme = Theme.of(context);
          final scheme = theme.colorScheme;
          final brightness = theme.brightness;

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
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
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
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          tr('全局网状网络概览'),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHighest
                                .withValues(alpha: 0.4),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${stats.totalLinks}',
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              Text(
                                tr('关联链接总数'),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.outline,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHighest
                                .withValues(alpha: 0.4),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${stats.linkedEntitiesCount}',
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              Text(
                                tr('已连接实体数'),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.outline,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (stats.topHubs.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest
                            .withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.info_outline,
                            size: 16,
                            color: scheme.outline,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              tr('暂无网络关联。先点击下方实体，即可建立双向关联。'),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.outline,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  else ...[
                    Text(
                      tr('TOP 核心生活枢纽'),
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    for (final hub in stats.topHubs)
                      Builder(
                        builder: (context) {
                          final color =
                              typeColor(hub.entity.reference.type, brightness);
                          return ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: color.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Icon(
                                entityIcon(hub.entity.reference.type),
                                size: 16,
                                color: color,
                              ),
                            ),
                            title: Text(
                              hub.entity.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              tr('{0} · {1} 个双向关联', [typeName(hub.entity.reference.type), hub.count]),
                              style: TextStyle(
                                fontSize: 11,
                                color: scheme.outline,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            trailing: Icon(
                              Icons.arrow_forward_ios,
                              size: 14,
                              color: scheme.outline,
                            ),
                            onTap: () => onSelectHub(hub.entity.reference),
                          );
                        },
                      ),
                  ],
                ],
              ),
            ),
          );
        },
      );
}
