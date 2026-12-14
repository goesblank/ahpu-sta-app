import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../../core/navigation/app_navigation.dart';
import '../../../core/app_info.dart';
import '../../../core/auth/ahpu_cas_login.dart';
import '../../../core/auth/passkey_bundle.dart';
import '../../../core/auth/passkey_store.dart';
import '../../../core/auth/portal_exceptions.dart';
import '../../../core/auth/portal_http.dart';
import '../../../core/auth/portal_session.dart';
import '../../../core/auth/service_auth_spec.dart';
import '../../../core/auth/webview_cookie_bridge.dart';
import '../../../core/config/campus_config.dart';
import '../../../core/colors.dart';
import '../../../core/html_table.dart';
import '../../../core/logging/app_log.dart';
import '../../../core/logging/diagnostic_error.dart';
import '../../../core/network/campus_net_detector.dart';
import '../../../core/network/campus_web_vpn.dart';
import '../../../core/network/web_diagnostics.dart';
import '../../../core/network/webvpn_url_codec.dart';
import '../../../core/ui/miuix_dialog.dart';
import 'portal_binding_actions.dart';

/// 「绑定统一门户」页：内嵌门户登录，登录后自动跳到「账户安全-通行密钥」，
/// 注入 assets/js/portal_passkey.js 完成软件 Passkey 注册，私钥包经
/// JavaScriptChannel 回传后存入安全存储。
class PortalBindPage extends StatefulWidget {
  const PortalBindPage({super.key, this.initialWebViewTab = false});

  final bool initialWebViewTab;

  // 网页补签直达官方 CAS 登录并回调 Enlink WebVPN，校内外均可完成验证码验证。
  static final portalHost = CampusHosts.authserver;
  static final portalUrl = AhpuCasLogin.buildLoginUrl(
    'https://${CampusHosts.authserver}',
    PortalServices.webvpn,
  );

  @override
  State<PortalBindPage> createState() => _PortalBindPageState();
}

class _PortalBindPageState extends State<PortalBindPage> {
  static final _log = AppLog.logger('shell.profile.portal_bind');

  static const _channelName = 'NuistPasskey';
  static const _scriptAsset = 'assets/js/portal_passkey.js';
  static const _vconsoleAsset = 'assets/js/vconsole.min.js';

  // 用桌面 UA 让门户走 PC 版页面，与参考脚本验证过的页面结构保持一致。
  static const _desktopUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36';

  late final WebViewController _controller;
  late final WebDiagnostics _diagnostics;
  late final AppLogSpan _bindingFlow;
  // 校园 VPN 依赖门户绑定，绑定页必须直连；从走 VPN 的小程序点「去绑定」进入时会清除代理。
  final _vpn = CampusWebVpn.instance.register(useCampusVpn: false);
  int _progress = 0;
  bool _finished = false;
  bool _useWebViewTab = false;
  bool _submittingPassword = false;
  bool _syncingWebView = false;
  bool _obscurePassword = true;
  final _studentIdController = TextEditingController();
  final _passwordController = TextEditingController();

  String _hint =
      '如触发图形/滑块验证码或更偏好扫码登录，可在此通过安工程统一身份认证官网完成登录。';
  String? _error;

