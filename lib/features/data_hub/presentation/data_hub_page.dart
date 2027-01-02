import 'package:flutter/material.dart';
import 'package:lifehub/features/archive/presentation/archive_page.dart';
import 'package:lifehub/features/course/presentation/courses_page.dart';
import 'package:lifehub/features/credentials/presentation/credentials_page.dart';
import 'package:lifehub/features/data_hub/application/data_hub_preferences.dart';
import 'package:lifehub/features/data_hub/application/module_usage_tracker.dart';
import 'package:lifehub/features/entertainment/presentation/entertainment_page.dart';
import 'package:lifehub/features/evening/presentation/evening_plan_page.dart';
import 'package:lifehub/features/finance/presentation/finance_page.dart';
import 'package:lifehub/features/first_aid/presentation/first_aid_page.dart';
import 'package:lifehub/features/focus/presentation/focus_page.dart';
import 'package:lifehub/features/goal/presentation/goals_page.dart';
import 'package:lifehub/features/habit/presentation/habits_page.dart';
import 'package:lifehub/features/household/presentation/household_page.dart';
import 'package:lifehub/features/inbox/presentation/inbox_page.dart';
import 'package:lifehub/features/knowledge/presentation/offline_knowledge_pages.dart';
import 'package:lifehub/features/library/presentation/library_page.dart';
import 'package:lifehub/features/lifecycle_guide/presentation/lifecycle_guide_page.dart';
import 'package:lifehub/features/life_records/presentation/anniversaries_page.dart';
import 'package:lifehub/features/life_records/presentation/mood_calendar_page.dart';
import 'package:lifehub/features/life_records/presentation/relationship_space_page.dart';
import 'package:lifehub/features/list/presentation/lists_page.dart';
import 'package:lifehub/features/location/presentation/locations_page.dart';
import 'package:lifehub/features/matches/presentation/match_schedule_page.dart';
import 'package:lifehub/features/media/presentation/media_home_page.dart';
import 'package:lifehub/features/medication/presentation/medication_page.dart';
import 'package:lifehub/features/parcel/presentation/parcels_page.dart';
import 'package:lifehub/features/project/presentation/projects_page.dart';
import 'package:lifehub/features/reading/presentation/reading_page.dart';
import 'package:lifehub/features/relations/presentation/relation_center_page.dart';
import 'package:lifehub/features/review/presentation/reviews_page.dart';
import 'package:lifehub/features/search/presentation/search_page.dart';
import 'package:lifehub/features/task/presentation/tasks_page.dart';
import 'package:lifehub/features/trip/presentation/trips_page.dart';
import 'package:lifehub/features/weather/presentation/weather_locations_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:lifehub/l10n/app_localizations.dart';

List<String> get kDataHubModuleIds =>
    _modules.map((module) => module.id).toList(growable: false);

class DataHubPage extends StatefulWidget {
  const DataHubPage({super.key});
  @override
  State<DataHubPage> createState() => _DataHubPageState();
}

class _DataHubPageState extends State<DataHubPage> {
  DataHubLayout layout =
      DataHubLayout(order: _modules.map((value) => value.id).toList());
  Set<String> lowFrequencySuggestions = const {};
  List<String> _recentModuleIds = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<DataHubPreferences> _store() async =>
      DataHubPreferences(await SharedPreferences.getInstance());

