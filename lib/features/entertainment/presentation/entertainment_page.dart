import 'package:flutter/material.dart';
import 'package:lifehub/features/entertainment/data/entertainment_repository.dart';
import 'package:lifehub/features/entertainment/domain/entertainment_models.dart';
import 'package:lifehub/l10n/app_localizations.dart';

/// 分组中文名：数据里的 group 只有英文标识，直接铺在界面上没人看得懂。
const List<String> _groupOrder = ['joke', 'story', 'atmosphere'];
final Map<String, String> _groupLabel = {
  'joke': tr('笑话与段子'),
  'story': tr('故事会'),
  'atmosphere': tr('睡前 · 治愈 · 悬疑'),
};
const Map<String, String> _groupEmoji = {
  'joke': '😄',
  'story': '📚',
  'atmosphere': '🌙',
};
final Map<String, String> _groupHint = {
  'joke': tr('一句话就能笑'),
  'story': tr('2 分钟读完一篇'),
  'atmosphere': tr('睡前、治愈与悬疑短篇'),
};

Color _groupAccent(String group, bool isDark, ColorScheme scheme) =>
    switch (group) {
      'joke' => isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706),
      'story' => isDark ? const Color(0xFF93C5FD) : const Color(0xFF2563EB),
      'atmosphere' =>
        isDark ? const Color(0xFFC4B5FD) : const Color(0xFF7C3AED),
      _ => scheme.primary,
    };

/// 分类专属 emoji：32 个分类此前只用 3 套配色 ×3 个图标，
/// 13 个笑话类卡片长得一模一样，只能靠文字辨认。
const Map<String, String> _categoryEmoji = {
  '普通笑话': '😄',
  '冷笑话': '🧊',
  '谐音梗': '🔤',
  '脑筋急转弯': '🤔',
  '反转笑话': '🔄',
  '程序员笑话': '💻',
  '校园笑话': '🎒',
  '职场笑话': '💼',
  '生活趣事': '🛒',
  '恋爱笑话': '💌',
  '儿童笑话': '🧒',
  '动物笑话': '🐾',
  '情侣笑话': '💞',
  '寓言故事': '🦊',
  '成语故事': '📜',
  '历史故事': '🏛️',
  '民间故事': '🧺',
  '神话故事': '🐉',
  '哲理故事': '🪷',
  '励志故事': '🌱',
  '爱情故事': '🌹',
  '友情故事': '🤝',
  '亲情故事': '🏡',
  '科幻故事': '🚀',
  '冒险故事': '🧭',
  '童话故事': '🏰',
  '名人小故事': '🎩',
  '一分钟历史': '⏳',
  '睡前故事': '🌙',
  '治愈故事': '🍵',
  '悬疑故事': '🔍',
  '微小说': '📖',
};

String _emojiFor(EntertainmentCategory category) =>
    _categoryEmoji[category.name] ?? _groupEmoji[category.group] ?? '🎈';

/// 长度标签：替换原来几乎恒为"约 8-9 秒"的无信息量徽章。
String _lengthLabel(EntertainmentItem item) {
  if (item.contentType == 'riddle') return tr('考考你');
  final length = item.body.replaceAll(RegExp(r'\s+'), '').length;
  if (length <= 40) return tr('一句话');
  if (length <= 200) return tr('1 分钟');
  final minutes = (length / 260).ceil().clamp(2, 30);
  return tr('{0} 分钟', [minutes]);
}

/// 脑筋急转弯的正文形如"答案：球门"，抽出来才能做到"先想再揭晓"。
String? _riddleAnswer(EntertainmentItem item) {
  if (item.contentType != 'riddle') return null;
  final body = item.body.trim();
  for (final prefix in [tr('答案：'), tr('答案:')]) {
    if (body.startsWith(prefix)) {
      return body.substring(prefix.length).trim();
    }
  }
  return null;
}

class EntertainmentPage extends StatefulWidget {
  const EntertainmentPage({super.key});

  @override
  State<EntertainmentPage> createState() => _EntertainmentPageState();
}