  @override
  void initState() {
    super.initState();
    _useWebViewTab = widget.initialWebViewTab;
    unawaited(_prefillStudentId());
    _bindingFlow = _log.startSpan();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(_desktopUserAgent)
      ..addJavaScriptChannel(
        _channelName,
        onMessageReceived: (m) => _bindingFlow.run(() => _onMessage(m.message)),
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) => setState(() => _progress = p),
          onNavigationRequest: (request) {
            final https = _rewriteToHttps(request.url);
            if (https == null) return NavigationDecision.navigate;
            _controller.loadRequest(Uri.parse(https));
            return NavigationDecision.prevent;
          },
          onWebResourceError: (error) {
            _diagnostics.resourceError(error);
            // 服务端 302 到 http 时 shouldOverrideUrlLoading 可能拦不到，兜底改写。
            final url = error.url;
            if (error.isForMainFrame == false || url == null) return;
            final https = _rewriteToHttps(url);
            if (https != null) _controller.loadRequest(Uri.parse(https));
          },
          onHttpError: (error) => _diagnostics.httpError(error),
          onPageStarted: (url) => _diagnostics.pageStarted(url),
          // 登录后落到个人中心（URL 含 personCenter）就注入；跳到通行密钥页、
          // polyfill、等按钮都由脚本自己完成。URL 变化时也注入一次，尽量赶在
          // SPA 组件挂载前把 polyfill 装上；脚本自身幂等。
          onUrlChange: (change) {
            _injectIfPersonCenter(change.url);
            _maybeHandleAhpuWebLogin(change.url);
          },
          onPageFinished: (url) {
            _diagnostics.pageFinished(url);
            // 先装 vConsole 再跑注册脚本：让我们的 XHR/fetch 钩子留在最外层，
            // 拦截不被 vConsole 的网络面板挡在里面。
            _injectVConsole();
            _injectIfPersonCenter(url);
            _maybeHandleAhpuWebLogin(url);
          },
        ),
      );
    _diagnostics = WebDiagnostics(
      _controller,
      scope: 'shell.profile.portal_bind',
    );
    _start();
  }

  /// 指向门户的 http 地址返回对应的 https 地址，其余返回 null。
  static String? _rewriteToHttps(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'http') return null;
    if (uri.host != PortalBindPage.portalHost) return null;
    return uri.replace(scheme: 'https').toString();
  }

  Future<void> _prefillStudentId() async {
    final existing = await PasskeyStore.read();
    if (!mounted) return;
    final id = existing?.studentId;
    if (_studentIdController.text.isEmpty && id != null && id.isNotEmpty) {
      _studentIdController.text = id;
    }
  }

  Future<void> _start() async {
    // 刻意**不清** WebView 的 Cookie：门户那边还登录着的话，用户就不必再输一
    // 遍密码和验证码。残留的万一不是本人账号，顶部有「换个账号」可以退出，
    // 且注册通行密钥本身要过一次身份验证、绑完状态页还会把学号摆出来，绑错
    // 了看得见。
    await _bindingFlow.run(
      () => _log.operation('registration.open', () async {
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
        await _controller.loadRequest(Uri.parse(PortalBindPage.portalUrl));
      }),
    );
  }

  @override
  void dispose() {
    _studentIdController.dispose();
    _passwordController.dispose();
    unawaited(_vpn.release());
    _diagnostics.dispose();
    super.dispose();
  }

  /// 退出门户登录态，从头登一个别的账号。
  Future<void> _switchAccount() async {
    try {
      await WebViewCookieManager().clearCookies();
    } catch (error, stackTrace) {
      _log.warning(
        'account.clear_failed',
        error: error,
        stackTrace: stackTrace,
        fields: {'stage': 'registration.switch_account'},
      );
    }
    if (!mounted) return;
    setState(() {
      _error = null;
      _hint = '已退出登录，请用要绑定的账号重新登录';
    });
    await _bindingFlow.run(
      () => _log.operation(
        'registration.switch_account',
        () => _controller.loadRequest(Uri.parse(PortalBindPage.portalUrl)),
      ),
    );
  }

  void _injectIfPersonCenter(String? url) {
    if (url == null || _finished) return;
    if (url.toLowerCase().contains('personcenter')) _inject();
  }

  bool _isAhpuLoginCompletedUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    final host = uri.host.toLowerCase();
    final path = uri.path.toLowerCase();
    if (path.contains('/authserver/login')) return false;
    if (host == CampusHosts.webvpn.toLowerCase()) {
      if (AhpuWebVpnSpec.extractAccessToken(uri) != null) return true;
      if (path.contains('/enclient/start.html')) {
        final frag = uri.fragment.toLowerCase();
        if (frag.isEmpty || frag.contains('/login')) return false;
        return true;
      }
      return uri.port == kWebVpnProxyPort ||
          (!path.contains('/enclient/') && path.isNotEmpty && path != '/');
    }
    if (host == CampusHosts.ehall.toLowerCase()) {
      return !path.contains('/authserver/');
    }
    if (host == CampusHosts.jwxt.toLowerCase()) {
      return !path.endsWith('/login.action') && !path.contains('/authserver/');
    }
    return false;
  }

  void _maybeHandleAhpuWebLogin(String? url) {
    if (url == null ||
        !_useWebViewTab ||
        _finished ||
        _syncingWebView ||
        !_isAhpuLoginCompletedUrl(url)) {
      return;
    }
    unawaited(_completeWebViewBind(landedUrl: url));
  }

  Future<String?> _promptStudentIdForWebSession() {
    return showDialog<String>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: false,
      builder: (_) => WebSessionStudentIdDialog(
        initialStudentId: _studentIdController.text.trim(),
      ),
    );
  }

  /// 网页登录同步完 Cookie 并预热教务会话后，尝试从学籍页自动读取学号，
  /// 成功时免去手动输入弹窗；失败或超时时安全返回 null 回退弹窗。
  Future<String?> _tryFetchStudentIdFromJwxt() async {
    try {
      final http = PortalSession.instance.http;
      final detailUri = Uri.parse(
        'http://${CampusHosts.jwxt}/ahpu/stdDetail.action',
      );
      var res = await http.get(detailUri).timeout(const Duration(seconds: 8));
      if (PortalHttp.isRedirect(res.statusCode)) {
        res = await http
            .followRedirects(res)
            .timeout(const Duration(seconds: 8));
      }
      final status = res.statusCode ?? 0;
      if (status < 200 || status >= 300) return null;
      final html = '${res.data ?? ''}';
      final info = parseHtmlInfoTable(html, tableId: 'studentInfoTb');
      final map = info.isNotEmpty ? info : parseHtmlInfoTable(html);
      final id = (map['学号'] ?? '').trim();
      if (RegExp(r'^\d{6,20}$').hasMatch(id)) return id;
    } catch (_) {
      // 自动读取失败时不阻塞网页绑定流程，交由弹窗让用户确认学号。
    }
    return null;
  }

  Future<void> _completeWebViewBind({
    String? landedUrl,
    bool manual = false,
  }) async {
    if (_finished || _syncingWebView) return;
    setState(() {
      _syncingWebView = true;
      _error = null;
      _hint = '正在同步网页登录会话…';
    });
    try {
      final landedUri = landedUrl == null ? null : Uri.tryParse(landedUrl);
      final token = landedUri == null
          ? null
          : AhpuWebVpnSpec.extractAccessToken(landedUri);
      final hasCastgc = await WebViewCookieBridge.hasCookie(
        'https://${CampusHosts.authserver}/authserver/login',
        'CASTGC',
      );
      final hasWebVpn =
          await WebViewCookieBridge.hasCookie(
            'https://${CampusHosts.webvpn}:$kWebVpnProxyPort/',
            'access_token',
          ) ||
          await WebViewCookieBridge.hasCookie(
            'https://${CampusHosts.webvpn}/',
            'access_token',
          );
      if (!mounted) return;
      if (!hasCastgc && !hasWebVpn && (token == null || token.isEmpty)) {
        if (manual) {
          setState(() {
            _error = '尚未检测到统一身份认证登录状态，请先在下方网页完成账号与验证码登录';
          });
        } else {
          setState(() {
            _hint =
                '如触发图形/滑块验证码或更偏好扫码登录，可在此通过安工程统一身份认证官网完成登录。';
          });
        }
        return;
      }

      final synced = await WebViewCookieBridge.syncUrlsToPortalStore(
        [
          'https://${CampusHosts.authserver}/authserver/login',
          'https://${CampusHosts.authserver}/',
          'https://${CampusHosts.webvpn}/',
          'https://${CampusHosts.webvpn}:$kWebVpnProxyPort/',
        ],
        pathOverrides: const {
          'CASTGC': '/authserver',
          'access_token': '/',
          'GUESTSESSIONID': '/',
        },
      );
      if (!mounted) return;
      if (synced == 0 && (token == null || token.isEmpty)) {
        if (manual) {
          setState(() {
            _error = '尚未检测到登录会话，请先在下方网页完成统一身份认证登录';
          });
        } else {
          setState(() {
            _hint =
                '如触发图形/滑块验证码或更偏好扫码登录，可在此通过安工程统一身份认证官网完成登录。';
          });
        }
        return;
      }

      if (hasWebVpn || hasCastgc || (token != null && token.isNotEmpty)) {
        try {
          final http = PortalSession.instance.http;
          final warmupUri = WebVpnUrlCodec.instance.rewriteUri(
            Uri.parse('http://${CampusHosts.jwxt}/ahpu/login.action'),
          );
          final first = await http
              .get(warmupUri)
              .timeout(const Duration(seconds: 8));
          if (PortalHttp.isRedirect(first.statusCode)) {
            await http
                .followRedirects(first)
                .timeout(const Duration(seconds: 8));
          }
        } catch (_) {
          // 后续业务访问时仍可按 CASTGC 自动完成换票，此处不阻塞绑定完成。
        }
      }

      final typedId = _studentIdController.text.trim();
      final typedPwd = _passwordController.text;
      final validTypedId = RegExp(r'^\d{6,20}$').hasMatch(typedId);
      final existing = await PasskeyStore.read();
      final PasskeyBundle targetBundle;
      if (validTypedId && typedPwd.isNotEmpty) {
        targetBundle = PasskeyBundle.password(
          studentId: typedId,
          password: typedPwd,
          rpId: PortalBindPage.portalHost,
        );
      } else if (existing != null) {
        targetBundle = existing;
      } else if (validTypedId) {
        targetBundle = PasskeyBundle.webSession(
          studentId: typedId,
          rpId: PortalBindPage.portalHost,
        );
      } else {
        final autoId = await _tryFetchStudentIdFromJwxt();
        if (!mounted) return;
        final resolvedId = autoId ?? await _promptStudentIdForWebSession();
        if (resolvedId == null || !mounted) return;
        targetBundle = PasskeyBundle.webSession(
          studentId: resolvedId,
          rpId: PortalBindPage.portalHost,
        );
      }

      await PortalBindingActions.instance.bind(
        targetBundle,
        clearSession: false,
      );
      PortalSession.instance.credentialError.value = null;
      _finished = true;
      if (!mounted) return;
      await showMiuixInfoDialog(
        context,
        title: '绑定成功',
        message: '已完成网页登录并将会话同步到本机安全存储。',
        confirmLabel: '完成',
        dismissible: false,
      );
      if (mounted) AppNavigation.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() => _error = '同步网页会话失败，请点击重试或完成同步');
      }
    } finally {
      if (mounted) {
        setState(() => _syncingWebView = false);
      } else {
        _syncingWebView = false;
      }
    }
  }

  /// debug 构建解锁日志入口后往页面装一个 vConsole：手机右下角会出现绿色按钮，
  /// 能看页面自己的 console、网络请求、Element 和 Storage。release 不注入。
  ///
  /// runJavaScript 走 evaluateJavascript，不受页面 CSP 限制，所以直接把
  /// 整份源码丢进去执行，不用 <script src>。页面每次跳转都要重装，故放在
  /// onPageFinished；重复执行由 window.__vConsole 兜住。
  Future<void> _injectVConsole() async {
    if (!kDebugMode || !AppLog.diagnosticsVisible.value) return;
    try {
      final source = await rootBundle.loadString(_vconsoleAsset);
      if (!mounted) return;
      await _controller.runJavaScript(
        '$source\n'
        'window.__vConsole = window.__vConsole || new window.VConsole();',
      );
    } catch (error, stackTrace) {
      _log.warning(
        'vconsole.inject_failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  static String get _deviceName {
    final platform = switch (defaultTargetPlatform) {
      TargetPlatform.android => 'Android',
      TargetPlatform.iOS => 'iOS',
      final other => other.name,
    };

    const letters = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ';
    final random = Random.secure();
    final randomChar = List.generate(
      4,
      (_) => letters[random.nextInt(letters.length)],
    ).join();

    return '$kAppName($platform)_$randomChar';
  }

  Future<void> _inject() async {
    if (_finished) return;
    try {
      await _bindingFlow.run(
        () => _log.operation('registration.inject', () async {
          final script = (await rootBundle.loadString(_scriptAsset))
              .replaceFirst('__DEVICE_NAME__', jsonEncode(_deviceName))
              // 门户 origin 来自 campus_config，脚本里不写明文域名。
              .replaceFirst(
                '__PORTAL_ALLOWED_ORIGIN__',
                jsonEncode('https://${CampusHosts.authserver}'),
              );
          if (!mounted || _finished) return;
          await _controller.runJavaScript(script);
        }, successLevel: AppLogLevel.debug),
      );
    } catch (_) {
      if (mounted) setState(() => _error = '注册脚本未能加载，请重新打开绑定页面');
    }
  }

  void _onMessage(String raw) {
    if (_finished) return;
    final Map<String, dynamic> msg;
    try {
      msg = jsonDecode(raw) as Map<String, dynamic>;
    } catch (error, stackTrace) {
      _log.warning(
        'registration.message_invalid',
        error: error,
        stackTrace: stackTrace,
        fields: {
          'stage': 'registration.bridge',
          'reason_code': 'script_message_invalid',
          'secret_context': true,
        },
      );
      return;
    }
    switch (msg['type']) {
      case 'status':
        setState(() {
          _error = null;
          _hint = switch (msg['stage']) {
            'navigating' => '正在跳转到通行密钥页…',
            'waiting_page' => '等待页面加载…',
            'enabling_biometrics' => '正在开启生物识别登录…',
            'verifying' => '请在页面中完成身份验证（登录密码 + 验证码）',
            'registering' => '正在注册通行密钥…',
            _ => _hint,
          };
        });
      case 'error':
        _log.warning(
          'registration.script_failed',
          error: DiagnosticException(
            msg['message'] as String? ?? '注册脚本失败',
            code: 'registration_script_failed',
            stage: 'registration.script',
          ),
        );
        setState(() => _error = msg['message'] as String? ?? '未知错误');
      case 'success':
        _onSuccess(msg['bundle']);
      case 'log':
        // 脚本原文交给统一日志出口脱敏，固定事件用于筛选。
        final message = msg['message'];
        final fields = AppLog.scriptEventFields(
          message is String ? message : '',
        );
        _log.debug(
          'passkey.script.${fields['script_event']}',
          fields: {
            ...fields,
            'details': {'message': message},
          },
        );
    }
  }

  Future<void> _onSuccess(Object? raw) async {
    if (raw is! Map) {
      _log.warning(
        'registration.result_invalid',
        fields: {
          'reason_code': 'registration_bundle_not_object',
          'stage': 'registration.save',
        },
      );
      setState(() => _error = '注册结果格式异常');
      return;
    }
    _finished = true;
    final PasskeyBundle bundle;
    try {
      bundle = await _log.operation('registration.save', () async {
        final value = PasskeyBundle.fromJson({
          ...raw.cast<String, dynamic>(),
          'deviceName': _deviceName,
          'createdAt': DateTime.now().toIso8601String(),
        });
        await PortalBindingActions.instance.bind(value);
        return value;
      }, fields: const {'stage': 'registration.save', 'secret_context': true});
    } catch (_) {
      _finished = false;
      if (mounted) setState(() => _error = '绑定未完成，请重试');
      return;
    }
    if (!mounted) return;
    await showMiuixInfoDialog(
      context,
      title: '绑定成功',
      message: '已注册通行密钥「${bundle.deviceName}」并保存到本机安全存储。',
      confirmLabel: '完成',
      dismissible: false,
    );
    if (mounted) AppNavigation.pop(context, true);
  }

  void _retry() {
    setState(() {
      _error = null;
      _hint = '正在重新加载…';
    });
    _controller.reload();
  }

  Future<void> _submitPasswordBind({required bool verifyOnline}) async {
    final studentId = _studentIdController.text.trim();
    final password = _passwordController.text;
    if (!RegExp(r'^\d{6,20}$').hasMatch(studentId)) {
      setState(() => _error = '请输入正确的学号（6-20 位数字）');
      return;
    }
    if (password.isEmpty) {
      setState(() => _error = '请输入统一身份认证密码');
      return;
    }
    setState(() {
      _error = null;
      _submittingPassword = true;
    });
    final bundle = PasskeyBundle.password(
      studentId: studentId,
      password: password,
      rpId: PortalBindPage.portalHost,
    );
    PasskeyBundle? previous;
    var swappedForVerify = false;
    try {
      if (!verifyOnline) {
        await PortalBindingActions.instance.bind(bundle);
      } else {
        previous = await PasskeyStore.read();
        await PasskeyStore.save(bundle);
        await PortalSession.instance.clear(includeWebView: false);
        swappedForVerify = true;
        await PortalSession.instance.verifyCredential(
          service: PortalServices.webvpn,
        );
        await PortalBindingActions.instance.bind(bundle, clearSession: false);
      }
      if (!mounted) return;
      await showMiuixInfoDialog(
        context,
        title: '绑定成功',
        message: verifyOnline
            ? '已完成安工程统一身份认证校验，凭据仅保存在本机系统安全存储中。'
            : '已将凭据保存在本机系统安全存储中，将在首次同步数据时自动认证。',
        confirmLabel: '完成',
        dismissible: false,
      );
      if (mounted) AppNavigation.pop(context, true);
    } on PortalLoginError catch (e) {
      if (swappedForVerify) {
        if (previous != null) {
          await PasskeyStore.save(previous);
        } else {
          await PasskeyStore.delete();
        }
        await PortalSession.instance.clear(includeWebView: false);
      }
      if (!mounted) return;
      setState(() {
        _error = e.message;
        if (e.code == 'captcha_required') _useWebViewTab = true;
      });
    } on PortalException catch (e) {
      if (swappedForVerify) {
        if (previous != null) {
          await PasskeyStore.save(previous);
        } else {
          await PasskeyStore.delete();
        }
        await PortalSession.instance.clear(includeWebView: false);
      }
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (_) {
      if (swappedForVerify) {
        if (previous != null) {
          await PasskeyStore.save(previous);
        } else {
          await PasskeyStore.delete();
        }
        await PortalSession.instance.clear(includeWebView: false);
      }
      if (!mounted) return;
      setState(() => _error = '绑定未完成，请检查网络后重试');
    } finally {
      if (mounted) setState(() => _submittingPassword = false);
    }
  }

  Widget _buildPasswordForm(BuildContext context, AppPalette palette) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Card(
          elevation: 0,
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '安徽工程大学统一身份认证',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: palette.titleText,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '凭据仅通过 Android Keystore / iOS Keychain 加密保存在本机，应用不设云端账号，绝不上传学号与密码。',
                  style: TextStyle(
                    fontSize: 12,
                    color: palette.hint,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _studentIdController,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: '学号',
                    prefixIcon: Icon(Icons.badge_outlined),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _passwordController,
                  obscureText: _obscurePassword,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) {
                    if (!_submittingPassword) {
                      _submitPasswordBind(verifyOnline: true);
                    }
                  },
                  decoration: InputDecoration(
                    labelText: '统一身份认证密码',
                    prefixIcon: const Icon(Icons.lock_outline),
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      onPressed: () =>
                          setState(() => _obscurePassword = !_obscurePassword),
                      icon: Icon(
                        _obscurePassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                ValueListenableBuilder<CampusNetworkMode>(
                  valueListenable: CampusNetDetector.instance.mode,
                  builder: (context, mode, _) => SegmentedButton<CampusNetworkMode>(
                    segments: const [
                      ButtonSegment(
                        value: CampusNetworkMode.auto,
                        label: Text('自动选路'),
                      ),
                      ButtonSegment(
                        value: CampusNetworkMode.directOnly,
                        label: Text('校内直连'),
                      ),
                      ButtonSegment(
                        value: CampusNetworkMode.webVpnOnly,
                        label: Text('WebVPN'),
                      ),
                    ],
                    selected: {mode},
                    onSelectionChanged: (next) {
                      CampusNetDetector.instance.mode.value = next.first;
                      CampusNetDetector.instance.invalidate();
                    },
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    style: TextStyle(
                      fontSize: 13,
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: _submittingPassword
                      ? null
                      : () => _submitPasswordBind(verifyOnline: true),
                  child: _submittingPassword
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('验证并绑定'),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: _submittingPassword
                      ? null
                      : () => _submitPasswordBind(verifyOnline: false),
                  child: const Text('仅离线保存凭据（稍后联调验证）'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final error = _error;
    // WebView 里是门户自己的页面，不注入任何样式脚本，只适配容器层。
    return Scaffold(
      appBar: AppBar(
        title: const Text('绑定安工程统一门户'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(2),
          child: _useWebViewTab && _progress < 100
              ? LinearProgressIndicator(
                  minHeight: 2,
                  value: _progress / 100,
                  color: Theme.of(context).colorScheme.primary,
                  backgroundColor: palette.rowDivider,
                )
              : const SizedBox(height: 2),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: SegmentedButton<bool>(
              segments: const [
                ButtonSegment(
                  value: false,
                  icon: Icon(Icons.password_outlined),
                  label: Text('学号密码绑定'),
                ),
                ButtonSegment(
                  value: true,
                  icon: Icon(Icons.language_outlined),
                  label: Text('网页登录/补签'),
                ),
              ],
              selected: {_useWebViewTab},
              onSelectionChanged: (next) => setState(() {
                _useWebViewTab = next.first;
                _error = null;
              }),
            ),
          ),
          if (!_useWebViewTab)
            Expanded(child: _buildPasswordForm(context, palette))
          else ...[
            Material(
              color: error == null
                  ? Theme.of(context).colorScheme.primaryContainer
                  : Theme.of(context).colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                child: Row(
                  children: [
                    Icon(
                      error == null ? Icons.info_outline : Icons.error_outline,
                      size: 18,
                      color: error == null
                          ? Theme.of(context).colorScheme.onPrimaryContainer
                          : Theme.of(context).colorScheme.onErrorContainer,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        error ?? _hint,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                    if (error != null)
                      TextButton(onPressed: _retry, child: const Text('重试'))
                    else if (!_finished) ...[
                      TextButton(
                        onPressed: _syncingWebView
                            ? null
                            : () => _completeWebViewBind(manual: true),
                        child: const Text('完成同步'),
                      ),
                      TextButton(
                        onPressed: _switchAccount,
                        child: const Text('换个账号'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Expanded(child: WebViewWidget(controller: _controller)),
          ],
        ],
      ),
    );
  }
}

/// 网页登录未能自动获取学号时的确认弹窗。
///
/// 使用独立 [StatefulWidget] 管理 [TextEditingController] 生命周期，
/// 在路由退场动画完成、节点真正卸载后才于 [dispose] 释放，
/// 避免 `showDialog` 返回瞬间释放导致 `TextEditingController was used after being disposed`。
@visibleForTesting
class WebSessionStudentIdDialog extends StatefulWidget {
  const WebSessionStudentIdDialog({super.key, this.initialStudentId = ''});

  final String initialStudentId;

  @override
  State<WebSessionStudentIdDialog> createState() =>
      _WebSessionStudentIdDialogState();
}

class _WebSessionStudentIdDialogState extends State<WebSessionStudentIdDialog> {
  late final TextEditingController _controller;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialStudentId);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final id = _controller.text.trim();
    if (!RegExp(r'^\d{6,20}$').hasMatch(id)) {
      setState(() => _errorText = '请输入正确的学号（6-20 位数字）');
      return;
    }
    Navigator.of(context).pop(id);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('确认学号'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '已完成网页登录，请输入你的 6-20 位学号以关联本机会话：',
            style: TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            autofocus: true,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: '学号',
              errorText: _errorText,
              border: const OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('确定')),
      ],
    );
  }
}
