import 'dart:convert';

import 'package:dio/dio.dart';

import '../config/campus_config.dart';
import '../logging/diagnostic_error.dart';
import '../network/webvpn_url_codec.dart';
import 'campus_transport.dart';
import 'portal_exceptions.dart';
import 'portal_session.dart';
import 'safe_message.dart';

/// 子系统的会话建立、凭据注入与失效判定契约。
abstract class ServiceAuthSpec<TSession> {
  const ServiceAuthSpec();
  String get id;
  String get casServiceUrl;
  List<String> get cookieHosts;
  bool get treat403AsExpired => true;
  Future<TSession> establish(CampusTransport transport, Uri casLandingUri);
  Future<void> applyAuth(RequestOptions options, TSession session) async {}
  bool isSubsystemExpired(Response<dynamic> response) => false;
}

/// 不依赖子系统的明确鉴权失效信号；5xx 始终交给服务错误处理。
bool isGlobalAuthExpired(Response<dynamic> response, {bool treat403 = true}) =>
    CampusTransport.isGlobalAuthExpired(response, treat403: treat403);

/// 解析业务正文前校验 HTTP 成功状态，避免把服务器错误页当作有效数据。
void requireServiceSuccess(
  Response<dynamic> response, {
  required String endpoint,
  required String service,
}) {
  final status = response.statusCode ?? 0;
  if (status >= 200 && status < 300) return;
  throw DiagnosticException(
    '服务返回异常状态，请稍后重试',
    code: 'http_status_rejected',
    stage: 'response.validate',
    context: {
      'endpoint': endpoint,
      'service': service,
      'status_code': response.statusCode,
    },
  );
}

Map<String, dynamic>? _json(Object? value) {
  if (value is String) {
    try {
      value = jsonDecode(value);
    } on FormatException {
      return null;
    }
  }
  return value is Map ? Map<String, dynamic>.from(value) : null;
}

void _validateLanding(Response<dynamic> response) {
  if (isGlobalAuthExpired(response) || (response.statusCode ?? 0) >= 400) {
    throw PortalLoginError(
      '业务登录未完成，请稍后再试',
      code: isGlobalAuthExpired(response)
          ? 'service_returned_to_login'
          : 'service_status_rejected',
      stage: 'service.establish',
      context: {'status_code': response.statusCode},
    );
  }
}

/// 教务查询返回普通 HTML 是协议异常，不能据此反复重登。
class JwxtUnexpectedHtmlError extends DiagnosticException {
  const JwxtUnexpectedHtmlError({super.context})
    : super(
        '教务接口返回了非登录 HTML 页面',
        code: 'jwxt_unexpected_html',
        stage: 'response.validate',
      );
}

/// 教务应用进入 index.do 后才能查询；角色初始化在全部业务 POST 之前完成。
class JwxtAppSpec extends ServiceAuthSpec<void> {
  const JwxtAppSpec({
    required this.appId,
    required this.indexUrl,
    required this.refererUrl,
    this.roleId,
  });
  final String appId;
  final String indexUrl;
  final String refererUrl;
  final String? roleId;
  @override
  String get id => 'jwxt.$appId';
  @override
  String get casServiceUrl => PortalServices.jwxt;
  @override
  List<String> get cookieHosts => [CampusHosts.jwxt];
  @override
  Future<void> establish(CampusTransport transport, Uri casLandingUri) async {
    _validateLanding(await transport.get(casLandingUri));
    _validateLanding(await transport.get(Uri.parse(indexUrl)));
    if (roleId case final role? when role.isNotEmpty) {
      _validateLanding(
        await transport.post(
          Uri.https(
            CampusHosts.jwxt,
            '/jwapp/sys/jwpubapp/pub/setJwCommonAppRole.do',
          ),
          data: {'ROLEID': role},
          headers: {'Referer': refererUrl},
          contentType: Headers.formUrlEncodedContentType,
          idempotent: false,
        ),
      );
    }
  }

  @override
  Future<void> applyAuth(RequestOptions options, void session) async {
    options.headers['Referer'] = refererUrl;
  }

  @override
  bool isSubsystemExpired(Response<dynamic> response) {
    if (isGlobalAuthExpired(response)) return true;
    final raw = response.data;
    if (response.statusCode == 200 &&
        raw is String &&
        RegExp(
          r'^\s*(?:<!doctype\s+html|<(?:html|head|body|form|script|div|table)\b)',
          caseSensitive: false,
        ).hasMatch(raw)) {
      throw JwxtUnexpectedHtmlError(
        context: {'status_code': response.statusCode, 'service': 'jwxt'},
      );
    }
    return false;
  }
}

/// 信息门户空响应、游客和 errcode 999 均需要重新建立会话。
class IportalSpec extends ServiceAuthSpec<void> {
  const IportalSpec();
  @override
  String get id => 'iportal';
  @override
  String get casServiceUrl => PortalServices.iportal;
  @override
  List<String> get cookieHosts => [CampusHosts.iportal];
  @override
  Future<void> establish(CampusTransport transport, Uri casLandingUri) async {
    _validateLanding(await transport.get(casLandingUri));
  }

