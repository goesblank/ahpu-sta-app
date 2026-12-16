import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_snack_bar.dart';
import '../../core/auth/portal_exceptions.dart';
import '../../core/colors.dart';
import '../../core/navigation/app_page.dart';
import '../../core/ui/miuix_dialog.dart';
import '../../core/weather/weather_controller.dart';
import '../../core/weather/weather_models.dart';
import 'second_class_api.dart';
import 'second_class_controller.dart';
import 'second_class_models.dart';
import 'second_class_records_page.dart';
import 'second_class_web_page.dart';

/// 第二课堂活动原生详情页：支持加载完整介绍、一键报名/取消、收藏与网页版兜底。
class SecondClassDetailPage extends StatefulWidget {
  const SecondClassDetailPage({
    super.key,
    required this.activity,
    this.controller,
    this.weatherController,
  });

  final SecondClassActivity activity;
  final SecondClassController? controller;
  final WeatherController? weatherController;

  @override
  State<SecondClassDetailPage> createState() => _SecondClassDetailPageState();
}

class _SecondClassDetailPageState extends State<SecondClassDetailPage> {
  late final SecondClassController _controller =
      widget.controller ?? SecondClassController.instance;
  late final WeatherController _weather =
      widget.weatherController ?? WeatherController.instance;
  late SecondClassActivity _activity = widget.activity;
  bool _loadingDetail = false;
  bool _submitting = false;
  String? _detailError;

  @override
  void initState() {
    super.initState();
    unawaited(_loadDetail());
    unawaited(_weather.ensureStarted());
  }

  Future<void> _loadDetail() async {
    if (_activity.id.isEmpty) return;
    setState(() {
      _loadingDetail = true;
      _detailError = null;
    });
    try {
      final fetched = await _controller.fetchDetail(_activity);
      if (!mounted) return;
      setState(() => _activity = fetched);
    } catch (_) {
      if (mounted) setState(() => _detailError = '未能加载完整简介，已展示基础信息');
    } finally {
      if (mounted) setState(() => _loadingDetail = false);
    }
  }

