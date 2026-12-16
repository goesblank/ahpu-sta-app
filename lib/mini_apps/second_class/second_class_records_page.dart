import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_snack_bar.dart';
import '../../core/auth/portal_exceptions.dart';
import '../../core/colors.dart';
import '../../core/navigation/app_page.dart';
import '../../core/pull_to_refresh.dart';
import 'second_class_controller.dart';
import 'second_class_models.dart';

/// 课程记录：活动报名记录分页查看页（`POST /acinfoService/getActivityEnrol`）。
class SecondClassEnrolRecordsPage extends StatefulWidget {
  const SecondClassEnrolRecordsPage({
    super.key,
    required this.activity,
    this.controller,
  });

  final SecondClassActivity activity;
  final SecondClassController? controller;

  @override
  State<SecondClassEnrolRecordsPage> createState() =>
      _SecondClassEnrolRecordsPageState();
}

class _SecondClassEnrolRecordsPageState
    extends State<SecondClassEnrolRecordsPage> {
  late final SecondClassController _controller =
      widget.controller ?? SecondClassController.instance;
  final TextEditingController _searchCtrl = TextEditingController();

  final List<SecondClassEnrolRecord> _items = [];
  int _page = 0;
  bool _loading = true;
  bool _hasMore = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load(reset: true));
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({required bool reset}) async {
    if (!reset && (_loading || !_hasMore)) return;
    final nextPage = reset ? 0 : _page;
    setState(() {
      _loading = true;
      if (reset) {
        _error = null;
        _hasMore = true;
      }
    });
    try {
      final list = await _controller.fetchEnrolRecords(
        acid: widget.activity.id,
        pageIndex: nextPage,
        keyword: _searchCtrl.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        if (reset) _items.clear();
        _items.addAll(list);
        _page = nextPage + 1;
        _hasMore = list.length >= 20;
      });
    } on PortalException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = '加载报名记录失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Scaffold(
      backgroundColor: palette.pageBg,
      appBar: AppBar(title: const Text('报名记录')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: _SearchBar(
              controller: _searchCtrl,
              hint: '按姓名或学号筛选报名记录',
              onSubmit: () => unawaited(_load(reset: true)),
            ),
          ),
          Expanded(
            child: PullToRefresh(
              onRefresh: () => _load(reset: true),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  16,
                  4,
                  16,
                  24 + MediaQuery.paddingOf(context).bottom,
                ),
                children: [
                  if (_loading && _items.isEmpty) ...[
                    const LinearProgressIndicator(minHeight: 2),
                    const SizedBox(height: 12),
                  ],
                  if (_error != null && _items.isEmpty)
                    _EmptyCard(message: _error!, isError: true)
                  else if (!_loading && _items.isEmpty)
                    const _EmptyCard(message: '暂无报名记录')
                  else
                    _SurfaceCard(
                      child: Column(
                        children: [
                          for (var i = 0; i < _items.length; i++) ...[
                            if (i > 0)
                              Divider(height: 1, color: palette.rowDivider),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 11,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${i + 1}. ${_items[i].label}',
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: palette.titleText,
                                      ),
                                    ),
                                  ),
                                  if (_items[i].statusText.isNotEmpty) ...[
                                    const SizedBox(width: 8),
                                    _StatusPill(text: _items[i].statusText),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  if (_hasMore && _items.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Center(
                      child: OutlinedButton(
                        onPressed: _loading
                            ? null
                            : () => _load(reset: false),
                        child: Text(_loading ? '加载中…' : '加载更多'),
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
}

/// 课程记录：活动签到记录与本人签到次数查看页（`POST /acinfoService/getPersonQdJl`）。
class SecondClassSignInRecordsPage extends StatefulWidget {
  const SecondClassSignInRecordsPage({
    super.key,
    required this.activity,
    this.controller,
  });

  final SecondClassActivity activity;
  final SecondClassController? controller;

  @override
  State<SecondClassSignInRecordsPage> createState() =>
      _SecondClassSignInRecordsPageState();
}

class _SecondClassSignInRecordsPageState
    extends State<SecondClassSignInRecordsPage> {
  late final SecondClassController _controller =
      widget.controller ?? SecondClassController.instance;

  final List<SecondClassSignInRecord> _items = [];
  int _myCount = 0;
  int _page = 1;
  bool _loading = true;
  bool _hasMore = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load(reset: true));
  }

  Future<void> _load({required bool reset}) async {
    if (!reset && (_loading || !_hasMore)) return;
    final nextPage = reset ? 1 : _page;
    setState(() {
      _loading = true;
      if (reset) {
        _error = null;
        _hasMore = true;
      }
    });
    try {
      final result = await _controller.fetchSignInRecords(
        acid: widget.activity.id,
        orgCode: widget.activity.orgCode,
        page: nextPage,
      );
      if (!mounted) return;
      setState(() {
        if (reset) _items.clear();
        _myCount = result.mySignInCount;
        _items.addAll(result.records);
        _page = nextPage + 1;
        _hasMore = result.records.length >= 20;
      });
    } on PortalException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = '加载签到记录失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Scaffold(
      backgroundColor: palette.pageBg,
      appBar: AppBar(title: const Text('签到记录')),
      body: PullToRefresh(
        onRefresh: () => _load(reset: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            12,
            16,
            24 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            if (_loading && _items.isEmpty) ...[
              const LinearProgressIndicator(minHeight: 2),
              const SizedBox(height: 12),
            ],
            if (_myCount > 0) ...[
              _SurfaceCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  key: const Key('second_class_signin_count_banner'),
                  children: [
                    Icon(
                      Icons.verified_outlined,
                      size: 18,
                      color: palette.success,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '你已签到 $_myCount 次',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: palette.titleText,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (_error != null && _items.isEmpty)
              _EmptyCard(message: _error!, isError: true)
            else if (!_loading && _items.isEmpty)
              const _EmptyCard(message: '暂无签到记录')
            else
              _SurfaceCard(
                child: Column(
                  children: [
                    for (var i = 0; i < _items.length; i++) ...[
                      if (i > 0) Divider(height: 1, color: palette.rowDivider),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${i + 1}. ${_items[i].name}',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: palette.titleText,
                                ),
                              ),
                            ),
                            if (_items[i].time.isNotEmpty) ...[
                              const SizedBox(width: 8),
                              Text(
                                _items[i].time,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: palette.hint,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            if (_hasMore && _items.isNotEmpty) ...[
              const SizedBox(height: 12),
              Center(
                child: OutlinedButton(
                  onPressed: _loading ? null : () => _load(reset: false),
                  child: Text(_loading ? '加载中…' : '加载更多'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 课程记录：活动成绩公示页（`POST /acinfoService/getAcCj`）。
class SecondClassGradePublicityPage extends StatefulWidget {
  const SecondClassGradePublicityPage({
    super.key,
    required this.activity,
    this.controller,
  });

  final SecondClassActivity activity;
  final SecondClassController? controller;

  @override
  State<SecondClassGradePublicityPage> createState() =>
      _SecondClassGradePublicityPageState();
}

class _SecondClassGradePublicityPageState
    extends State<SecondClassGradePublicityPage> {
  late final SecondClassController _controller =
      widget.controller ?? SecondClassController.instance;
  final TextEditingController _searchCtrl = TextEditingController();

  final List<SecondClassGradeRecord> _items = [];
  int _page = 0;
  bool _loading = true;
  bool _hasMore = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load(reset: true));
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({required bool reset}) async {
    if (!reset && (_loading || !_hasMore)) return;
    final nextPage = reset ? 0 : _page;
    setState(() {
      _loading = true;
      if (reset) {
        _error = null;
        _hasMore = true;
      }
    });
    try {
      final list = await _controller.fetchGradePublicity(
        acid: widget.activity.id,
        pageIndex: nextPage,
        keyword: _searchCtrl.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        if (reset) _items.clear();
        _items.addAll(list);
        _page = nextPage + 1;
        _hasMore = list.length >= 20;
      });
    } on PortalException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = '加载成绩公示失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Scaffold(
      backgroundColor: palette.pageBg,
      appBar: AppBar(title: const Text('成绩公示')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: _SearchBar(
              controller: _searchCtrl,
              hint: '按姓名或学号筛选成绩公示',
              onSubmit: () => unawaited(_load(reset: true)),
            ),
          ),
          Expanded(
            child: PullToRefresh(
              onRefresh: () => _load(reset: true),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  16,
                  4,
                  16,
                  24 + MediaQuery.paddingOf(context).bottom,
                ),
                children: [
                  if (_loading && _items.isEmpty) ...[
                    const LinearProgressIndicator(minHeight: 2),
                    const SizedBox(height: 12),
                  ],
                  if (_error != null && _items.isEmpty)
                    _EmptyCard(message: _error!, isError: true)
                  else if (!_loading && _items.isEmpty)
                    const _EmptyCard(message: '暂无公示成绩')
                  else
                    _SurfaceCard(
                      child: Column(
                        children: [
                          Container(
                            color: palette.pageBg.withValues(alpha: 0.6),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 9,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  flex: 3,
                                  child: Text(
                                    '姓名',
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
                                    '认定结果',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: palette.hint,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  flex: 2,
                                  child: Text(
                                    '基础',
                                    textAlign: TextAlign.right,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: palette.hint,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  flex: 2,
                                  child: Text(
                                    '发展',
                                    textAlign: TextAlign.right,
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
                          for (var i = 0; i < _items.length; i++) ...[
                            Divider(height: 1, color: palette.rowDivider),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    flex: 3,
                                    child: Text(
                                      _items[i].name,
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: palette.titleText,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 3,
                                    child: Text(
                                      _items[i].award.isEmpty
                                          ? '—'
                                          : _items[i].award,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: palette.labelText,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 2,
                                    child: Text(
                                      formatSecondClassHours(
                                        _items[i].baseHours,
                                      ),
                                      textAlign: TextAlign.right,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: palette.titleText,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 2,
                                    child: Text(
                                      formatSecondClassHours(
                                        _items[i].developmentHours,
                                      ),
                                      textAlign: TextAlign.right,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: palette.accent,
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
                  if (_hasMore && _items.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Center(
                      child: OutlinedButton(
                        onPressed: _loading
                            ? null
                            : () => _load(reset: false),
                        child: Text(_loading ? '加载中…' : '加载更多'),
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
}

/// 课程评价页：支持查看「我的评价 / 所有评价」，并在报名通过且未评价时原生提交评价。
class SecondClassEvaluationPage extends StatefulWidget {
  const SecondClassEvaluationPage({
    super.key,
    required this.activity,
    this.controller,
  });

  final SecondClassActivity activity;
  final SecondClassController? controller;

  @override
  State<SecondClassEvaluationPage> createState() =>
      _SecondClassEvaluationPageState();
}

class _SecondClassEvaluationPageState extends State<SecondClassEvaluationPage>
    with SingleTickerProviderStateMixin {
  late final SecondClassController _controller =
      widget.controller ?? SecondClassController.instance;
  late final TabController _tabs = TabController(length: 2, vsync: this);

  List<SecondClassEvaluationItem> _mine = const [];
  List<SecondClassEvaluationItem> _all = const [];
  bool _loadingMine = true;
  bool _loadingAll = true;
  String? _mineError;
  String? _allError;

  @override
  void initState() {
    super.initState();
    unawaited(_loadBoth());
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _loadBoth() async {
    await Future.wait([_loadTab(mineOnly: true), _loadTab(mineOnly: false)]);
  }

  Future<void> _loadTab({required bool mineOnly}) async {
    setState(() {
      if (mineOnly) {
        _loadingMine = true;
        _mineError = null;
      } else {
        _loadingAll = true;
        _allError = null;
      }
    });
    try {
      final list = await _controller.fetchEvaluations(
        acid: widget.activity.id,
        mineOnly: mineOnly,
      );
      if (!mounted) return;
      setState(() {
        if (mineOnly) {
          _mine = list;
        } else {
          _all = list;
        }
      });
    } on PortalException catch (e) {
      if (!mounted) return;
      setState(() {
        if (mineOnly) {
          _mineError = e.message;
        } else {
          _allError = e.message;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        if (mineOnly) {
          _mineError = '加载我的评价失败，请稍后重试';
        } else {
          _allError = '加载全部评价失败，请稍后重试';
        }
      });
    } finally {
      if (mounted) {
        setState(() {
          if (mineOnly) {
            _loadingMine = false;
          } else {
            _loadingAll = false;
          }
        });
      }
    }
  }

  Future<void> _openSubmit() async {
    final submitted = await Navigator.of(context).push<bool>(
      AppPageRoute(
        builder: (_) => SecondClassSubmitEvaluationPage(
          activity: widget.activity,
          controller: _controller,
        ),
      ),
    );
    if (submitted == true && mounted) {
      unawaited(_loadBoth());
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final canSubmit = !_loadingMine && _mine.isEmpty && widget.activity.canEvaluate;
    return Scaffold(
      backgroundColor: palette.pageBg,
      appBar: AppBar(
        title: const Text('课程评价'),
        bottom: TabBar(
          controller: _tabs,
          tabs: const [
            Tab(text: '我的评价'),
            Tab(text: '所有评价'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          _buildMineTab(palette),
          _buildAllTab(palette),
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
          child: canSubmit
              ? FilledButton.icon(
                  key: const Key('second_class_eval_write_btn'),
                  onPressed: _openSubmit,
                  icon: const Icon(Icons.rate_review_outlined, size: 18),
                  label: const Text('去评价'),
                )
              : Text(
                  _mine.isNotEmpty
                      ? '你已完成本活动评价，感谢参与！'
                      : widget.activity.canEvaluate
                      ? '正在核对评价状态…'
                      : '仅报名通过的参与者可提交课程评价',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: palette.hint),
                ),
        ),
      ),
    );
  }

  Widget _buildMineTab(AppPalette palette) {
    return PullToRefresh(
      onRefresh: () => _loadTab(mineOnly: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
        children: [
          if (_loadingMine)
            const LinearProgressIndicator(minHeight: 2)
          else if (_mineError != null)
            _EmptyCard(message: _mineError!, isError: true)
          else if (_mine.isEmpty)
            const _EmptyCard(
              message: '你暂未进行评价\n提示：官方规则要求完成评价后方可正常结算活动学时与积分。',
            )
          else
            _SurfaceCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.check_circle_outline,
                        size: 18,
                        color: palette.success,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '感谢你的评价！',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: palette.titleText,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  for (final item in _mine) ...[
                    Text(
                      item.content,
                      style: TextStyle(
                        fontSize: 14,
                        color: palette.titleText,
                        height: 1.5,
                      ),
                    ),
                    if (item.createdAt.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        item.createdAt,
                        style: TextStyle(fontSize: 11, color: palette.hint),
                      ),
                    ],
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildAllTab(AppPalette palette) {
    return PullToRefresh(
      onRefresh: () => _loadTab(mineOnly: false),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
        children: [
          if (_loadingAll)
            const LinearProgressIndicator(minHeight: 2)
          else if (_allError != null)
            _EmptyCard(message: _allError!, isError: true)
          else if (_all.isEmpty)
            const _EmptyCard(message: '暂无评价')
          else
            _SurfaceCard(
              child: Column(
                children: [
                  for (var i = 0; i < _all.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: palette.rowDivider),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _all[i].content,
                            style: TextStyle(
                              fontSize: 13,
                              color: palette.titleText,
                              height: 1.45,
                            ),
                          ),
                          if (_all[i].createdAt.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              _all[i].createdAt,
                              style: TextStyle(
                                fontSize: 11,
                                color: palette.hint,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// 课程评价表单页（1–10 星评分 + 1–200 字评价正文 + 评价/课程标签选择）。
class SecondClassSubmitEvaluationPage extends StatefulWidget {
  const SecondClassSubmitEvaluationPage({
    super.key,
    required this.activity,
    this.controller,
  });

  final SecondClassActivity activity;
  final SecondClassController? controller;

  @override
  State<SecondClassSubmitEvaluationPage> createState() =>
      _SecondClassSubmitEvaluationPageState();
}

class _SecondClassSubmitEvaluationPageState
    extends State<SecondClassSubmitEvaluationPage> {
  late final SecondClassController _controller =
      widget.controller ?? SecondClassController.instance;
  final TextEditingController _contentCtrl = TextEditingController();

  int _star = 10;
  List<SecondClassEvalTag> _evalTags = const [];
  List<SecondClassEvalTag> _courseTags = const [];
  final Set<String> _selectedEvalTags = <String>{};
  final Set<String> _selectedCourseTags = <String>{};
  bool _loadingTags = true;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadTags());
  }

  @override
  void dispose() {
    _contentCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadTags() async {
    setState(() => _loadingTags = true);
    try {
      final result = await _controller.fetchEvaluationTags(
        acid: widget.activity.id,
      );
      if (!mounted) return;
      setState(() {
        _evalTags = result.evalTags;
        _courseTags = result.courseTags;
      });
    } catch (_) {
      // 标签获取失败时不阻断页面展示，提交时由服务端校验。
    } finally {
      if (mounted) setState(() => _loadingTags = false);
    }
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final text = _contentCtrl.text.trim();
    if (text.isEmpty) {
      _toast('请填写评价内容', tone: AppSnackBarTone.error);
      return;
    }
    if (text.length > 200) {
      _toast('评价字数需控制在 200 字以内', tone: AppSnackBarTone.error);
      return;
    }
    if (_evalTags.isNotEmpty && _selectedEvalTags.isEmpty) {
      _toast('请至少选择一个评价标签', tone: AppSnackBarTone.error);
      return;
    }
    if (_star < 1 || _star > 10) {
      _toast('请选择评价星级', tone: AppSnackBarTone.error);
      return;
    }
    setState(() => _submitting = true);
    try {
      final msg = await _controller.submitEvaluation(
        acid: widget.activity.id,
        star: _star,
        content: text,
        evalTagKeys: _selectedEvalTags.toList(),
        courseTagKeys: _selectedCourseTags.toList(),
      );
      if (!mounted) return;
      _toast(msg, tone: AppSnackBarTone.success);
      Navigator.of(context).pop(true);
    } on PortalException catch (e) {
      if (mounted) _toast(e.message, tone: AppSnackBarTone.error);
    } catch (_) {
      if (mounted) _toast('提交评价失败，请稍后重试', tone: AppSnackBarTone.error);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _toast(String text, {AppSnackBarTone tone = AppSnackBarTone.info}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(AppSnackBar(tone: tone, content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Scaffold(
      backgroundColor: palette.pageBg,
      appBar: AppBar(title: const Text('提交课程评价')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          24 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          _SurfaceCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.activity.name,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: palette.titleText,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '官方提示：不评价没有积分！提交后成绩将于活动/赛事结算次日更新。',
                  style: TextStyle(fontSize: 12, color: palette.warning),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _SurfaceCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '评价星级',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: palette.titleText,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '$_star / 10 星',
                      key: const Key('second_class_eval_star_label'),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: palette.accent,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (var i = 1; i <= 10; i++)
                      InkWell(
                        key: Key('second_class_eval_star_$i'),
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => setState(() => _star = i),
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: Icon(
                            i <= _star
                                ? Icons.star_rounded
                                : Icons.star_border_rounded,
                            size: 24,
                            color: i <= _star
                                ? const Color(0xFFFF5252)
                                : palette.hint,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                TextField(
                  key: const Key('second_class_eval_input'),
                  controller: _contentCtrl,
                  minLines: 3,
                  maxLines: 6,
                  maxLength: 200,
                  decoration: const InputDecoration(
                    labelText: '评价内容',
                    hintText: '请输入你对本次活动的评价（1–200 字）',
                    border: OutlineInputBorder(),
                    alignLabelWithHint: true,
                  ),
                ),
              ],
            ),
          ),
          if (_loadingTags) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(minHeight: 2),
          ],
          if (_evalTags.isNotEmpty) ...[
            const SizedBox(height: 12),
            _SurfaceCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '评价标签（必选）',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: palette.titleText,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final tag in _evalTags)
                        FilterChip(
                          key: Key('second_class_eval_tag_${tag.key}'),
                          label: Text(tag.label),
                          selected: _selectedEvalTags.contains(tag.key),
                          onSelected: (checked) => setState(() {
                            if (checked) {
                              _selectedEvalTags.add(tag.key);
                            } else {
                              _selectedEvalTags.remove(tag.key);
                            }
                          }),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          if (_courseTags.isNotEmpty) ...[
            const SizedBox(height: 12),
            _SurfaceCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '课程标签（可选）',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: palette.titleText,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final tag in _courseTags)
                        FilterChip(
                          label: Text(tag.label),
                          selected: _selectedCourseTags.contains(tag.key),
                          onSelected: (checked) => setState(() {
                            if (checked) {
                              _selectedCourseTags.add(tag.key);
                            } else {
                              _selectedCourseTags.remove(tag.key);
                            }
                          }),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('second_class_eval_submit_btn'),
            onPressed: _submitting ? null : _submit,
            child: Text(_submitting ? '提交中…' : '提交评价'),
          ),
        ],
      ),
    );
  }
}

class _SearchBar extends StatelessWidget {
  const _SearchBar({
    required this.controller,
    required this.hint,
    required this.onSubmit,
  });

  final TextEditingController controller;
  final String hint;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Material(
      color: palette.surface,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: TextField(
        controller: controller,
        textInputAction: TextInputAction.search,
        onSubmitted: (_) => onSubmit(),
        decoration: InputDecoration(
          hintText: hint,
          isDense: true,
          border: InputBorder.none,
          prefixIcon: const Icon(Icons.search_rounded, size: 18),
          suffixIcon: IconButton(
            tooltip: '搜索',
            onPressed: onSubmit,
            icon: const Icon(Icons.arrow_forward_rounded, size: 18),
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 11,
          ),
        ),
      ),
    );
  }
}

class _SurfaceCard extends StatelessWidget {
  const _SurfaceCard({required this.child, this.padding});

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Material(
      color: palette.surface,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: padding == null ? child : Padding(padding: padding!, child: child),
    );
  }
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard({required this.message, this.isError = false});

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return _SurfaceCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 28),
      child: Center(
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13,
            height: 1.5,
            color: isError ? palette.danger : palette.hint,
          ),
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final color = text.contains('通过') || text.contains('成功')
        ? palette.success
        : text.contains('拒') || text.contains('退')
        ? palette.danger
        : palette.accent;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}