  @override
  bool isSubsystemExpired(Response<dynamic> response) {
    final raw = response.data;
    if (raw == null || (raw is String && raw.trim().isEmpty)) return true;
    final body = _json(raw);
    if ('${body?['errcode']}' == '999') return true;
    if (response.requestOptions.uri.path.endsWith('/getLoginUserAndGuest')) {
      final data = body?['data'];
      if (data is Map) {
        final user = data['userAccount'] ?? data['studentId'];
        return user == null || '$user'.trim().isEmpty;
      }
    }
    return false;
  }
}

/// 一卡通 API 的非 Cookie 令牌。
class IcardSession {
  const IcardSession(this.token);
  final String token;
}

/// 从完整 CAS 落地地址读取一卡通令牌，不采信缺令牌的缓存。
class IcardSpec extends ServiceAuthSpec<IcardSession> {
  const IcardSpec();
  @override
  String get id => 'icard';
  @override
  String get casServiceUrl => PortalServices.icard;
  @override
  List<String> get cookieHosts => [CampusHosts.icard];
  @override
  Future<IcardSession> establish(
    CampusTransport transport,
    Uri casLandingUri,
  ) async {
    final response = await transport.get(casLandingUri);
    _validateLanding(response);
    final token = response.realUri.queryParameters['synjones-auth'];
    if (token == null || token.isEmpty) {
      throw const PortalLoginError(
        '一卡通登录未返回令牌，请重试',
        code: 'icard_token_missing',
        stage: 'icard.establish',
      );
    }
    return IcardSession(token);
  }

  @override
  Future<void> applyAuth(RequestOptions options, IcardSession session) async {
    options.headers['synjones-auth'] = 'bearer ${session.token}';
  }

  @override
  bool isSubsystemExpired(Response<dynamic> response) {
    final body = _json(response.data);
    final code = '${body?['code']}';
    if (code == '200') return false;
    final msg = '${body?['msg'] ?? body?['message'] ?? ''}'.toLowerCase();
    return code == '401' ||
        code == '403' ||
        ['token', '登录', 'unauthorized', '认证'].any(msg.contains);
  }
}

/// 图书馆读者接口的 CSRF 凭据。
class LibrarySession {
  const LibrarySession(this.csrfToken);
  final String? csrfToken;
}

/// 读者登录与 CSRF 只在图书馆的服务契约中处理。
class LibrarySpec extends ServiceAuthSpec<LibrarySession> {
  const LibrarySpec();
  @override
  String get id => 'library';
  @override
  String get casServiceUrl => PortalServices.library;
  @override
  List<String> get cookieHosts => [CampusHosts.library];
  @override
  Future<LibrarySession> establish(
    CampusTransport transport,
    Uri casLandingUri,
  ) async {
    _validateLanding(await transport.get(casLandingUri));
    final cookies = await transport.cookieStore!.openJar().loadForRequest(
      Uri.https(CampusHosts.library, '/mspace/'),
    );
    String? csrf;
    for (final cookie in cookies) {
      if (cookie.name == 'CSRF-TOKEN') {
        csrf = Uri.decodeComponent(cookie.value);
        break;
      }
    }
    return LibrarySession(csrf);
  }

  @override
  Future<void> applyAuth(RequestOptions options, LibrarySession session) async {
    if (session.csrfToken case final csrf?) {
      options.headers['X-CSRF-TOKEN'] = csrf;
    }
  }

  @override
  bool isSubsystemExpired(Response<dynamic> response) {
    final body = _json(response.data);
    final code = '${body?['code']}';
    if (code == '0') return false;
    final msg = '${body?['msg'] ?? body?['message'] ?? ''}'.toLowerCase();
    return code == '401' ||
        code == '403' ||
        msg.contains('未登录') ||
        msg.contains('not logged') ||
        msg.contains('unauthorized');
  }
}

bool _tableLoginExpired(Response<dynamic> response) {
  final raw = response.data;
  if (raw is! String) return false;
  final table = response.requestOptions.extra['authTableId'];
  if (table is String && raw.contains(table)) return false;
  final lower = raw.toLowerCase();
  return response.realUri.path.toLowerCase().contains('login') ||
      lower.contains('authserver/login') ||
      lower.contains('/authserver/login');
}

