import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_snack_bar.dart';
import '../../core/auth/portal_exceptions.dart';
import '../../core/colors.dart';
import '../../core/navigation/app_page.dart';
import '../../core/ui/miuix_dialog.dart';
import '../../core/weather/weather_controller.dart';
import '../../core/weather/weather_models.dart';
import 'second_class_controller.dart';
import 'second_class_models.dart';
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
                  AppPageRoute(builder: (_) => const SecondClassWebViewPage()),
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
                        if (_activity.creditsText.isNotEmpty)
                          _TagChip(
                            label: '${_activity.creditsText} 学时',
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
                    if (capacityText != null)
                      _InfoLine(
                        icon: Icons.people_outline_rounded,
                        label: '报名情况',
                        value: capacityText,
                      ),
                    if (_activity.signInMode.isNotEmpty)
                      _InfoLine(
                        icon: Icons.qr_code_scanner_rounded,
                        label: '签到方式',
                        value: _activity.signInMode,
                      ),
                    if (_activity.audience.isNotEmpty)
                      _InfoLine(
                        icon: Icons.groups_outlined,
                        label: '面向对象',
                        value: _activity.audience,
                      ),
                    if (_activity.contact.isNotEmpty)
                      _InfoLine(
                        icon: Icons.person_outline_rounded,
                        label: '负责人',
                        value: _activity.contact,
                      ),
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
                  ],
                ),
              ),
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
                                builder: (_) => const SecondClassWebViewPage(),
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
