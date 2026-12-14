import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import '../config/campus_config.dart';
import '../network/webvpn_url_codec.dart';
import 'passkey_bundle.dart';
import 'portal_exceptions.dart';
import 'portal_http.dart';
import 'wisedu_aes.dart';

/// 解析后的金智 CAS 登录表单参数。
class CasLoginFormParams {
  const CasLoginFormParams({
    required this.execution,
    this.salt = '',
    this.lt,
    this.dllt = 'userNamePasswordLogin',
    this.cllt = 'userNameLogin',
    this.eventId = 'submit',
    this.rmShown = '1',
  });

  final String execution;
  final String salt;
  final String? lt;
  final String dllt;
  final String cllt;
  final String eventId;
  final String rmShown;
}

/// 安徽工程大学统一身份认证（金智 authserver）纯网络登录器。
///
/// 流程：
/// 1. GET `/authserver/login?service=...`：若已有有效 CASTGC，则走 SSO 快路径直接返回目标落地地址；
/// 2. 解析登录页隐藏字段（`execution`、`pwdEncryptSalt` / `pwdDefaultEncryptSalt`、`lt` 等）；
/// 3. 调用 `/authserver/checkNeedCaptcha.htl` 检查是否触发图形/滑块验证码；
/// 4. 本地 AES-128-CBC 加密密码并 POST 提交表单，跟随重定向取得业务 ST 落地 URL。
class AhpuCasLogin {
  AhpuCasLogin({
    required this.http,
    required this.bundle,
    this.onStage,
    this.cancelToken,
  });

  final PortalHttp http;
  final PasskeyBundle bundle;
  final void Function(String stage)? onStage;
  final CancelToken? cancelToken;

  static final authserverBase = 'https://${CampusHosts.authserver}';
  static const loginPath = '/authserver/login';
  static const checkCaptchaPath = '/authserver/checkNeedCaptcha.htl';

  static const userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  /// 仅检测 SSO 票根复用（用于 WebView 纯会话模式，不尝试提交账密）。
  Future<String> reuseSsoOnly(
    String service, {
    String? base,
    bool followServiceRedirects = true,
  }) async {
    final resolvedBase = base ?? authserverBase;
    final loginUrl = buildLoginUrl(resolvedBase, service);
    onStage?.call('opening');
    final (params, landed) = await _openLoginPage(
      loginUrl,
      followServiceRedirects: followServiceRedirects,
    );
    if (params == null) {
      onStage?.call('sso_reused');
      return landed;
    }
    throw const PortalCredentialError(
      '统一门户网页会话已过期，请重新登录统一门户',
      code: 'web_session_expired',
      stage: 'cas.opening',
    );
  }

  /// 执行完整安工程金智 CAS 登录，返回业务票据落地 URL。
  Future<String> login(
    String service, {
    String? base,
    bool followServiceRedirects = true,
  }) async {
    final studentId = bundle.studentId;
    final password = bundle.password;
    if (studentId == null ||
        studentId.isEmpty ||
        password == null ||
        password.isEmpty) {
      throw const PortalCredentialError(
        '尚未保存统一身份认证学号或密码，请重新绑定',
        code: 'password_credential_missing',
        stage: 'cas.credential',
      );
    }

    final resolvedBase = base ?? authserverBase;
    final loginUrl = buildLoginUrl(resolvedBase, service);

    onStage?.call('opening');
    final (params, landed) = await _openLoginPage(
      loginUrl,
      followServiceRedirects: followServiceRedirects,
    );
    if (params == null) {
      onStage?.call('sso_reused');
      return landed;
    }

    onStage?.call('checking_captcha');
    final needsCaptcha = await _checkNeedCaptcha(resolvedBase, studentId);
    if (needsCaptcha) {
      throw const PortalLoginError(
        '统一身份认证触发安全验证码，请点击「网页补签」完成一次验证',
        code: 'captcha_required',
        stage: 'cas.captcha',
      );
    }

    onStage?.call('submitting');
    final String encryptedPwd;
    try {
      encryptedPwd = WiseduAes.encryptPassword(password, params.salt);
    } on ArgumentError {
      throw const PortalLoginError(
        '统一身份认证加密参数异常，请稍后重试',
        code: 'cas_salt_invalid',
        stage: 'cas.encrypt',
      );
    }
    final form = <String, String>{
      'username': studentId,
      'password': encryptedPwd,
      'captcha': '',
      'execution': params.execution,
      '_eventId': params.eventId,
      'cllt': params.cllt,
      'dllt': params.dllt,
      'rmShown': params.rmShown,
      'lt': params.lt ?? '',
    };

    final response = await http.post(
      Uri.parse(loginUrl),
      cancelToken: cancelToken,
      data: form,
      headers: {
        'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        'Origin': resolvedBase,
        'Referer': loginUrl,
      },
      contentType: Headers.formUrlEncodedContentType,
      responseType: ResponseType.plain,
    );

    if (!PortalHttp.isRedirect(response.statusCode)) {
      _classifyLoginFailure('${response.data}', response.statusCode);
    }

    final (_, targetUrl) = await _followLoginRedirects(
      response,
      loginUrl,
      followServiceRedirects: followServiceRedirects,
    );
    if (targetUrl.contains(loginPath)) {
      throw const PortalLoginError(
        '认证提交后仍停留在登录页，请检查网络或使用网页补签',
        code: 'returned_to_login',
        stage: 'cas.redirect',
      );
    }
    onStage?.call('done');
    return targetUrl;
  }