/// 双创平台三步换票；汇总与明细共享同一会话。
class InnovationSpec extends ServiceAuthSpec<void> {
  const InnovationSpec();
  @override
  String get id => 'innovation';
  @override
  String get casServiceUrl => PortalServices.cxcyjy;
  @override
  List<String> get cookieHosts => [CampusHosts.cxcyjy, CampusHosts.cxxf];
  @override
  Future<void> establish(CampusTransport transport, Uri casLandingUri) async {
    final platform = 'https://${CampusHosts.cxcyjy}/pt';
    final page = await transport.get(casLandingUri);
    _validateLanding(page);
    final token = RegExp(
      r'name="__RequestVerificationToken"[^>]*value="([^"]+)"',
    ).firstMatch('${page.data}')?.group(1);
    if (token == null) {
      throw const PortalLoginError(
        '创新创业平台登录页未返回验证令牌',
        code: 'service_returned_to_login',
        stage: 'innovation.complete_login',
      );
    }
    final done = await transport.post(
      Uri.parse('$platform/HomePage/UnifiedAuthenticationLogin'),
      data: FormData.fromMap({'__RequestVerificationToken': token}),
      headers: {
        'Accept': 'application/json, text/javascript, */*; q=0.01',
        'X-Requested-With': 'XMLHttpRequest',
        'Referer': page.realUri.toString(),
      },
      idempotent: false,
    );
    _validateLanding(done);
    final result = _json(done.data);
    if (result?['Success'] != true) {
      throw PortalLoginError(
        prefixedServerMessage(
          '创新创业平台统一认证未完成：',
          result?['Message'],
          fallback: '创新创业平台登录失败，请稍后重试',
        ),
        code: 'authentication_incomplete',
        stage: 'innovation.complete_login',
      );
    }
    final redirect = '${(result?['Data'] as Map?)?['RedirectUrl'] ?? ''}';
    if (redirect.isNotEmpty) {
      final uri =
          redirect.startsWith('http://') || redirect.startsWith('https://')
          ? Uri.parse(redirect)
          : Uri.parse('$platform/${redirect.replaceFirst(RegExp(r'^/+'), '')}');
      _validateLanding(await transport.get(uri));
    }
    final referer = {'Referer': '$platform/'};
    final hop = await transport.get(
      Uri.parse(
        '$platform/System/Platform/AccessSubsystem/e8051115-0e26-47d1-963d-9a79992102ff',
      ),
      headers: referer,
      followRedirects: false,
    );
    final location = hop.headers.value('location');
    if (!CampusTransport.isRedirect(hop.statusCode) ||
        location == null ||
        location.isEmpty) {
      throw PortalLoginError(
        '双创平台未跳转到学分子系统',
        code: 'service_returned_to_login',
        stage: 'innovation.exchange_session',
        context: {'status_code': hop.statusCode},
      );
    }
    _validateLanding(
      await transport.get(hop.realUri.resolve(location), headers: referer),
    );
  }

  @override
  bool isSubsystemExpired(Response<dynamic> response) =>
      _tableLoginExpired(response);
}

/// 劳动平台 CAS 落地即建好会话，四个页面使用同一失效谓词。
/// 劳动教育平台（已弃用，保留兼容；安工程版请使用 [AhpuSecondClassSpec]）。
class LaborSpec extends ServiceAuthSpec<void> {
  const LaborSpec();
  @override
  String get id => 'labor';
  @override
  String get casServiceUrl => PortalServices.labor;
  @override
  List<String> get cookieHosts => [CampusHosts.secondClass];
  @override
  Future<void> establish(CampusTransport transport, Uri casLandingUri) async {
    _validateLanding(await transport.get(casLandingUri));
  }

  @override
  bool isSubsystemExpired(Response<dynamic> response) =>
      _tableLoginExpired(response);
}

/// 安徽工程大学 Enlink WebVPN 网关会话契约。
///
/// CAS 回调落地 `/enclient/`（含 `start.html#/...?accessToken=...`）后，
/// 再通过 `/enclient/api/users/sso/login` → `:10443/engateway/api/sso/authorized`
/// 完成 `:10443` 代理网关会话授权。
class AhpuWebVpnSpec extends ServiceAuthSpec<void> {
  const AhpuWebVpnSpec();
  @override
  String get id => 'ahpu.webvpn';
  @override
  String get casServiceUrl => PortalServices.webvpn;
  @override
  List<String> get cookieHosts => [CampusHosts.webvpn];

  /// 从 Enlink 回调落地 URL（query 或 `#/...?...` fragment）提取 `accessToken`。
  static String? extractAccessToken(Uri uri) {
    final direct = uri.queryParameters['accessToken'];
    if (direct != null && direct.isNotEmpty) return direct;
    final fragment = uri.fragment;
    final queryIdx = fragment.indexOf('?');
    if (queryIdx >= 0 && queryIdx + 1 < fragment.length) {
      final params = Uri.splitQueryString(fragment.substring(queryIdx + 1));
      final token = params['accessToken'];
      if (token != null && token.isNotEmpty) return token;
    }
    return null;
  }

  /// 从落地响应或其重定向记录中提取 Enlink `accessToken`。
  static String? extractAccessTokenFromResponse(Response<dynamic> response) {
    final fromReal = extractAccessToken(response.realUri);
    if (fromReal != null && fromReal.isNotEmpty) return fromReal;
    for (final hop in response.redirects.reversed) {
      final fromHop = extractAccessToken(hop.location);
      if (fromHop != null && fromHop.isNotEmpty) return fromHop;
    }
    return null;
  }

  /// 对 Enlink 回调 URL 中的 Base64 `accessToken` 先解码出原始 `entoken`；
  /// 解码失败或非可打印文本时安全回退原值。
  static String decodeEnToken(String accessToken) {
    final trimmed = accessToken.trim();
    if (trimmed.isEmpty) return '';
    try {
      var normalized = trimmed.replaceAll('-', '+').replaceAll('_', '/');
      final remainder = normalized.length % 4;
      if (remainder != 0) {
        normalized = normalized.padRight(
          normalized.length + (4 - remainder),
          '=',
        );
      }
      final bytes = base64.decode(normalized);
      final decoded = utf8.decode(bytes, allowMalformed: false);
      if (decoded.isEmpty ||
          decoded.codeUnits.any((c) => c < 0x20 || c == 0x7f)) {
        return accessToken;
      }
      return decoded;
    } catch (_) {
      return accessToken;
    }
  }

