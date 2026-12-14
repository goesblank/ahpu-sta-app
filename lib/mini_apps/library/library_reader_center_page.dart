import 'dart:async';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/colors.dart';
import '../../core/logging/app_log.dart';
import '../../core/network/campus_web_vpn.dart';
import '../../core/network/web_diagnostics.dart';
import 'library_api.dart';

/// 安工程图书馆超星 OPAC 读者个人中心内嵌页：支持查看当前借阅、历史借阅、续借与预约。
class LibraryReaderCenterPage extends StatefulWidget {
  const LibraryReaderCenterPage({super.key});

  @override
  State<LibraryReaderCenterPage> createState() =>
      _LibraryReaderCenterPageState();
}

class _LibraryReaderCenterPageState extends State<LibraryReaderCenterPage> {
  static final _log = AppLog.logger('mini_apps.library.reader_center');

  late final WebViewController _controller;
  late final WebDiagnostics _diagnostics;
  final _vpn = CampusWebVpn.instance.register(useCampusVpn: false);

  int _progress = 0;
  bool _canGoBack = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) {
            if (mounted) setState(() => _progress = p);
          },
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            if (uri == null ||
                (uri.scheme != 'http' && uri.scheme != 'https')) {
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onWebResourceError: (error) {
            _diagnostics.resourceError(error);
            if (error.isForMainFrame == false || !mounted) return;
            setState(() {
              _error = '图书馆读者中心加载失败，请检查网络后重试';
            });
          },
          onHttpError: (error) => _diagnostics.httpError(error),
          onPageStarted: (url) {
            _diagnostics.pageStarted(url);
            if (mounted && _error != null) {
              setState(() => _error = null);
            }
          },
          onUrlChange: (_) => unawaited(_refreshCanGoBack()),
          onPageFinished: (url) {
            _diagnostics.pageFinished(url);
            unawaited(_refreshCanGoBack());
          },
        ),
      );
    _diagnostics = WebDiagnostics(_controller, scope: 'library.reader_center');
    unawaited(_start());
  }

  Future<void> _start() async {
    try {
      await _diagnostics.attach();
    } catch (error, stackTrace) {
      _log.warning(
        'diagnostics.attach_failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
    await _vpn.prepare();
    if (!mounted) return;
    await _controller.loadRequest(LibraryApi.chaoxingPersonalCenterUri);
  }

  Future<void> _refreshCanGoBack() async {
    try {
      final can = await _controller.canGoBack();
      if (mounted && can != _canGoBack) {
        setState(() => _canGoBack = can);
      }
    } catch (_) {
      // 页面销毁时忽略状态查询。
    }
  }

  Future<void> _reload() async {
    setState(() => _error = null);
    await _controller.reload();
  }

  @override
  void dispose() {
    unawaited(_vpn.release());
    _diagnostics.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final scheme = Theme.of(context).colorScheme;
    return PopScope(
      canPop: !_canGoBack,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        final navigator = Navigator.of(context);
        unawaited(() async {
          if (await _controller.canGoBack()) {
            await _controller.goBack();
            await _refreshCanGoBack();
          } else if (mounted) {
            setState(() => _canGoBack = false);
            navigator.pop();
          }
        }());
      },
      child: Scaffold(
        backgroundColor: palette.pageBg,
        appBar: AppBar(
          title: const Text('读者个人中心'),
          actions: [
            IconButton(
              tooltip: '刷新',
              onPressed: _reload,
              icon: const Icon(Icons.refresh),
            ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(2),
            child: _progress < 100
                ? LinearProgressIndicator(
                    minHeight: 2,
                    value: _progress / 100,
                    color: scheme.primary,
                    backgroundColor: palette.rowDivider,
                  )
                : const SizedBox(height: 2),
          ),
        ),
        body: Column(
          children: [
            if (_error case final error?)
              Material(
                color: scheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.error_outline,
                        size: 18,
                        color: scheme.onErrorContainer,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          error,
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onErrorContainer,
                          ),
                        ),
                      ),
                      TextButton(onPressed: _reload, child: const Text('重试')),
                    ],
                  ),
                ),
              ),
            Expanded(child: WebViewWidget(controller: _controller)),
          ],
        ),
      ),
    );
  }
}
