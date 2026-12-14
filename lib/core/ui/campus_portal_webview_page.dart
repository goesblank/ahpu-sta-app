import 'dart:async';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../auth/passkey_store.dart';
import '../auth/portal_exceptions.dart';
import '../auth/portal_session.dart';
import '../auth/service_auth_spec.dart';
import '../colors.dart';
import '../config/campus_config.dart';
import '../logging/app_log.dart';
import '../navigation/app_navigation.dart';
import '../network/campus_net_detector.dart';
import '../network/campus_web_vpn.dart';
import '../network/vpn_http_adapter.dart' show CampusNetworkState;
import '../network/web_diagnostics.dart';
import '../network/webvpn_url_codec.dart';
import '../network/wxsmart_service_hall.dart';

/// 通用校内微应用内嵌承载页（经安工程微校园服务大厅 CAS 免密分发）。
///
/// 职责：
/// - 延迟初始化 WebView，未确认门户绑定态前不渲染无限循环加载动画，确保测试收敛；
/// - 纯 Dart 层先经 [WxsmartServiceHall] 拉取服务大厅目录并匹配目标微应用，
///   彻底绕开服务大厅网页端的微信绑定弹窗；
/// - 若目标微应用命名变化导致自动匹配未命中，展示原生分组目录选择器供用户点选，
///   并记住该 `functionCode` 下次直达；
/// - 校内直连、校外经 Enlink WebVPN `:10443` 双向规范化跳转并同步会话 Cookie；
/// - 使用 `PopScope` 遵循网页历史与 Android 预测性返回手势，并挂载 [WebDiagnostics]。
class CampusPortalWebViewPage extends StatefulWidget {
  const CampusPortalWebViewPage({
    super.key,
    required this.title,
    required this.preset,
    required this.diagnosticsScope,
    required this.guideIcon,
    required this.guideMessage,
    this.serviceHall,
    this.fallbackDirectUri,
  });

  /// 页面顶栏标题（如「移动教务」「图书馆座位预约」）。
  final String title;

  /// 服务大厅微应用匹配预设。
  final WxsmartAppPreset preset;

  /// 挂载给 [WebDiagnostics] 的独立诊断作用域。
  final String diagnosticsScope;

  /// 未绑定门户引导页展示的图标。
  final IconData guideIcon;

  /// 未绑定门户引导页说明文案。
  final String guideMessage;

  /// 可选注入的服务大厅客户端（测试或自定义场景使用）。
  final WxsmartServiceHall? serviceHall;

  /// 未绑定门户时点「直接打开网页登录」或兜底打开的原始入口，默认指向服务大厅首页。
  final Uri? fallbackDirectUri;

  /// 按当前校内外网络状态将目标地址转换为可直接加载的 URI。
  static Uri resolveRoutedUri(Uri origin, {required bool useWebVpn}) {
    if (origin.scheme.toLowerCase() == 'http' &&
        origin.host.toLowerCase() == CampusHosts.authserver.toLowerCase()) {
      return origin.replace(scheme: 'https');
    }
    final codec = WebVpnUrlCodec.instance;
    if (useWebVpn && codec.shouldProxyHost(origin.host)) {
      return codec.rewriteUri(origin);
    }
    return origin;
  }

  /// 是否为微信网页 OAuth 授权地址（在非微信 WebView 内无法完成授权）。
  static bool isWeChatOAuthUrl(String url) {
    final host = Uri.tryParse(url)?.host.toLowerCase();
    return host == 'open.weixin.qq.com';
  }

