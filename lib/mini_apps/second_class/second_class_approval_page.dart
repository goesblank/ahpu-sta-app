import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_snack_bar.dart';
import '../../core/auth/portal_exceptions.dart';
import '../../core/colors.dart';
import '../../core/pull_to_refresh.dart';
import 'second_class_api.dart';
import 'second_class_controller.dart';
import 'second_class_models.dart';
import 'second_class_web_page.dart';

/// 第二课堂原生审批中心（支持待办 / 已通过 / 未通过三栏分页与审批详情处理）。
class SecondClassApprovalPage extends StatefulWidget {
  const SecondClassApprovalPage({super.key, this.controller});

  final SecondClassController? controller;

  @override
  State<SecondClassApprovalPage> createState() =>
      _SecondClassApprovalPageState();
}

class _SecondClassApprovalPageState extends State<SecondClassApprovalPage>
    with SingleTickerProviderStateMixin {
  late final SecondClassController _controller =
      widget.controller ?? SecondClassController.instance;
  late final TabController _tabs = TabController(length: 3, vsync: this);

  final Map<SecondClassApprovalStatus, List<SecondClassApprovalItem>> _items = {
    for (final s in SecondClassApprovalStatus.values) s: const [],
  };
  final Map<SecondClassApprovalStatus, int> _pages = {
    for (final s in SecondClassApprovalStatus.values) s: 0,
  };
  final Map<SecondClassApprovalStatus, bool> _hasMore = {
    for (final s in SecondClassApprovalStatus.values) s: true,
  };
  final Map<SecondClassApprovalStatus, bool> _loaded = {
    for (final s in SecondClassApprovalStatus.values) s: false,
  };
  final Map<SecondClassApprovalStatus, bool> _loading = {
    for (final s in SecondClassApprovalStatus.values) s: false,
  };
  final Map<SecondClassApprovalStatus, String?> _errors = {
    for (final s in SecondClassApprovalStatus.values) s: null,
  };

  @override
  void initState() {
    super.initState();
    _tabs.addListener(_onTabChanged);
    unawaited(_load(SecondClassApprovalStatus.pending, reset: true));
  }

  @override
  void dispose() {
    _tabs.removeListener(_onTabChanged);
    _tabs.dispose();
    super.dispose();
  }

  SecondClassApprovalStatus get _activeStatus =>
      SecondClassApprovalStatus.values[_tabs.index];

  void _onTabChanged() {
    if (_tabs.indexIsChanging) return;
    final status = _activeStatus;
    if (!_loaded[status]! && !_loading[status]!) {
      unawaited(_load(status, reset: true));
    }
  }

  Future<void> _load(
    SecondClassApprovalStatus status, {
    bool reset = false,
  }) async {
    if (_loading[status] == true) return;
    if (!reset && _hasMore[status] == false) return;
    final nextPage = reset ? 0 : (_pages[status]! + 1);
    setState(() {
      _loading[status] = true;
      _errors[status] = null;
    });
    try {
      final list = await _controller.fetchApprovals(
        pageIndex: nextPage,
        spzt: status.code,
      );
      if (!mounted) return;
      setState(() {
        if (reset) {
          _items[status] = List.unmodifiable(list);
        } else {
          final seen = {for (final it in _items[status]!) it.nodeId};
          _items[status] = List.unmodifiable([
            ..._items[status]!,
            for (final it in list)
              if (it.nodeId.isEmpty || seen.add(it.nodeId)) it,
          ]);
        }
        _pages[status] = nextPage;
        _hasMore[status] = list.length >= 100;
        _loaded[status] = true;
      });
    } on PortalException catch (e) {
      if (mounted) setState(() => _errors[status] = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _errors[status] = '加载审批列表失败，请稍后重试');
      }
    } finally {
      if (mounted) setState(() => _loading[status] = false);
    }
  }

  Future<void> _openDetail(SecondClassApprovalItem item) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => SecondClassApprovalDetailPage(
          item: item,
          controller: _controller,
        ),
      ),
    );
    if (changed == true && mounted) {
      // 审批完成后刷新待办与目标历史列表
      _loaded[SecondClassApprovalStatus.approved] = false;
      _loaded[SecondClassApprovalStatus.rejected] = false;
      await _load(SecondClassApprovalStatus.pending, reset: true);
    }
  }

  void _openWebApproveList() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const SecondClassWebViewPage(
          postLoginHashRoute: '/page_sy/approve/approve',
          title: '审批中心（网页版）',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Scaffold(
      backgroundColor: palette.pageBg,
      appBar: AppBar(
        title: const Text('审批中心'),
        actions: [
          IconButton(
            tooltip: '刷新当前列表',
            icon: const Icon(Icons.refresh),
            onPressed: () => unawaited(_load(_activeStatus, reset: true)),
          ),
          TextButton(
            key: const Key('second_class_approval_web_btn'),
            onPressed: _openWebApproveList,
            child: const Text('网页版'),
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          tabs: [
            for (final s in SecondClassApprovalStatus.values)
              Tab(text: s.tabLabel),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          for (final status in SecondClassApprovalStatus.values)
            _buildTabBody(context, status),
        ],
      ),
    );
  }

  Widget _buildTabBody(BuildContext context, SecondClassApprovalStatus status) {
    final palette = AppPalette.of(context);
    final list = _items[status]!;
    final loading = _loading[status]!;
    final error = _errors[status];
    final hasMore = _hasMore[status]!;

    return PullToRefresh(
      onRefresh: () => _load(status, reset: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          24 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          if (loading && list.isEmpty) ...[
            const LinearProgressIndicator(minHeight: 2),
            const SizedBox(height: 16),
          ],
          if (error != null) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: palette.danger.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(Icons.error_outline, size: 18, color: palette.danger),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      error,
                      style: TextStyle(fontSize: 13, color: palette.titleText),
                    ),
                  ),
                  TextButton(
                    onPressed: () => unawaited(_load(status, reset: true)),
                    child: const Text('重试'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (!loading && error == null && list.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 42, horizontal: 20),
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                children: [
                  Icon(
                    status == SecondClassApprovalStatus.pending
                        ? Icons.task_alt_rounded
                        : Icons.inbox_outlined,
                    size: 38,
                    color: palette.hint,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    status == SecondClassApprovalStatus.pending
                        ? '当前没有待审批事项'
                        : '暂无${status.tabLabel}记录',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: palette.titleText,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '组织负责人、班委或审核角色收到新审批时会显示在这里',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: palette.hint),
                  ),
                ],
              ),
            ),
          for (var i = 0; i < list.length; i++) ...[
            _ApprovalCard(
              key: Key('second_class_approval_item_${list[i].nodeId}'),
              index: i + 1,
              item: list[i],
              onTap: () => unawaited(_openDetail(list[i])),
            ),
            const SizedBox(height: 10),
          ],
          if (list.isNotEmpty && hasMore)
            Center(
              child: TextButton(
                onPressed: loading
                    ? null
                    : () => unawaited(_load(status, reset: false)),
                child: Text(loading ? '加载中...' : '加载更多'),
              ),
            ),
        ],
      ),
    );
  }
}