  /// 校验服务最终落地响应是否仍停在登录页或返回错误状态；
  /// 不因重定向途中经过 SSO 自动放行跳板（`/authserver/login`）而误杀成功落地。
  static bool isLandingFailed(Response<dynamic> response) {
    final status = response.statusCode ?? 0;
    if (status >= 400) return true;
    final path = response.realUri.path.toLowerCase();
    if (path.contains('/authserver/login') ||
        path.contains('locallogin.action') ||
        _isEnclientPath(response.realUri)) {
      return true;
    }
    final raw = response.data;
    if (raw is String) {
      final lower = raw.toLowerCase();
      if (lower.contains('casloginform') ||
          lower.contains('pwdfromid') ||
          lower.contains('locallogin.action') ||
          (lower.contains('authserver/login') &&
              RegExp(r'''\bname\s*=\s*["']execution["']''').hasMatch(lower))) {
        return true;
      }
    }
    return false;
  }

  static bool _isEnclientPath(Uri uri) {
    final path = uri.path.toLowerCase();
    return path == '/enclient' ||
        path.startsWith('/enclient/') ||
        path.contains('/enclient/');
  }

  static bool _isEnlinkSsoLoginPath(Uri uri) =>
      uri.path.toLowerCase().contains('/enclient/api/users/sso/login');

  static bool _isEnlinkSsoAuthorizedPath(Uri uri) =>
      uri.path.toLowerCase().contains('/engateway/api/sso/authorized');

  static bool _isEnlinkProxiedPath(Uri uri) {
    final lower = uri.path.toLowerCase();
    return lower.startsWith('/http/') || lower.startsWith('/https/');
  }

  static bool _isSameTargetUri(Uri a, Uri b) =>
      a.scheme.toLowerCase() == b.scheme.toLowerCase() &&
      a.host.toLowerCase() == b.host.toLowerCase() &&
      a.port == b.port &&
      a.path == b.path &&
      a.query == b.query;

  static bool _landedOnEnlinkClient(Response<dynamic> response) {
    final token = extractAccessTokenFromResponse(response);
    if (token != null && token.isNotEmpty) return true;
    return response.realUri.host.toLowerCase() ==
            CampusHosts.webvpn.toLowerCase() &&
        _isEnclientPath(response.realUri) &&
        (response.statusCode ?? 0) < 400;
  }

  /// 构造 Enlink `:443 -> :10443` 官方 SSO 换票入口地址。
  static Uri buildEnlinkSsoLoginUri(Uri targetUri) {
    final codec = WebVpnUrlCodec.instance;
    final proxiedTarget = codec.rewriteUri(targetUri);
    return Uri.https(CampusHosts.webvpn, '/enclient/api/users/sso/login', {
      'redirectUrl': proxiedTarget.toString(),
      'gate': codec.proxyOrigin,
    });
  }

  /// 用已建立的 `:443` Enlink 会话驱动 `:10443` 网关官方握手完成授权：
  /// 1) 先请求 `:10443` 代理路径获取网关 `GUESTSESSIONID`（冷启动时会同址 302 种 Cookie）；
  /// 2) 跟随 `:10443` 返回的 `:443/enclient/api/users/sso/login`；
  /// 3) 跟随 `:443` 返回的 `:10443/engateway/api/sso/authorized` 完成该 `GUESTSESSIONID` 授权；
  /// 4) 重定向回 `/http/` 或 `/https/` 代理路径即确认换票完成，不强依赖校内后端当下响应。
  static Future<Response<dynamic>?> completeEnlinkExchange(
    CampusTransport transport,
    Response<dynamic> landed, {
    String? targetUrl,
    CancelToken? cancelToken,
  }) async {
    if (!_landedOnEnlinkClient(landed)) return null;
    final target = Uri.parse(
      targetUrl ?? 'http://${CampusHosts.jwxt}/ahpu/login.action',
    );
    final proxiedTarget = WebVpnUrlCodec.instance.rewriteUri(target);
    var res = await transport.get(
      proxiedTarget,
      followRedirects: false,
      cancelToken: cancelToken,
    );
    var sameUrlCookieHops = 0;
    var ssoLoginVisited = false;
    var authorizedHop = false;
    var rejected = false;
    for (
      var hop = 0;
      hop < 8 && CampusTransport.isRedirect(res.statusCode);
      hop++
    ) {
      final location = res.headers.value('location');
      if (location == null || location.isEmpty) break;
      final next = res.realUri.resolve(location);
      final onWebVpn =
          next.host.toLowerCase() == CampusHosts.webvpn.toLowerCase();

      // 已经过 /engateway/api/sso/authorized 且跳回代理路径，说明 :10443 授权已完成。
      if (onWebVpn && _isEnlinkProxiedPath(next) && authorizedHop) {
        return res;
      }

      // 首次请求代理路径但未经过 sso/login 就直接被校内后端 302 到其他业务/CAS 路径，
      // 说明当前已有有效的 :10443 代理会话，网关已透传。
      if (_isEnlinkProxiedPath(res.realUri) && !ssoLoginVisited) {
        if (!onWebVpn) {
          return res;
        }
        if (_isEnlinkProxiedPath(next)) {
          if (_isSameTargetUri(res.realUri, next)) {
            if (sameUrlCookieHops >= 1) {
              rejected = true;
              break;
            }
            sameUrlCookieHops++;
          } else {
            return res;
          }
        }
      }

      if (!onWebVpn) {
        rejected = true;
        break;
      }
      if (_isEnlinkSsoLoginPath(next)) {
        if (ssoLoginVisited) {
          rejected = true;
          break;
        }
        ssoLoginVisited = true;
      } else if (_isEnclientPath(next)) {
        rejected = true;
        break;
      } else if (_isEnlinkSsoAuthorizedPath(next)) {
        authorizedHop = true;
      }

      res = await transport.get(
        next,
        followRedirects: false,
        cancelToken: cancelToken,
      );
    }
    if (!rejected &&
        (res.statusCode ?? 0) < 400 &&
        !_isEnclientPath(res.realUri) &&
        !_isEnlinkSsoAuthorizedPath(res.realUri)) {
      return res;
    }
    throw PortalLoginError(
      'WebVPN 会话换票失败，请稍后重试',
      code: 'webvpn_exchange_rejected',
      stage: 'webvpn.exchange',
      context: {'status_code': res.statusCode},
    );
  }

