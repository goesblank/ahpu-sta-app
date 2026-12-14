import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/navigation/app_navigation.dart';
import '../../core/colors.dart';
import '../../core/layout/adaptive_card_grid.dart';
import 'academic_controller.dart';
import 'academic_models.dart';

/// 学习页的「学业概览」卡片：支持在「总绩点」与各学期之间切换查看绩点、
/// 加权均分、修读门数、培养方案学分进度与通过率。
///
/// 未绑定门户 / 从未拉到数据时只显示一行提示，不撑出空表格。
class AcademicSummaryCard extends StatefulWidget {
  const AcademicSummaryCard({super.key, this.controller});

  /// 宿主可注入独立状态，默认使用学习页共享实例。
  final AcademicController? controller;

  @override
  State<AcademicSummaryCard> createState() => _AcademicSummaryCardState();
}

class _AcademicSummaryCardState extends State<AcademicSummaryCard> {
  late final _controller = widget.controller ?? AcademicController.instance;
  bool _cacheLoadRequested = false;
  bool _startRequested = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_startRequested) return;
    if (AppNavigation.isVisibleOf(context)) {
      _startRequested = true;
      _cacheLoadRequested = true;
      unawaited(_controller.ensureStarted());
    } else if (!_cacheLoadRequested) {
      _cacheLoadRequested = true;
      unawaited(_controller.ensureCacheLoaded());
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final c = _controller;
        final summary = c.summary;
        final error = c.error;

        final Widget body;
        if (!c.portalBound) {
          body = _Placeholder(
            text: '请先绑定统一门户',
            action: '去绑定',
            onTap: () => AppNavigation.push(context, '/portal-bind'),
          );
        } else if (summary == null) {
          body = _Placeholder(
            text: c.loading ? '正在获取学业数据…' : (error ?? '暂无数据'),
            action: c.loading ? null : '重试',
            onTap: c.refresh,
            isError: !c.loading && error != null,
          );
        } else {
          body = AcademicSummaryBody(summary: summary);
        }

        return Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 16),
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.school, size: 18, color: palette.accent),
                  const SizedBox(width: 4),
                  Text(
                    '学业概览',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: palette.titleText,
                    ),
                  ),
                  const Spacer(),
                  // 学习页不再显示刷新时间与刷新按钮（作者意见：全部删去）。
                  const SizedBox(height: 32),
                ],
              ),
              Padding(padding: const EdgeInsets.only(right: 8), child: body),
            ],
          ),
        );
      },
    );
  }
}

/// 有数据时的卡片主体，公开仅为方便 widget 测试直接渲染。
@visibleForTesting
class AcademicSummaryBody extends StatefulWidget {
  /// 用一条学业概览数据构造。
  const AcademicSummaryBody({super.key, required this.summary});

  final AcademicSummary summary;

  @override
  State<AcademicSummaryBody> createState() => _AcademicSummaryBodyState();
}

class _AcademicSummaryBodyState extends State<AcademicSummaryBody> {
  /// 为 null 时展示全校期「总绩点」；非空时展示对应学期的绩点与统计。
  String? _selectedTerm;

