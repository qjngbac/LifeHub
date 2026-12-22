import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/household/data/maintenance_repository.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class MaintenancePage extends ConsumerStatefulWidget {
  const MaintenancePage({super.key});
  @override
  ConsumerState<MaintenancePage> createState() => _MaintenancePageState();
}

class _MaintenancePageState extends ConsumerState<MaintenancePage> {
  var revision = 0;
  @override
  Widget build(BuildContext context) {
    final repository = MaintenanceRepository(ref.read(databaseProvider));
    return Scaffold(
      appBar: AppBar(title: Text(tr('周期维护'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _add(repository),
        icon: const Icon(Icons.add),
        label: Text(tr('维护计划')),
      ),
      body: FutureBuilder(
        key: ValueKey(revision),
        future: repository.list(),
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final rows = snapshot.data!;
          if (rows.isEmpty) return Center(child: Text(tr('还没有周期维护计划')));
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: rows.length,
            itemBuilder: (context, index) {
              final row = rows[index];
              return Card(
                child: ListTile(
                  leading: const Icon(Icons.home_repair_service_outlined),
                  title: Text(row.title),
                  subtitle: Text(
                      tr('下次 {0} · 每 {1} 天', [DateFormat('yyyy-MM-dd').format(DateTime.fromMillisecondsSinceEpoch(row.nextDueAt)), row.intervalDays])),
                  trailing: PopupMenuButton<String>(
                    onSelected: (value) async {
                      if (value == 'task') {
                        await repository.ensureCurrentTask(row.id);
                      }
                      if (value == 'done') {
                        await repository.completePlan(row.id);
                      }
                      if (mounted) setState(() => revision++);
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(value: 'task', child: Text(tr('生成维护任务'))),
                      PopupMenuItem(value: 'done', child: Text(tr('完成本次维护'))),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _add(MaintenanceRepository repository) async {
    final title = TextEditingController();
    final days = TextEditingController(text: '30');
    var due = DateTime.now().add(const Duration(days: 30));
    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(tr('添加维护计划')),
          content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: title,
                autofocus: true,
                decoration: InputDecoration(labelText: tr('维护事项'))),
            TextField(
                controller: days,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: tr('间隔天数'))),
            ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('首次到期')),
                subtitle: Text(DateFormat('yyyy-MM-dd').format(due)),
                onTap: () async {
                  final value = await showDatePicker(
                      context: context,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2100),
                      initialDate: due,
                      barrierDismissible: false);
                  if (value != null) setDialogState(() => due = value);
                }),
          ])),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr('取消'))),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(tr('保存')))
          ],
        ),
      ),
    );
    if (accepted == true && title.text.trim().isNotEmpty) {
      final parsedDays = int.tryParse(days.text.trim());
      if (parsedDays == null || parsedDays <= 0) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr('请输入有效的天数'))),
          );
        }
      } else {
        await repository.create(MaintenanceDraft(
          title: title.text.trim(),
          intervalDays: parsedDays,
          nextDueAt: due,
        ));
        if (mounted) setState(() => revision++);
      }
    }
    title.dispose();
    days.dispose();
  }
}