  /// 校外经 Enlink WebVPN 访问子系统时，若首次尚未完成 `:10443` 网关授权，
  /// 会先经 SSO 落到 `/enclient/`；此处重新访问代理目标，由 `:10443` 网关自动
  /// 完成 `GUESTSESSIONID` 颁发 → `/enclient/api/users/sso/login` →
  /// `:10443/engateway/api/sso/authorized` 换票并落地目标业务地址。
  static Future<Response<dynamic>> landWithEnlinkFallback(
    CampusTransport transport,
    Uri casLandingUri, {
    Map<String, dynamic>? headers,
    CancelToken? cancelToken,
  }) async {
    final landed = await transport.get(
      casLandingUri,
      headers: headers,
      cancelToken: cancelToken,
    );
    if (_landedOnEnlinkClient(landed)) {
      final proxiedUri = WebVpnUrlCodec.instance.rewriteUri(casLandingUri);
      final exchanged = await transport.get(
        proxiedUri,
        headers: headers,
        cancelToken: cancelToken,
      );
      if (!isLandingFailed(exchanged)) {
        return exchanged;
      }
      throw PortalLoginError(
        '业务登录未完成，请稍后再试',
        code: (exchanged.statusCode ?? 0) >= 400
            ? 'service_status_rejected'
            : 'service_returned_to_login',
        stage: 'service.establish',
        context: {'status_code': exchanged.statusCode},
      );
    }
    if (isLandingFailed(landed)) {
      throw PortalLoginError(
        '业务登录未完成，请稍后再试',
        code: (landed.statusCode ?? 0) >= 400
            ? 'service_status_rejected'
            : 'service_returned_to_login',
        stage: 'service.establish',
        context: {'status_code': landed.statusCode},
      );
    }
    return landed;
  }

  @override
  Future<void> establish(CampusTransport transport, Uri casLandingUri) async {
    final landed = await transport.get(casLandingUri);
    final exchanged = await completeEnlinkExchange(transport, landed);
    if (exchanged == null) {
      _validateLanding(landed);
    }
  }

  @override
  bool isSubsystemExpired(Response<dynamic> response) {
    if (isGlobalAuthExpired(response)) return true;
    final path = response.realUri.path.toLowerCase();
    return path == '/login' || path.contains('/authserver/login');
  }
}

/// 安徽工程大学融合门户 / 网上办事大厅会话契约。
class AhpuEhallSpec extends ServiceAuthSpec<void> {
  const AhpuEhallSpec();
  @override
  String get id => 'ahpu.ehall';
  @override
  String get casServiceUrl => PortalServices.ehall;
  @override
  List<String> get cookieHosts => [CampusHosts.ehall];
  @override
  Future<void> establish(CampusTransport transport, Uri casLandingUri) async {
    await AhpuWebVpnSpec.landWithEnlinkFallback(transport, casLandingUri);
  }

  @override
  bool isSubsystemExpired(Response<dynamic> response) =>
      isGlobalAuthExpired(response);
}

/// 安徽工程大学教务系统会话契约（树维 EAMS `/ahpu/*.action`）。
class AhpuJwxtSpec extends ServiceAuthSpec<void> {
  const AhpuJwxtSpec({
    this.moduleId = 'default',
    this.entryPath,
    this.refererPath,
  });

  final String moduleId;
  final String? entryPath;
  final String? refererPath;

  @override
  String get id => 'ahpu.jwxt.$moduleId';
  @override
  String get casServiceUrl => PortalServices.jwxt;
  @override
  List<String> get cookieHosts => [CampusHosts.jwxt];

  @override
  Future<void> establish(CampusTransport transport, Uri casLandingUri) async {
    await AhpuWebVpnSpec.landWithEnlinkFallback(transport, casLandingUri);
    if (entryPath case final path? when path.isNotEmpty) {
      final normalized = path.startsWith('/') ? path : '/$path';
      final entered = await transport.get(
        Uri.parse('http://${CampusHosts.jwxt}$normalized'),
      );
      if (AhpuWebVpnSpec.isLandingFailed(entered)) {
        throw PortalLoginError(
          '业务登录未完成，请稍后再试',
          code: (entered.statusCode ?? 0) >= 400
              ? 'service_status_rejected'
              : 'service_returned_to_login',
          stage: 'service.establish',
          context: {'status_code': entered.statusCode},
        );
      }
    }
  }

  @override
  Future<void> applyAuth(RequestOptions options, void session) async {
    if (refererPath case final ref? when ref.isNotEmpty) {
      final normalized = ref.startsWith('/') ? ref : '/$ref';
      options.headers['Referer'] = 'http://${CampusHosts.jwxt}$normalized';
    }
  }