  Future<void> _handleEnrol() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      final resultText = await _controller.enrolActivity(_activity);
      if (!mounted) return;
      setState(() {
        _activity = _activity.copyWith(
          enrolled: true,
          enrolStatusText: resultText,
          enrolledCount: _activity.enrolledCount == null
              ? null
              : _activity.enrolledCount! + 1,
        );
      });
      _toast(resultText, tone: AppSnackBarTone.success);
    } on PortalException catch (e) {
      if (mounted) _toast(e.message, tone: AppSnackBarTone.error);
    } catch (e) {
      if (mounted) {
        final msg = '$e'.replaceFirst('DiagnosticException: ', '');
        _toast(msg.isEmpty ? '报名失败，请稍后重试' : msg, tone: AppSnackBarTone.error);
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _handleCancelEnrol() async {
    if (_submitting) return;
    final confirmed = await showMiuixConfirmDialog(
      context,
      title: '取消活动报名',
      message: '确认取消「${_activity.name}」的报名吗？取消后名额可能被其他同学占用。',
      confirmLabel: '确认取消',
      cancelLabel: '再想想',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    setState(() => _submitting = true);
    try {
      final msg = await _controller.cancelEnrolActivity(_activity);
      if (!mounted) return;
      setState(() {
        _activity = _activity.copyWith(
          enrolled: false,
          enrolStatusText: '',
          enrolledCount: _activity.enrolledCount == null
              ? null
              : (_activity.enrolledCount! > 0 ? _activity.enrolledCount! - 1 : 0),
        );
      });
      _toast(msg, tone: AppSnackBarTone.success);
    } on PortalException catch (e) {
      if (mounted) _toast(e.message, tone: AppSnackBarTone.error);
    } catch (_) {
      if (mounted) _toast('取消报名失败，请稍后重试', tone: AppSnackBarTone.error);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _handleToggleCollect() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      await _controller.toggleCollectActivity(_activity);
      if (!mounted) return;
      final next = !_activity.collected;
      setState(() => _activity = _activity.copyWith(collected: next));
      _toast(next ? '已收藏活动' : '已取消收藏', tone: AppSnackBarTone.success);
    } catch (_) {
      if (mounted) _toast('收藏状态更新失败，请重试', tone: AppSnackBarTone.error);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _handleToggleTimetable() async {
    if (_submitting) return;
    final added = await _controller.toggleTimetableActivity(_activity);
    if (!mounted) return;
    _toast(
      added
          ? (_activity.isLongTerm
                ? '已加入课表（长跨度活动仅显示在表头圆点，不占正课格）'
                : '已加入课表日程')
          : '已从课表移出',
      tone: AppSnackBarTone.success,
    );
  }

  void _toast(String text, {AppSnackBarTone tone = AppSnackBarTone.info}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(AppSnackBar(tone: tone, content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([_controller, _weather]),
      builder: (context, _) {
        final status = _activity.statusAt();
        final isEnded = status == SecondClassActivityStatus.ended;
        final blockReason = _activity.enrolBlockReason;
        final canToggleTimetable =
            !isEnded &&
            _activity.id.isNotEmpty &&
            _activity.startDateTime != null &&
            _activity.endDateTime != null;
        final inTimetable =
            canToggleTimetable && _controller.isInTimetable(_activity);
        final longLabel = _activity.longTermBadgeLabel;
        final weatherSnap = _weather.current;
        final weatherHint =
            !isEnded &&
                weatherSnap != null &&
                _activity.startDateTime != null &&
                _activity.endDateTime != null
            ? buildActivityWeatherHint(
                weather: weatherSnap,
                start: _activity.startDateTime!,
                end: _activity.endDateTime!,
                now: DateTime.now(),
              )
            : null;
        final capacityText = _activity.maxCount != null && _activity.maxCount! > 0
            ? '${_activity.enrolledCount ?? 0} / ${_activity.maxCount} 人'
            : _activity.enrolledCount != null
            ? '已报名 ${_activity.enrolledCount} 人（不限人数）'
            : null;
        final creditBadge = _activity.creditSummaryBadge;
        final signInLimitText = _activity.signInLimit == null
            ? null
            : (_activity.signInLimit == 0
                  ? '无限制'
                  : '${_activity.signInLimit} 次');
        final webHashRoute = SecondClassApi.activityDetailHashRoute(_activity);

        return Scaffold(
          backgroundColor: palette.pageBg,
          appBar: AppBar(
            title: const Text('活动详情'),
            actions: [
              if (canToggleTimetable)
                IconButton(
                  key: const Key('second_class_detail_timetable_btn'),
                  tooltip: inTimetable ? '移出课表' : '加入课表',
                  onPressed: _submitting ? null : _handleToggleTimetable,
                  icon: Icon(
                    inTimetable
                        ? Icons.event_available_rounded
                        : Icons.event_note_outlined,
                    color: inTimetable ? palette.accent : null,
                  ),
                ),
              IconButton(
                tooltip: _activity.collected ? '取消收藏' : '收藏活动',
                onPressed: _submitting ? null : _handleToggleCollect,
                icon: Icon(
                  _activity.collected
                      ? Icons.bookmark_rounded
                      : Icons.bookmark_border_rounded,
                ),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  AppPageRoute(
                    builder: (_) => SecondClassWebViewPage(
                      postLoginHashRoute: webHashRoute,
                    ),
                  ),
                ),
                child: const Text('网页版'),
              ),
            ],
          ),
          body: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              24 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              if (_loadingDetail) ...[
                const LinearProgressIndicator(minHeight: 2),
                const SizedBox(height: 10),
              ],
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        _TagChip(
                          label: isEnded
                              ? '已结束'
                              : _activity.enrolStatusText.isNotEmpty
                              ? _activity.enrolStatusText
                              : status.label,
                          color: isEnded
                              ? palette.hint
                              : _activity.enrolled
                              ? palette.success
                              : status == SecondClassActivityStatus.enrolling
                              ? palette.accent
                              : palette.warning,
                        ),
                        if (_activity.category.isNotEmpty)
                          _TagChip(
                            label:
                                kSecondClassCategories.contains(
                                  _activity.category,
                                )
                                ? '${_activity.category}育'
                                : _activity.category,
                            color: const Color(0xFFFF6B35),
                          ),
                        if (_activity.levelText.isNotEmpty)
                          _TagChip(
                            label: _activity.levelText,
                            color: palette.accent,
                          ),
                        if (creditBadge.isNotEmpty)
                          _TagChip(
                            label: creditBadge,
                            color: palette.success,
                          ),
                        if (longLabel != null)
                          _TagChip(label: longLabel, color: palette.hint),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _activity.name,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: palette.titleText,
                        height: 1.35,
                      ),
                    ),
                    if (_activity.organizer.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        '主办单位：${_activity.organizer}',
                        style: TextStyle(
                          fontSize: 13,
                          color: palette.labelText,
                        ),
                      ),
                    ],
                    if (_detailError != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        _detailError!,
                        style: TextStyle(fontSize: 12, color: palette.hint),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '活动信息',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: palette.titleText,
                      ),
                    ),
                    const SizedBox(height: 10),
                    _InfoLine(
                      icon: Icons.schedule_rounded,
                      label: '活动时间',
                      value: _formatRange(
                        _activity.startTime,
                        _activity.endTime,
                      ),
                    ),
                    if (weatherHint != null)
                      Padding(
                        key: const Key('second_class_detail_weather_hint'),
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: palette.accent.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.umbrella_outlined,
                                size: 15,
                                color: palette.accent,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  weatherHint,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: palette.titleText,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (_activity.enrolStartTime.isNotEmpty ||
                        _activity.enrolEndTime.isNotEmpty)
                      _InfoLine(
                        icon: Icons.how_to_reg_outlined,
                        label: '报名时间',
                        value: _formatRange(
                          _activity.enrolStartTime,
                          _activity.enrolEndTime,
                        ),
                      ),
                    if (_activity.location.isNotEmpty)
                      _InfoLine(
                        icon: Icons.location_on_outlined,
                        label: '活动地点',
                        value: _activity.location,
                      ),
                    if (_activity.activityForm.isNotEmpty)
                      _InfoLine(
                        icon: Icons.category_outlined,
                        label: '课程形式',
                        value: _activity.activityForm,
                      ),
                    if (_activity.courseTypeText.isNotEmpty)
                      _InfoLine(
                        icon: Icons.label_outline_rounded,
                        label: '课程类型',
                        value: _activity.courseTypeText,
                      ),
                    if (_activity.topicLabel.isNotEmpty)
                      _InfoLine(
                        icon: Icons.sell_outlined,
                        label: '分类',
                        value: _activity.topicLabel,
                      ),
                    if (_activity.campus.isNotEmpty)
                      _InfoLine(
                        icon: Icons.location_city_outlined,
                        label: '校区',
                        value: _activity.campus,
                      ),
                    if (capacityText != null)
                      _InfoLine(
                        icon: Icons.people_outline_rounded,
                        label: '报名情况',
                        value: capacityText,
                      ),
                    if (signInLimitText != null)
                      _InfoLine(
                        icon: Icons.fact_check_outlined,
                        label: '签到次数',
                        value: signInLimitText,
                      ),
                    if (_activity.signInMode.isNotEmpty)
                      _InfoLine(
                        icon: Icons.qr_code_scanner_rounded,
                        label: '签到方式',
                        value: _activity.signInMode,
                      ),
                    if (_activity.requiredPoints.isNotEmpty)
                      _InfoLine(
                        icon: Icons.stars_outlined,
                        label: '所需积分',
                        value: _activity.requiredPoints,
                      ),
                    if (_activity.audience.isNotEmpty)
                      _InfoLine(
                        icon: Icons.groups_outlined,
                        label: '面向组织',
                        value: _activity.audience,
                      ),
                    if (_activity.advisors.isNotEmpty)
                      _InfoLine(
                        icon: Icons.school_outlined,
                        label: '指导老师',
                        value: _activity.advisors.join('、'),
                      ),
                    if (_activity.initiators.isNotEmpty)
                      _InfoLine(
                        icon: Icons.badge_outlined,
                        label: '发起人',
                        value: _activity.initiators.join('、'),
                      ),
                    if (_activity.contact.isNotEmpty)
                      _InfoLine(
                        icon: Icons.person_outline_rounded,
                        label: '负责人',
                        value: _activity.contact,
                      ),
                    if (_activity.contactPhone.isNotEmpty)
                      _InfoLine(
                        icon: Icons.phone_outlined,
                        label: '联系电话',
                        value: _activity.contactPhone,
                      ),
                  ],
                ),
              ),
              if (_activity.creditTiers.isNotEmpty) ...[
                const SizedBox(height: 12),
                _CreditTiersCard(tiers: _activity.creditTiers),
              ],
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '活动简介',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: palette.titleText,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SelectableText(
                      _activity.description.isNotEmpty
                          ? _activity.description
                          : '暂无详细文字简介，可点击右上角「网页版」查看完整图文或签到入口。',
                      style: TextStyle(
                        fontSize: 13,
                        color: palette.labelText,
                        height: 1.55,
                      ),
                    ),
                    if (_activity.expectedOutcome.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Divider(height: 1, color: palette.rowDivider),
                      const SizedBox(height: 12),
                      Text(
                        '预计成果',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: palette.titleText,
                        ),
                      ),
                      const SizedBox(height: 6),
                      SelectableText(
                        _activity.expectedOutcome,
                        style: TextStyle(
                          fontSize: 13,
                          color: palette.labelText,
                          height: 1.55,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (_activity.id.isNotEmpty) ...[
                const SizedBox(height: 12),
                Material(
                  key: const Key('second_class_records_card'),
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(14),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                        child: Text(
                          '课程记录',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: palette.titleText,
                          ),
                        ),
                      ),
                      _NavActionRow(
                        rowKey: const Key('second_class_detail_enrol_records'),
                        icon: Icons.how_to_reg_outlined,
                        title: '报名记录',
                        onTap: () => Navigator.of(context).push<void>(
                          AppPageRoute(
                            builder: (_) => SecondClassEnrolRecordsPage(
                              activity: _activity,
                              controller: _controller,
                            ),
                          ),
                        ),
                      ),
                      Divider(height: 1, indent: 16, color: palette.rowDivider),
                      _NavActionRow(
                        rowKey: const Key('second_class_detail_signin_records'),
                        icon: Icons.fact_check_outlined,
                        title: '签到记录',
                        onTap: () => Navigator.of(context).push<void>(
                          AppPageRoute(
                            builder: (_) => SecondClassSignInRecordsPage(
                              activity: _activity,
                              controller: _controller,
                            ),
                          ),
                        ),
                      ),
                      if (_activity.showGradePublicity) ...[
                        Divider(
                          height: 1,
                          indent: 16,
                          color: palette.rowDivider,
                        ),
                        _NavActionRow(
                          rowKey: const Key(
                            'second_class_detail_grade_publicity',
                          ),
                          icon: Icons.workspace_premium_outlined,
                          title: '成绩公示',
                          onTap: () => Navigator.of(context).push<void>(
                            AppPageRoute(
                              builder: (_) => SecondClassGradePublicityPage(
                                activity: _activity,
                                controller: _controller,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Material(
                  key: const Key('second_class_evaluation_card'),
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(14),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                        child: Text(
                          '课程评价',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: palette.titleText,
                          ),
                        ),
                      ),
                      _NavActionRow(
                        rowKey: const Key('second_class_detail_evaluation'),
                        icon: Icons.star_outline_rounded,
                        title: '评价星级',
                        trailingText: _activity.starRating > 0
                            ? '${formatSecondClassHours(_activity.starRating)} / 10'
                            : '查看 / 评价',
                        onTap: () => Navigator.of(context).push<void>(
                          AppPageRoute(
                            builder: (_) => SecondClassEvaluationPage(
                              activity: _activity,
                              controller: _controller,
                            ),
                          ),
                        ),
                      ),
                      if (_activity.starRating > 0)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                          child: _StarRatingBar(rating: _activity.starRating),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
          bottomNavigationBar: SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              decoration: BoxDecoration(
                color: palette.surface,
                border: Border(top: BorderSide(color: palette.rowDivider)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _activity.enrolled
                        ? OutlinedButton.icon(
                            key: const Key('second_class_cancel_enrol_btn'),
                            onPressed: _submitting || isEnded
                                ? null
                                : _handleCancelEnrol,
                            icon: const Icon(Icons.close_rounded, size: 18),
                            label: Text(
                              _submitting
                                  ? '处理中…'
                                  : isEnded
                                  ? '活动已结束'
                                  : _activity.enrolStatusText.isNotEmpty
                                  ? '取消报名（${_activity.enrolStatusText}）'
                                  : '取消报名',
                            ),
                          )
                        : _activity.requiresMaterial
                        ? FilledButton.icon(
                            key: const Key('second_class_enrol_material_btn'),
                            onPressed: () => Navigator.of(context).push<void>(
                              AppPageRoute(
                                builder: (_) => SecondClassWebViewPage(
                                  postLoginHashRoute: webHashRoute,
                                ),
                              ),
                            ),
                            icon: const Icon(
                              Icons.upload_file_outlined,
                              size: 18,
                            ),
                            label: const Text('需提交报名材料 · 去网页版报名'),
                          )
                        : FilledButton.icon(
                            key: const Key('second_class_enrol_btn'),
                            onPressed:
                                _submitting || isEnded || blockReason.isNotEmpty
                                ? null
                                : _handleEnrol,
                            icon: Icon(
                              blockReason.isNotEmpty
                                  ? Icons.block_rounded
                                  : Icons.check_circle_outline,
                              size: 18,
                            ),
                            label: Text(
                              _submitting
                                  ? '提交中…'
                                  : isEnded
                                  ? '活动已结束'
                                  : blockReason.isNotEmpty
                                  ? blockReason
                                  : '立即报名',
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  static String _formatRange(String start, String end) {
    if (start.isEmpty && end.isEmpty) return '待定';
    return '${start.isEmpty ? "待定" : start} ～ ${end.isEmpty ? "待定" : end}';
  }
}

class _TagChip extends StatelessWidget {
  const _TagChip({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: palette.hint),
          const SizedBox(width: 8),
          SizedBox(
            width: 64,
            child: Text(
              label,
              style: TextStyle(fontSize: 12, color: palette.hint),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: TextStyle(
                fontSize: 13,
                color: palette.titleText,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 多重学时认定信息表（认定等次 / 基础学时 / 发展学时）。
class _CreditTiersCard extends StatelessWidget {
  const _CreditTiersCard({required this.tiers});

  final List<SecondClassCreditTier> tiers;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Material(
      key: const Key('second_class_credit_tiers_card'),
      color: palette.surface,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  '认定信息',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: palette.titleText,
                  ),
                ),
                const Spacer(),
                Text(
                  '共 ${tiers.length} 档',
                  style: TextStyle(fontSize: 11, color: palette.hint),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              decoration: BoxDecoration(
                border: Border.all(color: palette.rowDivider),
                borderRadius: BorderRadius.circular(10),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  Container(
                    color: palette.pageBg.withValues(alpha: 0.7),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 4,
                          child: Text(
                            '认定等次',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: palette.hint,
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 3,
                          child: Text(
                            '基础学时',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: palette.hint,
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 3,
                          child: Text(
                            '发展学时',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: palette.hint,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  for (final tier in tiers) ...[
                    Divider(height: 1, color: palette.rowDivider),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 9,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            flex: 4,
                            child: Text(
                              tier.label.isEmpty ? '默认认定' : tier.label,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: palette.titleText,
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 3,
                            child: Text(
                              formatSecondClassHours(tier.baseHours),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: tier.baseHours > 0
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                                color: tier.baseHours > 0
                                    ? palette.titleText
                                    : palette.hint,
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 3,
                            child: Text(
                              formatSecondClassHours(tier.developmentHours),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: tier.developmentHours > 0
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                                color: tier.developmentHours > 0
                                    ? palette.accent
                                    : palette.hint,
                              ),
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
        ),
      ),
    );
  }
}

class _NavActionRow extends StatelessWidget {
  const _NavActionRow({
    required this.rowKey,
    required this.icon,
    required this.title,
    required this.onTap,
    this.trailingText = '',
  });

  final Key rowKey;
  final IconData icon;
  final String title;
  final VoidCallback onTap;
  final String trailingText;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return InkWell(
      key: rowKey,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(
          children: [
            Icon(icon, size: 18, color: palette.hint),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: TextStyle(fontSize: 14, color: palette.titleText),
              ),
            ),
            if (trailingText.isNotEmpty) ...[
              Text(
                trailingText,
                style: TextStyle(fontSize: 12, color: palette.hint),
              ),
              const SizedBox(width: 4),
            ],
            Icon(Icons.chevron_right_rounded, size: 18, color: palette.hint),
          ],
        ),
      ),
    );
  }
}

class _StarRatingBar extends StatelessWidget {
  const _StarRatingBar({required this.rating});

  final double rating;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final clamped = rating.clamp(0.0, 10.0);
    return Wrap(
      spacing: 2,
      runSpacing: 2,
      children: [
        for (var i = 1; i <= 10; i++)
          Icon(
            clamped >= i
                ? Icons.star_rounded
                : clamped >= i - 0.5
                ? Icons.star_half_rounded
                : Icons.star_border_rounded,
            size: 18,
            color: clamped >= i - 0.5
                ? const Color(0xFFFF5252)
                : palette.hint.withValues(alpha: 0.45),
          ),
      ],
    );
  }
}