  /// 双向规范化 WebView 导航地址：
  /// 1) 若 Enlink `:10443` 把统一身份认证包装成代理地址，解包回直连 `https://<authserver>`
  ///    以便 WebView 携带已同步的 `CASTGC` 自动放行；
  /// 2) 若指向统一身份认证的明文 `http`，升级为 `https`；
  /// 3) 若 CAS 把微校园票据跳转改写到 `wxy` 网关（直连或已加 WebVPN 壳），还原回
  ///    `http://<wxsmart>` 并按当前网络环境决定是否套回 Enlink `:10443`，避免丢票循环；
  /// 4) 校外模式下若重定向落到未加壳的校内主机（如 `yd.xjwxt`、`wxsmart` 或内网 IP），
  ///    自动重写回 Enlink WebVPN `:10443` 代理路径；
  /// 其余无需改写的地址返回 null。
  static String? normalizeNavigationUrl(
    String url, {
    required bool useWebVpn,
  }) {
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
      if (!codec.isWebVpnUri(restored) &&
          restored.host.toLowerCase() == CampusHosts.wxy.toLowerCase() &&
          restored.path.startsWith('/microcampus/')) {
        final wxsmartUri = AhpuWxsmartSpec.normalizeCasLandingUri(restored);
        return resolveRoutedUri(wxsmartUri, useWebVpn: useWebVpn).toString();
      }
      return null;
    }
    final scheme = uri.scheme.toLowerCase();
    if (scheme == 'http' &&
        uri.host.toLowerCase() == CampusHosts.authserver.toLowerCase()) {
      return uri.replace(scheme: 'https').toString();
    }
    if ((scheme == 'http' || scheme == 'https') &&
        uri.host.toLowerCase() == CampusHosts.wxy.toLowerCase() &&
        uri.path.startsWith('/microcampus/')) {
      final wxsmartUri = AhpuWxsmartSpec.normalizeCasLandingUri(uri);
      return resolveRoutedUri(wxsmartUri, useWebVpn: useWebVpn).toString();
    }
    if (useWebVpn &&
        (scheme == 'http' || scheme == 'https') &&
        codec.shouldProxyHost(uri.host)) {
      return codec.rewriteUri(uri).toString();
    }
    return null;
  }

  @override
  State<CampusPortalWebViewPage> createState() =>
      _CampusPortalWebViewPageState();
}

/// 追踪 WebView 逻辑浏览栈，吸收入口自动重定向并阻断「返回→反弹」死循环。
///
/// 例如座位预约入口 `/tsgintf/main2/index` 打开后会立刻自动跳转到
/// `/tsgintf/wechat/seat/html/notice.html?version=2.2`；若直接信任
/// `WebViewController.canGoBack()`，按返回会退回 `main2/index` 并瞬间再次弹回
/// `notice.html`，导致需要反复点击返回仍无法退出页面。
class WebViewBackTracker {
  WebViewBackTracker({
    this.autoRedirectWindow = const Duration(milliseconds: 1600),
    this.bounceBackWindow = const Duration(milliseconds: 1800),
  });

  /// 入口加载完成后，该时间窗内发生的自动跳转视为入口重定向，不计入可回退层级。
  final Duration autoRedirectWindow;

  /// 执行 `goBack()` 后，该时间窗内若又自动弹回原 URL，则判定为反弹死循环。
  final Duration bounceBackWindow;

  final List<String> _stack = [];
  DateTime? _lastPageFinishedAt;
  bool _hasSettledLanding = false;
  bool _pendingGoBack = false;
  String? _lastBackFromUrl;
  DateTime? _lastBackAt;

  /// 当前是否存在真正可回退的页面内历史（不含入口自动重定向跳数）。
  bool get canGoBack => _stack.length > 1;

  /// 当前位于逻辑栈顶的页面地址。
  String? get currentUrl => _stack.isEmpty ? null : _stack.last;

  /// 打开新入口（首次进入、切换微应用或点顶栏「回首页」）时重置逻辑栈。
  void resetForEntry(String url, {DateTime? at}) {
    final key = _canonical(url);
    _stack.clear();
    if (key.isNotEmpty) _stack.add(key);
    _lastPageFinishedAt = null;
    _hasSettledLanding = false;
    _pendingGoBack = false;
    _lastBackFromUrl = null;
    _lastBackAt = null;
  }

