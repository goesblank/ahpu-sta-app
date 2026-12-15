import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_snack_bar.dart';
import '../../core/colors.dart';
import '../../core/layout/adaptive_card_grid.dart';
import '../../core/navigation/app_navigation.dart';
import '../../core/navigation/app_page.dart';
import '../../core/pull_to_refresh.dart';
import '../../core/time_format.dart';
import 'second_class_controller.dart';
import 'second_class_detail_page.dart';
import 'second_class_models.dart';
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
  SecondClassActivityStatus? _squareFilter;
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
                      ),
                    ],
                  ),
                  if (profile != null &&
                      (profile.major.isNotEmpty || profile.className.isNotEmpty)) ...[
                    const SizedBox(height: 10),
                    Text(
                      [profile.major, profile.className]
                          .where((s) => s.isNotEmpty)
                          .join(' · '),
                      style: TextStyle(fontSize: 12, color: palette.hint),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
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
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '系统通知',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: palette.titleText,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (var i = 0; i < c.notices.length && i < 3; i++) ...[
                      if (i > 0) Divider(height: 14, color: palette.rowDivider),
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
                        [c.notices[i].publisher, c.notices[i].publishedAt]
                            .where((s) => s.isNotEmpty)
                            .join(' · '),
                        style: TextStyle(fontSize: 11, color: palette.hint),
                      ),
                    ],
                  ],
                ),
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
    final list = _squareFilter == null
        ? raw
        : [
            for (final a in raw)
              if (a.statusAt() == _squareFilter) a,
          ];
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
          const SizedBox(height: 10),
          if (!c.hasActiveSearch &&
              (c.overview?.weekActivityCount ?? 0) > 0) ...[
            Text(
              '本周全校开展 ${c.overview!.weekActivityCount} 场活动 · 累计报名 ${c.overview!.weekEnrolCount} 人次',
              style: TextStyle(fontSize: 12, color: palette.hint),
            ),
            const SizedBox(height: 10),
          ],
          if (!c.hasActiveSearch) ...[
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var i = 0; i < SecondClassChannel.values.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    _FilterChipPill(
                      key: Key(
                        'second_class_channel_${SecondClassChannel.values[i].typeCode}',
                      ),
                      label: SecondClassChannel.values[i].label,
                      selected:
                          c.selectedTopicValue == null &&
                          c.squareChannel == SecondClassChannel.values[i],
                      onTap: () => unawaited(
                        c.selectSquareChannel(SecondClassChannel.values[i]),
                      ),
                    ),
                  ],
                ],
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
            if (c.squareTopics.isNotEmpty) ...[
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _FilterChipPill(
                      key: const Key('second_class_topic_all'),
                      label: '全部分类',
                      selected: c.selectedTopicValue == null,
                      onTap: () => unawaited(c.selectSquareTopic(null)),
                    ),
                    for (final topic in c.squareTopics) ...[
                      const SizedBox(width: 8),
                      _FilterChipPill(
                        key: Key('second_class_topic_${topic.value}'),
                        label: topic.label,
                        selected: c.selectedTopicValue == topic.value,
                        onTap: () =>
                            unawaited(c.selectSquareTopic(topic.value)),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
          ],
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _FilterChipPill(
                  label: '全部',
                  selected: _squareFilter == null,
                  onTap: () => setState(() => _squareFilter = null),
                ),
                for (final status in SecondClassActivityStatus.values) ...[
                  const SizedBox(width: 8),
                  _FilterChipPill(
                    label: status.label,
                    selected: _squareFilter == status,
                    onTap: () => setState(() => _squareFilter = status),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (c.isSearching || c.loadingSquare || (c.loading && list.isEmpty)) ...[
            const LinearProgressIndicator(minHeight: 2),
            const SizedBox(height: 12),
          ],
          if (list.isEmpty && !c.loading && !c.loadingSquare && !c.isSearching)
            _EmptyState(
              icon: Icons.event_note_outlined,
              title: c.hasActiveSearch ? '未找到匹配活动' : '暂无可展示的活动',
              subtitle: c.hasActiveSearch
                  ? '可以尝试更换关键词或清除搜索'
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
                          c.syncToTimetable
                              ? '已开启 · 待参加的个人活动将同步到课表（当前 ${c.upcomingCalendarEntries.length} 项）'
                              : '默认关闭 · 开启后自动将已报名的未开始活动同步到课表',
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
                      ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          AppSnackBar(
                            tone: AppSnackBarTone.success,
                            content: Text(
                              value
                                  ? (count > 0
                                        ? '已开启课表同步，已同步 $count 项待参加活动'
                                        : '已开启课表同步，后续报名的未开始活动将自动同步')
                                  : '已关闭课表同步并清理课表中的二课日程',
                            ),
                          ),
                        );
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _FilterChipPill(
                key: const Key('second_class_my_personal'),
                label: '个人活动',
                selected: !c.myActivitiesIsTeam,
                onTap: () => unawaited(c.selectMyActivitiesTeam(false)),
              ),
              const SizedBox(width: 8),
              _FilterChipPill(
                key: const Key('second_class_my_team'),
                label: '团队活动',
                selected: c.myActivitiesIsTeam,
                onTap: () => unawaited(c.selectMyActivitiesTeam(true)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _FilterChipPill(
                  label: '全部（${raw.length}）',
                  selected: _myFilter == null,
                  onTap: () => setState(() => _myFilter = null),
                ),
                for (final status in const [
                  SecondClassActivityStatus.upcoming,
                  SecondClassActivityStatus.ongoing,
                  SecondClassActivityStatus.ended,
                ]) ...[
                  const SizedBox(width: 8),
                  _FilterChipPill(
                    label: status.label,
                    selected: _myFilter == status,
                    onTap: () => setState(() => _myFilter = status),
                  ),
                ],
              ],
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
              _ActivityListCard(
                activity: item.copyWith(enrolled: true),
                onTap: () => _openDetail(item.copyWith(enrolled: true)),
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
    return Container(
      decoration: BoxDecoration(
        color: AppPalette.of(context).surface,
        borderRadius: BorderRadius.circular(14),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.value, required this.label});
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
            fontSize: 24,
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

class _CategoryProgressRow extends StatelessWidget {
  const _CategoryProgressRow({
    required this.category,
    required this.hours,
    required this.maxHours,
    required this.selected,
    required this.color,
    required this.onTap,
  });

  final String category;
  final double hours;
  final double maxHours;
  final bool selected;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final ratio = maxHours <= 0 ? 0.0 : (hours / maxHours).clamp(0.0, 1.0);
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
              width: 58,
              child: Text(
                '${formatSecondClassHours(hours)} 学时',
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: palette.titleText,
                ),
              ),
            ),
          ],
        ),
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
  const _ActivityListCard({required this.activity, required this.onTap});
  final SecondClassActivity activity;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final status = activity.statusAt();
    final badgeColor = activity.enrolled
        ? palette.success
        : status == SecondClassActivityStatus.enrolling
        ? palette.accent
        : status == SecondClassActivityStatus.ended
        ? palette.hint
        : palette.warning;
    final badgeText = activity.enrolStatusText.isNotEmpty
        ? activity.enrolStatusText
        : activity.enrolled
        ? '已报名'
        : status.label;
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
                        color: palette.titleText,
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
                  activity.creditsText.isNotEmpty ||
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
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFFFF6B35),
                        ),
                      ),
                    if (activity.levelText.isNotEmpty)
                      Text(
                        activity.levelText,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: palette.accent,
                        ),
                      ),
                    if (activity.creditsText.isNotEmpty)
                      Text(
                        '${activity.creditsText} 学时',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: palette.success,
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
              if (activity.startTime.isNotEmpty || activity.endTime.isNotEmpty) ...[
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(Icons.schedule_rounded, size: 14, color: palette.hint),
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
