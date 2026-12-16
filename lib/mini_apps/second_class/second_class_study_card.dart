import 'package:flutter/material.dart';

import '../../core/colors.dart';
import '../../core/layout/adaptive_card_grid.dart';
import '../../core/navigation/app_navigation.dart';
import 'second_class_controller.dart';
import 'second_class_models.dart';

/// 学习页常驻「第二课堂学分」概览卡片：展示总学时、五育分项与近期已报名活动。
class SecondClassStudyCard extends StatefulWidget {
  const SecondClassStudyCard({super.key, this.controller});

  final SecondClassController? controller;

  @override
  State<SecondClassStudyCard> createState() => _SecondClassStudyCardState();
}

class _SecondClassStudyCardState extends State<SecondClassStudyCard> {
  late final SecondClassController _controller =
      widget.controller ?? SecondClassController.instance;
  bool _refreshed = false;

  @override
  void initState() {
    super.initState();
    _controller.ensureStarted();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_refreshed && AppNavigation.isVisibleOf(context)) {
      _refreshed = true;
      _controller.ensureStarted().then((_) {
        if (mounted && _controller.portalBound && _controller.overview == null) {
          _controller.refresh(userInitiated: false, trigger: 'study_card');
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final c = _controller;
        final credits = c.credits;
        final report = c.graduationReport;
        final termWarning = report?.termWarning;
        final effectiveLevel = report?.effectiveLevel;
        final upcoming = c.upcomingCalendarEntries;
        final nextEvent = upcoming.isEmpty ? null : upcoming.first;
        final warningColor = effectiveLevel == null
            ? palette.hint
            : switch (effectiveLevel) {
                SecondClassWarningLevel.qualified => palette.success,
                SecondClassWarningLevel.onTrack => palette.accent,
                SecondClassWarningLevel.attention => palette.warning,
                SecondClassWarningLevel.urgent => palette.danger,
              };
        final warningSummary = () {
          if (report == null) return '';
          if (termWarning != null &&
              termWarning.level.index >= report.level.index &&
              termWarning.level != SecondClassWarningLevel.qualified) {
            return '${termWarning.semesterLabel}：${termWarning.detail}';
          }
          return report.detail.isNotEmpty ? report.detail : report.headline;
        }();
        return Material(
          color: palette.surface,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => AppNavigation.push(
              context,
              c.portalBound ? '/apps/second-class' : '/portal-bind',
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.school_outlined,
                        size: 18,
                        color: Color(0xFFFF6B35),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '第二课堂学分',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: palette.titleText,
                          ),
                        ),
                      ),
                      if (report != null && effectiveLevel != null) ...[
                        Container(
                          key: const Key('second_class_study_warning_badge'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: warningColor.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            effectiveLevel.label,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: warningColor,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                      ],
                      if (c.loading)
                        const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      else
                        Icon(Icons.chevron_right, color: palette.chevron),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (!c.portalBound)
                    Text(
                      '绑定统一门户后可查看五育学分、浏览并报名第二课堂活动。',
                      style: TextStyle(fontSize: 13, color: palette.hint),
                    )
                  else if (credits == null)
                    Text(
                      c.error ?? '点击进入第二课堂，查看五育学分与活动广场',
                      style: TextStyle(fontSize: 13, color: palette.hint),
                    )
                  else ...[
                    AdaptiveCardGrid(
                      maxColumns: 3,
                      minItemWidth: MediaQuery.textScalerOf(context).scale(72),
                      children: [
                        _Metric(
                          value: formatSecondClassHours(credits.totalHours),
                          label: '累计学时',
                        ),
                        _Metric(
                          value: '${credits.items.length}',
                          label: '已获记录',
                        ),
                        _Metric(
                          value: credits.qualityScoreTotal > 0
                              ? formatSecondClassHours(
                                  credits.qualityScoreTotal,
                                )
                              : '${c.myActivities.length}',
                          label: credits.qualityScoreTotal > 0 ? '素质学分' : '我的活动',
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final cat in kSecondClassCategories)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: palette.pageBg,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '$cat ${formatSecondClassHours(credits.categoryHours[cat] ?? 0)}',
                              style: TextStyle(
                                fontSize: 11,
                                color: palette.labelText,
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (report != null &&
                        effectiveLevel != null &&
                        effectiveLevel != SecondClassWarningLevel.qualified &&
                        warningSummary.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        key: const Key('second_class_study_warning_summary'),
                        warningSummary,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: warningColor,
                          height: 1.35,
                        ),
                      ),
                    ],
                    if (nextEvent != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        '近期活动：${nextEvent.title}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: palette.titleText,
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.value, required this.label});
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w700,
            color: palette.titleText,
            height: 1.1,
          ),
        ),
        const SizedBox(height: 3),
        Text(label, style: TextStyle(fontSize: 11, color: palette.labelText)),
      ],
    );
  }
}