  Future<void> _load() async {
    final store = await _store();
    final ids = _modules.map((module) => module.id).toList();
    final value = store.loadLayout(ids);
    final tracker = ModuleUsageTracker(await SharedPreferences.getInstance());
    await tracker.observeModules(ids);
    final suggestions = tracker.lowFrequencySuggestions(
      ids,
      pinned: value.pinned,
    );
    final recent = tracker.recentModules(value.visibleOrder, limit: 4);
    if (mounted) {
      setState(() {
        layout = value;
        lowFrequencySuggestions = suggestions;
        _recentModuleIds = recent;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final modules = [for (final id in layout.visibleOrder) _byId(id)];
    final recentModules = [
      for (final id in _recentModuleIds)
        if (!layout.hidden.contains(id)) _byId(id),
    ];
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('数据')),
        actions: [
          IconButton(
              tooltip: tr('管理模块'),
              icon: const Icon(Icons.tune),
              onPressed: _manage),
          IconButton(
              tooltip: tr('全局搜索'),
              icon: const Icon(Icons.search),
              onPressed: () => _open(context, const SearchPage())),
        ],
      ),
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? const [
                    Color(0xFF17131F),
                    Color(0xFF211A31),
                    Color(0xFF14242B),
                  ]
                : const [Color(0xFFFAF7FF), Color(0xFFF2F7FF)],
          ),
        ),
        child: modules.isEmpty
            ? Center(
                child: FilledButton.icon(
                    onPressed: _manage,
                    icon: const Icon(Icons.tune),
                    label: Text(tr('恢复或显示模块'))))
            : Column(
                children: [
                  if (recentModules.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6, bottom: 2),
                      child: SizedBox(
                        height: 44,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          itemCount: recentModules.length + 1,
                          separatorBuilder: (_, _) => const SizedBox(width: 8),
                          itemBuilder: (context, index) {
                            if (index == 0) {
                              return Center(
                                child: Text(
                                  tr('最近'),
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              );
                            }
                            final module = recentModules[index - 1];
                            return Center(
                              child: ActionChip(
                                visualDensity: VisualDensity.compact,
                                materialTapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                                avatar: Icon(module.icon, size: 16),
                                label: Text(module.title),
                                onPressed: () => _openModule(module),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  Expanded(
                    child: LayoutBuilder(builder: (context, constraints) {
                      final textScale = MediaQuery.textScalerOf(context)
                          .scale(1)
                          .clamp(1, 2);
                      // Two columns remain useful on phones, but accessibility text
                      // wraps module subtitles aggressively. Grow rows instead of
                      // clipping labels or silently switching the user's layout.
                      final cardHeight = AppLocalizations.isPtBr
                          ? (186 + ((textScale - 1) * 124)).toDouble()
                          : (168 + ((textScale - 1) * 116)).toDouble();
                      return GridView.builder(
                        padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                          mainAxisExtent: cardHeight,
                        ),
                        itemCount: modules.length,
                        itemBuilder: (context, index) => _HubCard(
                          module: modules[index],
                          pinned: layout.pinned.contains(modules[index].id),
                          onTap: () => _openModule(modules[index]),
                        ),
                      );
                    }),
                  ),
                ],
              ),
      ),
    );
  }

  Future<void> _manage() async {
    var draft = layout;
    var draftSuggestions = lowFrequencySuggestions;
    var resetRequested = false;
    String? activePresetId;
    final allIds = _modules.map((v) => v.id).toList();
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
          builder: (context, setSheetState) => SafeArea(
                  child: SizedBox(
                height: MediaQuery.sizeOf(context).height * .82,
                child: Column(children: [
                  ListTile(
                      title: Text(tr('管理数据模块')),
                      subtitle: Text(tr('固定模块优先显示；隐藏后数据不会删除')),
                      trailing: TextButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: Text(tr('完成')))),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr('场景预设（点完成后生效）'),
                          style: Theme.of(context)
                              .textTheme
                              .labelMedium
                              ?.copyWith(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            for (final preset in DataHubPreset.presets)
                              ChoiceChip(
                                showCheckmark: false,
                                visualDensity: VisualDensity.compact,
                                label: Text(preset.title),
                                selected: activePresetId == preset.id,
                                onSelected: (_) => setSheetState(() {
                                  activePresetId = preset.id;
                                  resetRequested = false;
                                  draft = preset.buildLayout(allIds);
                                }),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                      child: ReorderableListView.builder(
                    itemCount: draft.order.length,
                    onReorderItem: (oldIndex, newIndex) => setSheetState(() {
                      final order = [...draft.order];
                      final id = order.removeAt(oldIndex);
                      order.insert(newIndex, id);
                      activePresetId = null;
                      draft = draft.copyWith(order: order);
                    }),
                    itemBuilder: (context, index) {
                      final module = _byId(draft.order[index]);
                      final hidden = draft.hidden.contains(module.id);
                      final pinned = draft.pinned.contains(module.id);
                      final suggested = draftSuggestions.contains(module.id);
                      return ListTile(
                        key: ValueKey(module.id),
                        dense: true,
                        leading: Icon(module.icon),
                        title: Text(
                          module.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                            hidden
                                ? tr('已隐藏')
                                : pinned
                                    ? tr('已固定')
                                    : suggested
                                        ? tr('低频，可考虑隐藏')
                                        : module.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                        trailing:
                            Row(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(
                              visualDensity: VisualDensity.compact,
                              constraints: const BoxConstraints(
                                minWidth: 34,
                                minHeight: 34,
                              ),
                              tooltip: pinned ? tr('取消固定') : tr('固定'),
                              icon: Icon(
                                pinned
                                    ? Icons.push_pin
                                    : Icons.push_pin_outlined,
                                size: 20,
                              ),
                              onPressed: hidden
                                  ? null
                                  : () => setSheetState(() {
                                        final values = {...draft.pinned};
                                        pinned
                                            ? values.remove(module.id)
                                            : values.add(module.id);
                                        activePresetId = null;
                                        draft = draft.copyWith(pinned: values);
                                      })),
                          IconButton(
                              visualDensity: VisualDensity.compact,
                              constraints: const BoxConstraints(
                                minWidth: 34,
                                minHeight: 34,
                              ),
                              tooltip: hidden ? tr('显示') : tr('隐藏'),
                              icon: Icon(
                                hidden
                                    ? Icons.visibility_off
                                    : Icons.visibility,
                                size: 20,
                              ),
                              onPressed: () => setSheetState(() {
                                    final values = {...draft.hidden};
                                    if (hidden) {
                                      values.remove(module.id);
                                    } else if (draft.order
                                            .where((id) => !values.contains(id))
                                            .length >
                                        1) {
                                      values.add(module.id);
                                    }
                                    activePresetId = null;
                                    draft = draft.copyWith(hidden: values);
                                  })),
                          const Icon(Icons.drag_handle, size: 20),
                        ]),
                      );
                    },
                  )),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          TextButton.icon(
                              onPressed: () {
                                setSheetState(() {
                                  resetRequested = true;
                                  activePresetId = null;
                                  draft = DataHubLayout(
                                    order: allIds,
                                  );
                                  draftSuggestions = const {};
                                });
                              },
                              icon: const Icon(Icons.restore),
                              label: Text(tr('恢复默认'))),
                          TextButton(
                              onPressed: () => Navigator.pop(context, false),
                              child: Text(tr('取消'))),
                        ]),
                  ),
                ]),
              ))),
    );
    if (saved != true) return;
    final preferences = await SharedPreferences.getInstance();
    if (resetRequested) {
      await DataHubPreferences(preferences).reset();
      await ModuleUsageTracker(preferences).reset();
    }
    await DataHubPreferences(preferences).saveLayout(draft);
    final recent = ModuleUsageTracker(preferences)
        .recentModules(draft.visibleOrder, limit: 4);
    if (mounted) {
      setState(() {
        layout = draft;
        lowFrequencySuggestions = draftSuggestions;
        _recentModuleIds = recent;
      });
    }
  }

  Future<void> _openModule(_HubModule module) async {
    final preferences = await SharedPreferences.getInstance();
    final tracker = ModuleUsageTracker(preferences);
    await tracker.recordOpen(module.id);
    if (mounted) {
      setState(() {
        _recentModuleIds =
            tracker.recentModules(layout.visibleOrder, limit: 4);
      });
    }
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => module.page),
    );
  }
}

