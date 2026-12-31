import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/data_health/data/data_health_repository.dart';

class DataHealthPage extends ConsumerWidget {
  const DataHealthPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(refreshProvider);
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('数据健康'),
        actions: [
          IconButton(
            tooltip: '重新检查',
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.read(refreshProvider.notifier).state++,
          ),
        ],
      ),
      body: FutureBuilder<DataHealthReport>(
        future: DataHealthRepository(ref.read(databaseProvider)).inspect(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.error_outline, size: 48),
                  const SizedBox(height: 12),
                  const Text('数据检查失败'),
                  const SizedBox(height: 12),
                  FilledButton.tonal(
                    onPressed: () => ref.read(refreshProvider.notifier).state++,
                    child: const Text('重新检查'),
                  ),
                ],
              ),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final report = snapshot.data!;
          if (report.issues.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.verified_outlined, size: 64),
                    SizedBox(height: 16),
                    Text('没有发现数据问题'),
                    SizedBox(height: 8),
                    Text(
                      '这项检查只读取数据，不会自动修改。',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              Card(
                child: ListTile(
                  leading: Icon(
                    report.hasErrors
                        ? Icons.error_outline
                        : Icons.info_outline,
                    color: report.hasErrors ? scheme.error : scheme.tertiary,
                  ),
                  title: Text('发现 ${report.issues.length} 项问题'),
                  subtitle: const Text('这里只报告问题，不会自动修复或删除数据。'),
                ),
              ),
              ...report.issues.map((issue) {
                final isError = issue.severity == DataHealthSeverity.error;
                return Card(
                  child: ListTile(
                    leading: Icon(
                      isError
                          ? Icons.error_outline
                          : Icons.warning_amber_outlined,
                      color: isError ? scheme.error : scheme.tertiary,
                    ),
                    title: Text(issue.message),
                    subtitle: Text(_issueCodeLabel(issue.code)),
                  ),
                );
              }),
            ],
          );
        },
      ),
    );
  }
}

String _issueCodeLabel(String code) => switch (code) {
      'ORPHAN_TASK_PROJECT' => '任务关联项目缺失',
      'INVALID_TASK_RANGE' => '任务起止时间异常',
      'ORPHAN_LIST_ITEM' => '清单项所属清单缺失',
      'ORPHAN_COURSE_SCHEDULE' => '排课所属课程缺失',
      'REMINDER_DELETED_ENTITY' => '失效提醒指向已删除记录',
      'ORPHAN_TRIP_PROJECT' => '旅行关联项目缺失',
      'ORPHAN_TRIP_EXPENSE' => '旅行花费所属行程缺失',
      'MISSING_ATTACHMENT_FILE' => '本地附件文件缺失',
      'ORPHAN_ATTACHMENT_LINK' => '附件关联记录缺失',
      'ORPHAN_ENTITY_LINK' => '双向关联指向已删除记录',
      'INVALID_MEDICATION_RANGE' => '用药计划日期范围异常',
      'ORPHAN_MEDICATION_LOG' => '用药打卡所属计划缺失',
      'INVALID_WARRANTY_RANGE' => '物品保修日期范围异常',
      'INVALID_CONSUMABLE_STOCK' => '耗材库存数值异常',
      'INVALID_CONSUMABLE_RANGE' => '耗材有效日期异常',
      'INVALID_CREDENTIAL_RANGE' => '证件有效日期异常',
      'ORPHAN_MEDIA_SERIES' => '影视条目所属系列缺失',
      'INVALID_MEDIA_PROGRESS' => '影视进度超出范围',
      'ORPHAN_COURSE_GRADE' => '成绩所属课程缺失',
      'INVALID_COURSE_GRADE' => '课程成绩数值异常',
      'INVALID_SUBSCRIPTION' => '订阅周期或金额异常',
      'ORPHAN_MAINTENANCE_HOUSEHOLD' => '维保计划关联物品缺失',
      'INVALID_MAINTENANCE_PLAN' => '维保计划周期异常',
      'ORPHAN_MAINTENANCE_LOG' => '维保日志所属计划缺失',
      'INVALID_READING_PROGRESS' => '阅读进度超出范围',
      'INVALID_PARCEL_RANGE' => '快递时间范围异常',
      'INVALID_MATCH_DATE' => '比赛日期格式异常',
      'INVALID_MATCH_STATUS' => '比赛状态值异常',
      'INVALID_MATCH_TIME' => '比赛时间格式异常',
      'INVALID_MATCH_SCORE' => '比赛比分数值异常',
      'INCOMPLETE_MATCH_RESULT' => '完赛记录缺少比分或结果',
      _ => '数据一致性提示',
    };
