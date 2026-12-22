import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/core/time/date_keys.dart';
import 'package:lifehub/features/search/data/search_repository.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class EntityDetailPage extends ConsumerWidget {
  const EntityDetailPage({super.key, required this.result});
  final SearchResult result;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        appBar: AppBar(title: Text(result.title)),
        body: FutureBuilder<List<(String, String)>>(
          future: _load(ref),
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(child: Text(tr('该内容已删除或无法读取')));
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (final field in snapshot.data!)
                  ListTile(
                    title: Text(field.$1),
                    subtitle: Text(field.$2),
                  ),
              ],
            );
          },
        ),
      );

  Future<List<(String, String)>> _load(WidgetRef ref) async {
    final database = ref.read(databaseProvider);
    String date(int? value) => value == null
        ? tr('未设置')
        : DateFormat('yyyy-MM-dd HH:mm').format(
            DateTime.fromMillisecondsSinceEpoch(value, isUtc: true).toLocal());
    switch (result.type) {
      case 'TASK':
        final value = await (database.select(database.tasks)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          (tr('标题'), value.title),
          (tr('状态'), value.status),
          (tr('分类'), value.category),
          (tr('优先级'), '${value.priority}'),
          (tr('截止时间'), date(value.dueAt)),
        ];
      case 'EVENT':
        final value = await (database.select(database.events)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          (tr('标题'), value.title),
          (tr('开始'), value.allDay ? tr('全天') : date(value.startAt)),
          (tr('结束'), value.allDay ? tr('全天') : date(value.endAt)),
          (tr('地点'), value.location ?? tr('未设置')),
        ];
      case 'PROJECT':
        final value = await (database.select(database.projects)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          (tr('名称'), value.name),
          (tr('状态'), value.status),
          (tr('说明'), value.description ?? tr('无')),
        ];
      case 'LIST':
        final value = await (database.select(database.lists)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        final count = database.listItems.id.count();
        final row = await (database.selectOnly(database.listItems)
              ..addColumns([count])
              ..where(database.listItems.listId.equals(value.id) &
                  database.listItems.deletedAt.isNull()))
            .getSingle();
        return [(tr('名称'), value.title), (tr('项目数'), '${row.read(count) ?? 0}')];
      case 'HABIT':
        final value = await (database.select(database.habits)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          (tr('名称'), value.name),
          (tr('频率'), value.scheduleRule),
          (tr('目标'), '${value.targetCount}${value.unit}'),
          (tr('提醒'), value.reminderPolicy ?? tr('未设置')),
        ];
      case 'RELATIONSHIP':
        final value = await (database.select(database.relationshipProfiles)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          (tr('名称'), value.name),
          (tr('昵称'), value.nickname ?? tr('未设置')),
          (
            tr('开始日期'),
            value.startDate == null
                ? tr('未设置')
                : DateFormat('yyyy-MM-dd')
                    .format(DateKeys.fromLocalDateKey(value.startDate!)),
          ),
        ];
      case 'LIFE_EVENT':
        final value = await (database.select(database.lifeEvents)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        final minute = value.timeMinutes;
        return [
          (tr('标题'), value.title),
          (
            tr('日期'),
            DateFormat('yyyy-MM-dd')
                .format(DateKeys.fromLocalDateKey(value.localDate)),
          ),
          (
            tr('时间'),
            minute == null
                ? tr('未设置')
                : '${(minute ~/ 60).toString().padLeft(2, '0')}:'
                    '${(minute % 60).toString().padLeft(2, '0')}',
          ),
          (tr('记录'), value.note ?? tr('无')),
        ];
      case 'ANNIVERSARY':
        final value = await (database.select(database.anniversaries)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          (tr('名称'), value.title),
          (
            tr('日期'),
            DateFormat('yyyy-MM-dd')
                .format(DateKeys.fromLocalDateKey(value.date)),
          ),
          (tr('重复'), value.repeatYearly ? tr('每年') : tr('不重复')),
        ];
      case 'GOAL':
        final value = await (database.select(database.goals)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          (tr('名称'), value.name),
          (tr('状态'), value.status),
          (tr('进度方式'), value.progressMode)
        ];
      case 'SAVED_ITEM':
        final value = await (database.select(database.savedItems)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          (tr('标题'), value.title),
          (tr('类型'), value.itemType),
          (tr('内容'), value.content ?? tr('无'))
        ];
      case 'LOCATION':
        final value = await (database.select(database.locations)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          (tr('名称'), value.name),
          (tr('类型'), value.locationType),
          (tr('地址'), value.address ?? tr('未设置'))
        ];
      case 'TRIP':
        final value = await (database.select(database.tripProfiles)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        final project = await (database.select(database.projects)
              ..where((row) => row.id.equals(value.projectId)))
            .getSingle();
        return [
          (tr('名称'), project.name),
          (
            tr('开始'),
            DateFormat('yyyy-MM-dd')
                .format(DateKeys.fromLocalDateKey(value.startDate))
          ),
          (
            tr('结束'),
            DateFormat('yyyy-MM-dd')
                .format(DateKeys.fromLocalDateKey(value.endDate))
          ),
          (tr('状态'), value.status),
        ];
      case 'HOUSEHOLD':
        final value = await (database.select(database.householdItems)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          (tr('名称'), value.name),
          (tr('品牌型号'), value.brandModel ?? tr('未填写')),
          (
            tr('保修截止'),
            value.warrantyEndDate == null
                ? tr('未设置')
                : DateFormat('yyyy-MM-dd').format(
                    DateKeys.fromLocalDateKey(value.warrantyEndDate!),
                  ),
          ),
        ];
      case 'MEDICATION':
        final value = await (database.select(database.medicationPlans)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          (tr('名称'), value.name),
          (tr('用户说明'), value.instructions ?? tr('未填写')),
          (tr('提醒时间'), value.reminderTimesJson),
          (tr('注意'), tr('仅作记录与提醒，不提供诊断或剂量建议')),
        ];
      case 'FINANCE':
        final value = await (database.select(database.financeEntries)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          (tr('类型'), value.direction == 'INCOME' ? tr('收入') : tr('支出')),
          (
            tr('金额'),
            '${value.currency} ${(value.amountMinor / 100).toStringAsFixed(2)}'
          ),
          (tr('分类'), value.category),
          (tr('说明'), value.note ?? tr('未填写')),
        ];
      case 'SUBSCRIPTION':
        final value = await (database.select(database.subscriptions)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          (tr('名称'), value.name),
          (
            tr('金额'),
            '${value.currency} ${(value.amountMinor / 100).toStringAsFixed(2)}'
          ),
          (tr('续费周期'), value.cycleUnit),
          (
            tr('下次续费'),
            DateFormat('yyyy-MM-dd').format(
              DateKeys.fromLocalDateKey(value.nextRenewalDate),
            )
          ),
          (tr('状态'), value.status),
        ];
      default:
        throw StateError('Unsupported search type: ${result.type}');
    }
  }
}
