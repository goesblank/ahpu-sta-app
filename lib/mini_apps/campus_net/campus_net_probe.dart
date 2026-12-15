import 'dart:convert';
import 'dart:io';

import '../../core/config/campus_config.dart';
import '../../core/logging/app_log.dart';

/// 校园网 204 连通性探测结果类型。
enum CampusNetProbeKind {
  /// 外网已连通（收到 HTTP 204）。
  online,

  /// 检测到校园网网关劫持并重定向至认证门户。
  captivePortal,

  /// 探测无响应或网络不可达。
  unreachable,
}

/// 单次 204 连通性探测结果。
class CampusNetProbeResult {
  const CampusNetProbeResult({
    required this.kind,
    this.portalUri,
    this.statusCode,
  });

  final CampusNetProbeKind kind;
  final Uri? portalUri;
  final int? statusCode;

  bool get isOnline => kind == CampusNetProbeKind.online;
  bool get isCaptivePortal => kind == CampusNetProbeKind.captivePortal;
}

/// 纯 Dart 校园网连通性与网关劫持探测器（不携带任何 Cookie/个人凭据）。
class CampusNetProbe {
  CampusNetProbe({
    List<String>? probeUrls,
    Duration? timeout,
    this.singleProbe,
  }) : _probeUrls = probeUrls ?? kCampusNetProbeUrls,
       _timeout = timeout ?? const Duration(milliseconds: 2500);

  static final _log = AppLog.logger('campus_net.probe');

  final List<String> _probeUrls;
  final Duration _timeout;
  final Future<CampusNetProbeResult> Function(Uri url)? singleProbe;

  /// 安工程 SAM+ 官方主认证入口。
  static Uri get defaultPortalUri =>
      Uri.https(CampusHosts.campusNet, '/portal/portal-main');

  /// 安工程 SAM+ 备用认证入口（网关未跳转或主入口未刷出表单时回退）。
  static Uri get fallbackPortalUri =>
      Uri.https(CampusHosts.campusNet, '/portal/entry/pc/finish');

  /// 依次探测公开 204 端点，尽快判定外网已通或捕获网关重定向门户地址。
  Future<CampusNetProbeResult> probe() async {
    CampusNetProbeResult last = const CampusNetProbeResult(
      kind: CampusNetProbeKind.unreachable,
    );
    for (final raw in _probeUrls) {
      final uri = Uri.tryParse(raw);
      if (uri == null) continue;
      final res = await (singleProbe?.call(uri) ?? _probeOnce(uri));
      if (res.isOnline || res.isCaptivePortal) {
        _log.debug(
          'probe.completed',
          fields: {
            'stage': 'campus_net.probe',
            'outcome': res.isOnline ? 'success' : 'captive_portal',
            'status_code': ?res.statusCode,
            'details': {
              'probe_host': uri.host,
              'kind': res.kind.name,
              'portal_host': ?res.portalUri?.host,
              'portal_path': ?res.portalUri?.path,
            },
          },
        );
        return res;
      }
      last = res;
    }
    _log.debug(
      'probe.completed',
      fields: {
        'stage': 'campus_net.probe',
        'outcome': 'unreachable',
        'details': {'kind': last.kind.name, 'probe_count': _probeUrls.length},
      },
    );
    return last;
  }

  /// 从 200 HTML 响应体中提取常见校园网网关 JS / Meta 重定向地址。
  static Uri? extractHtmlRedirectUri(String html, Uri baseUri) {
    final trimmed = html.trim();
    if (trimmed.isEmpty) return null;
    final patterns = <RegExp>[
      RegExp(
        r'''(?:window\.)?(?:top\.)?location(?:\.href)?\s*=\s*['"]([^'"]+)['"]''',
        caseSensitive: false,
      ),
      RegExp(
        r'''location\.replace\(\s*['"]([^'"]+)['"]\s*\)''',
        caseSensitive: false,
      ),
      RegExp(
        r'''<meta[^>]+http-equiv\s*=\s*['"]?refresh['"]?[^>]+content\s*=\s*['"][^'"]*url\s*=\s*([^'">\s]+)''',
        caseSensitive: false,
      ),
    ];
    for (final pattern in patterns) {
      final match = pattern.firstMatch(trimmed);
      final raw = match?.group(1)?.trim();
      if (raw == null || raw.isEmpty) continue;
      final resolved = baseUri.resolve(raw);
      if (resolved.scheme == 'http' || resolved.scheme == 'https') {
        return resolved;
      }
    }
    return null;
  }

  Future<CampusNetProbeResult> _probeOnce(Uri uri) async {
    final client = HttpClient()..connectionTimeout = _timeout;
    try {
      final req = await client.getUrl(uri).timeout(_timeout);
      req.followRedirects = false;
      req.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
      final res = await req.close().timeout(_timeout);
      final status = res.statusCode;
      if (status == 204) {
        await res.drain<void>().timeout(const Duration(milliseconds: 500));
        return CampusNetProbeResult(
          kind: CampusNetProbeKind.online,
          statusCode: status,
        );
      }
      if (status >= 300 && status < 400) {
        final location = res.headers.value(HttpHeaders.locationHeader);
        await res.drain<void>().timeout(const Duration(milliseconds: 500));
        final portal = location != null && location.trim().isNotEmpty
            ? uri.resolve(location.trim())
            : defaultPortalUri;
        return CampusNetProbeResult(
          kind: CampusNetProbeKind.captivePortal,
          portalUri: portal,
          statusCode: status,
        );
      }
      final body = await res
          .transform(utf8.decoder)
          .take(8)
          .join()
          .timeout(const Duration(milliseconds: 800), onTimeout: () => '');
      final redirected = extractHtmlRedirectUri(body, uri);
      if (redirected != null) {
        return CampusNetProbeResult(
          kind: CampusNetProbeKind.captivePortal,
          portalUri: redirected,
          statusCode: status,
        );
      }
      if (status == 200 && body.trim().isEmpty) {
        return CampusNetProbeResult(
          kind: CampusNetProbeKind.online,
          statusCode: status,
        );
      }
      return CampusNetProbeResult(
        kind: CampusNetProbeKind.captivePortal,
        portalUri: defaultPortalUri,
        statusCode: status,
      );
    } catch (_) {
      return const CampusNetProbeResult(kind: CampusNetProbeKind.unreachable);
    } finally {
      client.close(force: true);
    }
  }
}