void _open(BuildContext context, Widget page) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => page));
_HubModule _byId(String id) => _modules.firstWhere((value) => value.id == id);

class _HubCard extends StatelessWidget {
  const _HubCard({
    required this.module,
    required this.pinned,
    required this.onTap,
  });
  final _HubModule module;
  final bool pinned;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final hsl = HSLColor.fromColor(module.accent);
    final avatarBg = isDark
        ? hsl
            .withSaturation((hsl.saturation * 0.6).clamp(0.25, 0.55))
            .withLightness(0.24)
            .toColor()
        : module.accent;
    final avatarFg = isDark
        ? hsl
            .withSaturation((hsl.saturation * 0.85).clamp(0.45, 0.85))
            .withLightness(0.84)
            .toColor()
        : const Color(0xFF514675);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                CircleAvatar(
                  backgroundColor: avatarBg,
                  foregroundColor: avatarFg,
                  child: Icon(module.icon),
                ),
                const Spacer(),
                if (pinned)
                  Icon(
                    Icons.push_pin,
                    size: 18,
                    color: theme.colorScheme.primary,
                  ),
              ]),
              const Spacer(),
              Text(
                module.title,
                maxLines: AppLocalizations.isPtBr ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              Text(
                module.subtitle,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HubModule {
  const _HubModule(
      this.id, this.icon, this.accent, this.title, this.subtitle, this.page);
  final String id;
  final IconData icon;
  final Color accent;
  final String title;
  final String subtitle;
  final Widget page;
}

List<_HubModule> get _modules => <_HubModule>[
  _HubModule('evening', Icons.nightlight_outlined, Color(0xFFE5D9FF), tr('晚间规划'),
      tr('集中查看明日任务、日程、课程、天气与准备项'), EveningPlanPage()),
  _HubModule('relations', Icons.hub_outlined, Color(0xFFD8EAF8), tr('关联中心'),
      tr('查看任务、目标、项目、旅行、地点与资料的联系'), RelationCenterPage()),
  _HubModule('weather', Icons.cloud_outlined, Color(0xFFD9ECFF), tr('天气地区'),
      tr('一个默认地区与多个常用地区'), WeatherLocationsPage()),
  _HubModule('household', Icons.inventory_2_outlined, Color(0xFFFFE5D5), tr('家庭物品'),
      tr('购买记录、保修截止和附件'), HouseholdPage()),
  _HubModule('medication', Icons.medication_outlined, Color(0xFFD9F0E7), tr('用药提醒'),
      tr('只做用户记录、提醒与本地急救卡'), MedicationPage()),
  _HubModule('finance', Icons.receipt_long_outlined, Color(0xFFFFE8C8), tr('财务收支'),
      tr('快速记录收入、支出与月度分类'), FinancePage()),
  _HubModule('credentials', Icons.badge_outlined, Color(0xFFE8DFFF), tr('证件到期'),
      tr('保存号码提示与到期提醒'), CredentialsPage()),
  _HubModule('first_aid', Icons.medical_services_outlined, Color(0xFFF2D7E1),
      tr('急救知识'), tr('按区域查找离线急救与野外求生步骤'), FirstAidPage()),
  _HubModule('consumer_guide', Icons.shopping_basket_outlined,
      Color(0xFFFFE6D5), tr('日用品选购'), tr('431 种常见用品的离线选购重点'), ConsumerGuidePage()),
  _HubModule('drug_info', Icons.medication_liquid_outlined, Color(0xFFD9F0E7),
      tr('药品信息'), tr('728 种药品通用名与安全提醒'), DrugInfoPage()),
  _HubModule('entertainment', Icons.auto_stories_outlined, Color(0xFFE3DFFF),
      tr('笑话与故事'), tr('随机浏览、收藏、屏蔽与睡前阅读'), EntertainmentPage()),
  _HubModule('media', Icons.movie_filter_outlined, Color(0xFFDCE7FF), tr('影视进度'),
      tr('记录看到哪里、下一集与下一部'), MediaHomePage()),
  _HubModule('matches', Icons.emoji_events_outlined, Color(0xFFFFE4B8), tr('比赛日程'),
      tr('导入未来比赛、固定提醒并保留赛事档案'), MatchSchedulePage()),
  _HubModule('reading', Icons.menu_book_outlined, Color(0xFFE2EBD8), tr('阅读进度'),
      tr('记录图书、小说、漫画和论文看到哪里'), ReadingPage()),
  _HubModule('parcels', Icons.local_shipping_outlined, Color(0xFFFFE1CC),
      tr('快递取件'), tr('集中查看运输中和待领取的快递'), ParcelsPage()),
  _HubModule('inbox', Icons.lightbulb_outline, Color(0xFFE7DFFF), tr('灵感库'),
      tr('收集灵感、速记并稍后转为行动'), InboxPage()),
  _HubModule('library', Icons.note_alt_outlined, Color(0xFFFFE2D3), tr('便签'),
      tr('随手备忘、想法与便签速记'), LibraryPage()),
  _HubModule('tasks', Icons.check_circle_outline, Color(0xFFDCD3FF), tr('任务'),
      tr('管理所有待办与完成状态'), TasksPage()),
  _HubModule('projects', Icons.folder_outlined, Color(0xFFD8E5FF), tr('项目'),
      tr('把任务组织成长期项目'), ProjectsPage()),
  _HubModule('lists', Icons.checklist, Color(0xFFD9F0E7), tr('清单'), tr('购物、旅行装备和检查清单'),
      ListsPage()),
  _HubModule('habits', Icons.repeat, Color(0xFFFFE6C9), tr('习惯'), tr('每日打卡与周期目标'),
      HabitsPage()),
  _HubModule('courses', Icons.school_outlined, Color(0xFFD8E8FA), tr('课程表'),
      tr('学期、课程和每周时间'), CoursesPage()),
  _HubModule('goals', Icons.flag_outlined, Color(0xFFE6DBFF), tr('目标'),
      tr('长期方向、里程碑和关联进度'), GoalsPage()),
  _HubModule('focus', Icons.timer_outlined, Color(0xFFD5F0EE), tr('专注与计时'),
      tr('倒计时专注或正向记录实际投入'), FocusPage()),
  _HubModule('reviews', Icons.insights_outlined, Color(0xFFFFE5D6), tr('复盘'),
      tr('查看周月事实并整理下一步'), ReviewsPage()),
  _HubModule('locations', Icons.place_outlined, Color(0xFFD7F0E7), tr('地点'),
      tr('手动保存位置，无需后台定位'), LocationsPage()),
  _HubModule('trips', Icons.luggage_outlined, Color(0xFFFFE0E8), tr('旅行'),
      tr('聚合计划、行程、地点与花费'), TripsPage()),
  _HubModule('moods', Icons.emoji_emotions_outlined, Color(0xFFFFE3B8), tr('心情日历'),
      tr('用表情记录每天的感受'), MoodCalendarPage()),
  _HubModule('relationship', Icons.favorite_outline, Color(0xFFFFDCE9), tr('关系空间'),
      tr('共同心情、事件和生理期记录'), RelationshipSpacePage()),
  _HubModule('anniversaries', Icons.celebration_outlined, Color(0xFFFFEDBF),
      tr('纪念日'), tr('生日、周年与重要日期倒数'), AnniversariesPage()),
  _HubModule('lifecycle_guide', Icons.spa_outlined, Color(0xFFD7EEDF),
      tr('生命选品'), tr('人生各阶段日用品、食品、水果与居家环境全景指南'), LifecycleGuidePage()),
  _HubModule('archive', Icons.archive_outlined, Color(0xFFE2DEE9), tr('归档'),
      tr('查找、恢复或删除归档内容'), ArchivePage()),
];
