import 'dart:async';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/auth/passkey_store.dart';
import '../../core/auth/portal_session.dart';
import '../../core/colors.dart';
import '../../core/config/campus_config.dart';
import '../../core/logging/app_log.dart';
import '../../core/navigation/app_navigation.dart';
import '../../core/network/campus_net_detector.dart';
import '../../core/network/campus_web_vpn.dart';
import '../../core/network/vpn_http_adapter.dart' show CampusNetworkState;
import '../../core/network/web_diagnostics.dart';
import '../../core/network/webvpn_url_codec.dart';

/// 安工程移动教务内嵌页（空教室查询入口）。
///
/// 校内直连 `http://<mobileJwxt>/app-web/#/tabs/home`，校外自动经 Enlink WebVPN
/// `:10443` 代理访问，并预先把统一门户与 WebVPN 会话 Cookie 同步进 WebView；
/// 同时挂载 [WebDiagnostics] 观察 XHR/fetch，供后续升级纯原生空教室查询使用。
class FreeClassroomMobilePage extends StatefulWidget {
  const FreeClassroomMobilePage({super.key});

  /// 移动教务校内原始入口地址。
  static Uri get directEntryUri =>
      Uri.parse('http://${CampusHosts.mobileJwxt}/app-web/#/tabs/home');

  /// 根据当前网络环境解析移动教务加载地址（校外经 Enlink WebVPN 重写）。
  static Uri resolveEntryUri({required bool useWebVpn}) {
    final origin = directEntryUri;
    return useWebVpn ? WebVpnUrlCodec.instance.rewriteUri(origin) : origin;
  }

  /// 规范化导航地址：
  /// 1) 若 Enlink `:10443` 把统一身份认证包装成代理地址，解包回直连 `https://<authserver>`
  ///    以便 WebView 携带已同步的 `CASTGC` 自动放行；
  /// 2) 若指向统一身份认证的明文 `http`，升级为 `https`；
  /// 其余无需改写的地址返回 null。
  @visibleForTesting
  static String? normalizeNavigationUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return null;
    final codec = WebVpnUrlCodec.instance;
    if (codec.isWebVpnUri(uri)) {
      final restored = codec.restoreUri(uri);
      if (!codec.isWebVpnUri(restored) &&
          restored.host.toLowerCase() ==
              CampusHosts.authserver.toLowerCase() &&
          restored.path.startsWith('/authserver/')) {
        return Uri(
          scheme: 'https',
          host: restored.host,
          path: restored.path,
          query: restored.hasQuery ? restored.query : null,
          fragment: restored.hasFragment ? restored.fragment : null,
        ).toString();
      }
      return null;
    }
    if (uri.scheme == 'http' &&
        uri.host.toLowerCase() == CampusHosts.authserver.toLowerCase()) {
      return uri.replace(scheme: 'https').toString();
    }
    return null;
  }

  @override
  State<FreeClassroomMobilePage> createState() =>
      _FreeClassroomMobilePageState();
}

class _FreeClassroomMobilePageState extends State<FreeClassroomMobilePage> {
  static final _log = AppLog.logger('mini_apps.free_classroom.mobile');

  WebViewController? _controller;
  WebDiagnostics? _diagnostics;
  final _vpn = CampusWebVpn.instance.register(useCampusVpn: false);

