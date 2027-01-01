import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/notifications/notification_actions.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/course/data/academic_repository.dart';
import 'package:lifehub/shared/ui/actionable_empty_state.dart';
import 'package:lifehub/shared/ui/keyboard_safe_form_dialog.dart';
import 'package:lifehub/l10n/app_localizations.dart';

class AcademicCenterPage extends ConsumerStatefulWidget {
  const AcademicCenterPage({
    super.key,
    this.semesterId,
    this.initialCourseId,
  });

  final String? semesterId;
  final String? initialCourseId;

  @override
  ConsumerState<AcademicCenterPage> createState() => _AcademicCenterPageState();
}

class _AcademicCenterPageState extends ConsumerState<AcademicCenterPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  String? _selectedCourseId;
  int _revision = 0;
  int _loadedKey = -1;
  Future<GlobalAcademicOverview>? _overviewFuture;

  @override
  void initState() {
    super.initState();
    _selectedCourseId = widget.initialCourseId;
    _tabController = TabController(length: 4, vsync: this);
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  void _refresh({bool syncReminders = false}) {
    ref.read(refreshProvider.notifier).state++;
    if (syncReminders) {
      refreshReminders(ref);
    }
    if (mounted) {
      setState(() => _revision++);
    }
  }

  Color _parseColor(String? hex) {
    if (hex == null || hex.trim().isEmpty) return const Color(0xFF4F46E5);
    final clean = hex.trim().replaceFirst('#', '');
    if (clean.length == 6) {
      final parsed = int.tryParse('FF$clean', radix: 16);
      if (parsed != null) return Color(parsed);
    } else if (clean.length == 8) {
      final parsed = int.tryParse(clean, radix: 16);
      if (parsed != null) return Color(parsed);
    }
    return const Color(0xFF4F46E5);
  }

  Color _adaptiveCourseColor(String? hex, Brightness brightness) {
    final base = _parseColor(hex);
    if (brightness != Brightness.dark) return base;
    final hsl = HSLColor.fromColor(base);
    if (hsl.lightness < 0.65) {
      return hsl
          .withLightness(0.68)
          .withSaturation((hsl.saturation * 0.95).clamp(0.45, 0.85))
          .toColor();
    }
    return base;
  }

  @override
  Widget build(BuildContext context) {
    final globalRefresh = ref.watch(refreshProvider);
    final db = ref.watch(databaseProvider);
    final repository = AcademicRepository(db);
    final loadKey = Object.hash(globalRefresh, _revision, widget.semesterId);
    if (_overviewFuture == null || _loadedKey != loadKey) {
      _loadedKey = loadKey;
      _overviewFuture = repository.globalOverview(semesterId: widget.semesterId);
    }

    return FutureBuilder<GlobalAcademicOverview>(
      future: _overviewFuture,
      builder: (context, snapshot) {
        final courses = snapshot.data?.courses ?? const <CourseEntry>[];
        final hasCourses = snapshot.hasData && courses.isNotEmpty;

        return Scaffold(
          appBar: AppBar(
            title: Text(tr('学业中心')),
            bottom: TabBar(
              controller: _tabController,
              tabs: [
                Tab(icon: Icon(Icons.assignment_outlined), text: tr('作业')),
                Tab(icon: Icon(Icons.event_note_outlined), text: tr('考试')),
                Tab(icon: Icon(Icons.bookmarks_outlined), text: tr('资料')),
                Tab(icon: Icon(Icons.grade_outlined), text: tr('成绩')),
              ],
            ),
          ),
          floatingActionButton: hasCourses
              ? _buildFabForCurrentTab(repository, courses)
              : null,
          body: _buildBody(context, repository, snapshot),
        );
      },
    );
  }

  Widget _buildBody(
    BuildContext context,
    AcademicRepository repository,
    AsyncSnapshot<GlobalAcademicOverview> snapshot,
  ) {
    final scheme = Theme.of(context).colorScheme;
    if (snapshot.hasError) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, size: 48, color: scheme.error),
              const SizedBox(height: 12),
              Text(tr('加载学业数据失败：{0}', [snapshot.error])),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _refresh,
                child: Text(tr('重试')),
              ),
            ],
          ),
        ),
      );
    }

    if (!snapshot.hasData) {
      return const Center(child: CircularProgressIndicator());
    }

    final data = snapshot.data!;
    final courses = data.courses;

    if (courses.isEmpty) {
      return ActionableEmptyState(
        icon: Icons.school_outlined,
        title: tr('暂无课程信息'),
        message: tr('请先在课程表中添加本学期的课程，即可统一记录作业、考试、资料与成绩。'),
        actionLabel: tr('返回课程表'),
        onAction: () => Navigator.pop(context),
      );
    }

    if (_selectedCourseId != null &&
        !courses.any((c) => c.id == _selectedCourseId)) {
      _selectedCourseId = null;
    }

    final filteredAssignments = _selectedCourseId == null
        ? data.assignments
        : data.assignments
            .where((a) => a.courseId == _selectedCourseId)
            .toList();

    final filteredExams = _selectedCourseId == null
        ? data.exams
        : data.exams.where((e) => e.courseId == _selectedCourseId).toList();

    final filteredMaterials = _selectedCourseId == null
        ? data.materials
        : data.materials
            .where((m) => m.courseId == _selectedCourseId)
            .toList();

    final filteredGrades = _selectedCourseId == null
        ? data.grades
        : data.grades.where((g) => g.courseId == _selectedCourseId).toList();

    final pendingAssignmentsCount =
        filteredAssignments.where((a) => !a.submitted).length;

    return Column(
      children: [
        _buildAcademicOverviewCard(
          pendingAssignments: pendingAssignmentsCount,
          upcomingExams: filteredExams.length,
          materialCount: filteredMaterials.length,
          gradeCount: filteredGrades.length,
        ),
        _buildCourseChips(courses),
        Expanded(
          child: TabBarView(
            controller: _tabController,
            children: [
              _buildAssignmentsTab(repository, filteredAssignments, courses),
              _buildExamsTab(repository, filteredExams, courses),
              _buildMaterialsTab(repository, filteredMaterials, courses),
              _buildGradesTab(repository, filteredGrades, courses),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAcademicOverviewCard({
    required int pendingAssignments,
    required int upcomingExams,
    required int materialCount,
    required int gradeCount,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final warnOrange =
        isDark ? const Color(0xFFFB923C) : const Color(0xFFD97706);
    final examRed = isDark ? const Color(0xFFF87171) : colorScheme.error;
    final gradeGreen =
        isDark ? const Color(0xFF34D399) : const Color(0xFF059669);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: colorScheme.outlineVariant.withValues(alpha: 0.5),
            width: 0.8,
          ),
        ),
        child: Row(
          children: [
            _buildStatItem(
              label: tr('待交作业'),
              count: pendingAssignments,
              color: pendingAssignments > 0
                  ? warnOrange
                  : colorScheme.onSurfaceVariant,
              icon: Icons.assignment_outlined,
              tabIndex: 0,
            ),
            _buildStatDivider(colorScheme),
            _buildStatItem(
              label: tr('即将考试'),
              count: upcomingExams,
              color: upcomingExams > 0 ? examRed : colorScheme.onSurfaceVariant,
              icon: Icons.event_note_outlined,
              tabIndex: 1,
            ),
            _buildStatDivider(colorScheme),
            _buildStatItem(
              label: tr('课件资料'),
              count: materialCount,
              color: colorScheme.primary,
              icon: Icons.bookmarks_outlined,
              tabIndex: 2,
            ),
            _buildStatDivider(colorScheme),
            _buildStatItem(
              label: tr('成绩记录'),
              count: gradeCount,
              color: gradeGreen,
              icon: Icons.grade_outlined,
              tabIndex: 3,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatDivider(ColorScheme colorScheme) {
    return Container(
      width: 0.8,
      height: 28,
      color: colorScheme.outlineVariant.withValues(alpha: 0.5),
    );
  }

  Widget _buildStatItem({
    required String label,
    required int count,
    required Color color,
    required IconData icon,
    required int tabIndex,
  }) {
    final isSelected = _tabController.index == tabIndex;
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => _tabController.animateTo(tabIndex),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: color,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      icon,
                      size: 11,
                      color: isSelected ? scheme.primary : scheme.outline,
                    ),
                    const SizedBox(width: 2),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight:
                            isSelected ? FontWeight.w600 : FontWeight.normal,
                        color: isSelected ? scheme.primary : scheme.outline,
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

  Widget _buildCourseChips(List<CourseEntry> courses) {
    final scheme = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(
          bottom: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.35),
          ),
        ),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            FilterChip(
              showCheckmark: false,
              label: Text(tr('全部课程 ({0})', [courses.length])),
              selected: _selectedCourseId == null,
              onSelected: (selected) {
                if (selected) setState(() => _selectedCourseId = null);
              },
            ),
            for (final c in courses) ...[
              const SizedBox(width: 8),
              FilterChip(
                showCheckmark: false,
                avatar: CircleAvatar(
                  radius: 6,
                  backgroundColor: _adaptiveCourseColor(c.color, brightness),
                ),
                label: Text(c.name),
                selected: _selectedCourseId == c.id,
                onSelected: (selected) {
                  setState(() => _selectedCourseId = selected ? c.id : null);
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ================= Tab 0: 作业 =================
  Widget _buildAssignmentsTab(
    AcademicRepository repo,
    List<GlobalAcademicAssignment> assignments,
    List<CourseEntry> courses,
  ) {
    if (assignments.isEmpty) {
      return ActionableEmptyState(
        icon: Icons.assignment_turned_in_outlined,
        title: _selectedCourseId == null ? tr('全部作业已完成') : tr('该课程暂无作业'),
        message: tr('随手记录课后作业与实验报告，截止日期井然有序。'),
        actionLabel: tr('添加作业'),
        onAction: () => _showAddAssignmentDialog(repo, courses),
      );
    }

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
      itemCount: assignments.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final item = assignments[index];
        final now = DateTime.now();
        final isOverdue =
            item.dueAt != null && item.dueAt!.isBefore(now) && !item.submitted;
        final courseColor =
            _adaptiveCourseColor(item.courseColor, theme.brightness);

        return Card(
          elevation: 0,
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
              color: isOverdue
                  ? scheme.error.withValues(alpha: 0.5)
                  : scheme.outlineVariant.withValues(alpha: 0.45),
              width: 0.8,
            ),
          ),
          child: ListTile(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            leading: Checkbox(
              value: item.submitted,
              onChanged: (_) async {
                await repo.toggleAssignmentStatus(item.taskId);
                _refresh(syncReminders: true);
              },
            ),
            title: Text(
              item.title,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                decoration:
                    item.submitted ? TextDecoration.lineThrough : null,
                color: item.submitted ? scheme.outline : scheme.onSurface,
              ),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: courseColor.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        item.courseName,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: courseColor,
                        ),
                      ),
                    ),
                    if (item.submissionMethod != null)
                      Text(
                        tr('提交：{0}', [item.submissionMethod]),
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    if (item.deadlineLabel != null)
                      Text(
                        item.deadlineLabel!,
                        style: TextStyle(
                          fontSize: 12,
                          color: isOverdue
                              ? scheme.error
                              : scheme.onSurfaceVariant,
                          fontWeight: isOverdue ? FontWeight.w600 : null,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                  ],
                ),
              ],
            ),
            trailing: IconButton(
              tooltip: tr('删除作业'),
              icon: const Icon(Icons.delete_outline, size: 20),
              color: scheme.outline,
              onPressed: () => _confirmDelete(
                title: tr('删除作业'),
                content: tr('确定要删除作业“{0}”吗？', [item.title]),
                onConfirm: () async {
                  await repo.deleteAssignment(item.taskId);
                  _refresh(syncReminders: true);
                },
              ),
            ),
          ),
        );
      },
    );
  }

  // ================= Tab 1: 考试 =================
  Widget _buildExamsTab(
    AcademicRepository repo,
    List<GlobalAcademicExam> exams,
    List<CourseEntry> courses,
  ) {
    if (exams.isEmpty) {
      return ActionableEmptyState(
        icon: Icons.event_available_outlined,
        title: _selectedCourseId == null ? tr('近期没有考试') : tr('该课程暂无考试计划'),
        message: tr('提前录入期中、期末与随堂测验，及时备考不慌乱。'),
        actionLabel: tr('添加考试'),
        onAction: () => _showAddExamDialog(repo, courses),
      );
    }

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final now = DateTime.now();
    final startOfToday = DateTime(now.year, now.month, now.day);

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
      itemCount: exams.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final exam = exams[index];
        final startOfExam =
            DateTime(exam.start.year, exam.start.month, exam.start.day);
        final daysLeft = startOfExam.difference(startOfToday).inDays;
        final courseColor =
            _adaptiveCourseColor(exam.courseColor, theme.brightness);

        final String countdownLabel;
        if (daysLeft < 0) {
          countdownLabel = tr('考试已结束');
        } else if (daysLeft == 0) {
          countdownLabel = tr('今天考试');
        } else {
          countdownLabel = tr('还有 {0} 天', [daysLeft]);
        }
        final isUrgent = daysLeft <= 3 && daysLeft >= 0;

        return Card(
          elevation: 0,
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
              color: isUrgent
                  ? scheme.error.withValues(alpha: 0.45)
                  : scheme.outlineVariant.withValues(alpha: 0.45),
              width: 0.8,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: courseColor.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        exam.courseName,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: courseColor,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        exam.title,
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: isUrgent
                            ? scheme.error.withValues(alpha: 0.14)
                            : scheme.primaryContainer.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        countdownLabel,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: isUrgent
                              ? scheme.error
                              : scheme.onPrimaryContainer,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(Icons.schedule, size: 16, color: scheme.outline),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        exam.scheduleLabel,
                        style: TextStyle(
                          fontSize: 13,
                          color: scheme.onSurface,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
                if (exam.location != null) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(
                        Icons.location_on_outlined,
                        size: 16,
                        color: scheme.outline,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          exam.location!,
                          style: TextStyle(
                            fontSize: 13,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                if (exam.notes != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    tr('备注：{0}', [exam.notes]),
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: scheme.error,
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.delete_outline, size: 16),
                    label: Text(tr('删除')),
                    onPressed: () => _confirmDelete(
                      title: tr('删除考试日程'),
                      content: tr('确定要删除“{0}”吗？', [exam.title]),
                      onConfirm: () async {
                        await repo.deleteExam(exam.eventId);
                        _refresh(syncReminders: true);
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ================= Tab 2: 资料 =================
  Widget _buildMaterialsTab(
    AcademicRepository repo,
    List<GlobalAcademicMaterial> materials,
    List<CourseEntry> courses,
  ) {
    if (materials.isEmpty) {
      return ActionableEmptyState(
        icon: Icons.menu_book_outlined,
        title: _selectedCourseId == null ? tr('暂无课程资料') : tr('该课程暂无学习资料'),
        message: tr('沉淀各科讲义、复习大纲、参考资料与笔记，复习时一目了然。'),
        actionLabel: tr('添加资料'),
        onAction: () => _showAddMaterialDialog(repo, courses),
      );
    }

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
      itemCount: materials.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final mat = materials[index];
        final courseColor =
            _adaptiveCourseColor(mat.courseColor, theme.brightness);
        return Card(
          elevation: 0,
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
              color: scheme.outlineVariant.withValues(alpha: 0.45),
              width: 0.8,
            ),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => _showMaterialDetailDialog(mat, repo),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: courseColor.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          mat.courseName,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: courseColor,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          mat.title,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: tr('删除资料'),
                        icon: const Icon(Icons.delete_outline, size: 18),
                        color: scheme.outline,
                        onPressed: () => _confirmDelete(
                          title: tr('删除课程资料'),
                          content: tr('确定要删除“{0}”吗？', [mat.title]),
                          onConfirm: () async {
                            await repo.deleteMaterial(mat.materialId);
                            _refresh();
                          },
                        ),
                      ),
                    ],
                  ),
                  if (mat.content != null && mat.content!.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      mat.content!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: scheme.onSurfaceVariant,
                        height: 1.4,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // ================= Tab 3: 成绩 =================
  Widget _buildGradesTab(
    AcademicRepository repo,
    List<GlobalAcademicGrade> grades,
    List<CourseEntry> courses,
  ) {
    if (grades.isEmpty) {
      return ActionableEmptyState(
        icon: Icons.auto_graph_outlined,
        title: _selectedCourseId == null ? tr('暂无成绩记录') : tr('该课程暂无成绩记录'),
        message: tr('录入平时作业、测验与期末成绩，随时了解自己的学业表现。'),
        actionLabel: tr('录入成绩'),
        onAction: () => _showAddGradeDialog(repo, courses),
      );
    }

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    double totalWeightedScore = 0;
    double totalWeight = 0;
    for (final g in grades) {
      final percentage = (g.grade.score / g.grade.maximum) * 100;
      final weight = g.grade.weight ?? 1.0;
      totalWeightedScore += percentage * weight;
      totalWeight += weight;
    }
    final avgScore = totalWeight > 0 ? (totalWeightedScore / totalWeight) : 0;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
      children: [
        Card(
          elevation: 0,
          color: scheme.primaryContainer.withValues(alpha: 0.35),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: scheme.primary.withValues(alpha: 0.25)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          avgScore.toStringAsFixed(1),
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.bold,
                            color: scheme.primary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        tr('加权平均分'),
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  height: 36,
                  width: 1,
                  color: scheme.outlineVariant.withValues(alpha: 0.45),
                ),
                Expanded(
                  child: Column(
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '${grades.length}',
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.bold,
                            color: scheme.primary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        tr('已录入项'),
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        for (final item in grades) ...[
          Builder(
            builder: (context) {
              final courseColor =
                  _adaptiveCourseColor(item.courseColor, theme.brightness);
              return Card(
                elevation: 0,
                margin: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(
                    color: scheme.outlineVariant.withValues(alpha: 0.45),
                    width: 0.8,
                  ),
                ),
                child: ListTile(
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                  title: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: courseColor.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          item.courseName,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: courseColor,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          item.grade.title,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                  subtitle:
                      item.grade.notes != null && item.grade.notes!.isNotEmpty
                          ? Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                tr('备注：{0}', [item.grade.notes]),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            )
                          : null,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${item.grade.score}/${item.grade.maximum}',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: scheme.primary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      IconButton(
                        tooltip: tr('删除成绩'),
                        icon: const Icon(Icons.delete_outline, size: 18),
                        color: scheme.outline,
                        onPressed: () => _confirmDelete(
                          title: tr('删除成绩记录'),
                          content: tr('确定要删除“{0}”的成绩记录吗？', [item.grade.title]),
                          onConfirm: () async {
                            await repo.deleteGrade(item.grade.id);
                            _refresh();
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  // ================= Floating Action Button =================
  Widget _buildFabForCurrentTab(
    AcademicRepository repo,
    List<CourseEntry> courses,
  ) {
    final index = _tabController.index;
    return switch (index) {
      0 => FloatingActionButton.extended(
          onPressed: () => _showAddAssignmentDialog(repo, courses),
          icon: const Icon(Icons.add),
          label: Text(tr('添加作业')),
        ),
      1 => FloatingActionButton.extended(
          onPressed: () => _showAddExamDialog(repo, courses),
          icon: const Icon(Icons.add),
          label: Text(tr('添加考试')),
        ),
      2 => FloatingActionButton.extended(
          onPressed: () => _showAddMaterialDialog(repo, courses),
          icon: const Icon(Icons.add),
          label: Text(tr('添加资料')),
        ),
      3 => FloatingActionButton.extended(
          onPressed: () => _showAddGradeDialog(repo, courses),
          icon: const Icon(Icons.add),
          label: Text(tr('录入成绩')),
        ),
      _ => const SizedBox.shrink(),
    };
  }

  // ================= Lifecycle-Safe Dialogs =================
  Future<void> _showAddAssignmentDialog(
    AcademicRepository repo,
    List<CourseEntry> courses,
  ) async {
    final result = await showDialog<
        ({
          String courseId,
          String title,
          String? submissionMethod,
          DateTime? dueAt,
        })>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CenterAssignmentDialog(
        courses: courses,
        initialCourseId: _selectedCourseId ?? courses.first.id,
      ),
    );
    if (result == null) return;
    await repo.createAssignment(
      courseId: result.courseId,
      title: result.title,
      submissionMethod: result.submissionMethod,
      dueAt: result.dueAt,
    );
    _refresh(syncReminders: true);
  }

  Future<void> _showAddExamDialog(
    AcademicRepository repo,
    List<CourseEntry> courses,
  ) async {
    final result = await showDialog<
        ({
          String courseId,
          String title,
          DateTime start,
          DateTime end,
          String? location,
          String? notes,
        })>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CenterExamDialog(
        courses: courses,
        initialCourseId: _selectedCourseId ?? courses.first.id,
      ),
    );
    if (result == null) return;
    await repo.createExam(
      courseId: result.courseId,
      title: result.title,
      start: result.start,
      end: result.end,
      location: result.location,
      notes: result.notes,
    );
    _refresh(syncReminders: true);
  }

  Future<void> _showAddMaterialDialog(
    AcademicRepository repo,
    List<CourseEntry> courses,
  ) async {
    final result = await showDialog<
        ({String courseId, String title, String? content})>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CenterMaterialDialog(
        courses: courses,
        initialCourseId: _selectedCourseId ?? courses.first.id,
      ),
    );
    if (result == null) return;
    await repo.createMaterial(
      courseId: result.courseId,
      title: result.title,
      content: result.content,
    );
    _refresh();
  }

  Future<void> _showAddGradeDialog(
    AcademicRepository repo,
    List<CourseEntry> courses,
  ) async {
    final draft = await showDialog<CourseGradeDraft>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CenterGradeDialog(
        courses: courses,
        initialCourseId: _selectedCourseId ?? courses.first.id,
      ),
    );
    if (draft == null) return;
    await repo.saveGrade(draft);
    _refresh();
  }

  Future<void> _showMaterialDetailDialog(
    GlobalAcademicMaterial material,
    AcademicRepository repo,
  ) async {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final courseColor =
        _adaptiveCourseColor(material.courseColor, theme.brightness);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: courseColor.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      material.courseName,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: courseColor,
                      ),
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: tr('复制内容'),
                    icon: const Icon(Icons.copy_outlined, size: 20),
                    onPressed: () {
                      final text =
                          '${material.title}\n\n${material.content ?? ''}';
                      Clipboard.setData(ClipboardData(text: text));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(tr('已复制资料内容'))),
                      );
                    },
                  ),
                  IconButton(
                    tooltip: tr('删除资料'),
                    icon: const Icon(Icons.delete_outline, size: 20),
                    color: scheme.error,
                    onPressed: () {
                      Navigator.pop(sheetContext);
                      _confirmDelete(
                        title: tr('删除课程资料'),
                        content: tr('确定要删除“{0}”吗？', [material.title]),
                        onConfirm: () async {
                          await repo.deleteMaterial(material.materialId);
                          _refresh();
                        },
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                material.title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              if (material.content != null && material.content!.isNotEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color:
                        scheme.surfaceContainerHighest.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: SelectableText(
                    material.content!,
                    style: const TextStyle(fontSize: 14, height: 1.6),
                  ),
                )
              else
                Text(
                  tr('（无正文内容）'),
                  style: TextStyle(color: scheme.outline),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDelete({
    required String title,
    required String content,
    required Future<void> Function() onConfirm,
  }) async {
    final scheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(content),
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
    );

    if (confirmed == true) {
      await onConfirm();
    }
  }
}

class _CenterAssignmentDialog extends StatefulWidget {
  const _CenterAssignmentDialog({
    required this.courses,
    required this.initialCourseId,
  });

  final List<CourseEntry> courses;
  final String initialCourseId;

  @override
  State<_CenterAssignmentDialog> createState() =>
      _CenterAssignmentDialogState();
}

class _CenterAssignmentDialogState extends State<_CenterAssignmentDialog> {
  late String _selectedCourse;
  final _title = TextEditingController();
  final _method = TextEditingController();
  DateTime? _dueDate;
  TimeOfDay? _dueTime;
  String? _error;

  @override
  void initState() {
    super.initState();
    _selectedCourse = widget.initialCourseId;
  }

  @override
  void dispose() {
    _title.dispose();
    _method.dispose();
    super.dispose();
  }

  void _submit() {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _error = tr('请输入作业名称'));
      return;
    }
    DateTime? dueAt;
    if (_dueDate != null) {
      dueAt = DateTime(
        _dueDate!.year,
        _dueDate!.month,
        _dueDate!.day,
        _dueTime?.hour ?? 23,
        _dueTime?.minute ?? 59,
      );
    }
    final method = _method.text.trim();
    Navigator.pop(context, (
      courseId: _selectedCourse,
      title: title,
      submissionMethod: method.isEmpty ? null : method,
      dueAt: dueAt,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return KeyboardSafeFormDialog(
      title: Text(tr('添加作业')),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _selectedCourse,
            decoration: InputDecoration(labelText: tr('所属课程')),
            items: widget.courses
                .map(
                  (c) => DropdownMenuItem(
                    value: c.id,
                    child: Text(
                      c.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                )
                .toList(),
            onChanged: (val) {
              if (val != null) setState(() => _selectedCourse = val);
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _title,
            autofocus: true,
            decoration: InputDecoration(
              labelText: tr('作业名称 *'),
              hintText: tr('如：第4章课后练习、期中论文'),
              errorText: _error,
            ),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _method,
            decoration: InputDecoration(
              labelText: tr('提交方式（可选）'),
              hintText: tr('如：雨课堂、邮箱、纸质递交'),
            ),
          ),
          const SizedBox(height: 12),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.calendar_today_outlined),
            title: Text(tr('截止日期（可选）')),
            subtitle: Text(
              _dueDate == null
                  ? tr('未设置')
                  : '${_dueDate!.year}-${_dueDate!.month.toString().padLeft(2, '0')}-${_dueDate!.day.toString().padLeft(2, '0')} '
                      '${_dueTime?.format(context) ?? ''}',
            ),
            trailing: _dueDate != null
                ? IconButton(
                    tooltip: tr('清除截止日期'),
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () => setState(() {
                      _dueDate = null;
                      _dueTime = null;
                    }),
                  )
                : null,
            onTap: () async {
              final pickedDate = await showDatePicker(
                context: context,
                firstDate: DateTime(2020),
                lastDate: DateTime(2100),
                initialDate: _dueDate ?? DateTime.now(),
              );
              if (pickedDate != null && context.mounted) {
                final pickedTime = await showTimePicker(
                  context: context,
                  initialTime:
                      _dueTime ?? const TimeOfDay(hour: 23, minute: 59),
                );
                if (!mounted) return;
                setState(() {
                  _dueDate = pickedDate;
                  _dueTime = pickedTime;
                });
              }
            },
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('取消')),
        ),
        FilledButton(onPressed: _submit, child: Text(tr('保存'))),
      ],
    );
  }
}

class _CenterExamDialog extends StatefulWidget {
  const _CenterExamDialog({
    required this.courses,
    required this.initialCourseId,
  });

  final List<CourseEntry> courses;
  final String initialCourseId;

  @override
  State<_CenterExamDialog> createState() => _CenterExamDialogState();
}

class _CenterExamDialogState extends State<_CenterExamDialog> {
  late String _selectedCourse;
  final _title = TextEditingController();
  final _location = TextEditingController();
  final _notes = TextEditingController();
  DateTime _examDate = DateTime.now().add(const Duration(days: 7));
  TimeOfDay _startTime = const TimeOfDay(hour: 9, minute: 0);
  TimeOfDay _endTime = const TimeOfDay(hour: 11, minute: 0);
  String? _error;

  @override
  void initState() {
    super.initState();
    _selectedCourse = widget.initialCourseId;
  }

  @override
  void dispose() {
    _title.dispose();
    _location.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _submit() {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _error = tr('请输入考试名称'));
      return;
    }
    final start = DateTime(
      _examDate.year,
      _examDate.month,
      _examDate.day,
      _startTime.hour,
      _startTime.minute,
    );
    final end = DateTime(
      _examDate.year,
      _examDate.month,
      _examDate.day,
      _endTime.hour,
      _endTime.minute,
    );
    if (!end.isAfter(start)) {
      setState(() => _error = tr('结束时间必须晚于开始时间'));
      return;
    }
    final loc = _location.text.trim();
    final notes = _notes.text.trim();
    Navigator.pop(context, (
      courseId: _selectedCourse,
      title: title,
      start: start,
      end: end,
      location: loc.isEmpty ? null : loc,
      notes: notes.isEmpty ? null : notes,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return KeyboardSafeFormDialog(
      title: Text(tr('添加考试日程')),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _selectedCourse,
            decoration: InputDecoration(labelText: tr('所属课程')),
            items: widget.courses
                .map(
                  (c) => DropdownMenuItem(
                    value: c.id,
                    child: Text(
                      c.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                )
                .toList(),
            onChanged: (val) {
              if (val != null) setState(() => _selectedCourse = val);
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _title,
            autofocus: true,
            decoration: InputDecoration(
              labelText: tr('考试名称 *'),
              hintText: tr('如：期中考试、期末闭卷'),
            ),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
          const SizedBox(height: 12),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event_outlined),
            title: Text(tr('考试日期')),
            subtitle: Text(
              '${_examDate.year}-${_examDate.month.toString().padLeft(2, '0')}-${_examDate.day.toString().padLeft(2, '0')}',
            ),
            onTap: () async {
              final picked = await showDatePicker(
                context: context,
                firstDate: DateTime(2020),
                lastDate: DateTime(2100),
                initialDate: _examDate,
              );
              if (picked != null) setState(() => _examDate = picked);
            },
          ),
          Row(
            children: [
              Expanded(
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('开始时间')),
                  subtitle: Text(_startTime.format(context)),
                  onTap: () async {
                    final val = await showTimePicker(
                      context: context,
                      initialTime: _startTime,
                    );
                    if (val != null) {
                      setState(() {
                        _startTime = val;
                        _error = null;
                      });
                    }
                  },
                ),
              ),
              Expanded(
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('结束时间')),
                  subtitle: Text(_endTime.format(context)),
                  onTap: () async {
                    final val = await showTimePicker(
                      context: context,
                      initialTime: _endTime,
                    );
                    if (val != null) {
                      setState(() {
                        _endTime = val;
                        _error = null;
                      });
                    }
                  },
                ),
              ),
            ],
          ),
          TextField(
            controller: _location,
            decoration: InputDecoration(
              labelText: tr('考场地点（可选）'),
              hintText: tr('如：教三-301、第一阶梯教室'),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _notes,
            decoration: InputDecoration(
              labelText: tr('备注（可选）'),
              hintText: tr('如：携带计算器、闭卷'),
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('取消')),
        ),
        FilledButton(onPressed: _submit, child: Text(tr('保存'))),
      ],
    );
  }
}

class _CenterMaterialDialog extends StatefulWidget {
  const _CenterMaterialDialog({
    required this.courses,
    required this.initialCourseId,
  });

  final List<CourseEntry> courses;
  final String initialCourseId;

  @override
  State<_CenterMaterialDialog> createState() => _CenterMaterialDialogState();
}

class _CenterMaterialDialogState extends State<_CenterMaterialDialog> {
  late String _selectedCourse;
  final _title = TextEditingController();
  final _content = TextEditingController();
  String? _error;

  @override
  void initState() {
    super.initState();
    _selectedCourse = widget.initialCourseId;
  }

  @override
  void dispose() {
    _title.dispose();
    _content.dispose();
    super.dispose();
  }

  void _submit() {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _error = tr('请输入资料标题'));
      return;
    }
    final content = _content.text.trim();
    Navigator.pop(context, (
      courseId: _selectedCourse,
      title: title,
      content: content.isEmpty ? null : content,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return KeyboardSafeFormDialog(
      title: Text(tr('添加课程资料')),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _selectedCourse,
            decoration: InputDecoration(labelText: tr('所属课程')),
            items: widget.courses
                .map(
                  (c) => DropdownMenuItem(
                    value: c.id,
                    child: Text(
                      c.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                )
                .toList(),
            onChanged: (val) {
              if (val != null) setState(() => _selectedCourse = val);
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _title,
            autofocus: true,
            decoration: InputDecoration(
              labelText: tr('资料标题 *'),
              hintText: tr('如：第3章核心公式集、复习参考大纲'),
              errorText: _error,
            ),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _content,
            maxLines: 4,
            decoration: InputDecoration(
              labelText: tr('资料内容或摘录（可选）'),
              hintText: tr('粘贴知识点重点、参考链接或书目...'),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('取消')),
        ),
        FilledButton(onPressed: _submit, child: Text(tr('保存'))),
      ],
    );
  }
}

class _CenterGradeDialog extends StatefulWidget {
  const _CenterGradeDialog({
    required this.courses,
    required this.initialCourseId,
  });

  final List<CourseEntry> courses;
  final String initialCourseId;

  @override
  State<_CenterGradeDialog> createState() => _CenterGradeDialogState();
}

class _CenterGradeDialogState extends State<_CenterGradeDialog> {
  late String _selectedCourse;
  final _title = TextEditingController(text: tr('平时测验'));
  final _score = TextEditingController();
  final _max = TextEditingController(text: '100');
  String? _error;

  @override
  void initState() {
    super.initState();
    _selectedCourse = widget.initialCourseId;
  }

  @override
  void dispose() {
    _title.dispose();
    _score.dispose();
    _max.dispose();
    super.dispose();
  }

  void _submit() {
    final s = double.tryParse(_score.text.trim());
    final m = double.tryParse(_max.text.trim());
    if (s == null || m == null || m <= 0) {
      setState(() => _error = tr('请输入有效的得分与满分'));
      return;
    }
    if (s < 0 || s > m) {
      setState(() => _error = tr('得分必须在 0 和满分之间'));
      return;
    }
    Navigator.pop(
      context,
      CourseGradeDraft(
        courseId: _selectedCourse,
        title: _title.text.trim().isEmpty ? tr('成绩记录') : _title.text.trim(),
        score: s,
        maximum: m,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return KeyboardSafeFormDialog(
      title: Text(tr('录入成绩')),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _selectedCourse,
            decoration: InputDecoration(labelText: tr('所属课程')),
            items: widget.courses
                .map(
                  (c) => DropdownMenuItem(
                    value: c.id,
                    child: Text(
                      c.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                )
                .toList(),
            onChanged: (val) {
              if (val != null) setState(() => _selectedCourse = val);
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _title,
            decoration: InputDecoration(
              labelText: tr('成绩项目名称'),
              hintText: tr('如：期中成绩、作业1、随堂小测'),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _score,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: tr('得分')),
                  onChanged: (_) {
                    if (_error != null) setState(() => _error = null);
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _max,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: tr('满分')),
                  onChanged: (_) {
                    if (_error != null) setState(() => _error = null);
                  },
                ),
              ),
            ],
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('取消')),
        ),
        FilledButton(onPressed: _submit, child: Text(tr('保存'))),
      ],
    );
  }
}