class _EntertainmentPageState extends State<EntertainmentPage> {
  final repository = EntertainmentRepository();
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('笑话与故事')),
        actions: [
          PopupMenuButton<String>(
            tooltip: tr('更多'),
            onSelected: (value) {
              if (value == 'favorites') {
                _openList(
                  title: tr('我的收藏'),
                  load: () => repository.visibleItems(favoritesOnly: true),
                  emptyHint: tr('还没有收藏\n在内容页点「收藏」就会出现在这里'),
                );
              } else {
                _openList(
                  title: tr('屏蔽管理'),
                  load: repository.blockedItems,
                  emptyHint: tr('没有被屏蔽的内容\n误触「屏蔽」后可在这里恢复'),
                );
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'favorites',
                child: Row(
                  children: [
                    Icon(Icons.star_outline_rounded, size: 19),
                    SizedBox(width: 8),
                    Text(tr('我的收藏')),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'blocked',
                child: Row(
                  children: [
                    Icon(Icons.block_rounded, size: 19),
                    SizedBox(width: 8),
                    Text(tr('屏蔽管理')),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: SearchBar(
              controller: _query,
              hintText: tr('搜索标题、正文或分类'),
              elevation: const WidgetStatePropertyAll(0),
              backgroundColor: WidgetStatePropertyAll(
                colorScheme.surfaceContainerLow,
              ),
              side: WidgetStatePropertyAll(
                BorderSide(
                  color: colorScheme.outlineVariant.withValues(
                    alpha: isDark ? 0.45 : 0.6,
                  ),
                ),
              ),
              constraints: const BoxConstraints(minHeight: 46),
              padding: const WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: 14),
              ),
              leading: Icon(
                Icons.search_rounded,
                size: 20,
                color: colorScheme.onSurfaceVariant,
              ),
              trailing: [
                if (_query.text.isNotEmpty)
                  IconButton(
                    tooltip: tr('清空'),
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.clear, size: 18),
                    onPressed: () => setState(_query.clear),
                  ),
              ],
              onChanged: (_) => setState(() {}),
            ),
          ),
          Expanded(
            child: FutureBuilder<EntertainmentLibrary>(
              future: repository.load(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.error_outline,
                            size: 40,
                            color: colorScheme.error,
                          ),
                          const SizedBox(height: 10),
                          Text(tr('内容库加载失败')),
                        ],
                      ),
                    ),
                  );
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (_query.text.trim().isNotEmpty) {
                  return FutureBuilder<List<EntertainmentItem>>(
                    future: repository.visibleItems(query: _query.text),
                    builder: (context, results) => results.hasData
                        ? EntertainmentItemList(
                            items: results.data!,
                            repository: repository,
                            emptyHint: tr('没有找到与「{0}」相关的内容', [_query.text.trim()]),
                          )
                        : const Center(child: CircularProgressIndicator()),
                  );
                }
                return _buildSections(context, snapshot.data!);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSections(BuildContext context, EntertainmentLibrary library) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final textScale =
        MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.35);
    final cardHeight = 104.0 * textScale;

    final byGroup = <String, List<EntertainmentCategory>>{};
    for (final category in library.categories) {
      (byGroup[category.group] ??= []).add(category);
    }
    final countByCategory = <String, int>{};
    for (final item in library.items) {
      countByCategory[item.categoryId] =
          (countByCategory[item.categoryId] ?? 0) + 1;
    }

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: _buildHero(context, totalItems: library.items.length),
        ),
        for (final group in _groupOrder)
          if ((byGroup[group] ?? const []).isNotEmpty) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: _groupAccent(group, isDark, colorScheme)
                            .withValues(alpha: isDark ? 0.18 : 0.14),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        _groupEmoji[group] ?? '🎈',
                        style: const TextStyle(fontSize: 15),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        _groupLabel[group] ?? group,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _groupHint[group] ?? '',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.outline,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: colorScheme.surfaceContainerHighest.withValues(
                          alpha: 0.65,
                        ),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        tr('{0} 类', [byGroup[group]!.length]),
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 10.5,
                          color: colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                  mainAxisExtent: cardHeight,
                ),
                itemCount: byGroup[group]!.length,
                itemBuilder: (context, index) {
                  final category = byGroup[group]![index];
                  return _CategoryCard(
                    emoji: _emojiFor(category),
                    name: category.name,
                    count: countByCategory[category.id] ?? 0,
                    accent: _groupAccent(group, isDark, colorScheme),
                    onTap: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => EntertainmentCategoryPage(
                            category: category,
                            repository: repository,
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        const SliverToBoxAdapter(child: SizedBox(height: 28)),
      ],
    );
  }

  /// 顶部入口卡：两个语义互补的快捷入口一行排开。
  Widget _buildHero(BuildContext context, {required int totalItems}) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final start = isDark
        ? colorScheme.primaryContainer.withValues(alpha: 0.42)
        : const Color(0xFFF1EAFF);
    final end = isDark
        ? colorScheme.tertiaryContainer.withValues(alpha: 0.34)
        : const Color(0xFFFFF0E2);

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 2, 16, 0),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [start, end],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: colorScheme.primary.withValues(alpha: isDark ? 0.28 : 0.16),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('今天来点什么？'),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      tr('离线收录 {0} 篇段子与短篇，随时放松片刻', [totalItems]),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colorScheme.surface.withValues(
                    alpha: isDark ? 0.35 : 0.72,
                  ),
                  borderRadius: BorderRadius.circular(13),
                ),
                alignment: Alignment.center,
                child: const Text('✨', style: TextStyle(fontSize: 20)),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    backgroundColor: colorScheme.surface.withValues(
                      alpha: isDark ? 0.42 : 0.85,
                    ),
                    foregroundColor: colorScheme.onSurface,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () =>
                      _random(contentTypes: const {'joke', 'riddle'}),
                  icon: Icon(
                    Icons.sentiment_very_satisfied_rounded,
                    size: 18,
                    color: _groupAccent('joke', isDark, colorScheme),
                  ),
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      tr('逗我一下'),
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    backgroundColor: colorScheme.surface.withValues(
                      alpha: isDark ? 0.42 : 0.85,
                    ),
                    foregroundColor: colorScheme.onSurface,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => _random(contentTypes: const {'story'}),
                  icon: Icon(
                    Icons.auto_stories_outlined,
                    size: 18,
                    color: _groupAccent('story', isDark, colorScheme),
                  ),
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      tr('听个故事'),
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _random({Set<String>? contentTypes}) async {
    final items = await repository.randomSequence(contentTypes: contentTypes);
    if (items.isEmpty || !mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => EntertainmentItemPage(
          item: items.first,
          items: items,
          repository: repository,
        ),
      ),
    );
  }

  Future<void> _openList({
    required String title,
    required Future<List<EntertainmentItem>> Function() load,
    required String emptyHint,
  }) async {
    final items = await load();
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(title)),
          body: EntertainmentItemList(
            items: items,
            repository: repository,
            emptyHint: emptyHint,
          ),
        ),
      ),
    );
  }
}