  /// 记录一次即将执行的网页内返回；若短时间内在同一页因反弹被重复触发，返回 true 表示应直接退出。
  bool recordBackAttempt({DateTime? at}) {
    final now = at ?? DateTime.now();
    final cur = currentUrl;
    if (cur != null &&
        _lastBackFromUrl == cur &&
        _lastBackAt != null &&
        now.difference(_lastBackAt!) <= bounceBackWindow) {
      _stack
        ..clear()
        ..add(cur);
      _pendingGoBack = false;
      _lastBackFromUrl = null;
      _lastBackAt = null;
      return true;
    }
    _pendingGoBack = true;
    _lastBackFromUrl = cur;
    _lastBackAt = now;
    return false;
  }

  /// 页面开始加载或 URL 变更（含 SPA Hash 路由）时更新逻辑栈。
  ///
  /// 若检测到 `goBack()` 后立刻被前页弹回原 URL，会截断死循环历史并返回 true。
  bool onNavigated(String url, {DateTime? at}) {
    final key = _canonical(url);
    if (key.isEmpty) return false;
    final now = at ?? DateTime.now();

    if (_stack.isEmpty) {
      _stack.add(key);
      return false;
    }

    if (!_pendingGoBack &&
        _lastBackFromUrl != null &&
        _lastBackAt != null &&
        now.difference(_lastBackAt!) <= bounceBackWindow &&
        key == _lastBackFromUrl) {
      final idx = _stack.indexOf(key);
      if (idx >= 0) {
        _stack.removeRange(0, idx);
      } else {
        _stack
          ..clear()
          ..add(key);
      }
      _lastBackFromUrl = null;
      _lastBackAt = null;
      return true;
    }

    if (_pendingGoBack) {
      _pendingGoBack = false;
      final existingIdx = _stack.lastIndexOf(key);
      if (existingIdx >= 0) {
        _stack.removeRange(existingIdx + 1, _stack.length);
      } else if (_stack.length > 1) {
        _stack.removeLast();
        _stack.add(key);
      } else {
        _stack[0] = key;
      }
      return false;
    }

    if (_stack.last == key) return false;

    final isAutoEntryRedirect =
        _stack.length == 1 &&
        (!_hasSettledLanding ||
            (_lastPageFinishedAt != null &&
                now.difference(_lastPageFinishedAt!) <= autoRedirectWindow));
    if (isAutoEntryRedirect) {
      _stack[0] = key;
      _lastPageFinishedAt = null;
      return false;
    }

    final prevIdx = _stack.lastIndexOf(key);
    if (prevIdx >= 0) {
      _stack.removeRange(prevIdx + 1, _stack.length);
      return false;
    }

    _stack.add(key);
    return false;
  }

  /// 页面加载完成时记录时间戳，用于区分自动重定向与用户停留后的主动跳转。
  void onPageFinished(String url, {DateTime? at}) {
    final key = _canonical(url);
    if (key.isEmpty) return;
    final now = at ?? DateTime.now();
    if (_stack.isEmpty) {
      _stack.add(key);
    } else if (_stack.length == 1 && !_hasSettledLanding) {
      _stack[0] = key;
    }
    _lastPageFinishedAt = now;
    _hasSettledLanding = true;
  }

  static String _canonical(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed == 'about:blank') return '';
    return trimmed;
  }
}

class _CampusPortalWebViewPageState extends State<CampusPortalWebViewPage> {
  static final _log = AppLog.logger('core.ui.campus_portal_webview');

  WebViewController? _controller;
  WebDiagnostics? _diagnostics;
  final _vpn = CampusWebVpn.instance.register(useCampusVpn: false);
  final _searchController = TextEditingController();
  final _backTracker = WebViewBackTracker();

  bool? _portalBound;
  bool _preparing = false;
  bool _canGoBack = false;
  bool _useWebVpn = false;
  bool _showingPicker = false;
  bool _needsRebind = false;
  int _progress = 0;
  int _loadGeneration = 0;
  Uri? _entryUri;
  WxsmartCatalog? _catalog;
  WxsmartAppItem? _activeItem;
  String? _error;
  String _searchQuery = '';

