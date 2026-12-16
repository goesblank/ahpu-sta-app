import 'package:flutter/material.dart';

import '../../core/colors.dart';
import '../../core/pull_to_refresh.dart';
import 'second_class_controller.dart';
import 'second_class_models.dart';

/// 第二课堂「学期 / 学年与毕业预警详情」页面：
///
/// 完整展示《2023 实施办法》第十一条学年预警（大一 64 / 大二 48 / 大三 32）与本学期进度、
/// 第十条综测挂钩提示、历学年回溯、官方 `/userService/getStuYjsh` 预警记录，
/// 以及五育与 80 基础学时毕业总进度，支持点击缺口模块直接返回活动广场找活动。
class SecondClassWarningDetailPage extends StatelessWidget {
  const SecondClassWarningDetailPage({
    super.key,
    required this.controller,
    required this.onEditTarget,
    required this.onTapGapCategory,
  });

  final SecondClassController controller;
  final VoidCallback onEditTarget;
  final void Function(String category) onTapGapCategory;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final report = controller.graduationReport;
        final termWarning = report?.termWarning;
        final serverWarnings =
            report?.serverWarnings ?? controller.serverWarnings;

        return Scaffold(
          backgroundColor: palette.pageBg,
          appBar: AppBar(
            title: const Text('学期与毕业预警'),
            actions: [
              TextButton(
                key: const Key('second_class_warning_detail_edit_btn'),
                onPressed: onEditTarget,
                child: const Text('设置标准'),
              ),
            ],
          ),
          body: PullToRefresh(
            onRefresh: () => controller.refresh(userInitiated: true),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                16,
                12,
                16,
                24 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                if (report == null)
                  _Card(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 28),
                      child: Center(
                        child: Text(
                          '暂无学分快照，下拉刷新后即可生成学期与毕业预警报告',
                          style: TextStyle(fontSize: 13, color: palette.hint),
                        ),
                      ),
                    ),
                  )
                else ...[
                  if (termWarning != null) ...[
                    _TermWarningCard(termWarning: termWarning),
                    const SizedBox(height: 12),
                    _YearlyHistoryCard(history: termWarning.yearlyHistory),
                    const SizedBox(height: 12),
                  ],
                  _GraduationSummaryCard(
                    report: report,
                    onTapGapCategory: (cat) {
                      Navigator.of(context).pop();
                      onTapGapCategory(cat);
                    },
                  ),
                  const SizedBox(height: 12),
                  _ServerWarningsSection(warnings: serverWarnings),
                  const SizedBox(height: 12),
                  _PolicyReferenceCard(target: controller.graduationTarget),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _TermWarningCard extends StatelessWidget {
  const _TermWarningCard({required this.termWarning});
  final SecondClassTermWarning termWarning;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final tone = _toneFor(termWarning.level, palette);
    final pct = (termWarning.yearProgress * 100).round();

    return _Card(
      key: const Key('second_class_term_warning_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.event_note_rounded, size: 18, color: tone),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '本学年 / 学期预警（${termWarning.semesterLabel}）',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: palette.titleText,
                  ),
                ),
              ),
              _LevelBadge(level: termWarning.level, tone: tone),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${termWarning.academicYear} 学年：已修 ${formatSecondClassHours(termWarning.yearEarnedHours)} / ${formatSecondClassHours(termWarning.yearTargetHours)} 学时（$pct%）',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: palette.titleText,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: termWarning.yearProgress,
              minHeight: 7,
              color: tone,
              backgroundColor: palette.rowDivider,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '当前学期（${termWarning.semesterTerm}）：已修 ${formatSecondClassHours(termWarning.semesterEarnedHours)} 学时'
            '${termWarning.semesterTargetHours > 0 ? ' · 本学期参考 ${formatSecondClassHours(termWarning.semesterTargetHours)} 学时' : ''}',
            style: TextStyle(fontSize: 12, color: palette.labelText),
          ),
          const SizedBox(height: 6),
          Text(
            termWarning.headline,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: tone,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            termWarning.detail,
            style: TextStyle(
              fontSize: 12,
              color: palette.labelText,
              height: 1.45,
            ),
          ),
          if (termWarning.affectsComprehensiveEval) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: palette.warning.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.gpp_maybe_outlined,
                    size: 16,
                    color: palette.warning,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '第十条提醒：每年 9 月汇总上一学年学时，若受到学年预警，当学年综测第二课堂基础分与发展分均以 0 分计入。',
                      style: TextStyle(
                        fontSize: 11,
                        color: palette.titleText,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _YearlyHistoryCard extends StatelessWidget {
  const _YearlyHistoryCard({required this.history});
  final List<SecondClassAcademicYearStatus> history;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '逐学年 / 学期学时回溯',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: palette.titleText,
            ),
          ),
          const SizedBox(height: 10),
          for (final row in history.reversed) ...[
            Container(
              key: Key('second_class_year_row_${row.gradeNumber}'),
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: palette.pageBg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${row.gradeLabel} · ${row.academicYear}${row.isCurrentYear ? '（当前）' : ''}',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: palette.titleText,
                          ),
                        ),
                      ),
                      Text(
                        row.isSatisfied
                            ? '已达标'
                            : row.isWarned
                            ? '未达标（差 ${formatSecondClassHours(row.missingHours)}）'
                            : '进行中（差 ${formatSecondClassHours(row.missingHours)}）',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: row.isSatisfied
                              ? palette.success
                              : row.isWarned
                              ? palette.danger
                              : palette.warning,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '学年合计 ${formatSecondClassHours(row.earnedHours)} / ${formatSecondClassHours(row.requiredHours)} 学时'
                    '（秋季 ${formatSecondClassHours(row.fallHours)} · 春季 ${formatSecondClassHours(row.springHours)}）',
                    style: TextStyle(fontSize: 12, color: palette.labelText),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _GraduationSummaryCard extends StatelessWidget {
  const _GraduationSummaryCard({
    required this.report,
    required this.onTapGapCategory,
  });

  final SecondClassGraduationReport report;
  final void Function(String category) onTapGapCategory;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final tone = _toneFor(report.level, palette);
    final basePct = report.targetBaseHours <= 0
        ? 1.0
        : (report.earnedBaseHours / report.targetBaseHours).clamp(0.0, 1.0);

    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.school_outlined, size: 18, color: tone),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '毕业总进度（预测：${report.gradeRatingLabel}）',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: palette.titleText,
                  ),
                ),
              ),
              _LevelBadge(level: report.level, tone: tone),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '累计总学时：${formatSecondClassHours(report.earnedTotalHours)} / ${formatSecondClassHours(report.targetTotalHours)} 学时（${(report.progress * 100).round()}%）',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: palette.titleText,
            ),
          ),
          const SizedBox(height: 5),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: report.progress,
              minHeight: 6,
              color: tone,
              backgroundColor: palette.rowDivider,
            ),
          ),
          if (report.targetBaseHours > 0) ...[
            const SizedBox(height: 10),
            Text(
              '基础学时（第八条）：${formatSecondClassHours(report.earnedBaseHours)} / ${formatSecondClassHours(report.targetBaseHours)} 学时'
              '${report.baseMissingHours > 0 ? '（还差 ${formatSecondClassHours(report.baseMissingHours)}）' : '（已达标）'}',
              style: TextStyle(fontSize: 12, color: palette.labelText),
            ),
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: basePct,
                minHeight: 5,
                color: report.baseMissingHours <= 0
                    ? palette.success
                    : palette.accent,
                backgroundColor: palette.rowDivider,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            report.headline,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: tone,
            ),
          ),
          if (report.detail.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              report.detail,
              style: TextStyle(
                fontSize: 12,
                color: palette.labelText,
                height: 1.4,
              ),
            ),
          ],
          if (report.categoryDeficits.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final gap in report.categoryDeficits)
                  GestureDetector(
                    key: Key('second_class_warning_gap_${gap.category}'),
                    onTap: () => onTapGapCategory(gap.category),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: tone.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '${gap.category}育差 ${formatSecondClassHours(gap.missingHours)} 学时 · 找活动 ›',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: tone,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ServerWarningsSection extends StatelessWidget {
  const _ServerWarningsSection({required this.warnings});
  final List<SecondClassServerWarning> warnings;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return _Card(
      key: const Key('second_class_server_warnings_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '官方系统预警记录',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: palette.titleText,
            ),
          ),
          const SizedBox(height: 8),
          if (warnings.isEmpty)
            Text(
              '学校第二课堂系统暂未下发官方预警记录（学院通常于每年 9 月集中统计并发布）。',
              style: TextStyle(
                fontSize: 12,
                color: palette.hint,
                height: 1.45,
              ),
            )
          else
            for (final w in warnings) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: palette.pageBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            w.title,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: palette.titleText,
                            ),
                          ),
                        ),
                        Text(
                          w.hasUnmet ? '存在缺口' : '已达标',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: w.hasUnmet
                                ? palette.warning
                                : palette.success,
                          ),
                        ),
                      ],
                    ),
                    if (w.remark.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        w.remark,
                        style: TextStyle(fontSize: 11, color: palette.hint),
                      ),
                    ],
                    if (w.dimensions.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      for (final dim in w.dimensions)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(
                            '${dim.category}：总 ${formatSecondClassHours(dim.totalActual)}'
                            '${dim.totalStd > 0 ? '/${formatSecondClassHours(dim.totalStd)}' : ''}'
                            ' · 基础 ${formatSecondClassHours(dim.baseActual)}'
                            '${dim.baseStd > 0 ? '/${formatSecondClassHours(dim.baseStd)}' : ''}'
                            ' · 发展 ${formatSecondClassHours(dim.devActual)}'
                            '${dim.devStd > 0 ? '/${formatSecondClassHours(dim.devStd)}' : ''}',
                            style: TextStyle(
                              fontSize: 11,
                              color: dim.isCompleted
                                  ? palette.labelText
                                  : palette.danger,
                            ),
                          ),
                        ),
                    ] else if (w.items.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      for (final it in w.items)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  it.category.isEmpty ? '在校最低要求' : it.category,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: palette.labelText,
                                  ),
                                ),
                              ),
                              Text(
                                '已修 ${formatSecondClassHours(it.earnedHours)} / ${formatSecondClassHours(it.requiredHours)} 学时',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: it.missingHours > 0
                                      ? palette.danger
                                      : palette.success,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ],
        ],
      ),
    );
  }
}

