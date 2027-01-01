import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/life_records/data/anniversary_repository.dart';
import 'package:lifehub/features/life_records/data/lunar_date_helper.dart';
import 'package:lifehub/features/life_records/presentation/life_record_dialogs.dart';
import 'package:lifehub/shared/ui/actionable_empty_state.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class AnniversariesPage extends ConsumerStatefulWidget {
  const AnniversariesPage({super.key});

  @override
  ConsumerState<AnniversariesPage> createState() => _AnniversariesPageState();
}

class _AnniversariesPageState extends ConsumerState<AnniversariesPage> {
  static const String _pinnedPrefKey = 'pinned_anniversary_id';

  int revision = 0;
  String? _pinnedId;
  bool _pinnedLoaded = false;

  @override
  void initState() {
    super.initState();
    _loadPinnedId();
  }

  Future<void> _loadPinnedId() async {
    final prefs = ref.read(sharedPreferencesProvider) ??
        await SharedPreferences.getInstance();
    if (mounted) {
      setState(() {
        _pinnedId = prefs.getString(_pinnedPrefKey);
        _pinnedLoaded = true;
      });
    }
  }

  Future<void> _togglePin(String id) async {
    final prefs = ref.read(sharedPreferencesProvider) ??
        await SharedPreferences.getInstance();
    final newId = _pinnedId == id ? null : id;
    if (newId == null) {
      await prefs.remove(_pinnedPrefKey);
    } else {
      await prefs.setString(_pinnedPrefKey, newId);
    }
    if (mounted) {
      setState(() {
        _pinnedId = newId;
        revision++;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final globalRefresh = ref.watch(refreshProvider);
    final repository = AnniversaryRepository(ref.read(databaseProvider));
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('纪念日与倒数日')),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(repository, null),
        icon: const Icon(Icons.add),
        label: Text(tr('添加')),
      ),
      body: FutureBuilder<List<AnniversaryEntry>>(
        key: ValueKey('$revision-$globalRefresh'),
        future: repository.listAll(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(child: Text(tr('加载失败：{0}', [snapshot.error])));
          }
          if (!snapshot.hasData || !_pinnedLoaded) {
            return const Center(child: CircularProgressIndicator());
          }

          final rawList = snapshot.data!;
          if (rawList.isEmpty) {
            return ActionableEmptyState(
              icon: Icons.celebration_outlined,
              title: tr('记录生日、考研、纪念日和重要节点'),
              message: tr('支持未来目标倒数与珍贵回忆累计'),
              actionLabel: tr('添加第一个纪念日'),
              onAction: () => _edit(repository, null),
            );
          }

          final now = DateTime.now();

          // 排序逻辑：
          // 1. 未来倒数（days >= 0）按天数从小到大（最近的在前）
          // 2. 过去累计（days < 0）按天数绝对值从小到大（最近刚过的在前）
          final countdowns = rawList
              .where((item) => repository.daysUntil(item, now) >= 0)
              .toList()
            ..sort((a, b) => repository
                .daysUntil(a, now)
                .compareTo(repository.daysUntil(b, now)));

          final countups = rawList
              .where((item) => repository.daysUntil(item, now) < 0)
              .toList()
            ..sort((a, b) => repository
                .daysUntil(b, now)
                .compareTo(repository.daysUntil(a, now)));

          final sortedList = [...countdowns, ...countups];

          // 寻找 Hero 推荐展示项：
          // 优先手动置顶项；若无置顶项，展示最近的倒数项；若无倒数项，展示最近的累计项
          AnniversaryEntry? heroItem;
          if (_pinnedId != null) {
            heroItem = rawList.where((it) => it.id == _pinnedId).firstOrNull;
          }
          heroItem ??= countdowns.isNotEmpty
              ? countdowns.first
              : (countups.isNotEmpty ? countups.first : rawList.first);

          final heroTargetDate = repository.nextOccurrence(heroItem, now);
          final heroDays = repository.daysUntil(heroItem, now);
          final isHeroPinned = heroItem.id == _pinnedId;

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 96),
            children: [
              _HeroBannerCard(
                item: heroItem,
                targetDate: heroTargetDate,
                days: heroDays,
                isPinned: isHeroPinned,
                onTap: () => _edit(repository, heroItem),
                onTogglePin: () => _togglePin(heroItem!.id),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Text(
                      tr('全部事项 ({0})', [sortedList.length]),
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                          ),
                    ),
                    Text(
                      tr('轻触编辑 · 长按设为置顶'),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: Theme.of(context).colorScheme.outline,
                          ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              ...sortedList.map((entry) {
                final targetDate = repository.nextOccurrence(entry, now);
                final days = repository.daysUntil(entry, now);
                final isPinned = entry.id == _pinnedId;
                return _AnniversaryListCard(
                  key: ValueKey(entry.id),
                  entry: entry,
                  targetDate: targetDate,
                  days: days,
                  isPinned: isPinned,
                  onTap: () => _edit(repository, entry),
                  onLongPress: () =>
                      _showActionsSheet(repository, entry, isPinned),
                );
              }),
            ],
          );
        },
      ),
    );
  }

  void _showActionsSheet(
    AnniversaryRepository repository,
    AnniversaryEntry entry,
    bool isPinned,
  ) {
    final scheme = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (bottomSheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              margin: const EdgeInsets.only(top: 10, bottom: 4),
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: scheme.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      entry.title,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: Icon(
                isPinned ? Icons.push_pin_outlined : Icons.push_pin,
                color: isPinned ? null : scheme.primary,
              ),
              title: Text(isPinned ? tr('取消置顶看板') : tr('设为顶部看板置顶')),
              onTap: () {
                Navigator.pop(bottomSheetContext);
                _togglePin(entry.id);
              },
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: Text(tr('修改事件')),
              onTap: () {
                Navigator.pop(bottomSheetContext);
                _edit(repository, entry);
              },
            ),
            ListTile(
              leading: Icon(Icons.delete_outline, color: scheme.error),
              title: Text(tr('删除事件'), style: TextStyle(color: scheme.error)),
              onTap: () {
                Navigator.pop(bottomSheetContext);
                _delete(repository, entry);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _edit(
    AnniversaryRepository repository,
    AnniversaryEntry? current,
  ) async {
    final draft = await showAnniversaryDialog(context, current: current);
    if (draft == null) return;
    if (current == null) {
      await repository.create(draft);
    } else {
      await repository.update(current.id, draft);
    }
    if (mounted) {
      ref.read(refreshProvider.notifier).state++;
      setState(() => revision++);
    }
  }

  Future<void> _delete(
    AnniversaryRepository repository,
    AnniversaryEntry value,
  ) async {
    final scheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            title: Text(tr('删除“{0}”？', [value.title])),
            content: Text(tr('删除后该倒数日/纪念日记录将不再显示。')),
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
    if (!confirmed) return;
    if (_pinnedId == value.id) {
      await _togglePin(value.id);
    }
    await repository.delete(value.id);
    if (mounted) {
      ref.read(refreshProvider.notifier).state++;
      setState(() => revision++);
    }
  }
}

/// 顶部焦点 Hero 大看板
class _HeroBannerCard extends StatelessWidget {
  const _HeroBannerCard({
    required this.item,
    required this.targetDate,
    required this.days,
    required this.isPinned,
    required this.onTap,
    required this.onTogglePin,
  });

  final AnniversaryEntry item;
  final DateTime targetDate;
  final int days;
  final bool isPinned;
  final VoidCallback onTap;
  final VoidCallback onTogglePin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final weekdays = [tr('一'), tr('二'), tr('三'), tr('四'), tr('五'), tr('六'), tr('日')];
    final weekday = weekdays[targetDate.weekday - 1];

    final isFuture = days > 0;
    final isToday = days == 0;
    final displayDays = days >= 0 ? days : -days;

    final categoryMeta = _resolveCategory(item, theme.brightness);
    final lunarInfo = LunarInfo.fromMetadata(item.metadata);

    // 渐变色彩定义：根据事项分类动态呈现丰富色系；当天则使用庆典金色
    final gradientColors = isToday
        ? const [Color(0xFFF59E0B), Color(0xFFD97706)]
        : categoryMeta.gradient;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Ink(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: gradientColors,
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: gradientColors.first.withValues(alpha: 0.28),
                blurRadius: 12,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          InkWell(
                            onTap: onTogglePin,
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.22),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    isPinned
                                        ? Icons.push_pin
                                        : isToday
                                            ? Icons.celebration
                                            : isFuture
                                                ? Icons.timelapse
                                                : Icons.favorite,
                                    size: 13,
                                    color: Colors.white,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    isPinned
                                        ? tr('置顶看板')
                                        : isToday
                                            ? tr('今日到来')
                                            : isFuture
                                                ? tr('焦点倒数')
                                                : tr('珍贵累计'),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              categoryMeta.label,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          if (lunarInfo.isLunar)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                tr('🌙 农历'),
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${item.title} ${isToday ? "就在今天 🎉" : isFuture ? "还有" : "已经"}',
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 19,
                          height: 1.25,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        lunarInfo.isLunar
                            ? tr('{0}\n对应公历 {1}年{2}月{3}日 星期{4}{5}', [lunarInfo.fullLunarString, targetDate.year, targetDate.month, targetDate.day, weekday, item.repeatYearly ? tr(' · 每年重复') : ''])
                            : tr('{0}年{1}月{2}日 星期{3}{4}\n{5}', [targetDate.year, targetDate.month, targetDate.day, weekday, item.repeatYearly ? tr(' · 每年') : '', LunarDateHelper.getLunarSummary(targetDate)]),
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                // 右侧大数字色块核心区
                Container(
                  constraints: const BoxConstraints(minWidth: 80, maxWidth: 104),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.28),
                      width: 1,
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          isToday ? tr('今天') : '$displayDays',
                          style: TextStyle(
                            fontSize: isToday ? 24 : 36,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                            height: 1.05,
                            letterSpacing: -0.5,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          isToday
                              ? '🎉 TODAY'
                              : isFuture
                                  ? tr('DAYS 天后')
                                  : tr('DAYS 已过'),
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.bold,
                            color: Colors.white70,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 列表卡片：包含左侧分类图标 + 完整信息，右侧现代双格大数字色块
class _AnniversaryListCard extends StatelessWidget {
  const _AnniversaryListCard({
    super.key,
    required this.entry,
    required this.targetDate,
    required this.days,
    required this.isPinned,
    required this.onTap,
    required this.onLongPress,
  });

  final AnniversaryEntry entry;
  final DateTime targetDate;
  final int days;
  final bool isPinned;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final weekdays = [tr('周一'), tr('周二'), tr('周三'), tr('周四'), tr('周五'), tr('周六'), tr('周日')];
    final weekday = weekdays[targetDate.weekday - 1];

    final isFuture = days > 0;
    final isToday = days == 0;
    final displayDays = days >= 0 ? days : -days;

    final categoryMeta = _resolveCategory(entry, theme.brightness);
    final lunarInfo = LunarInfo.fromMetadata(entry.metadata);

    // 右侧大数字色块配置：根据事项分类呈现专属高辨识度色彩，当天使用庆典金
    final blockColor = isToday
        ? const Color(0xFFD97706)
        : categoryMeta.blockColor;

    final todayTagBg =
        isDark ? const Color(0xFF451A03) : const Color(0xFFFEF3C7);
    final todayTagFg =
        isDark ? const Color(0xFFFCD34D) : const Color(0xFFB45309);

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
          width: 0.8,
        ),
      ),
      color: theme.colorScheme.surface,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // 左侧：分类图标圆徽章
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: categoryMeta.badgeBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  categoryMeta.icon,
                  size: 22,
                  color: categoryMeta.iconColor,
                ),
              ),
              const SizedBox(width: 12),
              // 中间：标题与完整日期（标题占满行宽，标签自动折行，杜绝窄屏截断）
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      entry.title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontSize: 15.5,
                        height: 1.25,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 5,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: isToday ? todayTagBg : categoryMeta.tagBg,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            isToday
                                ? tr('今天')
                                : isFuture
                                    ? tr('还有')
                                    : tr('已经'),
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: isToday
                                  ? todayTagFg
                                  : categoryMeta.tagTextColor,
                            ),
                          ),
                        ),
                        if (isPinned)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.primaryContainer,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Icon(
                              Icons.push_pin,
                              size: 11,
                              color: theme.colorScheme.onPrimaryContainer,
                            ),
                          ),
                        if (lunarInfo.isLunar)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.tertiaryContainer,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              tr('农历'),
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: theme.colorScheme.onTertiaryContainer,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      lunarInfo.isLunar
                          ? '${lunarInfo.fullLunarString} · ${entry.repeatYearly ? '每年重复' : '单次'}'
                          : '${targetDate.year}-${targetDate.month.toString().padLeft(2, '0')}-${targetDate.day.toString().padLeft(2, '0')} $weekday · ${entry.repeatYearly ? '每年重复' : '单次'}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      lunarInfo.isLunar
                          ? tr('公历 {0}-{1}-{2} {3}', [targetDate.year, targetDate.month.toString().padLeft(2, '0'), targetDate.day.toString().padLeft(2, '0'), weekday])
                          : LunarDateHelper.getLunarSummary(targetDate),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.outline,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              // 右侧：经典双格大数字色块 (自适应大字号防溢出)
              Container(
                width: 86,
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                decoration: BoxDecoration(
                  color: blockColor,
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(
                      color: blockColor.withValues(alpha: 0.25),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    // 左格：大数字
                    Expanded(
                      flex: 6,
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            isToday ? tr('今天') : '$displayDays',
                            style: TextStyle(
                              fontSize: isToday
                                  ? 15
                                  : displayDays >= 10000
                                      ? 14
                                      : displayDays >= 1000
                                          ? 16
                                          : 20,
                              fontWeight: FontWeight.w900,
                              color: Colors.white,
                              letterSpacing: -0.5,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                            maxLines: 1,
                          ),
                        ),
                      ),
                    ),
                    // 中间细分割线
                    Container(
                      width: 1,
                      height: 26,
                      color: Colors.white.withValues(alpha: 0.3),
                    ),
                    // 右格：单位
                    Expanded(
                      flex: 4,
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            isToday ? '🎉' : tr('天'),
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CategoryMeta {
  const _CategoryMeta({
    required this.label,
    required this.icon,
    required this.iconColor,
    required this.badgeBg,
    required this.blockColor,
    required this.tagBg,
    required this.tagTextColor,
    required this.gradient,
  });

  final String label;
  final IconData icon;
  final Color iconColor;
  final Color badgeBg;
  final Color blockColor;
  final Color tagBg;
  final Color tagTextColor;
  final List<Color> gradient;
}

_CategoryMeta _buildAdaptiveMeta({
  required String label,
  required IconData icon,
  required Color lightAccent,
  required Color darkAccent,
  required Color lightBg,
  required Color lightTagFg,
  required List<Color> gradient,
  required Brightness brightness,
}) {
  final isDark = brightness == Brightness.dark;
  return _CategoryMeta(
    label: label,
    icon: icon,
    iconColor: isDark ? darkAccent : lightAccent,
    badgeBg: isDark ? darkAccent.withValues(alpha: 0.18) : lightBg,
    blockColor: lightAccent,
    tagBg: isDark ? darkAccent.withValues(alpha: 0.18) : lightBg,
    tagTextColor: isDark ? darkAccent : lightTagFg,
    gradient: gradient,
  );
}

_CategoryMeta _resolveCategory(AnniversaryEntry entry, Brightness brightness) {
  final cat = entry.category.toUpperCase().trim();
  final title = entry.title;

  // 1. 恋爱与浪漫纪念
  if (entry.relationshipId != null ||
      cat == 'RELATIONSHIP' ||
      title.contains('恋') ||
      title.contains('爱') ||
      title.contains('相识') ||
      title.contains('结婚') ||
      title.contains('牵手') ||
      title.contains('告白') ||
      title.contains('表白') ||
      title.contains('求婚') ||
      title.contains('约会') ||
      title.contains('情侣') ||
      title.contains('纪念')) {
    return _buildAdaptiveMeta(
      label: tr('恋爱'),
      icon: Icons.favorite_rounded,
      lightAccent: const Color(0xFFE11D48),
      darkAccent: const Color(0xFFFB7185),
      lightBg: const Color(0xFFFFE4E6),
      lightTagFg: const Color(0xFFBE123C),
      gradient: const [Color(0xFFF43F5E), Color(0xFFE11D48)],
      brightness: brightness,
    );
  }

  // 2. 生日与诞辰
  if (cat == 'BIRTHDAY' ||
      title.contains('生日') ||
      title.contains('诞') ||
      title.contains('岁')) {
    return _buildAdaptiveMeta(
      label: tr('生日'),
      icon: Icons.cake_rounded,
      lightAccent: const Color(0xFFD97706),
      darkAccent: const Color(0xFFFBBF24),
      lightBg: const Color(0xFFFEF3C7),
      lightTagFg: const Color(0xFFB45309),
      gradient: const [Color(0xFFF59E0B), Color(0xFFD97706)],
      brightness: brightness,
    );
  }

  // 3. 答辩、毕业与重要学术节点（华丽尊贵紫）
  if (title.contains('答辩') ||
      title.contains('毕业') ||
      title.contains('论文') ||
      title.contains('学位') ||
      title.contains('开学') ||
      title.contains('结业')) {
    return _buildAdaptiveMeta(
      label: tr('答辩'),
      icon: Icons.school_rounded,
      lightAccent: const Color(0xFF7C3AED),
      darkAccent: const Color(0xFFA78BFA),
      lightBg: const Color(0xFFF3E8FF),
      lightTagFg: const Color(0xFF6D28D9),
      gradient: const [Color(0xFF8B5CF6), Color(0xFF6D28D9)],
      brightness: brightness,
    );
  }

  // 4. 考试与学业研考（睿智深邃靛蓝）
  if (cat == 'EXAM' ||
      title.contains('考') ||
      title.contains('研') ||
      title.contains('试') ||
      title.contains('毕') ||
      title.contains('学') ||
      title.contains('雅思') ||
      title.contains('托福') ||
      title.contains('软考')) {
    return _buildAdaptiveMeta(
      label: tr('学业'),
      icon: Icons.auto_stories_rounded,
      lightAccent: const Color(0xFF4F46E5),
      darkAccent: const Color(0xFF818CF8),
      lightBg: const Color(0xFFEEF2FF),
      lightTagFg: const Color(0xFF4338CA),
      gradient: const [Color(0xFF6366F1), Color(0xFF4338CA)],
      brightness: brightness,
    );
  }

  // 5. 工作与事业（现代商务天蓝）
  if (cat == 'WORK' ||
      title.contains('工') ||
      title.contains('入职') ||
      title.contains('项目') ||
      title.contains('发布') ||
      title.contains('转正') ||
      title.contains('成立') ||
      title.contains('上线') ||
      title.contains('述职') ||
      title.contains('晋升') ||
      title.contains('面试')) {
    return _buildAdaptiveMeta(
      label: tr('工作'),
      icon: Icons.work_rounded,
      lightAccent: const Color(0xFF0284C7),
      darkAccent: const Color(0xFF38BDF8),
      lightBg: const Color(0xFFE0F2FE),
      lightTagFg: const Color(0xFF0369A1),
      gradient: const [Color(0xFF0EA5E9), Color(0xFF0284C7)],
      brightness: brightness,
    );
  }

  // 6. 旅行与探索出游（清新松石青）
  if (cat == 'TRAVEL' ||
      title.contains('旅') ||
      title.contains('游') ||
      title.contains('度假') ||
      title.contains('出游') ||
      title.contains('机票') ||
      title.contains('自驾') ||
      title.contains('露营')) {
    return _buildAdaptiveMeta(
      label: tr('旅行'),
      icon: Icons.flight_takeoff_rounded,
      lightAccent: const Color(0xFF0D9488),
      darkAccent: const Color(0xFF2DD4BF),
      lightBg: const Color(0xFFCCFBF1),
      lightTagFg: const Color(0xFF0F766E),
      gradient: const [Color(0xFF14B8A6), Color(0xFF0D9488)],
      brightness: brightness,
    );
  }

  // 7. 节庆与假日（热烈庆典落日橙）
  if (cat == 'HOLIDAY' ||
      title.contains('节') ||
      title.contains('假') ||
      title.contains('年') ||
      title.contains('春') ||
      title.contains('中秋') ||
      title.contains('国庆') ||
      title.contains('元旦') ||
      title.contains('除夕')) {
    return _buildAdaptiveMeta(
      label: tr('节庆'),
      icon: Icons.celebration_rounded,
      lightAccent: const Color(0xFFEA580C),
      darkAccent: const Color(0xFFFB923C),
      lightBg: const Color(0xFFFFEDD5),
      lightTagFg: const Color(0xFFC2410C),
      gradient: const [Color(0xFFF97316), Color(0xFFEA580C)],
      brightness: brightness,
    );
  }

  // 8. 默认生活日常（自然翡翠绿）
  return _buildAdaptiveMeta(
    label: tr('生活'),
    icon: Icons.event_note_rounded,
    lightAccent: const Color(0xFF059669),
    darkAccent: const Color(0xFF34D399),
    lightBg: const Color(0xFFD1FAE5),
    lightTagFg: const Color(0xFF047857),
    gradient: const [Color(0xFF10B981), Color(0xFF059669)],
    brightness: brightness,
  );
}