  /// 构造标准 CAS 登录 URL（保留 service 协议中的 `:/` 字符以匹配服务端校验）。
  static String buildLoginUrl(String base, String service) {
    final encoded = Uri.encodeComponent(service)
        .replaceAll('%3A', ':')
        .replaceAll('%2F', '/');
    return '$base$loginPath?service=$encoded';
  }

  static final _pwdFormPattern = RegExp(
    r'''<form\b[^>]*\bid\s*=\s*["']pwdFromId["'][^>]*>[\s\S]*?</form>''',
    caseSensitive: false,
  );
  static const _nonPasswordClltValues = {
    'qrLogin',
    'fidoLogin',
    'dynamicLogin',
  };

  /// 判断页面是否为金智 CAS「未认证服务 / 未获授权」错误页。
  @visibleForTesting
  static bool isUnauthorizedServicePage(String html) {
    final lower = html.toLowerCase();
    return html.contains('未认证服务') ||
        html.contains('未获授权') ||
        html.contains('应用程序未获授权') ||
        html.contains('不允许使用') ||
        lower.contains('not authorized to use cas');
  }

  /// 从金智 CAS 登录页 HTML 中提取隐藏表单字段与 AES 加密盐。
  @visibleForTesting
  static CasLoginFormParams? parseLoginForm(String html) {
    final unescaped = html
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&#x2F;', '/')
        .replaceAll('&amp;', '&');
    final scope = _pwdFormPattern.firstMatch(unescaped)?.group(0) ?? unescaped;
    final execution =
        _extractInputValue(scope, 'execution') ??
        _extractInputValue(unescaped, 'execution');
    if (execution == null || execution.isEmpty) return null;

    final salt =
        _extractInputValue(scope, 'pwdEncryptSalt') ??
        _extractInputValue(scope, 'pwdDefaultEncryptSalt') ??
        _extractInputValue(unescaped, 'pwdEncryptSalt') ??
        _extractInputValue(unescaped, 'pwdDefaultEncryptSalt') ??
        _extractJsVar(unescaped, 'pwdDefaultEncryptSalt') ??
        _extractJsVar(unescaped, 'pwdEncryptSalt') ??
        '';
    final lt = _extractInputValue(scope, 'lt');
    final dllt = _extractInputValue(scope, 'dllt') ?? 'generalLogin';
    final rawCllt = _extractInputValue(scope, 'cllt');
    final cllt =
        rawCllt == null ||
            rawCllt.isEmpty ||
            _nonPasswordClltValues.contains(rawCllt)
        ? 'userNameLogin'
        : rawCllt;
    final eventId = _extractInputValue(scope, '_eventId') ?? 'submit';
    final rmShown = _extractInputValue(scope, 'rmShown') ?? '1';

    return CasLoginFormParams(
      execution: execution,
      salt: salt,
      lt: lt,
      dllt: dllt,
      cllt: cllt,
      eventId: eventId,
      rmShown: rmShown,
    );
  }

  static String? _extractInputValue(String html, String nameOrId) {
    final escaped = RegExp.escape(nameOrId);
    final patterns = [
      RegExp(
        '''<input[^>]+(?:name|id)=["']$escaped["'][^>]+value=["']([^"']*)["']''',
        caseSensitive: false,
      ),
      RegExp(
        '''<input[^>]+value=["']([^"']*)["'][^>]+(?:name|id)=["']$escaped["']''',
        caseSensitive: false,
      ),
    ];
    for (final p in patterns) {
      final m = p.firstMatch(html);
      if (m != null) return m.group(1);
    }
    return null;
  }

  static String? _extractJsVar(String html, String varName) {
    final escaped = RegExp.escape(varName);
    final match = RegExp(
      '''$escaped\\s*=\\s*["']([^"']+)["']''',
    ).firstMatch(html);
    return match?.group(1);
  }