/// 分类小卡：柔色图标底槽 + 名称 + 条数。
class _CategoryCard extends StatelessWidget {
  const _CategoryCard({
    required this.emoji,
    required this.name,
    required this.count,
    required this.accent,
    required this.onTap,
  });

  final String emoji;
  final String name;
  final int count;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: isDark
          ? colorScheme.surfaceContainerLow
          : colorScheme.surface.withValues(alpha: 0.94),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(
            alpha: isDark ? 0.42 : 0.55,
          ),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: isDark ? 0.18 : 0.13),
                  borderRadius: BorderRadius.circular(11),
                ),
                alignment: Alignment.center,
                child: Text(emoji, style: const TextStyle(fontSize: 18)),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    name,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      height: 1.2,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    tr('{0} 条', [count]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colorScheme.outline,
                      fontSize: 11,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class EntertainmentCategoryPage extends StatelessWidget {
  const EntertainmentCategoryPage({
    super.key,
    required this.category,
    required this.repository,
  });
  final EntertainmentCategory category;
  final EntertainmentRepository repository;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text('${_emojiFor(category)} ${category.name}'),
        ),
        body: FutureBuilder<List<EntertainmentItem>>(
          future: repository.visibleItems(categoryId: category.id),
          builder: (context, snapshot) => snapshot.hasData
              ? EntertainmentItemList(
                  items: snapshot.data!,
                  repository: repository,
                  emptyHint: tr('这个分类暂时没有内容'),
                )
              : const Center(child: CircularProgressIndicator()),
        ),
      );
}

/// 内容列表：带正文摘要、长度标签、收藏与已读标记。
class EntertainmentItemList extends StatefulWidget {
  const EntertainmentItemList({
    super.key,
    required this.items,
    required this.repository,
    this.emptyHint = '暂无内容',
  });

  final List<EntertainmentItem> items;
  final EntertainmentRepository repository;
  final String emptyHint;