  WxsmartServiceHall get _hall =>
      widget.serviceHall ?? WxsmartServiceHall.instance;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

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
            if (CampusPortalWebViewPage.isWeChatOAuthUrl(request.url)) {
              if (mounted) {
                setState(() {
                  _error = '已拦截微信授权跳转，请使用顶栏「切换入口」或直接刷新重试';
                });
              }
              return NavigationDecision.prevent;
            }
            final uri = Uri.tryParse(request.url);
            if (uri == null ||
                (uri.scheme != 'http' && uri.scheme != 'https')) {
              return NavigationDecision.prevent;
            }
            final normalized = CampusPortalWebViewPage.normalizeNavigationUrl(
              request.url,
              useWebVpn: _useWebVpn,
            );
            if (normalized != null) {
              unawaited(
                created.loadRequest(Uri.parse(normalized)).catchError((_) {}),
              );
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onWebResourceError: (error) {
            _diagnostics?.resourceError(error);
            if (error.isForMainFrame == false || !mounted) return;
            final url = error.url;
            if (url != null) {
              final normalized = CampusPortalWebViewPage.normalizeNavigationUrl(
                url,
                useWebVpn: _useWebVpn,
              );
              if (normalized != null) {
                unawaited(
                  created.loadRequest(Uri.parse(normalized)).catchError((_) {}),
                );
                return;
              }
            }
            setState(() {
              _error = '${widget.title}加载失败，请检查网络或切换校内外选路后重试';
            });
          },
          onHttpError: (error) => _diagnostics?.httpError(error),
          onPageStarted: (url) {
            _diagnostics?.pageStarted(url);
            _backTracker.onNavigated(url);
            if (mounted &&
                (_error != null || (_canGoBack && !_backTracker.canGoBack))) {
              setState(() {
                _error = null;
                if (!_backTracker.canGoBack) _canGoBack = false;
              });
            }
            unawaited(_refreshCanGoBack());
          },
          onUrlChange: (change) {
            final url = change.url;
            if (url != null) {
              _backTracker.onNavigated(url);
              if (mounted && _canGoBack && !_backTracker.canGoBack) {
                setState(() => _canGoBack = false);
              }
            }
            unawaited(_refreshCanGoBack());
          },
          onPageFinished: (url) {
            _diagnostics?.pageFinished(url);
            _backTracker.onPageFinished(url);
            unawaited(_refreshCanGoBack());
          },
        ),
      );
    _controller = created;
    _diagnostics = WebDiagnostics(created, scope: widget.diagnosticsScope);
    return created;
  }

  Future<void> _start({
    bool allowUnbound = false,
    bool forceRefreshCatalog = false,
  }) async {
    final gen = ++_loadGeneration;
    var bound = false;
    try {
      bound = await PasskeyStore.read() != null;
    } catch (_) {
      bound = false;
    }
    if (!mounted || gen != _loadGeneration) return;
    if (!bound && !allowUnbound) {
      setState(() {
        _portalBound = false;
        _preparing = false;
        _showingPicker = false;
        _error = null;
        _needsRebind = false;
      });
      return;
    }

    setState(() {
      _portalBound = true;
      _preparing = true;
      _showingPicker = false;
      _error = null;
      _needsRebind = false;
    });

    await _vpn.prepare();
    if (!mounted || gen != _loadGeneration) return;

    final netState = await CampusNetDetector.instance.detect();
    if (!mounted || gen != _loadGeneration) return;
    _useWebVpn = netState != CampusNetworkState.onCampus;

    if (!bound) {
      final fallback =
          widget.fallbackDirectUri ?? WxsmartServiceHall.hallIndexUri;
      await _openUriInWebView(
        fallback,
        syncPortalCookies: false,
        generation: gen,
      );
      return;
    }

    // 校外先尝试预热 Enlink WebVPN 网关会话，失败时不阻断主流程。
    if (_useWebVpn) {
      try {
        await PortalSession.instance
            .ensureLoggedIn(PortalServices.webvpn)
            .timeout(const Duration(seconds: 12));
      } catch (error, stackTrace) {
        _log.warning(
          'webvpn.warmup_failed',
          error: error,
          stackTrace: stackTrace,
          fields: {'slot_id': widget.preset.slotId},
        );
      }
      if (!mounted || gen != _loadGeneration) return;
    }

    try {
      final catalog = await _hall.loadCatalog(
        forceRefresh: forceRefreshCatalog,
      );
      if (!mounted || gen != _loadGeneration) return;
      _catalog = catalog;
      final savedCode = await WxsmartSelectionStore.read(widget.preset.slotId);
      if (!mounted || gen != _loadGeneration) return;
      final matched = widget.preset.match(
        catalog.items,
        preferredFunctionCode: savedCode,
      );
      final targetUri = matched?.resolvedWebUri;
      if (matched != null && targetUri != null) {
        _activeItem = matched;
        await _openUriInWebView(
          targetUri,
          syncPortalCookies: true,
          generation: gen,
        );
      } else {
        setState(() {
          _preparing = false;
          _showingPicker = true;
          _error = null;
        });
      }
    } on PortalCredentialError catch (e) {
      if (!mounted || gen != _loadGeneration) return;
      setState(() {
        _preparing = false;
        _needsRebind = true;
        _error = e.message;
      });
    } on PortalException catch (e) {
      if (!mounted || gen != _loadGeneration) return;
      setState(() {
        _preparing = false;
        _error = e.message;
      });
    } catch (error, stackTrace) {
      _log.warning(
        'wxsmart.entry.resolve_failed',
        error: error,
        stackTrace: stackTrace,
        fields: {'slot_id': widget.preset.slotId},
      );
      if (!mounted || gen != _loadGeneration) return;
      setState(() {
        _preparing = false;
        _error = '获取服务大厅入口失败，请重试或直接打开服务大厅网页';
      });
    }
  }

  Future<void> _openUriInWebView(
    Uri directUri, {
    required bool syncPortalCookies,
    required int generation,
  }) async {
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
    if (!mounted || generation != _loadGeneration) return;
    final routedUri = CampusPortalWebViewPage.resolveRoutedUri(
      directUri,
      useWebVpn: _useWebVpn,
    );
    _entryUri = routedUri;
    _backTracker.resetForEntry(routedUri.toString());

    if (syncPortalCookies) {
      final wxsmartDirect = 'http://${CampusHosts.wxsmart}/';
      final wxsmartApiDirect = 'http://${CampusHosts.wxsmart}/microcampus/';
      final wxsmartRouted = CampusPortalWebViewPage.resolveRoutedUri(
        Uri.parse(wxsmartDirect),
        useWebVpn: _useWebVpn,
      ).toString();
      final wxsmartApiRouted = CampusPortalWebViewPage.resolveRoutedUri(
        Uri.parse(wxsmartApiDirect),
        useWebVpn: _useWebVpn,
      ).toString();
      try {
        await PortalSession.instance.syncToWebView([
          'https://${CampusHosts.authserver}/authserver/login',
          'https://${CampusHosts.webvpn}/',
          'https://${CampusHosts.webvpn}:$kWebVpnProxyPort/',
          wxsmartDirect,
          wxsmartApiDirect,
          wxsmartRouted,
          wxsmartApiRouted,
          directUri.toString(),
          routedUri.toString(),
        ]);
      } catch (error, stackTrace) {
        _log.warning(
          'cookies.sync_failed',
          error: error,
          stackTrace: stackTrace,
          fields: {'slot_id': widget.preset.slotId},
        );
      }
    }

    if (!mounted || generation != _loadGeneration) return;
    setState(() {
      _preparing = false;
      _showingPicker = false;
      _canGoBack = false;
      _error = null;
    });
    await controller.loadRequest(routedUri);
  }

  Future<void> _selectCatalogItem(WxsmartAppItem item) async {
    final target = item.resolvedWebUri;
    if (target == null) return;
    final gen = ++_loadGeneration;
    setState(() {
      _preparing = true;
      _showingPicker = false;
      _activeItem = item;
      _error = null;
    });
    await WxsmartSelectionStore.write(widget.preset.slotId, item.functionCode);
    if (!mounted || gen != _loadGeneration) return;
    await _openUriInWebView(
      target,
      syncPortalCookies: true,
      generation: gen,
    );
  }

  Future<void> _openRawServiceHall() async {
    final gen = ++_loadGeneration;
    setState(() {
      _preparing = true;
      _showingPicker = false;
      _error = null;
    });
    // 若尚未建立微校园会话，直接打开 CAS 入口 /usercas/wapLogin 触发顶层登录，
    // 避免直接进 index.html 导致页面 XHR 静默跳登录页而无法进入大厅。
    final target = _catalog == null
        ? Uri.parse(PortalServices.wxsmart)
        : WxsmartServiceHall.hallIndexUri;
    await _openUriInWebView(
      target,
      syncPortalCookies: _portalBound == true,
      generation: gen,
    );
  }

  Future<void> _goBindPortal() async {
    await AppNavigation.push(context, '/portal-bind');
    if (!mounted) return;
    await _start(forceRefreshCatalog: true);
  }

  Future<void> _refreshCanGoBack() async {
    final controller = _controller;
    if (controller == null) return;
    try {
      final webCan = await controller.canGoBack();
      final can = webCan && _backTracker.canGoBack && _error == null;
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
      await _start(forceRefreshCatalog: true);
      return;
    }
    ++_loadGeneration;
    _backTracker.resetForEntry(uri.toString());
    setState(() {
      _showingPicker = false;
      _canGoBack = false;
      _error = null;
    });
    await controller.loadRequest(uri);
  }

  Future<void> _reload() async {
    if (_showingPicker || _controller == null) {
      await _start(forceRefreshCatalog: true);
      return;
    }
    setState(() => _error = null);
    await _controller!.reload();
  }

  void _togglePicker() {
    if (_catalog == null) {
      unawaited(_start(forceRefreshCatalog: true));
      return;
    }
    setState(() => _showingPicker = !_showingPicker);
  }

  @override
  void dispose() {
    _searchController.dispose();
    unawaited(_vpn.release());
    _diagnostics?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final scheme = Theme.of(context).colorScheme;
    final controller = _controller;
    final canDismissPickerToWeb = _showingPicker && controller != null;
    final canWebBack =
        _canGoBack && _backTracker.canGoBack && _error == null && !_preparing;
    return PopScope(
      canPop: !canDismissPickerToWeb && !canWebBack,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_showingPicker && _controller != null) {
          setState(() => _showingPicker = false);
          return;
        }
        final navigator = Navigator.of(context);
        final active = _controller;
        if (active == null || _error != null || !_backTracker.canGoBack) {
          if (mounted) {
            setState(() => _canGoBack = false);
            navigator.pop();
          }
          return;
        }
        if (_backTracker.recordBackAttempt()) {
          if (mounted) {
            setState(() => _canGoBack = false);
            navigator.pop();
          }
          return;
        }
        unawaited(() async {
          if (await active.canGoBack() && _backTracker.canGoBack) {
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
          title: Text(widget.title),
          actions: [
            if (_portalBound == true) ...[
              if (_catalog != null)
                IconButton(
                  tooltip: _showingPicker ? '返回当前页面' : '切换服务入口',
                  onPressed: _preparing ? null : _togglePicker,
                  icon: Icon(
                    _showingPicker
                        ? Icons.close_rounded
                        : Icons.apps_outlined,
                  ),
                ),
              if (!_showingPicker && controller != null)
                IconButton(
                  tooltip: '返回入口首页',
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
                    !_showingPicker &&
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
            : _showingPicker
            ? _buildCatalogPicker(context, palette)
            : _buildWebBody(context, palette, scheme, controller),
      ),
    );
  }

  Widget _buildWebBody(
    BuildContext context,
    AppPalette palette,
    ColorScheme scheme,
    WebViewController? controller,
  ) {
    if (!_preparing && controller == null && _error != null) {
      return _buildResolveError(context, palette);
    }
    return Column(
      children: [
        if (_error case final error?)
          Material(
            color: scheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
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
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        '正在连接${widget.title}…',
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
    );
  }

  Widget _buildResolveError(BuildContext context, AppPalette palette) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              _needsRebind ? Icons.gpp_maybe_outlined : Icons.wifi_off_outlined,
              size: 42,
              color: palette.hint,
            ),
            const SizedBox(height: 14),
            Text(
              _error ?? '连接失败，请重试',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: palette.labelText,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 20),
            if (_needsRebind)
              FilledButton(
                onPressed: _goBindPortal,
                child: const Text('去重新绑定统一门户'),
              )
            else
              FilledButton(
                onPressed: () => _start(forceRefreshCatalog: true),
                child: const Text('重试'),
              ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _openRawServiceHall,
              child: const Text('直接打开服务大厅网页'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCatalogPicker(BuildContext context, AppPalette palette) {
    final catalog = _catalog;
    final query = _searchQuery.trim().toLowerCase();
    final grouped = catalog?.usableByCategory ?? const {};
    final filtered = <MapEntry<String, List<WxsmartAppItem>>>[];
    for (final entry in grouped.entries) {
      final matched = [
        for (final item in entry.value)
          if (query.isEmpty ||
              item.functionName.toLowerCase().contains(query) ||
              entry.key.toLowerCase().contains(query))
            item,
      ];
      if (matched.isNotEmpty) {
        filtered.add(MapEntry(entry.key, matched));
      }
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _activeItem == null
                    ? '请选择「${widget.preset.displayName}」对应的服务入口（选中后将自动记住，下次直接进入）'
                    : '当前入口：${_activeItem!.functionName}，可随时切换并记住新入口',
                style: TextStyle(
                  fontSize: 12,
                  color: palette.hint,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _searchController,
                onChanged: (value) => setState(() => _searchQuery = value),
                decoration: InputDecoration(
                  hintText: '搜索服务名称，如 教务 / 座位 / 预约',
                  prefixIcon: const Icon(Icons.search, size: 20),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          tooltip: '清空',
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
                          },
                          icon: const Icon(Icons.clear, size: 18),
                        )
                      : null,
                  isDense: true,
                  filled: true,
                  fillColor: palette.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: palette.rowDivider),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: palette.rowDivider),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '未找到匹配的服务项',
                        style: TextStyle(
                          fontSize: 14,
                          color: palette.labelText,
                        ),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: _openRawServiceHall,
                        child: const Text('直接打开服务大厅网页'),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  itemCount: filtered.length + 1,
                  itemBuilder: (context, index) {
                    if (index == filtered.length) {
                      return Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Center(
                          child: TextButton(
                            onPressed: _openRawServiceHall,
                            child: const Text('都没找到？直接打开完整服务大厅网页'),
                          ),
                        ),
                      );
                    }
                    final section = filtered[index];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 6,
                            ),
                            child: Text(
                              section.key,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: palette.hint,
                              ),
                            ),
                          ),
                          Material(
                            color: palette.surface,
                            borderRadius: BorderRadius.circular(12),
                            clipBehavior: Clip.antiAlias,
                            child: Column(
                              children: [
                                for (var i = 0; i < section.value.length; i++) ...[
                                  if (i > 0)
                                    Divider(
                                      height: 1,
                                      indent: 16,
                                      endIndent: 16,
                                      color: palette.rowDivider,
                                    ),
                                  _buildCatalogTile(
                                    section.value[i],
                                    palette,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildCatalogTile(WxsmartAppItem item, AppPalette palette) {
    final isCurrent = _activeItem?.functionCode == item.functionCode;
    return ListTile(
      dense: true,
      title: Text(
        item.functionName,
        style: TextStyle(
          fontSize: 14,
          color: palette.titleText,
          fontWeight: isCurrent ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
      trailing: Icon(
        isCurrent ? Icons.check_circle_outline : Icons.chevron_right,
        size: 18,
        color: isCurrent
            ? Theme.of(context).colorScheme.primary
            : palette.hint,
      ),
      onTap: () => unawaited(_selectCatalogItem(item)),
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
              widget.guideIcon,
              size: 44,
              color: palette.hint.withValues(alpha: 0.7),
            ),
            const SizedBox(height: 14),
            Text(
              widget.guideMessage,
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
