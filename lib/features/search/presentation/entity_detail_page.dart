import 'dart:convert';

import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/core/time/date_keys.dart';
import 'package:lifehub/features/search/data/search_repository.dart';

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
              return const Center(child: Text('该内容已删除或无法读取'));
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
        ? '未设置'
        : DateFormat('yyyy-MM-dd HH:mm').format(
            DateTime.fromMillisecondsSinceEpoch(value, isUtc: true).toLocal());
    switch (result.type) {
      case 'TASK':
        final value = await (database.select(database.tasks)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          ('标题', value.title),
          ('状态', _taskStatusLabel(value.status)),
          ('分类', _taskCategoryLabel(value.category)),
          ('优先级', _priorityLabel(value.priority)),
          ('截止时间', date(value.dueAt)),
        ];
      case 'EVENT':
        final value = await (database.select(database.events)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          ('标题', value.title),
          ('开始', value.allDay ? '全天' : date(value.startAt)),
          ('结束', value.allDay ? '全天' : date(value.endAt)),
          ('地点', value.location ?? '未设置'),
        ];
      case 'PROJECT':
        final value = await (database.select(database.projects)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          ('名称', value.name),
          ('状态', _projectStatusLabel(value.status)),
          ('说明', value.description ?? '无'),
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
        return [('名称', value.title), ('项目数', '${row.read(count) ?? 0}')];
      case 'HABIT':
        final value = await (database.select(database.habits)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          ('名称', value.name),
          ('频率', _habitRuleLabel(value.scheduleRule)),
          ('目标', '${value.targetCount}${value.unit}'),
          ('提醒', value.reminderPolicy ?? '未设置'),
        ];
      case 'RELATIONSHIP':
        final value = await (database.select(database.relationshipProfiles)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          ('名称', value.name),
          ('昵称', value.nickname ?? '未设置'),
          (
            '开始日期',
            value.startDate == null
                ? '未设置'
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
          ('标题', value.title),
          (
            '日期',
            DateFormat('yyyy-MM-dd')
                .format(DateKeys.fromLocalDateKey(value.localDate)),
          ),
          (
            '时间',
            minute == null
                ? '未设置'
                : '${(minute ~/ 60).toString().padLeft(2, '0')}:'
                    '${(minute % 60).toString().padLeft(2, '0')}',
          ),
          ('记录', value.note ?? '无'),
        ];
      case 'ANNIVERSARY':
        final value = await (database.select(database.anniversaries)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          ('名称', value.title),
          (
            '日期',
            DateFormat('yyyy-MM-dd')
                .format(DateKeys.fromLocalDateKey(value.date)),
          ),
          ('重复', value.repeatYearly ? '每年' : '不重复'),
        ];
      case 'GOAL':
        final value = await (database.select(database.goals)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          ('名称', value.name),
          ('状态', _goalStatusLabel(value.status)),
          ('进度方式', _goalProgressModeLabel(value.progressMode)),
        ];
      case 'SAVED_ITEM':
        final value = await (database.select(database.savedItems)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          ('标题', value.title),
          ('类型', _savedItemTypeLabel(value.itemType)),
          ('内容', value.content ?? '无'),
        ];
      case 'LOCATION':
        final value = await (database.select(database.locations)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          ('名称', value.name),
          ('类型', _locationTypeLabel(value.locationType)),
          ('地址', value.address ?? '未设置'),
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
          ('名称', project.name),
          (
            '开始',
            DateFormat('yyyy-MM-dd')
                .format(DateKeys.fromLocalDateKey(value.startDate))
          ),
          (
            '结束',
            DateFormat('yyyy-MM-dd')
                .format(DateKeys.fromLocalDateKey(value.endDate))
          ),
          ('状态', _tripStatusLabel(value.status)),
        ];
      case 'HOUSEHOLD':
        final value = await (database.select(database.householdItems)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          ('名称', value.name),
          ('品牌型号', value.brandModel ?? '未填写'),
          (
            '保修截止',
            value.warrantyEndDate == null
                ? '未设置'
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
          ('名称', value.name),
          ('用户说明', value.instructions ?? '未填写'),
          ('提醒时间', _formatReminderTimes(value.reminderTimesJson)),
          ('注意', '仅作记录与提醒，不提供诊断或剂量建议'),
        ];
      case 'FINANCE':
        final value = await (database.select(database.financeEntries)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          ('类型', value.direction == 'INCOME' ? '收入' : '支出'),
          (
            '金额',
            '${value.currency} ${(value.amountMinor / 100).toStringAsFixed(2)}'
          ),
          ('分类', value.category),
          ('说明', value.note ?? '未填写'),
        ];
      case 'SUBSCRIPTION':
        final value = await (database.select(database.subscriptions)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          ('名称', value.name),
          (
            '金额',
            '${value.currency} ${(value.amountMinor / 100).toStringAsFixed(2)}'
          ),
          ('续费周期', _cycleUnitLabel(value.cycleUnit)),
          (
            '下次续费',
            DateFormat('yyyy-MM-dd').format(
              DateKeys.fromLocalDateKey(value.nextRenewalDate),
            )
          ),
          ('状态', _subscriptionStatusLabel(value.status)),
        ];
      case 'COURSE':
        final value = await (database.select(database.courses)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          ('课程', value.name),
          ('教师', value.teacher ?? '未填写'),
          ('教室', value.room ?? '未填写'),
        ];
      case 'CREDENTIAL':
        final value = await (database.select(database.credentialRecords)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          ('名称', value.name),
          ('类型', value.credentialType),
          ('持有人', value.holder ?? '未填写'),
          ('尾号提示', value.numberHint ?? '未填写'),
          (
            '到期日',
            value.expiryDate == null
                ? '未设置'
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
          ('包裹', value.title),
          ('快递公司', value.carrier ?? '未填写'),
          ('状态', value.status),
          ('取件码', value.pickupCode ?? '未填写'),
          ('单号', value.trackingNumber ?? '未填写'),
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
          ('标题', value.title),
          ('作者', value.author ?? '未填写'),
          ('类型', value.readingType),
          ('状态', value.status),
          ('进度', '$progress (${value.progressUnit})'),
        ];
      case 'MAINTENANCE':
        final value = await (database.select(database.maintenancePlans)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          ('计划', value.title),
          ('周期', '每 ${value.intervalDays} 天'),
          ('下次到期', date(value.nextDueAt)),
          ('状态', value.active ? '启用中' : '已暂停'),
          ('备注', value.notes ?? '无'),
        ];
      case 'MATCH':
        final value = await (database.select(database.matchRecords)
              ..where(
                  (row) => row.id.equals(result.id) & row.deletedAt.isNull()))
            .getSingle();
        return [
          ('赛事', value.competition),
          ('对阵', '${value.participantA} vs ${value.participantB}'),
          (
            '日期',
            DateFormat('yyyy-MM-dd').format(
              DateKeys.fromLocalDateKey(value.matchDate),
            ),
          ),
          ('状态', value.status),
          ('场地', value.venue ?? '未填写'),
        ];
      default:
        throw StateError('Unsupported search type: ${result.type}');
    }
  }
}

String _taskStatusLabel(String value) => switch (value.toUpperCase()) {
      'TODO' => '待办',
      'DOING' || 'IN_PROGRESS' => '进行中',
      'DONE' => '已完成',
      'CANCELED' => '已取消',
      'ARCHIVED' => '已归档',
      _ => value,
    };

String _taskCategoryLabel(String value) => switch (value.toUpperCase()) {
      'LIFE' => '生活',
      'WORK' => '工作',
      'STUDY' => '学习',
      'OUTDOOR' => '户外',
      'HEALTH' => '健康',
      _ => value,
    };

String _priorityLabel(int priority) => switch (priority) {
      >= 4 => '极高 (P$priority)',
      3 => '高 (P3)',
      2 => '中 (P2)',
      1 => '低 (P1)',
      _ => '普通',
    };

String _projectStatusLabel(String value) => switch (value.toUpperCase()) {
      'ACTIVE' => '进行中',
      'PAUSED' => '已暂停',
      'COMPLETED' || 'DONE' => '已完成',
      'ARCHIVED' => '已归档',
      _ => value,
    };

String _habitRuleLabel(String rule) {
  final upper = rule.trim().toUpperCase();
  if (upper == 'DAILY') return '每天';
  if (upper == 'WEEKDAYS') return '工作日（周一至周五）';
  if (upper == 'WEEKENDS') return '周末';
  if (upper.startsWith('WEEKLY_')) {
    final count = int.tryParse(upper.substring(7));
    if (count != null) return '每周 $count 次';
  }
  if (upper.startsWith('DAYS:')) {
    const names = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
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
      'ACTIVE' => '进行中',
      'COMPLETED' || 'DONE' => '已达成',
      'PAUSED' => '已暂停',
      'ARCHIVED' => '已归档',
      _ => value,
    };

String _goalProgressModeLabel(String value) => switch (value.toUpperCase()) {
      'MILESTONE' => '按里程碑计算',
      'LINKED' || 'PROJECT' || 'AUTO' => '按关联项目计算',
      'MANUAL' => '手动更新',
      _ => value,
    };

String _savedItemTypeLabel(String value) => switch (value.toUpperCase()) {
      'NOTE' => '便签',
      'LINK' => '链接',
      'FILE' => '文件',
      'COLLECTIBLE' => '收藏',
      _ => value,
    };

String _locationTypeLabel(String value) => switch (value.toUpperCase()) {
      'HOME' => '家',
      'WORK' => '公司/办公',
      'SCHOOL' => '学校',
      'FOOD' || 'RESTAURANT' => '餐厅',
      'SCENIC' || 'TRAVEL' => '景点',
      'HOSPITAL' => '医院',
      'OTHER' || 'GENERAL' => '常用地点',
      _ => value,
    };

String _tripStatusLabel(String value) => switch (value.toUpperCase()) {
      'PLANNING' => '计划中',
      'ACTIVE' || 'ONGOING' => '进行中',
      'COMPLETED' || 'DONE' => '已完成',
      'ARCHIVED' => '已归档',
      _ => value,
    };

String _cycleUnitLabel(String value) => switch (value.toUpperCase()) {
      'DAY' || 'DAILY' => '每日',
      'WEEK' || 'WEEKLY' => '每周',
      'MONTH' || 'MONTHLY' => '每月',
      'QUARTER' || 'QUARTERLY' => '每季度',
      'YEAR' || 'YEARLY' => '每年',
      _ => value,
    };

String _subscriptionStatusLabel(String value) => switch (value.toUpperCase()) {
      'ACTIVE' => '生效中',
      'PAUSED' => '已暂停',
      'CANCELED' || 'CANCELLED' => '已取消',
      'ARCHIVED' => '已归档',
      _ => value,
    };

String _formatReminderTimes(String raw) {
  try {
    final decoded = jsonDecode(raw);
    if (decoded is List) {
      final times = decoded.map((e) => '$e'.trim()).where((e) => e.isNotEmpty).toList();
      return times.isEmpty ? '未设置' : times.join('、');
    }
  } catch (_) {}
  final trimmed = raw.trim();
  return trimmed.isEmpty ? '未设置' : trimmed;
}
