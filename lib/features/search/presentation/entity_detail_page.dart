import 'dart:convert';

import 'package:drift/drift.dart' hide Column;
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
            final fields = snapshot.data!;
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                Card(
                  child: Column(
                    children: [
                      for (var i = 0; i < fields.length; i++) ...[
                        if (i > 0) const Divider(height: 1),
                        ListTile(
                          title: Text(
                            fields[i].$1,
                            style: Theme.of(context)
                                .textTheme
                                .labelLarge
                                ?.copyWith(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                          ),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              fields[i].$2,
                              style: Theme.of(context).textTheme.bodyLarge,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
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
          (tr('状态'), _taskStatusLabel(value.status)),
          (tr('分类'), _taskCategoryLabel(value.category)),
          (tr('优先级'), _priorityLabel(value.priority)),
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
          (tr('状态'), _projectStatusLabel(value.status)),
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
          (tr('频率'), _habitRuleLabel(value.scheduleRule)),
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
          (tr('状态'), _goalStatusLabel(value.status)),
          (tr('进度方式'), _goalProgressModeLabel(value.progressMode)),
        ];
      case 'SAVED_ITEM':
        final value = await (database.select(database.savedItems)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          (tr('标题'), value.title),
          (tr('类型'), _savedItemTypeLabel(value.itemType)),
          (tr('内容'), value.content ?? tr('无')),
        ];
      case 'LOCATION':
        final value = await (database.select(database.locations)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          (tr('名称'), value.name),
          (tr('类型'), _locationTypeLabel(value.locationType)),
          (tr('地址'), value.address ?? tr('未设置')),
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
          (tr('状态'), _tripStatusLabel(value.status)),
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
          (tr('提醒时间'), _formatReminderTimes(value.reminderTimesJson)),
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
          (tr('续费周期'), _cycleUnitLabel(value.cycleUnit)),
          (
            tr('下次续费'),
            DateFormat('yyyy-MM-dd').format(
              DateKeys.fromLocalDateKey(value.nextRenewalDate),
            )
          ),
          (tr('状态'), _subscriptionStatusLabel(value.status)),
        ];
      case 'COURSE':
        final value = await (database.select(database.courses)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          (tr('课程'), value.name),
          (tr('教师'), value.teacher ?? tr('未填写')),
          (tr('教室'), value.room ?? tr('未填写')),
        ];
      case 'CREDENTIAL':
        final value = await (database.select(database.credentialRecords)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          (tr('名称'), value.name),
          (tr('类型'), value.credentialType),
          (tr('持有人'), value.holder ?? tr('未填写')),
          (tr('尾号提示'), value.numberHint ?? tr('未填写')),
          (
            tr('到期日'),
            value.expiryDate == null
                ? tr('未设置')
                : DateFormat('yyyy-MM-dd').format(
                    DateKeys.fromLocalDateKey(value.expiryDate!),
                  ),
          ),
        ];
      case 'PARCEL':
        final value = await (database.select(database.parcels)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          (tr('包裹'), value.title),
          (tr('快递公司'), value.carrier ?? tr('未填写')),
          (tr('状态'), value.status),
          (tr('取件码'), value.pickupCode ?? tr('未填写')),
          (tr('单号'), value.trackingNumber ?? tr('未填写')),
        ];
      case 'READING':
        final value = await (database.select(database.readingItems)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        final progress = value.totalProgress == null
            ? '${value.currentProgress}'
            : '${value.currentProgress}/${value.totalProgress}';
        return [
          (tr('标题'), value.title),
          (tr('作者'), value.author ?? tr('未填写')),
          (tr('类型'), value.readingType),
          (tr('状态'), value.status),
          (tr('进度'), '$progress (${value.progressUnit})'),
        ];
      case 'MAINTENANCE':
        final value = await (database.select(database.maintenancePlans)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          (tr('计划'), value.title),
          (tr('周期'), tr('每 {0} 天', [value.intervalDays])),
          (tr('下次到期'), date(value.nextDueAt)),
          (tr('状态'), value.active ? tr('启用中') : tr('已暂停')),
          (tr('备注'), value.notes ?? tr('无')),
        ];
      case 'MATCH':
        final value = await (database.select(database.matchRecords)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          (tr('赛事'), value.competition),
          (tr('对阵'), '${value.participantA} vs ${value.participantB}'),
          (
            tr('日期'),
            DateFormat('yyyy-MM-dd').format(
              DateKeys.fromLocalDateKey(value.matchDate),
            ),
          ),
          (tr('状态'), value.status),
          (tr('场地'), value.venue ?? tr('未填写')),
        ];
      default:
        throw StateError('Unsupported search type: ${result.type}');
    }
  }
}

String _taskStatusLabel(String value) => switch (value.toUpperCase()) {
      'TODO' => tr('待办'),
      'DOING' || 'IN_PROGRESS' => tr('进行中'),
      'DONE' => tr('已完成'),
      'CANCELED' => tr('已取消'),
      'ARCHIVED' => tr('已归档'),
      _ => value,
    };

String _taskCategoryLabel(String value) => switch (value.toUpperCase()) {
      'LIFE' => tr('生活'),
      'WORK' => tr('工作'),
      'STUDY' => tr('学习'),
      'OUTDOOR' => tr('户外'),
      'HEALTH' => tr('健康'),
      _ => value,
    };

String _priorityLabel(int priority) => switch (priority) {
      >= 4 => tr('极高 (P{0})', [priority]),
      3 => tr('高 (P3)'),
      2 => tr('中 (P2)'),
      1 => tr('低 (P1)'),
      _ => tr('普通'),
    };

String _projectStatusLabel(String value) => switch (value.toUpperCase()) {
      'ACTIVE' => tr('进行中'),
      'PAUSED' => tr('已暂停'),
      'COMPLETED' || 'DONE' => tr('已完成'),
      'ARCHIVED' => tr('已归档'),
      _ => value,
    };

String _habitRuleLabel(String rule) {
  final upper = rule.trim().toUpperCase();
  if (upper == 'DAILY') return tr('每天');
  if (upper == 'WEEKDAYS') return tr('工作日（周一至周五）');
  if (upper == 'WEEKENDS') return tr('周末');
  if (upper.startsWith('WEEKLY_')) {
    final count = int.tryParse(upper.substring(7));
    if (count != null) return tr('每周 {0} 次', [count]);
  }
  if (upper.startsWith('DAYS:')) {
    final names = [tr('周一'), tr('周二'), tr('周三'), tr('周四'), tr('周五'), tr('周六'), tr('周日')];
    final parts = upper
        .substring(5)
        .split(',')
        .map((e) => int.tryParse(e.trim()))
        .whereType<int>()
        .where((d) => d >= 1 && d <= 7)
        .map((d) => names[d - 1])
        .toList();
    if (parts.isNotEmpty) return parts.join('、');
  }
  return rule;
}

String _goalStatusLabel(String value) => switch (value.toUpperCase()) {
      'ACTIVE' => tr('进行中'),
      'COMPLETED' || 'DONE' => tr('已达成'),
      'PAUSED' => tr('已暂停'),
      'ARCHIVED' => tr('已归档'),
      _ => value,
    };

String _goalProgressModeLabel(String value) => switch (value.toUpperCase()) {
      'MILESTONE' => tr('按里程碑计算'),
      'LINKED' || 'PROJECT' || 'AUTO' => tr('按关联项目计算'),
      'MANUAL' => tr('手动更新'),
      _ => value,
    };

String _savedItemTypeLabel(String value) => switch (value.toUpperCase()) {
      'NOTE' => tr('便签'),
      'LINK' => tr('链接'),
      'FILE' => tr('文件'),
      'COLLECTIBLE' => tr('收藏'),
      _ => value,
    };

String _locationTypeLabel(String value) => switch (value.toUpperCase()) {
      'HOME' => tr('家'),
      'WORK' => tr('公司/办公'),
      'SCHOOL' => tr('学校'),
      'FOOD' || 'RESTAURANT' => tr('餐厅'),
      'SCENIC' || 'TRAVEL' => tr('景点'),
      'HOSPITAL' => tr('医院'),
      'OTHER' || 'GENERAL' => tr('常用地点'),
      _ => value,
    };

String _tripStatusLabel(String value) => switch (value.toUpperCase()) {
      'PLANNING' => tr('计划中'),
      'ACTIVE' || 'ONGOING' => tr('进行中'),
      'COMPLETED' || 'DONE' => tr('已完成'),
      'ARCHIVED' => tr('已归档'),
      _ => value,
    };

String _cycleUnitLabel(String value) => switch (value.toUpperCase()) {
      'DAY' || 'DAILY' => tr('每日'),
      'WEEK' || 'WEEKLY' => tr('每周'),
      'MONTH' || 'MONTHLY' => tr('每月'),
      'QUARTER' || 'QUARTERLY' => tr('每季度'),
      'YEAR' || 'YEARLY' => tr('每年'),
      _ => value,
    };

String _subscriptionStatusLabel(String value) => switch (value.toUpperCase()) {
      'ACTIVE' => tr('生效中'),
      'PAUSED' => tr('已暂停'),
      'CANCELED' || 'CANCELLED' => tr('已取消'),
      'ARCHIVED' => tr('已归档'),
      _ => value,
    };

String _formatReminderTimes(String raw) {
  try {
    final decoded = jsonDecode(raw);
    if (decoded is List) {
      final times = decoded.map((e) => '$e'.trim()).where((e) => e.isNotEmpty).toList();
      return times.isEmpty ? tr('未设置') : times.join('、');
    }
  } catch (_) {}
  final trimmed = raw.trim();
  return trimmed.isEmpty ? tr('未设置') : trimmed;
}