  @override
  State<EntertainmentItemList> createState() => _EntertainmentItemListState();
}

class _EntertainmentItemListState extends State<EntertainmentItemList> {
  Set<String> _favorites = const {};
  Set<String> _history = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final favorites = await widget.repository.favorites();
    final history = await widget.repository.history();
    if (!mounted) return;
    setState(() {
      _favorites = favorites;
      _history = history.toSet();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final starColor =
        isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706);

    if (widget.items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer.withValues(
                    alpha: isDark ? 0.35 : 0.55,
                  ),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.auto_stories_outlined,
                  size: 30,
                  color: colorScheme.primary,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                widget.emptyHint,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
      itemCount: widget.items.length,
      itemBuilder: (context, index) {
        final item = widget.items[index];
        final answer = _riddleAnswer(item);
        final isRead = _history.contains(item.id);
        final isFav = _favorites.contains(item.id);
        final preview = answer != null
            ? tr('点击揭晓答案')
            : item.body.replaceAll('\n', ' ').trim();

        return Card(
          elevation: 0,
          margin: const EdgeInsets.only(bottom: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: colorScheme.outlineVariant.withValues(
                alpha: isDark ? 0.42 : 0.55,
              ),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => EntertainmentItemPage(
                    item: item,
                    items: widget.items,
                    initialIndex: index,
                    repository: widget.repository,
                  ),
                ),
              );
              if (mounted) await _load();
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            if (isFav) ...[
                              Icon(Icons.star_rounded, size: 15, color: starColor),
                              const SizedBox(width: 4),
                            ],
                            Flexible(
                              child: Text(
                                item.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: isRead
                                      ? colorScheme.onSurfaceVariant
                                      : colorScheme.onSurface,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        Text(
                          preview,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant.withValues(
                              alpha: 0.9,
                            ),
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            _MiniTag(text: _lengthLabel(item)),
                            const SizedBox(width: 6),
                            if (isRead) ...[
                              _MiniTag(text: tr('已读'), subtle: true),
                              const SizedBox(width: 6),
                            ],
                            Flexible(
                              child: Text(
                                item.category,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colorScheme.outline,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: colorScheme.outlineVariant,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _MiniTag extends StatelessWidget {
  const _MiniTag({required this.text, this.subtle = false});
  final String text;
  final bool subtle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: subtle
            ? colorScheme.surfaceContainerHighest.withValues(alpha: 0.7)
            : colorScheme.secondaryContainer.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: theme.textTheme.labelSmall?.copyWith(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: subtle
              ? colorScheme.onSurfaceVariant
              : colorScheme.onSecondaryContainer,
        ),
      ),
    );
  }
}

class EntertainmentItemPage extends StatefulWidget {
  const EntertainmentItemPage({
    super.key,
    required this.item,
    required this.repository,
    this.items,
    this.initialIndex = 0,
  });
  final EntertainmentItem item;
  final EntertainmentRepository repository;
  final List<EntertainmentItem>? items;
  final int initialIndex;

  @override
  State<EntertainmentItemPage> createState() => _EntertainmentItemPageState();
}

class _EntertainmentItemPageState extends State<EntertainmentItemPage> {
  bool favorite = false;
  bool blocked = false;
  bool deferred = false;
  bool revealed = false;
  late final List<EntertainmentItem> items;
  late int index;

  EntertainmentItem get item => items[index];

  @override
  void initState() {
    super.initState();
    items = widget.items?.isNotEmpty == true
        ? List<EntertainmentItem>.of(widget.items!)
        : [widget.item];
    index = widget.initialIndex.clamp(0, items.length - 1);
    _loadState();
    widget.repository.recordViewed(item.id);
  }

  Future<void> _loadState() async {
    final values = await Future.wait([
      widget.repository.favorites(),
      widget.repository.blocked(),
      widget.repository.deferred(),
    ]);
    if (!mounted) return;
    setState(() {
      favorite = values[0].contains(item.id);
      blocked = values[1].contains(item.id);
      deferred = values[2].contains(item.id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final starColor =
        isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706);
    final accent = _groupAccent(item.group, isDark, colorScheme);
    final answer = _riddleAnswer(item);

    return Scaffold(
      appBar: AppBar(
        title: Text(item.category),
        actions: [
          if (items.length > 1)
            Padding(
              padding: const EdgeInsets.only(right: 14),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest.withValues(
                      alpha: 0.7,
                    ),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${index + 1}/${items.length}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      body: GestureDetector(
        onHorizontalDragEnd: (details) {
          final velocity = details.primaryVelocity ?? 0;
          if (velocity < -120) {
            _next();
          } else if (velocity > 120) {
            _previous();
          }
        },
        behavior: HitTestBehavior.deferToChild,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            Card(
              elevation: 0,
              margin: EdgeInsets.zero,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
                side: BorderSide(
                  color: colorScheme.outlineVariant.withValues(
                    alpha: isDark ? 0.45 : 0.6,
                  ),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: accent.withValues(
                              alpha: isDark ? 0.18 : 0.13,
                            ),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            _lengthLabel(item),
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: accent,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const Spacer(),
                        if (favorite)
                          Icon(Icons.star_rounded, size: 20, color: starColor),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      item.title,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Divider(
                      height: 1,
                      color: colorScheme.outlineVariant.withValues(alpha: 0.45),
                    ),
                    const SizedBox(height: 16),
                    if (answer == null)
                      SelectableText(
                        item.body,
                        style: theme.textTheme.bodyLarge?.copyWith(height: 1.8),
                      )
                    else if (revealed)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: colorScheme.primaryContainer.withValues(
                            alpha: isDark ? 0.35 : 0.55,
                          ),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: colorScheme.primary.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tr('揭晓答案'),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: colorScheme.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 6),
                            SelectableText(
                              answer,
                              style: theme.textTheme.headlineSmall?.copyWith(
                                height: 1.5,
                                fontWeight: FontWeight.w700,
                                color: colorScheme.primary,
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        decoration: BoxDecoration(
                          color: colorScheme.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        alignment: Alignment.center,
                        child: FilledButton.tonalIcon(
                          onPressed: () => setState(() => revealed = true),
                          icon: const Icon(Icons.lightbulb_outline_rounded),
                          label: Text(tr('点击揭晓答案')),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: index == 0 ? null : _previous,
                    icon: const Icon(Icons.arrow_back_rounded, size: 18),
                    label: Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text(tr('上一条')),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: _next,
                    icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                    label: Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text(tr('下一条')),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                FilterChip(
                  showCheckmark: false,
                  selected: favorite,
                  avatar: Icon(
                    favorite ? Icons.star_rounded : Icons.star_outline_rounded,
                    size: 18,
                    color: favorite ? starColor : null,
                  ),
                  label: Text(tr('收藏')),
                  onSelected: (_) async {
                    final value =
                        await widget.repository.toggleFavorite(item.id);
                    if (mounted) setState(() => favorite = value);
                  },
                ),
                FilterChip(
                  showCheckmark: false,
                  selected: deferred,
                  avatar: const Icon(Icons.vertical_align_bottom, size: 18),
                  label: Text(tr('置为最后')),
                  onSelected: (_) async {
                    final value =
                        await widget.repository.toggleDeferred(item.id);
                    if (mounted) setState(() => deferred = value);
                  },
                ),
                FilterChip(
                  showCheckmark: false,
                  selected: blocked,
                  avatar: Icon(
                    Icons.block_rounded,
                    size: 18,
                    color: blocked ? colorScheme.error : null,
                  ),
                  label: Text(tr('屏蔽')),
                  onSelected: (_) async {
                    final value =
                        await widget.repository.toggleBlocked(item.id);
                    if (!context.mounted) return;
                    setState(() => blocked = value);
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(
                          content: Text(
                            value ? tr('已屏蔽，可在「屏蔽管理」里恢复') : tr('已取消屏蔽'),
                          ),
                        ),
                      );
                  },
                ),
              ],
            ),
            const SizedBox(height: 10),
            Center(
              child: Text(
                tr('左右滑动也可以切换上一条 / 下一条'),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colorScheme.outline,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _previous() async {
    if (index == 0) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr('这已经是第一条了'))));
      return;
    }
    setState(() {
      index--;
      revealed = false;
    });
    await widget.repository.recordViewed(item.id);
    await _loadState();
  }

  Future<void> _next() async {
    if (index >= items.length - 1) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr('这已经是最后一条了'))));
      return;
    }
    setState(() {
      index++;
      revealed = false;
    });
    await widget.repository.recordViewed(item.id);
    await _loadState();
  }
}