  @override
  void didUpdateWidget(covariant AcademicSummaryBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_selectedTerm != null &&
        widget.summary.termGpaFor(_selectedTerm) == null) {
      _selectedTerm = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final s = widget.summary;
    final activeTerm = s.termGpaFor(_selectedTerm);
    // 永远是确定值：新生数据全空 / 全 0 时为 0，不能传 null 让进度条无限转圈。
    final progress = s.creditProgressRatio;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (s.termGpas.isNotEmpty) ...[
          const SizedBox(height: 6),
          _TermSelectorBar(
            terms: s.termGpas,
            selectedTerm: activeTerm?.term,
            onSelected: (term) {
              if (_selectedTerm == term) return;
              setState(() => _selectedTerm = term);
            },
          ),
          const SizedBox(height: 12),
        ] else
          const SizedBox(height: 8),
        if (activeTerm == null)
          AdaptiveCardGrid(
            maxColumns: 3,
            minItemWidth: MediaQuery.textScalerOf(context).scale(70),
            children: [
              _Metric(label: '总绩点 (GPA)', value: s.effectiveGpaText),
              _Metric(label: '加权平均分', value: s.weightedAverageScore),
              _Metric(label: '已修门数', value: s.totalCourseCountText),
            ],
          )
        else
          AdaptiveCardGrid(
            maxColumns: 3,
            minItemWidth: MediaQuery.textScalerOf(context).scale(70),
            children: [
              _Metric(label: '学期绩点', value: activeTerm.gpaText),
              _Metric(label: '加权平均分', value: activeTerm.weightedAverageScore),
              _Metric(label: '学期门数', value: activeTerm.courseCountText),
            ],
          ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Text(
              '学分进度',
              style: TextStyle(fontSize: 12, color: palette.labelText),
            ),
            Text(
              '已获 ${_orDash(s.earnedCredits)} / 应修 ${_orDash(s.requiredCredits)}'
              '　${s.creditProgressText}',
              style: TextStyle(fontSize: 12, color: palette.labelText),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 6,
            backgroundColor: palette.rowDivider,
            color: palette.accent,
          ),
        ),
        const SizedBox(height: 14),
        Divider(height: 1, color: palette.rowDivider),
        const SizedBox(height: 10),
        if (activeTerm == null)
          AdaptiveCardGrid(
            maxColumns: 2,
            minItemWidth: MediaQuery.textScalerOf(context).scale(110),
            children: [
              _Stat(label: '算术平均分', value: s.averageScore),
              _Stat(label: '课程通过率', value: s.passRateText),
              _Stat(label: '已计绩点学分', value: s.gradedCredits),
              _Stat(label: '待修学分', value: s.remainingCreditsText),
            ],
          )
        else
          AdaptiveCardGrid(
            maxColumns: 2,
            minItemWidth: MediaQuery.textScalerOf(context).scale(110),
            children: [
              _Stat(label: '算术平均分', value: activeTerm.averageScore),
              _Stat(label: '学期通过率', value: activeTerm.passRateText),
              _Stat(label: '当学期学分', value: activeTerm.credits),
              _Stat(label: '通过 / 未通过', value: activeTerm.passFailText),
            ],
          ),
      ],
    );
  }

  static String _orDash(String v) => v.isEmpty ? '--' : v;
}

/// 横向可滚动的「总绩点 / 各学期」切换胶囊栏。
class _TermSelectorBar extends StatelessWidget {
  const _TermSelectorBar({
    required this.terms,
    required this.selectedTerm,
    required this.onSelected,
  });

  final List<AcademicTermGpa> terms;
  final String? selectedTerm;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _TermChip(
            key: const Key('academic_term_all'),
            label: '总绩点',
            selected: selectedTerm == null,
            onTap: () => onSelected(null),
          ),
          for (final item in terms) ...[
            const SizedBox(width: 6),
            _TermChip(
              key: Key('academic_term_${item.term}'),
              label: item.term,
              selected: selectedTerm == item.term,
              onTap: () => onSelected(item.term),
            ),
          ],
        ],
      ),
    );
  }
}

class _TermChip extends StatelessWidget {
  const _TermChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final bg = selected
        ? palette.accent.withValues(alpha: 0.14)
        : palette.pageBg;
    final fg = selected ? palette.accent : palette.labelText;
    return Semantics(
      selected: selected,
      button: true,
      label: label,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected
                    ? palette.accent.withValues(alpha: 0.45)
                    : palette.divider,
              ),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: fg,
                height: 1.2,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 大号主要指标：数值在上，标签在下。
class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value.isEmpty ? '--' : value,
          style: TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.w700,
            color: palette.titleText,
            height: 1.1,
          ),
        ),
        const SizedBox(height: 2),
        Text(label, style: TextStyle(fontSize: 12, color: palette.labelText)),
      ],
    );
  }
}

/// 次要指标纵向展示，长标签与完整排名不争抢同一行。
class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: palette.labelText)),
        const SizedBox(height: 3),
        Text(
          value.isEmpty ? '--' : value,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: palette.titleText,
          ),
        ),
      ],
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({
    required this.text,
    required this.onTap,
    this.action,
    this.isError = false,
  });

  final String text;
  final String? action;
  final VoidCallback onTap;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 14,
                color: isError
                    ? Theme.of(context).colorScheme.error
                    : palette.hint,
              ),
            ),
          ),
          if (action != null)
            TextButton(
              onPressed: onTap,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(action!),
            ),
        ],
      ),
    );
  }
}

/// 刷新图标按钮，加载中原位换成小转圈，占位尺寸不变。