  Future<(CasLoginFormParams?, String)> _openLoginPage(
    String loginUrl, {
    required bool followServiceRedirects,
  }) async {
    final (response, landed) = await _followLoginRedirects(
      await http.get(
        Uri.parse(loginUrl),
        cancelToken: cancelToken,
        headers: {'Accept': 'text/html,application/xhtml+xml'},
      ),
      loginUrl,
      followServiceRedirects: followServiceRedirects,
    );
    if (!landed.contains(loginPath)) return (null, landed);

    final body = '${response.data}';
    if (isUnauthorizedServicePage(body)) {
      throw PortalLoginError(
        '该校园服务暂未接入统一身份认证或回调地址未授权',
        code: 'service_not_authorized',
        stage: 'cas.opening',
        context: {'status_code': response.statusCode},
      );
    }

    final params = parseLoginForm(body);
    if (response.statusCode != 200 || params == null) {
      throw PortalLoginError(
        '统一身份认证页面结构异常或正在维护，请稍后再试',
        code: params == null ? 'login_form_missing' : 'login_page_status_rejected',
        stage: 'cas.opening',
        context: {'status_code': response.statusCode},
      );
    }
    return (params, landed);
  }

  Future<bool> _checkNeedCaptcha(String base, String username) async {
    try {
      final ts = DateTime.now().millisecondsSinceEpoch;
      final response = await http.get(
        Uri.parse(
          '$base$checkCaptchaPath?username=${Uri.encodeQueryComponent(username)}&_=$ts',
        ),
        cancelToken: cancelToken,
        headers: {'X-Requested-With': 'XMLHttpRequest'},
      );
      final raw = '${response.data}'.trim();
      if (raw == 'true') return true;
      if (raw == 'false' || raw.isEmpty) return false;
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return decoded['isNeed'] == true || decoded['need'] == true;
      }
      return false;
    } catch (_) {
      // 探测验证码接口不可用时不阻断主流程，交由 POST 响应判定。
      return false;
    }
  }

  Never _classifyLoginFailure(String body, int? statusCode) {
    final text = body.toLowerCase();
    if (body.contains('用户名或者密码有误') ||
        body.contains('用户名或密码错误') ||
        body.contains('密码错误') ||
        body.contains('账号被锁定') ||
        body.contains('冻结') ||
        statusCode == 401) {
      throw PortalCredentialError(
        '学号或统一身份认证密码错误（或账号已被锁定），请核对后重新绑定',
        code: 'invalid_credentials',
        stage: 'cas.submitting',
        context: {'status_code': statusCode},
      );
    }
    if (body.contains('验证码') ||
        text.contains('captcha') ||
        body.contains('滑块') ||
        body.contains('动态码')) {
      throw PortalLoginError(
        '统一身份认证要求输入验证码或二次校验，请使用网页补签',
        code: 'captcha_required',
        stage: 'cas.submitting',
        context: {'status_code': statusCode},
      );
    }
    throw PortalLoginError(
      '统一身份认证未通过（HTTP $statusCode），请稍后重试',
      code: 'cas_submit_rejected',
      stage: 'cas.submitting',
      context: {'status_code': statusCode},
    );
  }

  Future<(Response<dynamic>, String)> _followLoginRedirects(
    Response<dynamic> response,
    String loginUrl, {
    required bool followServiceRedirects,
  }) async {
    var current = response;
    final auth = Uri.parse(loginUrl);
    for (var hop = 0; hop < PortalHttp.maxRedirects; hop++) {
      if (!PortalHttp.isRedirect(current.statusCode)) {
        return (current, current.realUri.toString());
      }
      final location = current.headers.value('location');
      if (location == null || location.isEmpty) {
        throw PortalLoginError(
          '认证跳转缺少 Location',
          code: 'redirect_location_missing',
          stage: 'cas.redirect',
          context: {'status_code': current.statusCode},
        );
      }
      final Uri target;
      try {
        target = current.realUri.resolve(location);
      } on FormatException {
        throw const PortalLoginError(
          '统一身份认证跳转地址无效，请稍后重试',
          code: 'redirect_location_invalid',
          stage: 'cas.redirect',
        );
      }
      final restoredTarget = WebVpnUrlCodec.instance.restoreUri(target);
      final isAuthServerHop =
          restoredTarget.host.toLowerCase() == auth.host.toLowerCase() &&
          restoredTarget.path.startsWith('/authserver/');
      if (!followServiceRedirects && !isAuthServerHop) {
        return (current, target.toString());
      }
      current = await http.get(target, cancelToken: cancelToken);
    }
    throw const PortalLoginError(
      '统一身份认证重定向次数过多，请稍后再试',
      code: 'redirect_limit_exceeded',
      stage: 'cas.redirect',
    );
  }
}