  bool? _portalBound;
  bool _preparing = false;
  bool _canGoBack = false;
  int _progress = 0;
  Uri? _entryUri;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  /// 仅在确认进入网页视图时按需初始化 WebViewController，
  /// 避免未绑定门户展示引导页或测试环境无平台实现时提前构造 WebView。
  WebViewController _ensureController() {
    final existing = _controller;
    if (existing != null) return existing;
    late final WebViewController created;
    created = WebViewController()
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
            final normalized = FreeClassroomMobilePage.normalizeNavigationUrl(
              request.url,
            );
            if (normalized != null) {
              unawaited(created.loadRequest(Uri.parse(normalized)));
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onWebResourceError: (error) {
            _diagnostics?.resourceError(error);
            if (error.isForMainFrame == false || !mounted) return;
            final url = error.url;
            if (url != null) {
              final normalized = FreeClassroomMobilePage.normalizeNavigationUrl(
                url,
              );
              if (normalized != null) {
                unawaited(created.loadRequest(Uri.parse(normalized)));
                return;
              }
            }
            setState(() {
              _error = '移动教务加载失败，请检查网络或切换校内外选路后重试';
            });
          },
          onHttpError: (error) => _diagnostics?.httpError(error),
          onPageStarted: (url) {
            _diagnostics?.pageStarted(url);
            if (mounted && _error != null) {
              setState(() => _error = null);
            }
          },
          onUrlChange: (_) => unawaited(_refreshCanGoBack()),
          onPageFinished: (url) {
            _diagnostics?.pageFinished(url);
            unawaited(_refreshCanGoBack());
          },
        ),
      );
    _controller = created;
    _diagnostics = WebDiagnostics(created, scope: 'free_classroom.mobile');
    return created;
  }

  Future<void> _start({bool allowUnbound = false}) async {
    var bound = false;
    try {
      bound = await PasskeyStore.read() != null;
    } catch (_) {
      bound = false;
    }
    if (!mounted) return;
    if (!bound && !allowUnbound) {
      setState(() {
        _portalBound = false;
        _preparing = false;
        _error = null;
      });
      return;
    }
    setState(() {
      _portalBound = true;
      _preparing = true;
      _error = null;
    });

    final controller = _ensureController();
    try {
      await _diagnostics?.attach();
    } catch (error, stackTrace) {
      _log.warning(
        'diagnostics.attach_failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
    await _vpn.prepare();
    if (!mounted) return;

    final netState = await CampusNetDetector.instance.detect();
    final useWebVpn = netState != CampusNetworkState.onCampus;
    final entryUri = FreeClassroomMobilePage.resolveEntryUri(
      useWebVpn: useWebVpn,
    );
    _entryUri = entryUri;

    if (bound) {
      // 校外先尝试建立 WebVPN 网关会话并同步 Cookie，尽量免去二次输密码；
      // 失败时不阻塞打开，用户仍可在网页内直接完成认证。
      if (useWebVpn) {
        try {
          await PortalSession.instance
              .ensureLoggedIn(PortalServices.webvpn)
              .timeout(const Duration(seconds: 12));
        } catch (error, stackTrace) {
          _log.warning(
            'webvpn.warmup_failed',
            error: error,
            stackTrace: stackTrace,
            fields: {'stage': 'free_classroom.mobile_warmup'},
          );
        }
      }
      try {
        await PortalSession.instance.syncToWebView([
          'https://${CampusHosts.authserver}/authserver/login',
          'https://${CampusHosts.webvpn}/',
          'https://${CampusHosts.webvpn}:$kWebVpnProxyPort/',
          entryUri.toString(),
        ]);
      } catch (error, stackTrace) {
        _log.warning(
          'cookies.sync_failed',
          error: error,
          stackTrace: stackTrace,
          fields: {'stage': 'free_classroom.mobile_sync'},
        );
      }
    }

    if (!mounted) return;
    setState(() => _preparing = false);
    await controller.loadRequest(entryUri);
  }

  Future<void> _goBindPortal() async {
    await AppNavigation.push(context, '/portal-bind');
    if (!mounted) return;
    await _start();
  }

  Future<void> _refreshCanGoBack() async {
    final controller = _controller;
    if (controller == null) return;
    try {
      final can = await controller.canGoBack();
      if (mounted && can != _canGoBack) {
        setState(() => _canGoBack = can);
      }
    } catch (_) {
      // 页面销毁时忽略状态查询。
    }
  }

  Future<void> _goHome() async {
    final uri = _entryUri;
    final controller = _controller;
    if (uri == null || controller == null) {
      await _start(allowUnbound: true);
      return;
    }
    setState(() => _error = null);
    await controller.loadRequest(uri);
  }

  Future<void> _reload() async {
    final controller = _controller;
    if (controller == null) return;
    setState(() => _error = null);
    await controller.reload();
  }

  @override
  void dispose() {
    unawaited(_vpn.release());
    _diagnostics?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final scheme = Theme.of(context).colorScheme;
    final controller = _controller;
    return PopScope(
      canPop: !_canGoBack,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        final navigator = Navigator.of(context);
        final active = _controller;
        if (active == null) {
          if (mounted) {
            setState(() => _canGoBack = false);
            navigator.pop();
          }
          return;
        }
        unawaited(() async {
          if (await active.canGoBack()) {
            await active.goBack();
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
          title: const Text('空教室'),
          actions: [
            if (_portalBound == true) ...[
              IconButton(
                tooltip: '返回移动教务首页',
                onPressed: _preparing ? null : _goHome,
                icon: const Icon(Icons.home_outlined),
              ),
              IconButton(
                tooltip: '刷新',
                onPressed: _preparing ? null : _reload,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(2),
            child:
                _portalBound == true &&
                    (_preparing || (controller != null && _progress < 100))
                ? LinearProgressIndicator(
                    minHeight: 2,
                    value: _preparing ? null : _progress / 100,
                    color: scheme.primary,
                    backgroundColor: palette.rowDivider,
                  )
                : const SizedBox(height: 2),
          ),
        ),
        body: _portalBound == null
            ? const SizedBox.shrink()
            : _portalBound == false
            ? _buildPortalGuide(context, palette)
            : Column(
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
                            TextButton(
                              onPressed: _reload,
                              child: const Text('重试'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  Expanded(
                    child: _preparing || controller == null
                        ? Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const SizedBox(
                                  width: 24,
                                  height: 24,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  '正在连接移动教务…',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: palette.labelText,
                                  ),
                                ),
                              ],
                            ),
                          )
                        : WebViewWidget(controller: controller),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildPortalGuide(BuildContext context, AppPalette palette) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.meeting_room_outlined,
              size: 44,
              color: palette.hint.withValues(alpha: 0.7),
            ),
            const SizedBox(height: 14),
            Text(
              '绑定安工程统一门户后，可自动免密进入移动教务查询空教室',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: palette.labelText,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _goBindPortal,
              child: const Text('去绑定统一门户'),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => _start(allowUnbound: true),
              child: const Text('直接打开网页登录'),
            ),
          ],
        ),
      ),
    );
  }
}
