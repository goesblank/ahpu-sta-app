import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/auth/portal_session.dart';
import '../../core/colors.dart';
import '../../core/config/campus_config.dart';
import '../../core/logging/app_log.dart';
import '../../core/network/web_diagnostics.dart';
import 'second_class_api.dart';

/// 第二课堂官方网页版兜底页（用于自主申报传附件、组织审批、扫码签到等长尾功能）。
class SecondClassWebViewPage extends StatefulWidget {
  const SecondClassWebViewPage({
    super.key,
    this.initialUri,
    this.postLoginHashRoute,
    this.title = '第二课堂（网页版）',
  });

  final Uri? initialUri;

  /// 若提供（如 `/page_sy/approveDetails/ActivitySp?id=...`），先经 `login_ahpu.jsp`
  /// 完成单点落地与 `userId` 写入，再自动跳转至对应 `/yb/#` 路由。
  final String? postLoginHashRoute;
  final String title;

  @override
  State<SecondClassWebViewPage> createState() => _SecondClassWebViewPageState();
}

class _SecondClassWebViewPageState extends State<SecondClassWebViewPage> {
  static final _log = AppLog.logger('second_class.web');

  WebViewController? _controller;
  WebDiagnostics? _diagnostics;
  int _progress = 0;
  bool _canGoBack = false;
  bool _preparing = true;
  bool _redirectedToHash = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_init());
  }

  Future<void> _init() async {
    final target = widget.initialUri ?? SecondClassApi.webEntryUri;
    try {
      await PortalSession.instance.syncToWebView([
        'https://${CampusHosts.authserver}/authserver/login',
        'http://${CampusHosts.secondClass}/',
        target.toString(),
      ]);
    } catch (error, stackTrace) {
      _log.warning('cookies.sync_failed', error: error, stackTrace: stackTrace);
    }
    if (!mounted) return;
    late final WebViewController controller;
    controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) {
            if (mounted) setState(() => _progress = p);
          },
          onPageStarted: (url) {
            _diagnostics?.pageStarted(url);
            if (mounted && _error != null) setState(() => _error = null);
            unawaited(_refreshBackState());
          },
          onPageFinished: (url) {
            _diagnostics?.pageFinished(url);
            unawaited(_refreshBackState());
            final hashRoute = widget.postLoginHashRoute;
            if (hashRoute != null &&
                hashRoute.isNotEmpty &&
                !_redirectedToHash &&
                url.contains('/yb/')) {
              _redirectedToHash = true;
              final normalized = hashRoute.startsWith('#')
                  ? hashRoute
                  : '#$hashRoute';
              unawaited(
                controller.runJavaScript(
                  'window.location.hash = ${jsonEncode(normalized)};',
                ),
              );
            }
          },
          onWebResourceError: (err) {
            _diagnostics?.resourceError(err);
            if (err.isForMainFrame == false || !mounted) return;
            setState(() => _error = '网页加载失败，请检查网络后刷新重试');
          },
          onHttpError: (err) => _diagnostics?.httpError(err),
        ),
      );
    _controller = controller;
    _diagnostics = WebDiagnostics(controller, scope: 'second_class.web');
    try {
      await _diagnostics?.attach();
    } catch (_) {}
    if (!mounted) return;
    setState(() => _preparing = false);
    await controller.loadRequest(target);
  }

  Future<void> _refreshBackState() async {
    final c = _controller;
    if (c == null) return;
    try {
      final can = await c.canGoBack();
      if (mounted && can != _canGoBack) {
        setState(() => _canGoBack = can);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _diagnostics?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final controller = _controller;
    return PopScope(
      canPop: !_canGoBack,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        final navigator = Navigator.of(context);
        final active = _controller;
        if (active == null) {
          navigator.pop();
          return;
        }
        unawaited(() async {
          if (await active.canGoBack()) {
            await active.goBack();
            await _refreshBackState();
          } else if (mounted) {
            setState(() => _canGoBack = false);
            navigator.pop();
          }
        }());
      },
      child: Scaffold(
        backgroundColor: palette.pageBg,
        appBar: AppBar(
          title: Text(widget.title),
          actions: [
            IconButton(
              tooltip: '刷新网页',
              icon: const Icon(Icons.refresh),
              onPressed: controller == null
                  ? null
                  : () {
                      setState(() => _error = null);
                      unawaited(controller.reload());
                    },
            ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(2),
            child: _preparing || (_progress > 0 && _progress < 100)
                ? LinearProgressIndicator(
                    minHeight: 2,
                    value: _preparing ? null : _progress / 100,
                  )
                : const SizedBox(height: 2),
          ),
        ),
        body: _error != null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.wifi_off_rounded, size: 40, color: palette.hint),
                      const SizedBox(height: 12),
                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: palette.labelText),
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: () {
                          setState(() => _error = null);
                          unawaited(_controller?.reload());
                        },
                        child: const Text('重新加载'),
                      ),
                    ],
                  ),
                ),
              )
            : controller == null
            ? const Center(child: CircularProgressIndicator())
            : WebViewWidget(controller: controller),
      ),
    );
  }
}