class _ApprovalCard extends StatelessWidget {
  const _ApprovalCard({
    super.key,
    required this.index,
    required this.item,
    required this.onTap,
  });

  final int index;
  final SecondClassApprovalItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final statusColor = switch (item.status) {
      SecondClassApprovalStatus.pending => palette.warning,
      SecondClassApprovalStatus.approved => palette.success,
      SecondClassApprovalStatus.rejected => palette.danger,
    };
    return Material(
      color: palette.surface,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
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
                      '$index. ${item.title}',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: palette.titleText,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      item.status.badgeLabel,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: statusColor,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: palette.accent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      item.typeLabel,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: palette.accent,
                      ),
                    ),
                  ),
                  if (item.orgName.isNotEmpty)
                    Text(
                      item.orgName,
                      style: TextStyle(fontSize: 12, color: palette.labelText),
                    ),
                ],
              ),
              if (item.createdAt.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  '提交时间：${item.createdAt}',
                  style: TextStyle(fontSize: 11, color: palette.hint),
                ),
              ],
              if (item.advice.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  '审核意见：${item.advice}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: palette.labelText),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 单条审批原生详情页：展示业务字段、审批流程与原生同意/拒绝操作，并保留网页版兜底入口。
class SecondClassApprovalDetailPage extends StatefulWidget {
  const SecondClassApprovalDetailPage({
    super.key,
    required this.item,
    this.controller,
  });

  final SecondClassApprovalItem item;
  final SecondClassController? controller;

  @override
  State<SecondClassApprovalDetailPage> createState() =>
      _SecondClassApprovalDetailPageState();
}

class _SecondClassApprovalDetailPageState
    extends State<SecondClassApprovalDetailPage> {
  late final SecondClassController _controller =
      widget.controller ?? SecondClassController.instance;
  final TextEditingController _adviceCtrl = TextEditingController();

  SecondClassApprovalDetail? _detail;
  bool _loading = true;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_loadDetail());
  }

  @override
  void dispose() {
    _adviceCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadDetail() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final detail = await _controller.fetchApprovalDetail(widget.item);
      if (mounted) setState(() => _detail = detail);
    } on PortalException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = '加载审批详情失败，可切换网页端查看');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _openWebDetail() {
    final uri = SecondClassApi.approvalWebUri(widget.item);
    final hashRoute = uri.fragment.isNotEmpty
        ? uri.fragment
        : '/page_sy/approve/approve';
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SecondClassWebViewPage(
          postLoginHashRoute: hashRoute,
          title: '${widget.item.typeLabel}（网页版）',
        ),
      ),
    );
  }

  Future<void> _submit(int status) async {
    final advice = _adviceCtrl.text.trim();
    if (status == 2 && advice.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          AppSnackBar(
            tone: AppSnackBarTone.error,
            content: const Text('拒绝审批时请先填写审核意见'),
          ),
        );
      return;
    }
    setState(() => _submitting = true);
    try {
      final msg = await _controller.submitApproval(
        item: widget.item,
        status: status,
        advice: advice,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          AppSnackBar(
            tone: AppSnackBarTone.success,
            content: Text(msg),
          ),
        );
      Navigator.of(context).pop(true);
    } on PortalException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          AppSnackBar(
            tone: AppSnackBarTone.error,
            content: Text(e.message),
          ),
        );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          AppSnackBar(
            tone: AppSnackBarTone.error,
            content: const Text('提交审批失败，若需电子签字请点击右上角「网页版」办理'),
          ),
        );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final item = widget.item;
    final detail = _detail;
    final isPending = item.status == SecondClassApprovalStatus.pending;

    return Scaffold(
      backgroundColor: palette.pageBg,
      appBar: AppBar(
        title: const Text('审批详情'),
        actions: [
          TextButton(
            key: const Key('second_class_approval_detail_web_btn'),
            onPressed: _openWebDetail,
            child: const Text('网页端'),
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
          if (_loading) ...[
            const LinearProgressIndicator(minHeight: 2),
            const SizedBox(height: 12),
          ],
          // 基础信息卡
          _DetailCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: palette.titleText,
                  ),
                ),
                const SizedBox(height: 10),
                _KeyValueRow(label: '审批类型', value: item.typeLabel),
                _KeyValueRow(label: '当前状态', value: item.status.badgeLabel),
                if (item.orgName.isNotEmpty)
                  _KeyValueRow(label: '申请来源', value: item.orgName),
                if (item.createdAt.isNotEmpty)
                  _KeyValueRow(label: '提交时间', value: item.createdAt),
                if (item.advice.isNotEmpty)
                  _KeyValueRow(label: '审核意见', value: item.advice),
              ],
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            _DetailCard(
              child: Text(
                _error!,
                style: TextStyle(fontSize: 13, color: palette.danger),
              ),
            ),
          ],
          if (detail != null &&
              (detail.summaryFields.isNotEmpty ||
                  detail.description.isNotEmpty)) ...[
            const SizedBox(height: 12),
            _DetailCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '申报内容',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: palette.titleText,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final f in detail.summaryFields)
                    _KeyValueRow(label: f.label, value: f.value),
                  if (detail.description.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      detail.description,
                      style: TextStyle(
                        fontSize: 13,
                        color: palette.labelText,
                        height: 1.5,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (detail != null && detail.memberChanges.isNotEmpty) ...[
            const SizedBox(height: 12),
            _DetailCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '人员变动（${detail.memberChanges.length} 人）',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: palette.titleText,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final m in detail.memberChanges)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${m.name}${m.studentId.isNotEmpty ? '（${m.studentId}）' : ''}',
                              style: TextStyle(
                                fontSize: 13,
                                color: palette.titleText,
                              ),
                            ),
                          ),
                          if (m.roleName.isNotEmpty)
                            Text(
                              m.roleName,
                              style: TextStyle(
                                fontSize: 12,
                                color: palette.accent,
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
          if (detail != null && detail.processNodes.isNotEmpty) ...[
            const SizedBox(height: 12),
            _DetailCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '审批流程',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: palette.titleText,
                    ),
                  ),
                  const SizedBox(height: 10),
                  for (final node in detail.processNodes) ...[
                    _ProcessRow(node: node),
                    const SizedBox(height: 8),
                  ],
                ],
              ),
            ),
          ],
          if (isPending && !item.isInvalid) ...[
            const SizedBox(height: 12),
            _DetailCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '审批办理',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: palette.titleText,
                    ),
                  ),
                  if (item.mayNeedSignature) ...[
                    const SizedBox(height: 6),
                    Text(
                      '提示：部分活动申请审批可能要求手写电子签字，如直接提交被拒可点右上角「网页端」完成签字审批。',
                      style: TextStyle(fontSize: 12, color: palette.warning),
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('second_class_approval_advice_input'),
                    controller: _adviceCtrl,
                    maxLines: 3,
                    maxLength: 200,
                    decoration: const InputDecoration(
                      labelText: '审核意见',
                      hintText: '同意时选填，拒绝时必填',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          key: const Key('second_class_approval_reject_btn'),
                          onPressed: _submitting ? null : () => _submit(2),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: palette.danger,
                            side: BorderSide(color: palette.danger),
                          ),
                          child: const Text('拒绝'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          key: const Key('second_class_approval_approve_btn'),
                          onPressed: _submitting ? null : () => _submit(1),
                          child: _submitting
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text('同意'),
                        ),
                      ),
                    ],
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

class _DetailCard extends StatelessWidget {
  const _DetailCard({required this.child});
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

class _KeyValueRow extends StatelessWidget {
  const _KeyValueRow({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: TextStyle(fontSize: 12, color: palette.hint),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(fontSize: 13, color: palette.titleText),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProcessRow extends StatelessWidget {
  const _ProcessRow({required this.node});
  final SecondClassApprovalProcessNode node;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final tone = node.statusText.contains('通过')
        ? palette.success
        : node.statusText.contains('拒绝')
        ? palette.danger
        : palette.warning;
    return Container(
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
                  node.role.isEmpty ? '审核节点' : node.role,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: palette.titleText,
                  ),
                ),
              ),
              Text(
                node.statusText,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: tone,
                ),
              ),
            ],
          ),
          if (node.time.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              node.time,
              style: TextStyle(fontSize: 11, color: palette.hint),
            ),
          ],
          if (node.advice.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              '意见：${node.advice}',
              style: TextStyle(fontSize: 12, color: palette.labelText),
            ),
          ],
        ],
      ),
    );
  }
}
