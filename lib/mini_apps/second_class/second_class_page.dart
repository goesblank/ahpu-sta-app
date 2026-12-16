import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_snack_bar.dart';
import '../../core/colors.dart';
import '../../core/layout/adaptive_card_grid.dart';
import '../../core/navigation/app_navigation.dart';
import '../../core/navigation/app_page.dart';
import '../../core/pull_to_refresh.dart';
import '../../core/time_format.dart';
import 'second_class_approval_page.dart';
import 'second_class_controller.dart';
import 'second_class_detail_page.dart';
import 'second_class_models.dart';
import 'second_class_notice_page.dart';
import 'second_class_transcript_page.dart';
import 'second_class_warning_page.dart';
import 'second_class_web_page.dart';

/// 安徽工程大学第二课堂（`2ndc`）原生主页。
///
/// 分为三个标签页：学分总览（五育分项 + 学期明细 + 公告）、活动广场（搜索 + 筛选 + 分页）
/// 与我的活动（同步课表日程）；顶栏保留「网页版」一键兜底入口。
class SecondClassPage extends StatefulWidget {
  const SecondClassPage({super.key, this.controller});

  final SecondClassController? controller;

  @override
  State<SecondClassPage> createState() => _SecondClassPageState();
}

class _SecondClassPageState extends State<SecondClassPage>
    with SingleTickerProviderStateMixin {
  late final SecondClassController _controller =
      widget.controller ?? SecondClassController.instance;
  late final TabController _tabs = TabController(length: 3, vsync: this);
  final _searchInput = TextEditingController();

  String? _selectedTerm;
  String? _selectedCategory;
  String? _squareCategoryFilter;
  bool _hideEndedSquare = false;
  bool _noticesExpanded = false;
  SecondClassActivityStatus? _myFilter;

  @override
  void initState() {
    super.initState();
    unawaited(_boot());
  }

  Future<void> _boot() async {
    await _controller.ensureStarted();
    if (!mounted) return;
    if (_controller.portalBound && _controller.overview == null) {
      await _controller.refresh(userInitiated: false, trigger: 'page_open');
    } else if (_controller.portalBound) {
      await _controller.ensureSquareLoaded();
    }
  }

  @override
  void dispose() {
    _tabs.dispose();
    _searchInput.dispose();
    super.dispose();
  }

  void _openWebFallback() {
    Navigator.of(context).push<void>(
      AppPageRoute(builder: (_) => const SecondClassWebViewPage()),
    );
  }

  void _openDetail(SecondClassActivity activity) {
    Navigator.of(context).push<void>(
      AppPageRoute(
        builder: (_) => SecondClassDetailPage(
          activity: activity,
          controller: _controller,
        ),
      ),
    );
  }

  Future<void> _toggleTimetableForActivity(SecondClassActivity activity) async {
    final added = await _controller.toggleTimetableActivity(activity);
    if (!mounted) return;
    final message = added
        ? (activity.isLongTerm
              ? '已加入课表（长跨度活动仅显示在表头圆点，不占正课格）'
              : '已加入课表日程')
        : '已从课表移出';
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        AppSnackBar(
          tone: AppSnackBarTone.success,
          content: Text(message),
        ),
      );
  }

  void _showOrgsSheet(BuildContext context, List<SecondClassOrg> orgs) {
    final palette = AppPalette.of(context);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: palette.pageBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.65,
          ),
          child: Column(
            key: const Key('second_class_orgs_sheet'),
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: palette.rowDivider,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Row(
                  children: [
                    Text(
                      '已加入组织（${orgs.length}）',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: palette.titleText,
                      ),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  itemCount: orgs.length,
                  separatorBuilder: (_, _) =>
                      Divider(height: 14, color: palette.rowDivider),
                  itemBuilder: (_, index) {
                    final org = orgs[index];
                    return Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                org.name.isEmpty ? '未命名组织' : org.name,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                  color: palette.titleText,
                                ),
                              ),
                              if (org.category.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  org.category,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: palette.hint,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (org.isManager)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: palette.accent.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '管理员',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: palette.accent,
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showTopicPickerSheet(BuildContext context, SecondClassController c) {
    final palette = AppPalette.of(context);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: palette.pageBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          key: const Key('second_class_topic_sheet'),
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: palette.rowDivider,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '按课程内容分类筛选',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: palette.titleText,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _FilterChipPill(
                    key: const Key('second_class_topic_all'),
                    label: '全部分类',
                    selected: c.selectedTopicValue == null,
                    onTap: () {
                      Navigator.of(ctx).pop();
                      unawaited(c.selectSquareTopic(null));
                    },
                  ),
                  for (final topic in c.squareTopics)
                    _FilterChipPill(
                      key: Key('second_class_topic_${topic.value}'),
                      label: topic.label,
                      selected: c.selectedTopicValue == topic.value,
                      onTap: () {
                        Navigator.of(ctx).pop();
                        unawaited(c.selectSquareTopic(topic.value));
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openTranscript() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SecondClassTranscriptPage(controller: _controller),
      ),
    );
  }

  void _openApprovalCenter() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SecondClassApprovalPage(controller: _controller),
      ),
    );
  }

  void _openWarningDetail() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SecondClassWarningDetailPage(
          controller: _controller,
          onEditTarget: () => _showGraduationTargetSheet(context, _controller),
          onTapGapCategory: _jumpToFindCategoryActivities,
        ),
      ),
    );
  }

  void _jumpToFindCategoryActivities(String category) {
    setState(() {
      _squareCategoryFilter = category;
      _hideEndedSquare = true;
    });
    _tabs.animateTo(1);
    unawaited(_controller.selectSquareChannel(SecondClassChannel.enrollable));
  }

  void _showGraduationTargetSheet(
    BuildContext context,
    SecondClassController c,
  ) {
    final palette = AppPalette.of(context);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: palette.pageBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => _GraduationTargetSheet(
        initial: c.graduationTarget,
        onSave: (next) async {
          await c.setGraduationTarget(next);
          if (!context.mounted) return;
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              AppSnackBar(
                tone: AppSnackBarTone.success,
                content: Text(
                  '已更新毕业预警标准（${formatSecondClassHours(next.totalHours)} 学时 / ${next.studyYears} 年制）',
                ),
              ),
            );
        },
      ),
    );
  }

  Future<void> _recountCredits() async {
    final err = await _controller.recountCredits();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        AppSnackBar(
          tone: err == null ? AppSnackBarTone.success : AppSnackBarTone.error,
          content: Text(err ?? '已触发学分重算并刷新最新成绩单'),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final c = _controller;
        return Scaffold(
          backgroundColor: palette.pageBg,
          appBar: AppBar(
            title: const Text('第二课堂'),
            actions: [
              if (c.portalBound)
                IconButton(
                  tooltip: '刷新数据',
                  onPressed: c.loading
                      ? null
                      : () => unawaited(c.refresh(userInitiated: true)),
                  icon: const Icon(Icons.refresh),
                ),
              TextButton(
                key: const Key('second_class_web_fallback_btn'),
                onPressed: _openWebFallback,
                child: const Text('网页版'),
              ),
            ],
            bottom: c.portalBound
                ? TabBar(
                    controller: _tabs,
                    tabs: const [
                      Tab(text: '学分总览'),
                      Tab(text: '活动广场'),
                      Tab(text: '我的活动'),
                    ],
                  )
                : null,
          ),
          body: !c.portalBound
              ? _PortalBindGuide(
                  onBind: () async {
                    await AppNavigation.push(context, '/portal-bind');
                    if (mounted) await _boot();
                  },
                  onOpenWeb: _openWebFallback,
                )
              : TabBarView(
                  controller: _tabs,
                  children: [
                    _buildCreditsTab(context, c),
                    _buildSquareTab(context, c),
                    _buildMyActivitiesTab(context, c),
                  ],
                ),
        );
      },
    );
  }

  Widget _buildCreditsTab(BuildContext context, SecondClassController c) {
    final palette = AppPalette.of(context);
    final credits = c.credits;
    final profile = c.profile;
    final terms = credits?.terms ?? const <String>[];
    final activeTerm =
        _selectedTerm != null && terms.contains(_selectedTerm)
        ? _selectedTerm
        : null;
    final items = [
      for (final item in credits?.items ?? const <SecondClassCreditItem>[])
        if ((activeTerm == null || item.term == activeTerm) &&
            (_selectedCategory == null || item.category == _selectedCategory))
          item,
    ];
    final maxCategoryHours = [
      for (final cat in kSecondClassCategories)
        credits?.categoryHours[cat] ?? 0.0,
    ].fold<double>(1.0, (a, b) => a > b ? a : b);

    return PullToRefresh(
      onRefresh: () => c.refresh(userInitiated: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          24 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          if (c.loading && credits == null) ...[
            const LinearProgressIndicator(minHeight: 2),
            const SizedBox(height: 12),
          ],
          if (c.error != null) ...[
            _ErrorBanner(
              message: c.error!,
              onRetry: () => unawaited(c.refresh(userInitiated: true)),
            ),
            const SizedBox(height: 12),
          ],
          _SectionCard(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.school_outlined,
                        size: 20,
                        color: Color(0xFFFF6B35),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '学分总览',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: palette.titleText,
                          ),
                        ),
                      ),
                      if (c.overview?.fetchedAt case final at?)
                        Text(
                          formatShortTime(at),
                          style: TextStyle(fontSize: 11, color: palette.hint),
                        ),
                      const SizedBox(width: 8),
                      TextButton.icon(
                        onPressed: c.recounting ? null : _recountCredits,
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        icon: c.recounting
                            ? const SizedBox(
                                width: 12,
                                height: 12,
                                child: CircularProgressIndicator(
                                  strokeWidth: 1.8,
                                ),
                              )
                            : const Icon(Icons.sync_rounded, size: 15),
                        label: const Text('重算学分'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  AdaptiveCardGrid(
                    maxColumns: 3,
                    minItemWidth: MediaQuery.textScalerOf(context).scale(80),
                    children: [
                      _StatTile(
                        value: credits == null
                            ? '--'
                            : formatSecondClassHours(credits.totalHours),
                        label: '累计学时',
                      ),
                      _StatTile(
                        value: credits == null ? '--' : '${credits.items.length}',
                        label: '已获项目',
                      ),
                      _StatTile(
                        key: const Key('second_class_third_stat_tile'),
                        value: (credits?.qualityScoreTotal ?? 0) > 0
                            ? formatSecondClassHours(credits!.qualityScoreTotal)
                            : profile?.rank != null && profile!.rank! > 0
                            ? '#${profile.rank}'
                            : '${profile?.orgs.length ?? 0}',
                        label: (credits?.qualityScoreTotal ?? 0) > 0
                            ? '素质学分'
                            : profile?.rank != null && profile!.rank! > 0
                            ? '综合排名'
                            : '加入组织',
                        onTap:
                            ((credits?.qualityScoreTotal ?? 0) <= 0 &&
                                    (profile?.rank == null ||
                                        profile!.rank! <= 0) &&
                                    (profile?.orgs.isNotEmpty ?? false))
                                ? () => _showOrgsSheet(context, profile!.orgs)
                                : null,
                      ),
                    ],
                  ),
                  if (profile != null &&
                      (profile.major.isNotEmpty ||
                          profile.className.isNotEmpty ||
                          ((credits?.qualityScoreTotal ?? 0) > 0 ||
                                  (profile.rank ?? 0) > 0) &&
                              profile.orgs.isNotEmpty)) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 10,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (profile.major.isNotEmpty ||
                            profile.className.isNotEmpty)
                          Text(
                            [profile.major, profile.className]
                                .where((s) => s.isNotEmpty)
                                .join(' · '),
                            style: TextStyle(fontSize: 12, color: palette.hint),
                          ),
                        if ((((credits?.qualityScoreTotal ?? 0) > 0) ||
                                (profile.rank ?? 0) > 0) &&
                            profile.orgs.isNotEmpty)
                          GestureDetector(
                            key: const Key('second_class_orgs_chip'),
                            onTap: () => _showOrgsSheet(context, profile.orgs),
                            child: Text(
                              '已加入 ${profile.orgs.length} 个组织 ›',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: palette.accent,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          _QuickActionRow(
            pendingApprovals: c.pendingApprovalCount,
            warningLevel: c.graduationReport?.effectiveLevel,
            onOpenTranscript: _openTranscript,
            onOpenApproval: _openApprovalCenter,
            onOpenWarning: _openWarningDetail,
          ),
          const SizedBox(height: 12),
          if (c.graduationReport case final report?) ...[
            _GraduationWarningCard(
              report: report,
              onOpenDetail: _openWarningDetail,
              onEditTarget: () => _showGraduationTargetSheet(context, c),
              onTapGapCategory: _jumpToFindCategoryActivities,
            ),
            const SizedBox(height: 12),
          ],
          _SectionCard(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        '五育分项（点选筛选明细）',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: palette.titleText,
                        ),
                      ),
                      const Spacer(),
                      if (_selectedCategory != null)
                        GestureDetector(
                          onTap: () => setState(() => _selectedCategory = null),
                          child: Text(
                            '显示全部',
                            style: TextStyle(
                              fontSize: 12,
                              color: palette.accent,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  for (final cat in kSecondClassCategories) ...[
                    _CategoryProgressRow(
                      category: cat,
                      hours: credits?.categoryHours[cat] ?? 0,
                      maxHours: maxCategoryHours,
                      requiredHours: c.graduationTarget.minHoursFor(cat) > 0
                          ? c.graduationTarget.minHoursFor(cat)
                          : null,
                      selected: _selectedCategory == cat,
                      color: _categoryColor(cat, palette),
                      onTap: () => setState(() {
                        _selectedCategory = _selectedCategory == cat ? null : cat;
                      }),
                    ),
                    const SizedBox(height: 8),
                  ],
                ],
              ),
            ),
          ),
          if (c.notices.isNotEmpty) ...[
            const SizedBox(height: 12),
            _SectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  InkWell(
                    key: const Key('second_class_notices_toggle'),
                    onTap: () =>
                        setState(() => _noticesExpanded = !_noticesExpanded),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
                      child: Row(
                        children: [
                          Icon(
                            Icons.campaign_outlined,
                            size: 16,
                            color: palette.hint,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '系统通知（${c.notices.length}）',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: palette.titleText,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _noticesExpanded
                                ? const SizedBox.shrink()
                                : Text(
                                    c.notices.first.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: palette.hint,
                                    ),
                                  ),
                          ),
                          Icon(
                            _noticesExpanded
                                ? Icons.expand_less_rounded
                                : Icons.expand_more_rounded,
                            size: 20,
                            color: palette.hint,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_noticesExpanded)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Divider(
                          height: 1,
                          indent: 16,
                          endIndent: 16,
                          color: palette.rowDivider,
                        ),
                        for (
                          var i = 0;
                          i < c.notices.length && i < 5;
                          i++
                        ) ...[
                          if (i > 0)
                            Divider(
                              height: 1,
                              indent: 16,
                              endIndent: 16,
                              color: palette.rowDivider,
                            ),
                          InkWell(
                            key: Key(
                              'second_class_notice_item_${c.notices[i].id.isNotEmpty ? c.notices[i].id : i}',
                            ),
                            onTap: () => Navigator.of(context).push<void>(
                              AppPageRoute(
                                builder: (_) => SecondClassNoticeDetailPage(
                                  notice: c.notices[i],
                                  controller: _controller,
                                ),
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          c.notices[i].title,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13,
                                            color: palette.titleText,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          [
                                            c.notices[i].publisher,
                                            c.notices[i].publishedAt,
                                          ].where((s) => s.isNotEmpty).join(
                                            ' · ',
                                          ),
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: palette.hint,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Icon(
                                    Icons.chevron_right_rounded,
                                    size: 16,
                                    color: palette.hint,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                        Divider(
                          height: 1,
                          indent: 16,
                          endIndent: 16,
                          color: palette.rowDivider,
                        ),
                        InkWell(
                          key: const Key('second_class_notices_all_btn'),
                          onTap: () => Navigator.of(context).push<void>(
                            AppPageRoute(
                              builder: (_) => SecondClassNoticeListPage(
                                initialNotices: c.notices,
                                controller: _controller,
                              ),
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  '查看全部系统通知',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    color: palette.accent,
                                  ),
                                ),
                                const SizedBox(width: 2),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  size: 15,
                                  color: palette.accent,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          if (terms.isNotEmpty) ...[
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _FilterChipPill(
                    key: const Key('second_class_term_all'),
                    label: '全部学期',
                    selected: activeTerm == null,
                    onTap: () => setState(() => _selectedTerm = null),
                  ),
                  for (final term in terms) ...[
                    const SizedBox(width: 8),
                    _FilterChipPill(
                      key: Key('second_class_term_$term'),
                      label: term,
                      selected: activeTerm == term,
                      onTap: () => setState(() => _selectedTerm = term),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
          _SectionCard(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '学分明细（${items.length} 条）',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: palette.titleText,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (items.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        credits == null ? '下拉刷新获取第二课堂学分明细' : '当前筛选条件下暂无学分记录',
                        style: TextStyle(fontSize: 12, color: palette.hint),
                      ),
                    )
                  else
                    for (var i = 0; i < items.length; i++) ...[
                      if (i > 0) Divider(height: 16, color: palette.rowDivider),
                      _CreditRecordRow(
                        item: items[i],
                        categoryColor: _categoryColor(
                          items[i].category,
                          palette,
                        ),
                      ),
                    ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSquareTab(BuildContext context, SecondClassController c) {
    final palette = AppPalette.of(context);
    final raw = c.squareActivities;
    final list = [
      for (final a in raw)
        if ((!_hideEndedSquare ||
                a.statusAt() != SecondClassActivityStatus.ended) &&
            (_squareCategoryFilter == null ||
                a.category == _squareCategoryFilter))
          a,
    ];
    String? activeTopicLabel;
    if (c.selectedTopicValue != null) {
      for (final t in c.squareTopics) {
        if (t.value == c.selectedTopicValue) {
          activeTopicLabel = t.label;
          break;
        }
      }
    }
    final weekCount = c.overview?.weekActivityCount ?? 0;

    return PullToRefresh(
      onRefresh: () => c.refresh(userInitiated: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          24 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          TextField(
            key: const Key('second_class_search_input'),
            controller: _searchInput,
            textInputAction: TextInputAction.search,
            onSubmitted: (value) => unawaited(c.search(value)),
            decoration: InputDecoration(
              hintText: '搜索活动名称或关键词',
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
              suffixIcon: _searchInput.text.isNotEmpty || c.hasActiveSearch
                  ? IconButton(
                      tooltip: '清除搜索',
                      icon: const Icon(Icons.close_rounded, size: 18),
                      onPressed: () {
                        _searchInput.clear();
                        unawaited(c.search(''));
                      },
                    )
                  : IconButton(
                      tooltip: '搜索',
                      icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                      onPressed: () => unawaited(c.search(_searchInput.text)),
                    ),
              filled: true,
              fillColor: palette.surface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
          if (!c.hasActiveSearch) ...[
            Container(
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: palette.rowDivider)),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (
                      var i = 0;
                      i < SecondClassChannel.values.length;
                      i++
                    ) ...[
                      if (i > 0) const SizedBox(width: 16),
                      _ChannelUnderlineTab(
                        key: Key(
                          'second_class_channel_${SecondClassChannel.values[i].typeCode}',
                        ),
                        label: SecondClassChannel.values[i].label,
                        selected:
                            c.selectedTopicValue == null &&
                            c.squareChannel == SecondClassChannel.values[i],
                        onTap: () {
                          if (_squareCategoryFilter != null) {
                            setState(() => _squareCategoryFilter = null);
                          }
                          unawaited(
                            c.selectSquareChannel(SecondClassChannel.values[i]),
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (c.selectedTopicValue == null &&
                c.squareChannel == SecondClassChannel.enrollable) ...[
              const SizedBox(height: 6),
              Text(
                '已按当前账号学籍与组织身份筛选符合活动要求的「可报名」活动',
                style: TextStyle(fontSize: 11, color: palette.accent),
              ),
            ],
            const SizedBox(height: 8),
          ],
          Row(
            children: [
              if (!c.hasActiveSearch && c.squareTopics.isNotEmpty) ...[
                _CompactToolButton(
                  key: const Key('second_class_topic_picker'),
                  label: activeTopicLabel ?? '全部分类',
                  icon: Icons.tune_rounded,
                  trailingIcon: Icons.keyboard_arrow_down_rounded,
                  active: activeTopicLabel != null,
                  onTap: () => _showTopicPickerSheet(context, c),
                ),
                const SizedBox(width: 8),
              ],
              _CompactToolButton(
                key: const Key('second_class_hide_ended_toggle'),
                label: _hideEndedSquare ? '已隐藏往期' : '隐藏已结束',
                icon: _hideEndedSquare
                    ? Icons.visibility_off_outlined
                    : Icons.filter_alt_outlined,
                active: _hideEndedSquare,
                onTap: () =>
                    setState(() => _hideEndedSquare = !_hideEndedSquare),
              ),
              if (!c.hasActiveSearch && weekCount > 0) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '本周 $weekCount 场',
                    textAlign: TextAlign.right,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: palette.hint),
                  ),
                ),
              ],
            ],
          ),
          if (_squareCategoryFilter != null) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: GestureDetector(
                key: const Key('second_class_square_cat_filter_chip'),
                onTap: () => setState(() => _squareCategoryFilter = null),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: palette.accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '定向补齐：仅看「$_squareCategoryFilter育」活动',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: palette.accent,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.close_rounded,
                        size: 14,
                        color: palette.accent,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          if (c.isSearching || c.loadingSquare || (c.loading && list.isEmpty)) ...[
            const LinearProgressIndicator(minHeight: 2),
            const SizedBox(height: 12),
          ],
          if (list.isEmpty && !c.loading && !c.loadingSquare && !c.isSearching)
            _EmptyState(
              icon: Icons.event_note_outlined,
              title: c.hasActiveSearch
                  ? '未找到匹配活动'
                  : _hideEndedSquare && raw.isNotEmpty
                  ? '当前页活动均已结束'
                  : '暂无可展示的活动',
              subtitle: c.hasActiveSearch
                  ? '可以尝试更换关键词或清除搜索'
                  : _hideEndedSquare && raw.isNotEmpty
                  ? '可关闭「已隐藏往期」或切换至「可报名 / 正在报名」榜单'
                  : '切换其他榜单、分类或下拉刷新重试',
            )
          else ...[
            for (final item in list) ...[
              _ActivityListCard(
                activity: item,
                onTap: () => _openDetail(item),
              ),
              const SizedBox(height: 10),
            ],
            if (c.squareHasMore)
              Center(
                child: TextButton(
                  onPressed: c.loadingSquareMore
                      ? null
                      : () => unawaited(c.loadMoreSquare()),
                  child: Text(c.loadingSquareMore ? '加载中…' : '加载更多活动'),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildMyActivitiesTab(BuildContext context, SecondClassController c) {
    final palette = AppPalette.of(context);
    final raw = c.myActivities;
    final list = _myFilter == null
        ? raw
        : [
            for (final a in raw)
              if (a.statusAt() == _myFilter) a,
          ];
    final syncedCount = c.upcomingCalendarEntries.length;
    final skippedLongCount = c.longTermUpcomingActivities.length;
    final manualCount = c.manualIncludedCount;
    final syncSubtitle = c.syncToTimetable
        ? '已开启 · 仅同步单场定时活动（已同步 $syncedCount 项${skippedLongCount > 0 ? '，已自动跳过 $skippedLongCount 项长期活动' : ''}）'
        : manualCount > 0
        ? '自动同步已关闭 · 已手动加入 $manualCount 项活动至课表'
        : '默认关闭 · 开启后仅自动同步单场定时活动（≤6h），不破坏正课排版';

    return PullToRefresh(
      onRefresh: () => c.refresh(userInitiated: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          24 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          _SectionCard(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
              child: Row(
                children: [
                  Icon(
                    Icons.calendar_today_outlined,
                    size: 18,
                    color: palette.accent,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '同步活动至课表日程',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: palette.titleText,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          syncSubtitle,
                          style: TextStyle(fontSize: 11, color: palette.hint),
                        ),
                      ],
                    ),
                  ),
                  Switch.adaptive(
                    key: const Key('second_class_sync_timetable_switch'),
                    value: c.syncToTimetable,
                    onChanged: (value) async {
                      await c.setSyncToTimetable(value);
                      if (!context.mounted) return;
                      final count = c.upcomingCalendarEntries.length;
                      final skipped = c.longTermUpcomingActivities.length;
                      final snackText = value
                          ? (count > 0
                                ? '已开启课表同步，已同步 $count 项定时活动${skipped > 0 ? '（已跳过 $skipped 项长期活动）' : ''}'
                                : skipped > 0
                                ? '已开启课表同步（已自动跳过 $skipped 项长期活动，可在详情页按需手动加入）'
                                : '已开启课表同步，后续报名的单场定时活动将自动同步')
                          : (count > 0
                                ? '已关闭自动同步，保留 $count 项手动加入的活动'
                                : '已关闭课表同步并清理课表中的二课日程');
                      ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          AppSnackBar(
                            tone: AppSnackBarTone.success,
                            content: Text(snackText),
                          ),
                        );
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _SegmentButton(
                    key: const Key('second_class_my_personal'),
                    label: '个人活动',
                    selected: !c.myActivitiesIsTeam,
                    onTap: () => unawaited(c.selectMyActivitiesTeam(false)),
                  ),
                ),
                Expanded(
                  child: _SegmentButton(
                    key: const Key('second_class_my_team'),
                    label: '团队活动',
                    selected: c.myActivitiesIsTeam,
                    onTap: () => unawaited(c.selectMyActivitiesTeam(true)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: palette.rowDivider)),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _ChannelUnderlineTab(
                    label: '全部（${raw.length}）',
                    selected: _myFilter == null,
                    onTap: () => setState(() => _myFilter = null),
                  ),
                  for (final status in const [
                    SecondClassActivityStatus.upcoming,
                    SecondClassActivityStatus.ongoing,
                    SecondClassActivityStatus.ended,
                  ]) ...[
                    const SizedBox(width: 16),
                    _ChannelUnderlineTab(
                      label: status.label,
                      selected: _myFilter == status,
                      onTap: () => setState(() => _myFilter = status),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (c.loadingMyActivities || (c.loading && list.isEmpty)) ...[
            const LinearProgressIndicator(minHeight: 2),
            const SizedBox(height: 12),
          ],
          if (list.isEmpty && !c.loading && !c.loadingMyActivities)
            const _EmptyState(
              icon: Icons.fact_check_outlined,
              title: '暂无参与活动记录',
              subtitle: '去「活动广场」发现感兴趣的校内活动并报名吧',
            )
          else ...[
            for (final item in list) ...[
              Builder(
                builder: (_) {
                  final enrolledItem = item.copyWith(enrolled: true);
                  final canAddTimetable =
                      enrolledItem.statusAt() !=
                          SecondClassActivityStatus.ended &&
                      enrolledItem.startDateTime != null &&
                      enrolledItem.endDateTime != null;
                  return _ActivityListCard(
                    activity: enrolledItem,
                    onTap: () => _openDetail(enrolledItem),
                    inTimetable: canAddTimetable
                        ? c.isInTimetable(enrolledItem)
                        : null,
                    onToggleTimetable: canAddTimetable
                        ? () =>
                              unawaited(_toggleTimetableForActivity(enrolledItem))
                        : null,
                  );
                },
              ),
              const SizedBox(height: 10),
            ],
            if (c.myHasMore)
              Center(
                child: TextButton(
                  onPressed: c.loadingMyMore
                      ? null
                      : () => unawaited(c.loadMoreMyActivities()),
                  child: Text(c.loadingMyMore ? '加载中…' : '加载更多'),
                ),
              ),
          ],
        ],
      ),
    );
  }

  static Color _categoryColor(String category, AppPalette palette) =>
      switch (category) {
        '德' => const Color(0xFFE05A47),
        '智' => palette.accent,
        '体' => palette.success,
        '美' => const Color(0xFF9B6BFF),
        '劳' => palette.warning,
        _ => palette.hint,
      };
}

class _PortalBindGuide extends StatelessWidget {
  const _PortalBindGuide({required this.onBind, required this.onOpenWeb});

  final VoidCallback onBind;
  final VoidCallback onOpenWeb;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: _SectionCard(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.school_outlined,
                  size: 40,
                  color: Color(0xFFFF6B35),
                ),
                const SizedBox(height: 12),
                Text(
                  '请先绑定统一门户',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: palette.titleText,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '绑定统一身份认证后可免密直连第二课堂，原生查看五育学分、浏览与报名活动。',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    color: palette.labelText,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton(onPressed: onBind, child: const Text('去绑定统一门户')),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: onOpenWeb,
                  child: const Text('直接打开网页版'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppPalette.of(context).surface,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    super.key,
    required this.value,
    required this.label,
    this.onTap,
  });

  final String value;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w700,
            color: palette.titleText,
            height: 1.1,
          ),
        ),
        const SizedBox(height: 3),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                color: onTap != null ? palette.accent : palette.labelText,
              ),
            ),
            if (onTap != null) ...[
              const SizedBox(width: 2),
              Icon(Icons.chevron_right_rounded, size: 13, color: palette.accent),
            ],
          ],
        ),
      ],
    );
    if (onTap == null) return content;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: content,
    );
  }
}

class _CategoryProgressRow extends StatelessWidget {
  const _CategoryProgressRow({
    required this.category,
    required this.hours,
    required this.maxHours,
    this.requiredHours,
    required this.selected,
    required this.color,
    required this.onTap,
  });

  final String category;
  final double hours;
  final double maxHours;
  final double? requiredHours;
  final bool selected;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final denom = (requiredHours != null && requiredHours! > 0)
        ? requiredHours!
        : maxHours;
    final ratio = denom <= 0 ? 0.0 : (hours / denom).clamp(0.0, 1.0);
    final isShort = requiredHours != null && hours < requiredHours!;
    final hoursLabel = requiredHours != null
        ? '${formatSecondClassHours(hours)}/${formatSecondClassHours(requiredHours!)}'
        : '${formatSecondClassHours(hours)} 学时';
    return InkWell(
      key: Key('second_class_cat_$category'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: 0.12) : palette.pageBg,
          borderRadius: BorderRadius.circular(8),
          border: selected
              ? Border.all(color: color.withValues(alpha: 0.6), width: 1)
              : null,
        ),
        child: Row(
          children: [
            Container(
              width: 24,
              height: 24,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                category,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: ratio,
                  minHeight: 6,
                  color: color,
                  backgroundColor: palette.rowDivider,
                ),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 64,
              child: Text(
                hoursLabel,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: isShort ? palette.warning : palette.titleText,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickActionRow extends StatelessWidget {
  const _QuickActionRow({
    required this.pendingApprovals,
    required this.warningLevel,
    required this.onOpenTranscript,
    required this.onOpenApproval,
    required this.onOpenWarning,
  });

  final int pendingApprovals;
  final SecondClassWarningLevel? warningLevel;
  final VoidCallback onOpenTranscript;
  final VoidCallback onOpenApproval;
  final VoidCallback onOpenWarning;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final warningDotColor = switch (warningLevel) {
      SecondClassWarningLevel.urgent => palette.danger,
      SecondClassWarningLevel.attention => palette.warning,
      SecondClassWarningLevel.qualified => palette.success,
      _ => null,
    };
    return Row(
      key: const Key('second_class_quick_actions'),
      children: [
        Expanded(
          child: _QuickActionTile(
            key: const Key('second_class_entry_transcript'),
            icon: Icons.description_outlined,
            iconColor: palette.accent,
            label: '二课成绩单',
            onTap: onOpenTranscript,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _QuickActionTile(
            key: const Key('second_class_entry_approval'),
            icon: Icons.fact_check_outlined,
            iconColor: const Color(0xFFFF6B35),
            label: '审批中心',
            badgeCount: pendingApprovals,
            onTap: onOpenApproval,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _QuickActionTile(
            key: const Key('second_class_entry_warning'),
            icon: Icons.shield_outlined,
            iconColor: warningDotColor ?? palette.accent,
            label: '预警详情',
            statusDotColor: warningDotColor,
            onTap: onOpenWarning,
          ),
        ),
      ],
    );
  }
}

class _QuickActionTile extends StatelessWidget {
  const _QuickActionTile({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.onTap,
    this.badgeCount = 0,
    this.statusDotColor,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final VoidCallback onTap;
  final int badgeCount;
  final Color? statusDotColor;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Material(
      color: palette.surface,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 11),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(icon, size: 20, color: iconColor),
                  if (badgeCount > 0)
                    Positioned(
                      right: -12,
                      top: -6,
                      child: Container(
                        key: const Key('second_class_approval_badge'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: palette.danger,
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Text(
                          badgeCount > 99 ? '99+' : '$badgeCount',
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                            height: 1.2,
                          ),
                        ),
                      ),
                    )
                  else if (statusDotColor != null)
                    Positioned(
                      right: -3,
                      top: -2,
                      child: Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: statusDotColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: palette.titleText,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GraduationWarningCard extends StatelessWidget {
  const _GraduationWarningCard({
    required this.report,
    required this.onOpenDetail,
    required this.onEditTarget,
    required this.onTapGapCategory,
  });

  final SecondClassGraduationReport report;
  final VoidCallback onOpenDetail;
  final VoidCallback onEditTarget;
  final void Function(String category) onTapGapCategory;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final effective = report.effectiveLevel;
    final (tone, icon) = switch (effective) {
      SecondClassWarningLevel.qualified => (
        palette.success,
        Icons.verified_outlined,
      ),
      SecondClassWarningLevel.onTrack => (
        palette.accent,
        Icons.trending_up_rounded,
      ),
      SecondClassWarningLevel.attention => (
        palette.warning,
        Icons.info_outline_rounded,
      ),
      SecondClassWarningLevel.urgent => (
        palette.danger,
        Icons.warning_amber_rounded,
      ),
    };
    final pct = (report.progress * 100).round();
    final termWarning = report.termWarning;
    final showZeroActions =
        report.categoryDeficits.isEmpty &&
        report.level != SecondClassWarningLevel.qualified &&
        report.zeroCategories.isNotEmpty;

    return _SectionCard(
      child: InkWell(
        onTap: onOpenDetail,
        child: Padding(
          key: const Key('second_class_graduation_warning_card'),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 18, color: tone),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      termWarning != null ? '学期与毕业预警' : '毕业预警',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: palette.titleText,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    key: const Key('second_class_warning_badge'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: tone.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      effective.label,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: tone,
                      ),
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    key: const Key('second_class_target_edit_btn'),
                    onPressed: onEditTarget,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('设置标准', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
              if (termWarning != null) ...[
                const SizedBox(height: 10),
                Container(
                  key: const Key('second_class_term_warning_banner'),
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
                              '本学年（${termWarning.semesterLabel}）：'
                              '${formatSecondClassHours(termWarning.yearEarnedHours)} / '
                              '${formatSecondClassHours(termWarning.yearTargetHours)} 学时',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: palette.titleText,
                              ),
                            ),
                          ),
                          Text(
                            '详情 ›',
                            style: TextStyle(
                              fontSize: 11,
                              color: palette.accent,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '本学期已修 ${formatSecondClassHours(termWarning.semesterEarnedHours)} 学时 · ${termWarning.headline}',
                        style: TextStyle(
                          fontSize: 11,
                          color: switch (termWarning.level) {
                            SecondClassWarningLevel.qualified => palette.success,
                            SecondClassWarningLevel.onTrack => palette.labelText,
                            SecondClassWarningLevel.attention => palette.warning,
                            SecondClassWarningLevel.urgent => palette.danger,
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '毕业累计 ${formatSecondClassHours(report.earnedTotalHours)} / '
                      '${formatSecondClassHours(report.targetTotalHours)} 学时（$pct%）',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: palette.titleText,
                      ),
                    ),
                  ),
                  if (report.gradeProgressLabel case final label?)
                    Text(
                      label,
                      style: TextStyle(fontSize: 11, color: palette.hint),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: report.progress,
                  minHeight: 7,
                  color: tone,
                  backgroundColor: palette.rowDivider,
                ),
              ),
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
              if (report.categoryDeficits.isNotEmpty || showZeroActions) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final gap in report.categoryDeficits)
                      _GapActionChip(
                        key: Key('second_class_gap_action_${gap.category}'),
                        label:
                            '${gap.category}育差 ${formatSecondClassHours(gap.missingHours)} 学时 · 找活动 ›',
                        color: tone,
                        onTap: () => onTapGapCategory(gap.category),
                      ),
                    if (showZeroActions)
                      for (final cat in report.zeroCategories)
                        _GapActionChip(
                          key: Key('second_class_gap_action_$cat'),
                          label: '$cat育 0 学时 · 找活动 ›',
                          color: palette.accent,
                          onTap: () => onTapGapCategory(cat),
                        ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _GapActionChip extends StatelessWidget {
  const _GapActionChip({
    super.key,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ),
    );
  }
}

class _GraduationTargetSheet extends StatefulWidget {
  const _GraduationTargetSheet({required this.initial, required this.onSave});

  final SecondClassGraduationTarget initial;
  final Future<void> Function(SecondClassGraduationTarget next) onSave;

  @override
  State<_GraduationTargetSheet> createState() => _GraduationTargetSheetState();
}

class _GraduationTargetSheetState extends State<_GraduationTargetSheet> {
  late final TextEditingController _totalCtrl = TextEditingController(
    text: formatSecondClassHours(widget.initial.totalHours),
  );
  late final TextEditingController _baseCtrl = TextEditingController(
    text: widget.initial.minBaseHours > 0
        ? formatSecondClassHours(widget.initial.minBaseHours)
        : '',
  );
  late final List<TextEditingController> _yearCtrls = [
    for (var g = 1; g <= 3; g++)
      TextEditingController(
        text: formatSecondClassHours(widget.initial.minHoursForGrade(g)),
      ),
  ];
  late final Map<String, TextEditingController> _catCtrls = {
    for (final cat in kSecondClassCategories)
      cat: TextEditingController(
        text: widget.initial.minHoursFor(cat) > 0
            ? formatSecondClassHours(widget.initial.minHoursFor(cat))
            : '',
      ),
  };
  late int _studyYears = widget.initial.studyYears;

  @override
  void dispose() {
    _totalCtrl.dispose();
    _baseCtrl.dispose();
    for (final ctrl in _yearCtrls) {
      ctrl.dispose();
    }
    for (final ctrl in _catCtrls.values) {
      ctrl.dispose();
    }
    super.dispose();
  }

  void _resetDefault() {
    setState(() {
      _totalCtrl.text = formatSecondClassHours(
        SecondClassGraduationTarget.defaultTotalHours,
      );
      _baseCtrl.text = formatSecondClassHours(
        SecondClassGraduationTarget.defaultMinBaseHours,
      );
      _studyYears = SecondClassGraduationTarget.defaultStudyYears;
      for (var i = 0; i < _yearCtrls.length; i++) {
        _yearCtrls[i].text = formatSecondClassHours(
          SecondClassGraduationTarget.defaultYearlyMinHours[i],
        );
      }
      for (final cat in kSecondClassCategories) {
        final v = SecondClassGraduationTarget.defaultCategoryMinHours[cat] ?? 0;
        _catCtrls[cat]!.text = v > 0 ? formatSecondClassHours(v) : '';
      }
    });
  }

  Future<void> _save() async {
    final total =
        double.tryParse(_totalCtrl.text.trim()) ??
        SecondClassGraduationTarget.defaultTotalHours;
    final base = (double.tryParse(_baseCtrl.text.trim()) ?? 0).clamp(
      0.0,
      999.0,
    );
    final yearly = <double>[
      for (var i = 0; i < _yearCtrls.length; i++)
        (double.tryParse(_yearCtrls[i].text.trim()) ??
                SecondClassGraduationTarget.defaultYearlyMinHours[i])
            .clamp(0.0, 999.0),
      SecondClassGraduationTarget.defaultYearlyMinHours[3],
    ];
    final mins = <String, double>{
      for (final cat in kSecondClassCategories)
        cat: (double.tryParse(_catCtrls[cat]!.text.trim()) ?? 0).clamp(
          0.0,
          999.0,
        ),
    };
    final next = SecondClassGraduationTarget(
      totalHours: total > 0
          ? total
          : SecondClassGraduationTarget.defaultTotalHours,
      minBaseHours: base,
      studyYears: _studyYears,
      categoryMinHours: Map<String, double>.unmodifiable(mins),
      yearlyMinHours: List<double>.unmodifiable(yearly),
    );
    Navigator.of(context).pop();
    await widget.onSave(next);
  }

  double get _categoryMinSum {
    var total = 0.0;
    for (final cat in kSecondClassCategories) {
      final v = double.tryParse(_catCtrls[cat]!.text.trim()) ?? 0;
      if (v > 0) total += v;
    }
    return total;
  }

  InputDecoration _numberInputDecoration(
    AppPalette palette, {
    String? hintText,
    String? suffixText,
    EdgeInsetsGeometry contentPadding = const EdgeInsets.symmetric(
      horizontal: 12,
      vertical: 10,
    ),
  }) {
    final borderRadius = BorderRadius.circular(10);
    return InputDecoration(
      hintText: hintText,
      hintStyle: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w400,
        color: palette.hint,
      ),
      suffixText: suffixText,
      suffixStyle: TextStyle(fontSize: 12, color: palette.hint),
      filled: true,
      fillColor: palette.pageBg,
      isDense: true,
      contentPadding: contentPadding,
      enabledBorder: OutlineInputBorder(
        borderRadius: borderRadius,
        borderSide: BorderSide(color: palette.rowDivider),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: borderRadius,
        borderSide: BorderSide(color: palette.accent, width: 1.4),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.88;
    final catSum = _categoryMinSum;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SafeArea(
          top: false,
          child: Column(
            key: const Key('second_class_target_sheet'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 8, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: palette.rowDivider,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '学期与毕业预警标准',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: palette.titleText,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          key: const Key('second_class_target_reset_btn'),
                          onPressed: _resetDefault,
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            visualDensity: VisualDensity.compact,
                          ),
                          icon: const Icon(Icons.restart_alt_rounded, size: 16),
                          label: const Text('恢复官方默认'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: palette.rowDivider),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: palette.accent.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 1),
                              child: Icon(
                                Icons.info_outline_rounded,
                                size: 15,
                                color: palette.accent,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '默认采用《2023 实施办法》：总计 160、基础 80、五育 40/40/25/25/30，大一 64 / 大二 48 / 大三 32 学年预警。',
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 1.45,
                                  color: palette.labelText,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Material(
                        color: palette.surface,
                        borderRadius: BorderRadius.circular(14),
                        clipBehavior: Clip.antiAlias,
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    '毕业总体要求',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: palette.titleText,
                                    ),
                                  ),
                                  const Spacer(),
                                  Text(
                                    '单位：学时',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: palette.hint,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: _LabeledNumberField(
                                      label: '毕业总学时',
                                      fieldKey: const Key(
                                        'second_class_target_total_input',
                                      ),
                                      controller: _totalCtrl,
                                      decoration: _numberInputDecoration(
                                        palette,
                                        hintText: '160',
                                        suffixText: '学时',
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: _LabeledNumberField(
                                      label: '基础学时下限',
                                      fieldKey: const Key(
                                        'second_class_target_base_input',
                                      ),
                                      controller: _baseCtrl,
                                      decoration: _numberInputDecoration(
                                        palette,
                                        hintText: '0 不限',
                                        suffixText: '学时',
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              Divider(height: 1, color: palette.rowDivider),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Text(
                                    '学制',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                      color: palette.titleText,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Container(
                                      padding: const EdgeInsets.all(3),
                                      decoration: BoxDecoration(
                                        color: palette.pageBg,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Row(
                                        children: [
                                          for (final years in const [2, 4, 5])
                                            Expanded(
                                              child: _StudyYearsSegment(
                                                key: Key(
                                                  'second_class_target_years_$years',
                                                ),
                                                label: '$years年制',
                                                selected: _studyYears == years,
                                                onTap: () => setState(
                                                  () => _studyYears = years,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Material(
                        color: palette.surface,
                        borderRadius: BorderRadius.circular(14),
                        clipBehavior: Clip.antiAlias,
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    '学年预警线',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: palette.titleText,
                                    ),
                                  ),
                                  const Spacer(),
                                  Text(
                                    '第十一条 · 单位：学时',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: palette.hint,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  for (
                                    var i = 0;
                                    i < _yearCtrls.length;
                                    i++
                                  ) ...[
                                    if (i > 0) const SizedBox(width: 10),
                                    Expanded(
                                      child: _LabeledNumberField(
                                        label: '大${['一', '二', '三'][i]}学年',
                                        fieldKey: Key(
                                          'second_class_target_year_${i + 1}',
                                        ),
                                        controller: _yearCtrls[i],
                                        textAlign: TextAlign.center,
                                        decoration: _numberInputDecoration(
                                          palette,
                                          hintText: formatSecondClassHours(
                                            SecondClassGraduationTarget
                                                .defaultYearlyMinHours[i],
                                          ),
                                          contentPadding:
                                              const EdgeInsets.symmetric(
                                                horizontal: 8,
                                                vertical: 10,
                                              ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Material(
                        color: palette.surface,
                        borderRadius: BorderRadius.circular(14),
                        clipBehavior: Clip.antiAlias,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    '五育分项最低学时',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: palette.titleText,
                                    ),
                                  ),
                                  const Spacer(),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: palette.accent.withValues(
                                        alpha: 0.1,
                                      ),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      '合计 ${formatSecondClassHours(catSum)} 学时',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: palette.accent,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '留空或填 0 表示不设该模块最低下限',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: palette.hint,
                                ),
                              ),
                              const SizedBox(height: 8),
                              for (
                                var i = 0;
                                i < kSecondClassCategories.length;
                                i++
                              ) ...[
                                if (i > 0)
                                  Divider(
                                    height: 1,
                                    color: palette.rowDivider,
                                  ),
                                _CategoryMinInputRow(
                                  category: kSecondClassCategories[i],
                                  color: _SecondClassPageState._categoryColor(
                                    kSecondClassCategories[i],
                                    palette,
                                  ),
                                  defaultHours:
                                      SecondClassGraduationTarget
                                          .defaultCategoryMinHours[kSecondClassCategories[i]] ??
                                      0,
                                  controller:
                                      _catCtrls[kSecondClassCategories[i]]!,
                                  decoration: _numberInputDecoration(
                                    palette,
                                    hintText: '不限',
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 8,
                                    ),
                                  ),
                                  onChanged: (_) => setState(() {}),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                decoration: BoxDecoration(
                  color: palette.surface,
                  border: Border(top: BorderSide(color: palette.rowDivider)),
                ),
                child: FilledButton(
                  key: const Key('second_class_target_save_btn'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(46),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () => unawaited(_save()),
                  child: const Text(
                    '保存标准',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LabeledNumberField extends StatelessWidget {
  const _LabeledNumberField({
    required this.label,
    required this.fieldKey,
    required this.controller,
    required this.decoration,
    this.textAlign = TextAlign.start,
  });

  final String label;
  final Key fieldKey;
  final TextEditingController controller;
  final InputDecoration decoration;
  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Column(
      crossAxisAlignment: textAlign == TextAlign.center
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: palette.labelText,
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          key: fieldKey,
          controller: controller,
          textAlign: textAlign,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: palette.titleText,
          ),
          decoration: decoration,
        ),
      ],
    );
  }
}

class _StudyYearsSegment extends StatelessWidget {
  const _StudyYearsSegment({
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
    return Material(
      color: selected ? palette.accent : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? Colors.white : palette.labelText,
            ),
          ),
        ),
      ),
    );
  }
}

class _CategoryMinInputRow extends StatelessWidget {
  const _CategoryMinInputRow({
    required this.category,
    required this.color,
    required this.defaultHours,
    required this.controller,
    required this.decoration,
    required this.onChanged,
  });

  final String category;
  final Color color;
  final double defaultHours;
  final TextEditingController controller;
  final InputDecoration decoration;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(7),
            ),
            child: Text(
              category,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$category育',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: palette.titleText,
                  ),
                ),
                if (defaultHours > 0)
                  Text(
                    '官方默认 ${formatSecondClassHours(defaultHours)} 学时',
                    style: TextStyle(fontSize: 11, color: palette.hint),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 84,
            child: TextField(
              key: Key('second_class_target_cat_$category'),
              controller: controller,
              textAlign: TextAlign.center,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: palette.titleText,
              ),
              decoration: decoration,
              onChanged: onChanged,
            ),
          ),
          const SizedBox(width: 6),
          Text('学时', style: TextStyle(fontSize: 12, color: palette.hint)),
        ],
      ),
    );
  }
}

class _CreditRecordRow extends StatelessWidget {
  const _CreditRecordRow({required this.item, required this.categoryColor});
  final SecondClassCreditItem item;
  final Color categoryColor;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final meta = [
      if (item.term.isNotEmpty) item.term,
      if (item.organizer.isNotEmpty) item.organizer,
      if (item.recordedAt.isNotEmpty) item.recordedAt,
    ].join(' · ');
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (item.category.isNotEmpty) ...[
          Container(
            margin: const EdgeInsets.only(top: 2, right: 8),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: categoryColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(5),
            ),
            child: Text(
              item.category,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: categoryColor,
              ),
            ),
          ),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.displayTitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: palette.titleText,
                ),
              ),
              if (meta.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: palette.hint),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 10),
        Text(
          '+${formatSecondClassHours(item.hours)}',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: palette.success,
          ),
        ),
      ],
    );
  }
}

class _ActivityListCard extends StatelessWidget {
  const _ActivityListCard({
    required this.activity,
    required this.onTap,
    this.inTimetable,
    this.onToggleTimetable,
  });

  final SecondClassActivity activity;
  final VoidCallback onTap;
  final bool? inTimetable;
  final VoidCallback? onToggleTimetable;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final status = activity.statusAt();
    final isEnded = status == SecondClassActivityStatus.ended;
    final badgeColor = isEnded
        ? palette.hint
        : activity.enrolled
        ? palette.success
        : status == SecondClassActivityStatus.enrolling
        ? palette.accent
        : palette.warning;
    final badgeText = isEnded
        ? '已结束'
        : activity.enrolStatusText.isNotEmpty
        ? activity.enrolStatusText
        : activity.enrolled
        ? '已报名'
        : status.label;
    final longLabel = activity.longTermBadgeLabel;
    return Material(
      color: palette.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      activity.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: isEnded ? palette.labelText : palette.titleText,
                        height: 1.3,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: badgeColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      badgeText,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: badgeColor,
                      ),
                    ),
                  ),
                ],
              ),
              if (activity.organizer.isNotEmpty ||
                  activity.category.isNotEmpty ||
                  activity.levelText.isNotEmpty ||
                  activity.creditSummaryBadge.isNotEmpty ||
                  longLabel != null ||
                  (activity.enrolledCount ?? 0) > 0) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (activity.category.isNotEmpty)
                      Text(
                        kSecondClassCategories.contains(activity.category)
                            ? '${activity.category}育'
                            : activity.category,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: isEnded
                              ? palette.hint
                              : const Color(0xFFFF6B35),
                        ),
                      ),
                    if (activity.levelText.isNotEmpty)
                      Text(
                        activity.levelText,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: isEnded ? palette.hint : palette.accent,
                        ),
                      ),
                    if (activity.creditSummaryBadge.isNotEmpty)
                      Text(
                        activity.creditSummaryBadge,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: isEnded ? palette.hint : palette.success,
                        ),
                      ),
                    if (longLabel != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: palette.pageBg,
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          longLabel,
                          style: TextStyle(fontSize: 10, color: palette.hint),
                        ),
                      ),
                    if ((activity.enrolledCount ?? 0) > 0)
                      Text(
                        '已报名 ${activity.enrolledCount} 人',
                        style: TextStyle(fontSize: 11, color: palette.hint),
                      ),
                    if (activity.organizer.isNotEmpty)
                      Text(
                        activity.organizer,
                        style: TextStyle(
                          fontSize: 12,
                          color: palette.labelText,
                        ),
                      ),
                  ],
                ),
              ],
              if (activity.description.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  activity.description.replaceAll(RegExp(r'\s+'), ' '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: palette.hint,
                    height: 1.35,
                  ),
                ),
              ],
              if (activity.location.isNotEmpty) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    Icon(
                      Icons.location_on_outlined,
                      size: 14,
                      color: palette.hint,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        activity.location,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: palette.labelText),
                      ),
                    ),
                  ],
                ),
              ],
              if (activity.startTime.isNotEmpty ||
                  activity.endTime.isNotEmpty ||
                  onToggleTimetable != null) ...[
                const SizedBox(height: 4),
                Row(
                  children: [
                    if (activity.startTime.isNotEmpty ||
                        activity.endTime.isNotEmpty) ...[
                      Icon(
                        Icons.schedule_rounded,
                        size: 14,
                        color: palette.hint,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          '${activity.startTime.isEmpty ? "待定" : activity.startTime} ～ '
                          '${activity.endTime.isEmpty ? "待定" : activity.endTime}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: palette.hint),
                        ),
                      ),
                    ] else
                      const Spacer(),
                    if (onToggleTimetable != null && inTimetable != null) ...[
                      const SizedBox(width: 8),
                      InkWell(
                        key: Key('second_class_card_timetable_${activity.id}'),
                        onTap: onToggleTimetable,
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: inTimetable!
                                ? palette.accent.withValues(alpha: 0.14)
                                : palette.pageBg,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                inTimetable!
                                    ? Icons.event_available_rounded
                                    : Icons.add_rounded,
                                size: 12,
                                color: inTimetable!
                                    ? palette.accent
                                    : palette.labelText,
                              ),
                              const SizedBox(width: 3),
                              Text(
                                inTimetable! ? '已在课表' : '加课表',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: inTimetable!
                                      ? palette.accent
                                      : palette.labelText,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ChannelUnderlineTab extends StatelessWidget {
  const _ChannelUnderlineTab({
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
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.only(top: 6, bottom: 8),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: selected ? palette.accent : Colors.transparent,
              width: 2.5,
            ),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? palette.accent : palette.labelText,
          ),
        ),
      ),
    );
  }
}

class _CompactToolButton extends StatelessWidget {
  const _CompactToolButton({
    super.key,
    required this.label,
    required this.icon,
    this.trailingIcon,
    required this.active,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final IconData? trailingIcon;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final fg = active ? palette.accent : palette.labelText;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: active
              ? palette.accent.withValues(alpha: 0.14)
              : palette.surface,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: 4),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 84),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                  color: fg,
                ),
              ),
            ),
            if (trailingIcon != null) ...[
              const SizedBox(width: 2),
              Icon(trailingIcon, size: 15, color: fg),
            ],
          ],
        ),
      ),
    );
  }
}

class _SegmentButton extends StatelessWidget {
  const _SegmentButton({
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
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 7),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? palette.accent : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? Colors.white : palette.labelText,
          ),
        ),
      ),
    );
  }
}

class _FilterChipPill extends StatelessWidget {
  const _FilterChipPill({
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
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? palette.accent : palette.surface,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? Colors.white : palette.labelText,
          ),
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: palette.danger.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, size: 18, color: palette.danger),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(fontSize: 12, color: palette.titleText),
            ),
          ),
          TextButton(
            onPressed: onRetry,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text('重试'),
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 16),
      child: Column(
        children: [
          Icon(icon, size: 42, color: palette.hint),
          const SizedBox(height: 10),
          Text(
            title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: palette.titleText,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: palette.hint),
          ),
        ],
      ),
    );
  }
}
