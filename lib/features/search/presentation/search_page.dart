import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/search/data/search_repository.dart';
import 'package:lifehub/features/search/presentation/entity_detail_page.dart';
import 'package:lifehub/features/first_aid/data/first_aid_repository.dart';
import 'package:lifehub/features/first_aid/presentation/first_aid_page.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key});
  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  String query = '';
  Timer? _debounce;
  Future<List<SearchResult>>? _results;
  int _revision = 0;
  int? _refreshRevision;

  void _queryChanged(String value) {
    _debounce?.cancel();
    final revision = ++_revision;
    setState(() {
      query = value;
      _results = null;
    });
    if (value.trim().isEmpty) return;
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      setState(() {
        _results = _search(revision);
      });
    });
  }

  Future<List<SearchResult>> _search(int revision) => SearchRepository(
    ref.read(databaseProvider), firstAid: FirstAidRepository(),
  ).search(query, isCurrent: () => mounted && revision == _revision);

  @override
  void dispose() {
    _debounce?.cancel();
    _revision++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final refresh = ref.watch(refreshProvider);
    if (_refreshRevision != refresh) {
      final hadPreviousRefresh = _refreshRevision != null;
      _refreshRevision = refresh;
      if (hadPreviousRefresh && query.trim().isNotEmpty) {
        _debounce?.cancel();
        _results = _search(++_revision);
      }
    }
    return Scaffold(
        appBar: AppBar(title: Text(tr('全局搜索'))),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: SearchBar(
              autoFocus: true,
              hintText: tr('搜索任务、目标、资料、地点和旅行'),
              leading: const Icon(Icons.search),
              onChanged: _queryChanged,
            ),
          ),
          Expanded(
            child: query.trim().isEmpty
                ? Center(child: Text(tr('输入关键词开始搜索')))
                : FutureBuilder<List<SearchResult>>(
                    future: _results,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return Center(child: Text(tr('搜索失败')));
                      }
                      if (!snapshot.hasData) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (snapshot.data!.isEmpty) {
                        return Center(child: Text(tr('没有找到相关内容')));
                      }
                      return ListView(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        children: snapshot.data!
                            .map((result) => Card(
                                  child: ListTile(
                                    leading: Icon(_icon(result.type)),
                                    title: Text(result.title),
                                    subtitle: Text(_label(result.type)),
                                    trailing: const Icon(Icons.chevron_right),
                                    onTap: () => _openResult(context, result),
                                  ),
                                ))
                            .toList(),
                      );
                    },
                  ),
          ),
        ]),
      );
  }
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
      'GOAL' => tr('目标'),
      'SAVED_ITEM' => tr('资料'),
      'LOCATION' => tr('地点'),
      'TRIP' => tr('旅行'),
      'FIRST_AID' => tr('急救知识'),
      'HOUSEHOLD' => tr('家庭物品'),
      'MEDICATION' => tr('用药提醒'),
      'FINANCE' => tr('财务收支'),
      'SUBSCRIPTION' => tr('订阅与续费'),
      _ => type,
    };
