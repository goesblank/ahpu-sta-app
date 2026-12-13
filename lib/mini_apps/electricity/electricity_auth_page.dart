import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/auth/webview_cookie_bridge.dart';
import '../../core/colors.dart';
import '../../core/config/campus_config.dart';
import '../../core/logging/app_log.dart';
import '../../core/network/campus_web_vpn.dart';
import '../../core/network/web_diagnostics.dart';
import 'electricity_api.dart';
import 'electricity_store.dart';

/// 安工程校园一卡通服务大厅授权页：引导用户登录 `tysf:8053` 并进入电控查询，
/// 完成后校验 `:8063` 的 `JSESSIONID` 并同步到本机门户 Cookie 仓库。
class ElectricityAuthPage extends StatefulWidget {
  const ElectricityAuthPage({super.key});

  /// 校验从 WebView CookieManager 读取的 Cookie 头中是否包含非空 `JSESSIONID`。
  @visibleForTesting
  static bool hasElecJsessionId(String? cookieHeader) {
    if (cookieHeader == null || cookieHeader.trim().isEmpty) return false;
    final cookies = WebViewCookieBridge.parseCookieHeader(cookieHeader);
    return cookies.any(
      (c) =>
          c.name.toUpperCase() == 'JSESSIONID' && c.value.trim().isNotEmpty,
    );
  }

  @override
  State<ElectricityAuthPage> createState() => _ElectricityAuthPageState();
}

class _ElectricityAuthPageState extends State<ElectricityAuthPage> {
  static final _log = AppLog.logger('electricity.auth');
  static final _ipv4Pattern = RegExp(r'^\d{1,3}(?:\.\d{1,3}){3}$');

  late final WebViewController _controller;
  late final WebDiagnostics _diagnostics;
  final _vpn = CampusWebVpn.instance.register(useCampusVpn: false);

  int _progress = 0;
  bool _syncing = false;
  bool _finished = false;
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
            if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
              return NavigationDecision.prevent;
            }
            if ((uri.port == 8053 || uri.port == 8063) &&
                _ipv4Pattern.hasMatch(uri.host)) {
              final rewritten = uri.replace(host: CampusHosts.tysf);
              unawaited(_controller.loadRequest(rewritten));
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onWebResourceError: (error) {
            _diagnostics.resourceError(error);
            if (error.isForMainFrame == false || !mounted) return;
            setState(() {
              _error = '一卡通页面加载失败，请检查网络连接后重试';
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
    _diagnostics = WebDiagnostics(_controller, scope: 'electricity.auth');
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
    await _controller.loadRequest(ElectricityApi.ahpuCardPortalUri);
  }

  Future<void> _refreshCanGoBack() async {
    try {
      final can = await _controller.canGoBack();
      if (mounted && can != _canGoBack) {
        setState(() => _canGoBack = can);
      }
    } catch (_) {
      // 页面销毁过程中忽略状态查询。
    }
  }

  @override
  void dispose() {
    unawaited(_vpn.release());
    _diagnostics.dispose();
    super.dispose();
  }

  Future<void> _captureCardAccount() async {
    try {
      final raw = await _controller.runJavaScriptReturningResult('''
        (function() {
          var el = document.querySelector('input[name="account"], #account');
          if (el && el.value) return String(el.value);
          var text = document.body ? document.body.innerText : '';
          var m = text.match(/(?:账号|卡号)[：:\\s]*(\\d{4,12})/);
          return m ? m[1] : '';
        })();
      ''');
      final decoded = raw is String && raw.startsWith('"')
          ? jsonDecode(raw)
          : raw;
      if (decoded is String && decoded.trim().isNotEmpty) {
        await ElectricityStore.saveCardAccount(decoded.trim());
      }
    } catch (_) {
      // 无法提取卡号时保持默认空串，不影响 Tsm.html 查询。
    }
  }

  Future<void> _syncSession() async {
    if (_finished || _syncing) return;
    setState(() {
      _syncing = true;
      _error = null;
    });
    try {
      final tsmHeader = await WebViewCookieBridge.getCookieHeader(
        ElectricityApi.ahpuTsmApi.toString(),
      );
      final webHeader = await WebViewCookieBridge.getCookieHeader(
        'http://${CampusHosts.tysf}:8063/web/',
      );
      final hasElecSession =
          ElectricityAuthPage.hasElecJsessionId(tsmHeader) ||
          ElectricityAuthPage.hasElecJsessionId(webHeader);
      if (!mounted) return;
      if (!hasElecSession) {
        setState(() {
          _error = '尚未获取到电控页面会话，请先点击进入「电控缴费 / 电费查询」页面后再点完成授权';
        });
        return;
      }
      await _captureCardAccount();
      final count = await WebViewCookieBridge.syncUrlsToPortalStore([
        ElectricityApi.ahpuTsmApi.toString(),
        'http://${CampusHosts.tysf}:8063/web/',
        ElectricityApi.ahpuCardPortalUri.toString(),
      ]);
      if (!mounted) return;
      if (count == 0) {
        setState(() {
          _error = '尚未检测到一卡通会话，请先登录并进入「电控缴费/电费查询」页面';
        });
        return;
      }
      _finished = true;
      Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(() => _error = '同步会话失败，请重试');
      }
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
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
          title: const Text('一卡通电控授权'),
          actions: [
            TextButton(
              onPressed: _syncing ? null : _syncSession,
              child: const Text('完成授权'),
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
            Material(
              color: _error == null
                  ? scheme.primaryContainer
                  : scheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Icon(
                      _error == null ? Icons.info_outline : Icons.error_outline,
                      size: 18,
                      color: _error == null
                          ? scheme.onPrimaryContainer
                          : scheme.onErrorContainer,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _error ??
                            '请登录校园一卡通服务大厅并打开「电控缴费 / 电费查询」页面，随后点击右上角「完成授权」。',
                        style: const TextStyle(fontSize: 12, height: 1.4),
                      ),
                    ),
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
