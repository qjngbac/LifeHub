import 'package:lifehub/features/lifecycle_guide/domain/lifecycle_models.dart';
import 'package:lifehub/features/task/data/task_repository.dart';

class FamilyCheckupService {
  const FamilyCheckupService();

  List<CheckupScheduleItem> getRecommendedCheckups({
    required int stageIndex,
    required String memberName,
    required String roleLabel,
    required List<CheckupScheduleItem> allCheckups,
  }) {
    if (allCheckups.isEmpty) return const [];

    final matched = <CheckupScheduleItem>[];
    final isFemaleSpecialStage =
        stageIndex == 8 || stageIndex == 9 || stageIndex == 10;
    final genderSearchName = memberName.replaceAll('父母', '');
    final isFemale = isFemaleSpecialStage ||
        genderSearchName.contains('女') ||
        genderSearchName.contains('妈') ||
        genderSearchName.contains('母') ||
        genderSearchName.contains('妻') ||
        genderSearchName.contains('妹') ||
        genderSearchName.contains('姐') ||
        genderSearchName.contains('婆') ||
        roleLabel.contains('女性') ||
        roleLabel.contains('孕') ||
        roleLabel.contains('经期') ||
        roleLabel.contains('更年期') ||
        roleLabel.contains('专项 A') ||
        roleLabel.contains('专项 B') ||
        roleLabel.contains('专项 C');

    final isMale = !isFemaleSpecialStage &&
        (genderSearchName.contains('爸') ||
            genderSearchName.contains('父') ||
            genderSearchName.contains('夫') ||
            genderSearchName.contains('哥') ||
            genderSearchName.contains('弟') ||
            genderSearchName.contains('公') ||
            genderSearchName.contains('男'));

    for (final c in allCheckups) {
      final item = c.item;
      final target = c.target;

      // Filter by gender specific
      if (item.contains('前列腺') ||
          (target.contains('男性') && !target.contains('女性'))) {
        if (!isMale && !target.contains('全员')) continue;
      }
      if (item.contains('乳腺') ||
          item.contains('宫颈') ||
          (target.contains('女性') && !target.contains('男性'))) {
        if (!isFemale && !target.contains('全员')) continue;
      }

      // Aligned with catalog.json 11 stages:
      // 0: 婴幼儿 (0–3)
      // 1: 儿童 (3–12)
      // 2: 青少年 (12–18)
      // 3: 青年 (18–25)
      // 4: 成年 (25–35)
      // 5: 中年 (35–50)
      // 6: 中老年 (50–65)
      // 7: 老年 (65+)
      // 8: 专项 A（孕期 · 哺乳期）
      // 9: 专项 B（经期）
      // 10: 专项 C（更年期）
      switch (stageIndex) {
        case 0: // 婴幼儿 (0-3岁)
          if (item.contains('视力') ||
              item.contains('口腔') ||
              item.contains('血常规') ||
              item.contains('听力')) {
            matched.add(c);
          }
          break;

        case 1: // 儿童 (3-12岁)
        case 2: // 青少年 (12-18岁)
          if (item.contains('视力') ||
              item.contains('口腔') ||
              item.contains('血常规') ||
              item.contains('体重') ||
              item.contains('骨龄') ||
              item.contains('脊柱侧弯')) {
            matched.add(c);
          }
          break;

        case 3: // 青年 (18-25岁)
          if (item.contains('血压') ||
              item.contains('口腔') ||
              item.contains('肝功能') ||
              item.contains('血常规') ||
              item.contains('视力') ||
              item.contains('甲状腺') ||
              item.contains('幽门螺杆菌')) {
            matched.add(c);
          }
          break;

        case 4: // 成年 (25-35岁)
          if (item.contains('血压') ||
              item.contains('血糖') ||
              item.contains('血脂') ||
              item.contains('肝功能') ||
              item.contains('血常规') ||
              item.contains('甲状腺') ||
              item.contains('口腔') ||
              item.contains('腹部超声') ||
              item.contains('心电图') ||
              (isFemale &&
                  (item.contains('乳腺') ||
                      item.contains('宫颈') ||
                      item.contains('铁蛋白')))) {
            matched.add(c);
          }
          break;

        case 5: // 中年 (35-50岁)
          if (item.contains('胃肠镜') ||
              item.contains('血糖') ||
              item.contains('血脂') ||
              item.contains('肝功能') ||
              item.contains('血压') ||
              item.contains('口腔') ||
              item.contains('腹部超声') ||
              item.contains('心电图') ||
              item.contains('颈动脉') ||
              item.contains('血尿酸') ||
              (isFemale && (item.contains('乳腺') || item.contains('宫颈'))) ||
              (isMale && item.contains('前列腺'))) {
            matched.add(c);
          }
          break;

        case 6: // 中老年 (50-65岁)
          if (item.contains('胃肠镜') ||
              item.contains('骨密度') ||
              item.contains('血糖') ||
              item.contains('血脂') ||
              item.contains('血压') ||
              item.contains('肺部') ||
              item.contains('结肠') ||
              item.contains('颈动脉') ||
              item.contains('眼压') ||
              (isFemale && (item.contains('乳腺') || item.contains('宫颈'))) ||
              (isMale && item.contains('前列腺'))) {
            matched.add(c);
          }
          break;

        case 7: // 老年 (65岁以上)
          if (item.contains('骨密度') ||
              item.contains('视力') ||
              item.contains('眼压') ||
              item.contains('听力') ||
              item.contains('胃肠镜') ||
              item.contains('血压') ||
              item.contains('血糖') ||
              item.contains('血脂') ||
              item.contains('结肠') ||
              item.contains('肺部') ||
              item.contains('认知功能') ||
              (isFemale && item.contains('乳腺')) ||
              (isMale && item.contains('前列腺'))) {
            matched.add(c);
          }
          break;

        case 8: // 专项 A（孕期 · 哺乳期）
          if (item.contains('血常规') ||
              item.contains('甲状腺') ||
              item.contains('血糖') ||
              item.contains('血压') ||
              item.contains('口腔') ||
              item.contains('尿常规') ||
              item.contains('铁蛋白') ||
              item.contains('肝功能')) {
            matched.add(c);
          }
          break;

        case 9: // 专项 B（经期）
          if (item.contains('血常规') ||
              item.contains('铁蛋白') ||
              item.contains('甲状腺') ||
              item.contains('乳腺') ||
              item.contains('宫颈') ||
              item.contains('血压')) {
            matched.add(c);
          }
          break;

        case 10: // 专项 C（更年期）
          if (item.contains('骨密度') ||
              item.contains('乳腺') ||
              item.contains('宫颈') ||
              item.contains('血脂') ||
              item.contains('血糖') ||
              item.contains('血压') ||
              item.contains('甲状腺') ||
              item.contains('铁蛋白') ||
              item.contains('眼压')) {
            matched.add(c);
          }
          break;

        default:
          if (item.contains('血压') ||
              item.contains('血糖') ||
              item.contains('血脂') ||
              item.contains('肝功能') ||
              item.contains('视力')) {
            matched.add(c);
          }
          break;
      }
    }

    final unique = <String, CheckupScheduleItem>{};
    for (final m in matched) {
      unique[m.item] = m;
    }
    if (unique.isEmpty) {
      for (final c in allCheckups) {
        final target = c.target;
        final maleOnly = target.contains('男性') && !target.contains('女性');
        final femaleOnly = target.contains('女性') && !target.contains('男性');
        if (maleOnly && !isMale && !target.contains('全员')) continue;
        if (femaleOnly && !isFemale && !target.contains('全员')) continue;
        unique[c.item] = c;
        if (unique.length >= 5) break;
      }
    }
    return unique.values.toList();
  }

  Future<void> addCheckupToTasks({
    required TaskRepository taskRepo,
    required String memberName,
    required CheckupScheduleItem checkup,
    required DateTime dueDate,
  }) async {
    final notePart = checkup.notes.isNotEmpty ? '\n注意事项：${checkup.notes}' : '';
    final draft = TaskDraft(
      title: '【体检提醒】为「$memberName」预约：${checkup.item}',
      description: '建议频率：${checkup.frequency}\n'
          '适用人群：${checkup.target}'
          '$notePart\n\n'
          '来自全生命周期健康筛查路线图',
      category: TaskCategory.life,
      priority: 1,
      dueAt: dueDate,
    );
    await taskRepo.create(draft);
  }
}