class _PolicyReferenceCard extends StatelessWidget {
  const _PolicyReferenceCard({required this.target});
  final SecondClassGraduationTarget target;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '预警机制参考（2023 级起实施办法）',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: palette.titleText,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '• 第十一条：一年级不足 ${formatSecondClassHours(target.minHoursForGrade(1))} 学时、'
            '二年级不足 ${formatSecondClassHours(target.minHoursForGrade(2))} 学时、'
            '三年级不足 ${formatSecondClassHours(target.minHoursForGrade(3))} 学时进行学年预警，每年 9 月学院汇总公布。\n'
            '• 第五条：本科修满 ${formatSecondClassHours(target.totalHours)} 学时（4 学分），'
            '默认五育下限德 ${formatSecondClassHours(target.minHoursFor('德'))} / '
            '智 ${formatSecondClassHours(target.minHoursFor('智'))} / '
            '体 ${formatSecondClassHours(target.minHoursFor('体'))} / '
            '美 ${formatSecondClassHours(target.minHoursFor('美'))} / '
            '劳 ${formatSecondClassHours(target.minHoursFor('劳'))}。\n'
            '• 第八条：原则上在校期间应获得至少 ${formatSecondClassHours(target.minBaseHours)} 个基础学时（活动学时）。',
            style: TextStyle(
              fontSize: 11,
              color: palette.hint,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: child,
    );
  }
}

class _LevelBadge extends StatelessWidget {
  const _LevelBadge({required this.level, required this.tone});
  final SecondClassWarningLevel level;
  final Color tone;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        level.label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: tone,
        ),
      ),
    );
  }
}

Color _toneFor(SecondClassWarningLevel level, AppPalette palette) =>
    switch (level) {
      SecondClassWarningLevel.qualified => palette.success,
      SecondClassWarningLevel.onTrack => palette.accent,
      SecondClassWarningLevel.attention => palette.warning,
      SecondClassWarningLevel.urgent => palette.danger,
    };