  @override
  bool isSubsystemExpired(Response<dynamic> response) {
    if (isGlobalAuthExpired(response)) return true;
    final path = response.realUri.path.toLowerCase();
    if (path.endsWith('/ahpu/login.action') ||
        path.contains('locallogin.action') ||
        path.contains('login_slogin') ||
        path.contains('authserver/login') ||
        AhpuWebVpnSpec._isEnclientPath(response.realUri)) {
      return true;
    }
    final raw = response.data;
    if (raw is String) {
      if (raw.trim().isEmpty) return true;
      if (raw.contains('pwdFromId') ||
          raw.contains('authserver/login') ||
          raw.contains('localLogin.action') ||
          (raw.contains('loginForm') && raw.contains('name="password"')) ||
          (raw.contains('用户登录') && raw.contains('yhm'))) {
        return true;
      }
    }
    return false;
  }
}

/// 安徽工程大学第二课堂（`2ndc`）已建立会话凭据。
class SecondClassSession {
  const SecondClassSession({
    required this.userId,
    this.studentId = '',
    this.name = '',
    this.unreadCount = 0,
    this.unapprovedCount = 0,
  });

  /// 第二课堂接口使用的用户标识（`yb_uid` / `userId` / `openId`）。
  final String userId;

  /// 绑定学号（供重算学分 `/userService/countScore` 等接口使用）。
  final String studentId;

  /// 姓名（展示用，不写入诊断日志明文）。
  final String name;

  /// 未读系统/活动消息数。
  final int unreadCount;

  /// 当前账号待审批事项数量（来自 `isUserBind` 的 `unapprova`）。
  final int unapprovedCount;
}

/// 安徽工程大学第二课堂系统会话契约（`/yb/` 原生 REST JSON）。
///
/// 经 CAS 落地 `login_ahpu.jsp` 后提取 `yb_uid`，并通过
/// `/wxController/isUserBind` 核验会话与用户信息。
class AhpuSecondClassSpec extends ServiceAuthSpec<SecondClassSession> {
  const AhpuSecondClassSpec();

  /// 在请求 `extra` 中声明需要自动注入 [SecondClassSession.userId] 的参数名。
  static const userIdParamExtraKey = 'secondClassUserIdParam';

  /// 在请求 `extra` 中声明需要自动注入 [SecondClassSession.studentId] 的参数名。
  static const studentIdParamExtraKey = 'secondClassStudentIdParam';

  /// 第二课堂移动端落地页 UA，与 WebView 一致，确保 `login_ahpu.jsp` 进入移动端 `/yb/` 跳转分支。
  static const mobileUserAgent =
      'Mozilla/5.0 (Linux; Android 14; Mobile) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

  static const Map<String, dynamic> _mobileHeaders = {
    'User-Agent': mobileUserAgent,
  };

  @override
  String get id => 'ahpu.second_class';
  @override
  String get casServiceUrl => PortalServices.secondClass;
  @override
  List<String> get cookieHosts => [CampusHosts.secondClass];

  /// 从 `login_ahpu.jsp` 响应地址、重定向链、Location 头或跳转脚本提取 `yb_uid`。
  static String? extractYbUid(Response<dynamic> response) {
    final fromReal = _extractUidFromUri(response.realUri);
    if (fromReal != null) return fromReal;
    final location = response.headers.value('location');
    if (location != null && location.trim().isNotEmpty) {
      final resolved = response.realUri.resolve(location.trim());
      final fromLocation = _extractUidFromUri(resolved);
      if (fromLocation != null) return fromLocation;
    }
    for (final hop in response.redirects.reversed) {
      final fromHop = _extractUidFromUri(hop.location);
      if (fromHop != null) return fromHop;
    }
    final raw = response.data;
    if (raw is String && raw.isNotEmpty) {
      final match = RegExp(
        r'(?:yb_uid|openId|userid|userId)(?:\s*=\s*|%3D)([A-Za-z0-9_-]{8,})',
        caseSensitive: false,
      ).firstMatch(raw);
      final value = match?.group(1)?.trim();
      if (value != null && value.isNotEmpty && value != 'null') {
        return value;
      }
    }
    return null;
  }

