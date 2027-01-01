import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/first_aid/data/first_aid_repository.dart';
import 'package:lifehub/features/first_aid/presentation/first_aid_page.dart';
import 'package:lifehub/features/search/application/search_history_preferences.dart';
import 'package:lifehub/features/search/data/search_repository.dart';
import 'package:lifehub/features/search/presentation/entity_detail_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key});
  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  final TextEditingController _controller = TextEditingController();
  String _inputText = '';
  String _submittedQuery = '';
  String? _selectedType;
  Future<List<SearchResult>>? _results;
  int _revision = 0;
  int? _refreshRevision;
  List<String> _history = const <String>[];
  SearchHistoryPreferences? _historyStore;

  @override
  void initState() {
    super.initState();
    unawaited(_initHistory());
  }

  Future<void> _initHistory() async {
    final store = await _resolveHistoryStore();
    if (store == null || !mounted) return;
    setState(() {
      _historyStore = store;
      _history = store.load();
    });
  }

  Future<SearchHistoryPreferences?> _resolveHistoryStore() async {
    if (_historyStore != null) return _historyStore;
    final injected = ref.read(sharedPreferencesProvider);
    if (injected != null) {
      return _historyStore = SearchHistoryPreferences(injected);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      return _historyStore = SearchHistoryPreferences(prefs);
    } catch (_) {
      return null;
    }
  }

  Future<void> _recordHistory(String value) async {
    final term = value.trim();
    if (term.isEmpty) return;
    final store = await _resolveHistoryStore();
    if (store == null) return;
    final updated = await store.add(term);
    if (mounted) setState(() => _history = updated);
  }

  Future<void> _removeHistoryItem(String term) async {
    final store = await _resolveHistoryStore();
    if (store == null) return;
    final updated = await store.remove(term);
    if (mounted) setState(() => _history = updated);
  }

  Future<void> _clearAllHistory() async {
    final store = await _resolveHistoryStore();
    if (store == null) return;
    final updated = await store.clear();
    if (mounted) setState(() => _history = updated);
  }

  void _queryChanged(String value) {
    setState(() {
      _inputText = value;
      if (value.trim().isEmpty) {
        _revision++;
        _submittedQuery = '';
        _selectedType = null;
        _results = null;
      }
    });
  }

  void _submitSearch(String value) {
    final term = value.trim();
    if (term.isEmpty) {
      _queryChanged('');
      return;
    }
    unawaited(_recordHistory(term));
    final revision = ++_revision;
    setState(() {
      _inputText = value;
      _submittedQuery = term;
      _selectedType = null;
      _results = _search(term, revision);
    });
  }

  void _applyHistoryTerm(String term) {
    _controller.value = TextEditingValue(
      text: term,
      selection: TextSelection.collapsed(offset: term.length),
    );
    _submitSearch(term);
  }

  void _clearSearch() {
    _controller.clear();
    _queryChanged('');
  }

  Future<List<SearchResult>> _search(String term, int revision) =>
      SearchRepository(
        ref.read(databaseProvider),
        firstAid: FirstAidRepository(),
      ).search(term, isCurrent: () => mounted && revision == _revision);

  @override
  void dispose() {
    _controller.dispose();
    _revision++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final refresh = ref.watch(refreshProvider);
    if (_refreshRevision != refresh) {
      final hadPreviousRefresh = _refreshRevision != null;
      _refreshRevision = refresh;
      if (hadPreviousRefresh && _submittedQuery.isNotEmpty) {
        _results = _search(_submittedQuery, ++_revision);
      }
    }
    return Scaffold(
      appBar: AppBar(title: Text(tr('全局搜索'))),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: SearchBar(
            controller: _controller,
            autoFocus: true,
            textInputAction: TextInputAction.search,
            hintText: tr('输入关键词后按回车搜索'),
            leading: const Icon(Icons.search),
            trailing: [
              if (_inputText.isNotEmpty)
                IconButton(
                  tooltip: tr('清空搜索'),
                  icon: const Icon(Icons.close),
                  onPressed: _clearSearch,
                ),
              if (_inputText.trim().isNotEmpty)
                IconButton(
                  tooltip: tr('确认搜索'),
                  icon: const Icon(Icons.arrow_forward_rounded),
                  onPressed: () => _submitSearch(_controller.text),
                ),
            ],
            onChanged: _queryChanged,
            onSubmitted: _submitSearch,
          ),
        ),
        Expanded(
          child: _submittedQuery.isEmpty
              ? _buildEmptyOrHistory(context)
              : FutureBuilder<List<SearchResult>>(
                  future: _results,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return Center(child: Text(tr('搜索失败')));
                    }
                    if (!snapshot.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final allResults = snapshot.data!;
                    if (allResults.isEmpty) {
                      return Center(child: Text(tr('没有找到相关内容')));
                    }
                    final counts = <String, int>{};
                    for (final item in allResults) {
                      counts[item.type] = (counts[item.type] ?? 0) + 1;
                    }
                    final activeFilter =
                        _selectedType != null && counts.containsKey(_selectedType)
                            ? _selectedType
                            : null;
                    final visible = activeFilter == null
                        ? allResults
                        : allResults
                            .where((item) => item.type == activeFilter)
                            .toList();
                    final term = _submittedQuery;

                    return Column(
                      children: [
                        if (counts.length >= 2)
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                            child: Row(
                              children: [
                                ChoiceChip(
                                  showCheckmark: false,
                                  visualDensity: VisualDensity.compact,
                                  label: Text(tr('全部 ({0})', [allResults.length])),
                                  selected: activeFilter == null,
                                  onSelected: (_) =>
                                      setState(() => _selectedType = null),
                                ),
                                for (final entry in counts.entries) ...[
                                  const SizedBox(width: 8),
                                  ChoiceChip(
                                    showCheckmark: false,
                                    visualDensity: VisualDensity.compact,
                                    label: Text(
                                      '${_label(entry.key)} (${entry.value})',
                                    ),
                                    selected: activeFilter == entry.key,
                                    onSelected: (_) => setState(
                                      () => _selectedType = entry.key,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        Expanded(
                          child: ListView.builder(
                            padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                            itemCount: visible.length,
                            itemBuilder: (context, index) {
                              final result = visible[index];
                              return Card(
                                child: ListTile(
                                  leading: Icon(_icon(result.type)),
                                  title: Text.rich(
                                    _highlightedTitle(
                                      context,
                                      result.title,
                                      term,
                                    ),
                                  ),
                                  subtitle: Text(_label(result.type)),
                                  trailing: const Icon(Icons.chevron_right),
                                  onTap: () {
                                    unawaited(_recordHistory(term));
                                    _openResult(context, result);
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
      ]),
    );
  }

  Widget _buildEmptyOrHistory(BuildContext context) {
    if (_history.isEmpty) {
      return Center(child: Text(tr('输入关键词开始搜索')));
    }
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tr('最近搜索'),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: _clearAllHistory,
                icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                label: Text(tr('全部删除')),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final term in _history)
                InputChip(
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                  label: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 220),
                    child: Text(
                      term,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  onPressed: () => _applyHistoryTerm(term),
                  deleteIcon: const Icon(Icons.close, size: 16),
                  deleteButtonTooltipMessage: tr('删除 {0}', [term]),
                  onDeleted: () => _removeHistoryItem(term),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

TextSpan _highlightedTitle(
  BuildContext context,
  String title,
  String term,
) {
  if (term.isEmpty) return TextSpan(text: title);
  final lowerTitle = title.toLowerCase();
  final lowerTerm = term.toLowerCase();
  final start = lowerTitle.indexOf(lowerTerm);
  if (start < 0) return TextSpan(text: title);
  final scheme = Theme.of(context).colorScheme;
  final spans = <InlineSpan>[];
  var cursor = 0;
  var match = start;
  while (match >= 0) {
    if (match > cursor) {
      spans.add(TextSpan(text: title.substring(cursor, match)));
    }
    final end = match + term.length;
    spans.add(
      TextSpan(
        text: title.substring(match, end),
        style: TextStyle(
          backgroundColor: scheme.primaryContainer,
          color: scheme.onPrimaryContainer,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    cursor = end;
    match = lowerTitle.indexOf(lowerTerm, cursor);
  }
  if (cursor < title.length) {
    spans.add(TextSpan(text: title.substring(cursor)));
  }
  return TextSpan(children: spans);
}

Future<void> _openResult(BuildContext context, SearchResult result) async {
  if (result.type == 'FIRST_AID') {
    final item = await FirstAidRepository().find(result.id);
    if (item == null || !context.mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => FirstAidItemPage(item: item)),
    );
    return;
  }
  Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => EntityDetailPage(result: result)),
  );
}

IconData _icon(String type) => switch (type) {
      'TASK' => Icons.check_circle_outline,
      'EVENT' => Icons.event_outlined,
      'PROJECT' => Icons.folder_outlined,
      'LIST' => Icons.checklist,
      'HABIT' => Icons.repeat,
      'RELATIONSHIP' => Icons.favorite_outline,
      'LIFE_EVENT' => Icons.auto_awesome_outlined,
      'ANNIVERSARY' => Icons.celebration_outlined,
      'GOAL' => Icons.flag_outlined,
      'SAVED_ITEM' => Icons.bookmark_outline,
      'LOCATION' => Icons.place_outlined,
      'TRIP' => Icons.luggage_outlined,
      'FIRST_AID' => Icons.medical_services_outlined,
      'HOUSEHOLD' => Icons.inventory_2_outlined,
      'MEDICATION' => Icons.medication_outlined,
      'FINANCE' => Icons.receipt_long_outlined,
      'SUBSCRIPTION' => Icons.autorenew,
      _ => Icons.description_outlined,
    };

String _label(String type) => switch (type) {
      'TASK' => tr('任务'),
      'EVENT' => tr('日程'),
      'PROJECT' => tr('项目'),
      'LIST' => tr('清单'),
      'HABIT' => tr('习惯'),
      'RELATIONSHIP' => tr('关系空间'),
      'LIFE_EVENT' => tr('生活事件'),
      'ANNIVERSARY' => tr('纪念日'),
      'GOAL' => tr('目标'),
      'SAVED_ITEM' => tr('资料'),
      'LOCATION' => tr('地点'),
      'TRIP' => tr('旅行'),
      'FIRST_AID' => tr('急救知识'),
      'HOUSEHOLD' => tr('家庭物品'),
      'MEDICATION' => tr('用药提醒'),
      'FINANCE' => tr('财务收支'),
      'SUBSCRIPTION' => tr('订阅与续费'),
      _ => tr('记录'),
    };
