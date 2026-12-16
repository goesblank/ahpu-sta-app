import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/auth/portal_exceptions.dart';
import '../../core/colors.dart';
import '../../core/navigation/app_page.dart';
import '../../core/pull_to_refresh.dart';
import 'second_class_api.dart';
import 'second_class_controller.dart';
import 'second_class_models.dart';
import 'second_class_web_page.dart';

/// 第二课堂系统通知完整详情页（调用 `GET /wxController/getMessageById`）。
class SecondClassNoticeDetailPage extends StatefulWidget {
  const SecondClassNoticeDetailPage({
    super.key,
    required this.notice,
    this.controller,
  });

  final SecondClassNotice notice;
  final SecondClassController? controller;

  @override
  State<SecondClassNoticeDetailPage> createState() =>
      _SecondClassNoticeDetailPageState();
}

class _SecondClassNoticeDetailPageState
    extends State<SecondClassNoticeDetailPage> {
  late final SecondClassController _controller =
      widget.controller ?? SecondClassController.instance;

  SecondClassNoticeDetail? _detail;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final fetched = await _controller.fetchNoticeDetail(
        widget.notice.id,
        fallback: widget.notice,
      );
      if (!mounted) return;
      setState(() => _detail = fetched);
    } on PortalException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = '加载系统通知正文失败，请下拉重试或打开网页版查看');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _openWebFallback() {
    final hashRoute = widget.notice.id.isNotEmpty
        ? '/page_sy/tzgg/tzggdetail?id=${widget.notice.id}'
        : '/page_sy/tzgg/tzgg';
    Navigator.of(context).push<void>(
      AppPageRoute(
        builder: (_) => SecondClassWebViewPage(postLoginHashRoute: hashRoute),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final title = _detail?.title.isNotEmpty == true
        ? _detail!.title
        : widget.notice.title;
    final publisher = _detail?.publisher.isNotEmpty == true
        ? _detail!.publisher
        : widget.notice.publisher;
    final publishedAt = _detail?.publishedAt.isNotEmpty == true
        ? _detail!.publishedAt
        : widget.notice.publishedAt;
    final blocks = _detail == null
        ? const <SecondClassContentBlock>[]
        : parseSecondClassHtmlBlocks(
            _detail!.htmlContent,
            resolveImageUrl: SecondClassApi.resolveMediaUrl,
          );

    return Scaffold(
      backgroundColor: palette.pageBg,
      appBar: AppBar(
        title: const Text('系统通知'),
        actions: [
          TextButton(onPressed: _openWebFallback, child: const Text('网页版')),
        ],
      ),
      body: PullToRefresh(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            12,
            16,
            24 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            if (_loading) ...[
              const LinearProgressIndicator(minHeight: 2),
              const SizedBox(height: 10),
            ],
            Material(
              color: palette.surface,
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SelectableText(
                      title,
                      key: const Key('second_class_notice_detail_title'),
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: palette.titleText,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      [
                        if (publisher.isNotEmpty) publisher,
                        if (publishedAt.isNotEmpty) publishedAt,
                      ].join(' · '),
                      style: TextStyle(fontSize: 12, color: palette.hint),
                    ),
                    const SizedBox(height: 14),
                    Divider(height: 1, color: palette.rowDivider),
                    const SizedBox(height: 14),
                    if (_error != null) ...[
                      Text(
                        _error!,
                        style: TextStyle(fontSize: 13, color: palette.danger),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _openWebFallback,
                        icon: const Icon(Icons.open_in_browser_rounded, size: 16),
                        label: const Text('在网页版查看原文'),
                      ),
                    ] else if (!_loading && blocks.isEmpty) ...[
                      Text(
                        '该通知暂无纯文本正文，可能包含附件或图文表格，可点击下方在网页版查看完整内容。',
                        style: TextStyle(
                          fontSize: 13,
                          color: palette.hint,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _openWebFallback,
                        icon: const Icon(Icons.open_in_browser_rounded, size: 16),
                        label: const Text('在网页版查看原文'),
                      ),
                    ] else
                      for (final block in blocks) ...[
                        if (block.type == SecondClassContentBlockType.heading)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: SelectableText(
                              block.text,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: palette.titleText,
                                height: 1.45,
                              ),
                            ),
                          )
                        else if (block.type ==
                            SecondClassContentBlockType.image)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.network(
                                block.text,
                                fit: BoxFit.contain,
                                errorBuilder: (_, _, _) => Container(
                                  padding: const EdgeInsets.all(10),
                                  color: palette.pageBg,
                                  child: Text(
                                    '图片加载失败，可点击右上角「网页版」查看',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: palette.hint,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          )
                        else
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: SelectableText(
                              block.text,
                              style: TextStyle(
                                fontSize: 14,
                                color: palette.titleText,
                                height: 1.65,
                              ),
                            ),
                          ),
                      ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 第二课堂全部系统通知分页列表页（调用 `GET /wxController/messageList`）。
class SecondClassNoticeListPage extends StatefulWidget {
  const SecondClassNoticeListPage({
    super.key,
    this.initialNotices = const [],
    this.controller,
  });

  final List<SecondClassNotice> initialNotices;
  final SecondClassController? controller;

  @override
  State<SecondClassNoticeListPage> createState() =>
      _SecondClassNoticeListPageState();
}

class _SecondClassNoticeListPageState extends State<SecondClassNoticeListPage> {
  late final SecondClassController _controller =
      widget.controller ?? SecondClassController.instance;

  late final List<SecondClassNotice> _items = List<SecondClassNotice>.from(
    widget.initialNotices,
  );
  int _page = 0;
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
    final nextPage = reset ? 0 : _page;
    setState(() {
      _loading = true;
      if (reset) {
        _error = null;
        _hasMore = true;
      }
    });
    try {
      final list = await _controller.fetchNotices(page: nextPage, rows: 20);
      if (!mounted) return;
      setState(() {
        if (reset && list.isNotEmpty) _items.clear();
        if (reset && list.isEmpty && _items.isNotEmpty) {
          _hasMore = false;
        } else {
          _items.addAll(list);
          _page = nextPage + 1;
          _hasMore = list.length >= 20;
        }
      });
    } on PortalException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = '加载通知列表失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Scaffold(
      backgroundColor: palette.pageBg,
      appBar: AppBar(title: const Text('系统通知')),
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
            if (_error != null && _items.isEmpty)
              Material(
                color: palette.surface,
                borderRadius: BorderRadius.circular(14),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    _error!,
                    style: TextStyle(fontSize: 13, color: palette.danger),
                  ),
                ),
              )
            else if (!_loading && _items.isEmpty)
              Material(
                color: palette.surface,
                borderRadius: BorderRadius.circular(14),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Center(
                    child: Text(
                      '暂无系统通知',
                      style: TextStyle(fontSize: 13, color: palette.hint),
                    ),
                  ),
                ),
              )
            else
              Material(
                color: palette.surface,
                borderRadius: BorderRadius.circular(14),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (var i = 0; i < _items.length; i++) ...[
                      if (i > 0) Divider(height: 1, color: palette.rowDivider),
                      InkWell(
                        onTap: () => Navigator.of(context).push<void>(
                          AppPageRoute(
                            builder: (_) => SecondClassNoticeDetailPage(
                              notice: _items[i],
                              controller: _controller,
                            ),
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _items[i].title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w500,
                                        color: palette.titleText,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      [
                                        _items[i].publisher,
                                        _items[i].publishedAt,
                                      ].where((s) => s.isNotEmpty).join(' · '),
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
                                size: 18,
                                color: palette.hint,
                              ),
                            ],
                          ),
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