  /// 从 `login_ahpu.jsp` 落地 HTML 中提取前端 JS 跳转目标（优先默认学生分支）。
  static List<Uri> extractJsRedirectUris(String html, Uri baseUri) {
    if (html.isEmpty) return const [];
    // 截断到手动表单登录回调之前，避免把失败/绑定回调中的 `/home/bindUserInfo` 当作自动跳转。
    final loginFnIdx = html.indexOf('function login(');
    final head = loginFnIdx > 0 ? html.substring(0, loginFnIdx) : html;
    final seen = <String>{};
    final results = <Uri>[];

    void addCandidate(String? raw) {
      final trimmed = raw?.trim() ?? '';
      if (trimmed.isEmpty ||
          trimmed.startsWith('javascript:') ||
          trimmed.contains('bindUserInfo')) {
        return;
      }
      final Uri resolved;
      try {
        resolved = baseUri.resolve(trimmed);
      } on FormatException {
        return;
      }
      if (resolved.scheme != 'http' && resolved.scheme != 'https') return;
      final key = resolved.toString();
      if (seen.add(key)) results.add(resolved);
    }

    // 优先提取 `else { if (true==true) { window.location = '...'; } }` 默认落地分支。
    final defaultBranch = RegExp(
      r'''else\s*\{\s*if\s*\(\s*true\s*==\s*true\s*\)\s*\{\s*(?:window\.)?location(?:\.href)?\s*=\s*['"]([^'"]+)['"]''',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(head);
    addCandidate(defaultBranch?.group(1));

    // 其次收集其余非拼接的 `window.location = '...'` / `location.replace('...')` 语句。
    final general = RegExp(
      r'''(?:window\.)?location(?:\.href)?\s*=\s*['"]([^'"]+)['"]\s*;|location\.replace\(\s*['"]([^'"]+)['"]\s*\)''',
      caseSensitive: false,
    );
    for (final m in general.allMatches(head)) {
      addCandidate(m.group(1) ?? m.group(2));
    }
    return results;
  }

  static String? _extractUidFromUri(Uri uri) {
    final direct = uri.queryParameters['yb_uid'] ?? uri.queryParameters['openId'];
    if (direct != null && direct.trim().isNotEmpty && direct != 'null') {
      return direct.trim();
    }
    final fragment = uri.fragment;
    final queryIdx = fragment.indexOf('?');
    if (queryIdx >= 0 && queryIdx + 1 < fragment.length) {
      final params = Uri.splitQueryString(fragment.substring(queryIdx + 1));
      final fragUid = params['yb_uid'] ?? params['openId'];
      if (fragUid != null && fragUid.trim().isNotEmpty && fragUid != 'null') {
        return fragUid.trim();
      }
    }
    return null;
  }

  @override
  Future<SecondClassSession> establish(
    CampusTransport transport,
    Uri casLandingUri,
  ) async {
    final landed = await AhpuWebVpnSpec.landWithEnlinkFallback(
      transport,
      casLandingUri,
      headers: _mobileHeaders,
    );
    var extractedUid = extractYbUid(landed) ?? '';
    final inspectedPaths = <String>[];

    // `login_ahpu.jsp` 可能通过前端 `window.location = '...'` 跳转到中间路由再 302 附带 `yb_uid`。
    if (extractedUid.isEmpty && landed.data is String) {
      var currentHtml = landed.data as String;
      var currentBase = landed.realUri;
      for (var hop = 0; hop < 2 && extractedUid.isEmpty; hop++) {
        final candidates = extractJsRedirectUris(currentHtml, currentBase);
        if (candidates.isEmpty) break;
        Uri? nextToFetch;
        for (final uri in candidates) {
          inspectedPaths.add(uri.path);
          final direct = _extractUidFromUri(uri);
          if (direct != null && direct.isNotEmpty) {
            extractedUid = direct;
            break;
          }
          nextToFetch ??= uri;
        }
        if (extractedUid.isNotEmpty || nextToFetch == null) break;
        final followed = await transport.get(
          nextToFetch,
          headers: _mobileHeaders,
        );
        extractedUid = extractYbUid(followed) ?? '';
        if (extractedUid.isNotEmpty) break;
        if (followed.data is String) {
          currentHtml = followed.data as String;
          currentBase = followed.realUri;
        } else {
          break;
        }
      }
    }

    if (extractedUid.isEmpty) {
      throw PortalLoginError(
        '第二课堂未返回有效的用户标识，请稍后重试',
        code: 'second_class_uid_missing',
        stage: 'second_class.establish',
        context: {
          'status_code': landed.statusCode,
          'details': {
            'landed_path': landed.realUri.path,
            'js_redirect_paths': inspectedPaths,
          },
        },
      );
    }

    final bindRes = await transport.get(
      Uri.http(CampusHosts.secondClass, '/wxController/isUserBind', {
        'userno': '',
        'userId': extractedUid,
        'verify_request': '',
      }),
      headers: {
        ..._mobileHeaders,
        'Referer': 'http://${CampusHosts.secondClass}/yb/',
      },
    );
    if ((bindRes.statusCode ?? 0) >= 400 || isGlobalAuthExpired(bindRes)) {
      throw PortalLoginError(
        '第二课堂登录校验未通过，请稍后重试',
        code: 'service_returned_to_login',
        stage: 'second_class.establish',
        context: {'status_code': bindRes.statusCode},
      );
    }
    final body = _json(bindRes.data);
    final data = body?['data'];
    if (body == null || '${body['code']}' != '200' || data is! Map) {
      throw PortalLoginError(
        prefixedServerMessage(
          '第二课堂登录未完成：',
          body?['msg'],
          fallback: '第二课堂会话建立失败，请稍后重试',
        ),
        code: 'service_returned_to_login',
        stage: 'second_class.establish',
        context: {'status_code': bindRes.statusCode, 'code': body?['code']},
      );
    }
    final resolvedUid = '${data['userId'] ?? ''}'.trim().isNotEmpty
        ? '${data['userId']}'.trim()
        : extractedUid;
    if (resolvedUid.isEmpty) {
      throw const PortalLoginError(
        '第二课堂未返回有效的用户标识，请重试',
        code: 'second_class_uid_missing',
        stage: 'second_class.establish',
      );
    }
    final unread = int.tryParse('${data['unread'] ?? ''}') ?? 0;
    final unapproved = int.tryParse('${data['unapprova'] ?? ''}') ?? 0;
    return SecondClassSession(
      userId: resolvedUid,
      studentId: '${data['xh'] ?? ''}'.trim(),
      name: '${data['xm'] ?? ''}'.trim(),
      unreadCount: unread < 0 ? 0 : unread,
      unapprovedCount: unapproved < 0 ? 0 : unapproved,
    );
  }

  @override
  Future<void> applyAuth(
    RequestOptions options,
    SecondClassSession session,
  ) async {
    options.headers['Referer'] = 'http://${CampusHosts.secondClass}/yb/';
    options.headers['Origin'] = 'http://${CampusHosts.secondClass}';
    final userKey = options.extra[userIdParamExtraKey];
    if (userKey is String && userKey.isNotEmpty) {
      _injectParam(options, userKey, session.userId);
    }
    final studentKey = options.extra[studentIdParamExtraKey];
    if (studentKey is String &&
        studentKey.isNotEmpty &&
        session.studentId.isNotEmpty) {
      _injectParam(options, studentKey, session.studentId);
    }
  }

  static void _injectParam(RequestOptions options, String key, String value) {
    if (options.method.toUpperCase() == 'GET') {
      options.queryParameters = {...options.queryParameters, key: value};
    } else if (options.data is Map) {
      options.data = {
        ...Map<String, dynamic>.from(options.data as Map),
        key: value,
      };
    } else {
      options.data ??= <String, dynamic>{key: value};
    }
  }

  @override
  bool isSubsystemExpired(Response<dynamic> response) {
    if (isGlobalAuthExpired(response)) return true;
    final path = response.realUri.path.toLowerCase();
    if (path.endsWith('/login_ahpu.jsp') || path.contains('authserver/login')) {
      return true;
    }
    final raw = response.data;
    if (raw is String) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) return true;
      final lower = trimmed.toLowerCase();
      if (lower.startsWith('<!doctype') || lower.startsWith('<html')) {
        return lower.contains('login') || lower.contains('用户登录');
      }
    }
    final body = _json(raw);
    if (body == null) return false;
    final code = '${body['code'] ?? ''}';
    if (code == '401' || code == '403') return true;
    if (code != '200') {
      final msg = '${body['msg'] ?? ''}'.toLowerCase();
      return msg.contains('未登录') ||
          msg.contains('登录超时') ||
          msg.contains('重新登录') ||
          msg.contains('会话') ||
          msg.contains('unauthorized');
    }
    return false;
  }
}

/// 安徽工程大学微校园服务大厅会话契约（`/microcampus/api/*`）。
///
/// 通过统一身份认证 CAS 单点登录 `/microcampus/api/usercas/wapLogin`，
/// 校外自动经 Enlink WebVPN `:10443` 透明代理；会话过期时服务端返回 302 跳转
/// 或 JSON `code == "2020"`。
class AhpuWxsmartSpec extends ServiceAuthSpec<void> {
  const AhpuWxsmartSpec();

  @override
  String get id => 'ahpu.wxsmart';

  @override
  String get casServiceUrl => PortalServices.wxsmart;

  @override
  List<String> get cookieHosts => [CampusHosts.wxsmart];

  /// 将校外 CAS 返回的 `wxy` 跳转落地地址还原为 `wxsmart` 原始业务地址并保留 `ticket`。
  ///
  /// 学校统一身份认证（`ids`）在向校外返回 `wxsmart` 票据时，会把 `Location` 主机改写为
  /// `https://<wxy>/microcampus/api/usercas/wapLogin?ticket=ST-...`；而 `wxy` 网关会
  /// 无条件 302 回登录页并丢弃 `ticket` 导致重定向死循环。将主机还原为 `http://<wxsmart>`
  /// 后再经校内直连 / Enlink WebVPN `:10443` 落地，即可由 `wxsmart` 自身 CAS 客户端完成校验。
  static Uri normalizeCasLandingUri(Uri casLandingUri) {
    final host = casLandingUri.host.toLowerCase();
    if (host == CampusHosts.wxy.toLowerCase() &&
        host != CampusHosts.wxsmart.toLowerCase()) {
      return Uri(
        scheme: 'http',
        host: CampusHosts.wxsmart,
        path: casLandingUri.path,
        query: casLandingUri.hasQuery ? casLandingUri.query : null,
        fragment: casLandingUri.hasFragment ? casLandingUri.fragment : null,
      );
    }
    return casLandingUri;
  }

  @override
  Future<void> establish(CampusTransport transport, Uri casLandingUri) async {
    final target = normalizeCasLandingUri(casLandingUri);
    await AhpuWebVpnSpec.landWithEnlinkFallback(transport, target);
  }

  @override
  bool isSubsystemExpired(Response<dynamic> response) {
    if (isGlobalAuthExpired(response)) return true;
    final path = response.realUri.path.toLowerCase();
    if (path.contains('/authserver/login') ||
        path.contains('/usercas/waplogin') ||
        AhpuWebVpnSpec._isEnclientPath(response.realUri)) {
      return true;
    }
    final wentThroughCas = response.redirects.any((record) {
      final locPath = record.location.path.toLowerCase();
      return locPath.contains('/authserver/login') ||
          locPath.contains('/usercas/waplogin');
    });
    final body = _json(response.data);
    if (wentThroughCas && (response.statusCode != 200 || body == null)) {
      return true;
    }
    return '${body?['code'] ?? ''}' == '2020';
  }
}
