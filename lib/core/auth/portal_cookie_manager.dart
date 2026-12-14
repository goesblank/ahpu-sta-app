import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import '../logging/app_log.dart';
import '../network/webvpn_url_codec.dart';
import 'portal_cookie_store.dart';

/// 只负责 Cookie 读写和学校响应中畸形 Set-Cookie 的规范化。
class PortalCookieManager extends CookieManager {
  static final _log = AppLog.logger('core.auth.cookie_manager');
  PortalCookieManager(super.cookieJar, {this.store, this.checkSession}) {
    ignoreInvalidCookies = true;
  }

  /// Cookie 的账号和域代次来源，防止旧响应覆盖重登后的 Cookie。
  final PortalCookieStore? store;
  final void Function()? checkSession;
  static const _revisionKey = 'portal.cookieHostRevision';
  static const _rawRevisionKey = 'portal.cookieRawHostRevision';
  static const _generationKey = 'portal.cookieAccountGeneration';
  static const _refreshOwnerKey = 'portal.cookieRefreshOwner';
  static const _logicalHostKey = 'portal.cookieLogicalHost';
  static const _webVpnOriginalUriKey = 'webvpn.originalUri';

  String _logicalHost(RequestOptions options) {
    final original = options.extra[_webVpnOriginalUriKey];
    if (original is Uri && original.host.isNotEmpty) return original.host;
    final restored = WebVpnUrlCodec.instance.restoreUri(options.uri);
    return restored.host.isNotEmpty ? restored.host : options.uri.host;
  }

  Map<String, int>? _sessionRevisions(RequestOptions options) {
    final raw = options.extra[PortalCookieStore.hostRevisionsKey];
    return raw is Map ? Map<String, int>.from(raw) : null;
  }

  bool _snapshotMatches(RequestOptions options) {
    final snapshot = _sessionRevisions(options);
    return store == null ||
        snapshot == null ||
        snapshot.entries.every(
          (entry) => store!.hostRevision(entry.key) == entry.value,
        );
  }

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    try {
      checkSession?.call();
      final store = this.store;
      if (store != null) {
        final logicalHost = _logicalHost(options);
        final scoped = store.requestHostRevisions;
        final snapshot =
            _sessionRevisions(options) ??
            (scoped?.containsKey(logicalHost) == true ||
                    scoped?.containsKey(options.uri.host) == true
                ? scoped
                : null);
        final generation =
            options.extra[PortalCookieStore.accountGenerationKey] as int? ??
            store.requestAccountGeneration ??
            store.generation;
        if (snapshot != null) {
          options.extra[PortalCookieStore.hostRevisionsKey] =
              Map<String, int>.unmodifiable(snapshot);
          store.checkHostRevisions(snapshot);
        }
        options.extra[PortalCookieStore.accountGenerationKey] = generation;
        store.checkGeneration(generation);
        final rawHost = PortalCookieStore.normalizeHost(options.uri.host);
        options.extra[_logicalHostKey] = logicalHost;
        options.extra[_revisionKey] =
            snapshot?[logicalHost] ?? store.hostRevision(logicalHost);
        options.extra[_rawRevisionKey] =
            snapshot?[rawHost] ?? store.hostRevision(rawHost);
        options.extra[_generationKey] = generation;
        options.extra[_refreshOwnerKey] = store.requestRefreshOwner;
      }
      final cookies = await loadCookies(options);
      checkSession?.call();
      if (store != null) {
        store.checkGeneration(options.extra[_generationKey] as int);
        final snapshot = _sessionRevisions(options);
        if (snapshot != null) store.checkHostRevisions(snapshot);
      }
      if (options.cancelToken?.isCancelled == true) {
        throw options.cancelToken!.cancelError!;
      }
      options.headers[HttpHeaders.cookieHeader] = cookies.isNotEmpty
          ? cookies
          : null;
      handler.next(options);
    } catch (error, stackTrace) {
      handler.reject(
        error is DioException
            ? error
            : DioException(
                requestOptions: options,
                error: error,
                stackTrace: stackTrace,
              ),
        true,
      );
    }
  }

  @override
  Future<void> onResponse(
    Response response,
    ResponseInterceptorHandler handler,
  ) async {
    if (response.requestOptions.cancelToken?.isCancelled == true) {
      handler.next(response);
      return;
    }
    try {
      checkSession?.call();
      final expected = response.requestOptions.extra[_revisionKey];
      final rawExpected = response.requestOptions.extra[_rawRevisionKey];
      final logicalHost =
          response.requestOptions.extra[_logicalHostKey] as String? ??
          _logicalHost(response.requestOptions);
      final rawHost = PortalCookieStore.normalizeHost(
        response.requestOptions.uri.host,
      );
      final serviceExpired =
          store != null && expected != store!.hostRevision(logicalHost);
      final gatewayExpired =
          store != null &&
          rawExpected is int &&
          rawExpected != store!.hostRevision(rawHost);
      final allExpired = logicalHost == rawHost
          ? serviceExpired
          : (serviceExpired && gatewayExpired);
      if (!_snapshotMatches(response.requestOptions) || allExpired) {
        // 业务层仍可查看失效响应，用 revision 合并恢复；旧 Cookie 不再写回。
        handler.next(response);
        return;
      }
    } catch (error, stackTrace) {
      handler.reject(
        DioException(
          requestOptions: response.requestOptions,
          error: error,
          stackTrace: stackTrace,
        ),
        true,
      );
      return;
    }
    await super.onResponse(response, handler);
  }

  /// 仅在 Cookie 边界逗号处拆分，Expires 日期中的逗号不构成边界。
  static final _setCookieSeparator = RegExp(r',(?=\s*[^=;,\s]+\s*=)');
  static final _sameSiteNone = RegExp(
    r';\s*samesite\s*=\s*none\b',
    caseSensitive: false,
  );
  static final _secureAttribute = RegExp(r';\s*secure\b', caseSensitive: false);

  /// 每条 Cookie 只在保护范围内解析一次，不让坏项中断其他合法项。
  static List<Cookie> _parseSetCookieHeaders(Iterable<String> headers) {
    final kept = <Cookie>[];
    var discarded = 0;
    for (final header in headers) {
      for (final raw in header.split(_setCookieSeparator)) {
        if (raw.trim().isEmpty) continue;
        final repaired =
            _sameSiteNone.hasMatch(raw) && !_secureAttribute.hasMatch(raw)
            ? raw.replaceAll(_sameSiteNone, '')
            : raw;
        try {
          kept.add(Cookie.fromSetCookieValue(repaired));
        } on FormatException {
          discarded++;
        } on HttpException {
          discarded++;
        }
      }
    }
    if (discarded > 0) {
      _log.warning(
        'cookie.invalid_discarded',
        fields: {
          'skipped_count': discarded,
          'reason_code': 'response_cookie_invalid',
          'stage': 'session.cookie.parse',
        },
      );
    }
    return kept;
  }

  static final _proxiedPrefixPattern = RegExp(
    r'^/(https?)/(webvpn[0-9a-fA-F]{32,})(?:/|$)',
  );

  /// 修正 Enlink WebVPN `:10443/<scheme>/webvpn<hex>` 代理响应下发的 Cookie：
  /// 1. 清除校内后端原始 Domain（否则与 `webvpn` 主机不匹配而被丢弃）；
  /// 2. 网关全局 Cookie（`GUESTSESSIONID`、`access_token`、`rurl`、`gate` 等）
  ///    始终保留在根路径 `/`，避免无法覆盖根路径旧值导致 302 死循环；
  /// 3. 校内子系统 Cookie 的相对 `Path`（如 `/ahpu`、`/`）补齐 `/<scheme>/webvpn<hex>`
  ///    前缀，防止不同子系统的 `JSESSIONID` 互相覆盖。
  @visibleForTesting
  static List<Cookie> normalizeWebVpnCookies(
    Uri requestUri,
    List<Cookie> cookies, {
    WebVpnUrlCodec? codec,
  }) {
    final resolvedCodec = codec ?? WebVpnUrlCodec.instance;
    if (!resolvedCodec.isWebVpnUri(requestUri) || cookies.isEmpty) {
      return cookies;
    }
    final match = _proxiedPrefixPattern.firstMatch(requestUri.path);
    if (match == null) return cookies;
    final prefix = '/${match.group(1)!.toLowerCase()}/${match.group(2)!}';
    final normalized = <Cookie>[];
    for (final cookie in cookies) {
      final copy = Cookie(cookie.name, cookie.value)
        ..expires = cookie.expires
        ..maxAge = cookie.maxAge
        ..httpOnly = cookie.httpOnly
        ..secure = cookie.secure
        ..sameSite = cookie.sameSite;
      final domain = cookie.domain?.trim();
      if (domain != null && domain.isNotEmpty) {
        final cleanDomain = domain.startsWith('.')
            ? domain.substring(1).toLowerCase()
            : domain.toLowerCase();
        if (cleanDomain == resolvedCodec.webVpnHost) {
          copy.domain = domain;
        }
      }
      if (WebVpnUrlCodec.isGatewayCookieName(cookie.name)) {
        copy.path = '/';
        normalized.add(copy);
        continue;
      }
      final rawPath = cookie.path?.trim();
      if (rawPath != null && rawPath.isNotEmpty) {
        if (rawPath == prefix || rawPath.startsWith('$prefix/')) {
          copy.path = rawPath;
        } else {
          final suffix = rawPath.startsWith('/') ? rawPath : '/$rawPath';
          copy.path = '$prefix$suffix';
        }
      }
      normalized.add(copy);
    }
    return normalized;
  }

  /// 只保存实际响应来源；取消或失效的响应不写回 Cookie。
  @override
  Future<void> saveCookies(Response response) async {
    final options = response.requestOptions;
    if (options.cancelToken?.isCancelled == true ||
        !_snapshotMatches(options)) {
      return;
    }
    checkSession?.call();
    final parsed = _parseSetCookieHeaders([
      for (final entry in response.headers.map.entries)
        if (entry.key.toLowerCase() == HttpHeaders.setCookieHeader)
          ...entry.value,
    ]);
    final cookies = normalizeWebVpnCookies(options.uri, parsed);
    if (cookies.isEmpty || options.cancelToken?.isCancelled == true) return;
    final store = this.store;
    final expected = options.extra[_revisionKey];
    final generation = options.extra[_generationKey];
    if (store != null && expected is int && generation is int) {
      await store.saveForRevision(
        options.uri,
        cookies,
        generation: generation,
        hostRevision: expected,
        rawHostRevision: options.extra[_rawRevisionKey] as int?,
        logicalHost: options.extra[_logicalHostKey] as String? ??
            _logicalHost(options),
        refreshOwner: options.extra[_refreshOwnerKey],
        sessionRevisions: _sessionRevisions(options),
        isCancelled: () => options.cancelToken?.isCancelled == true,
      );
      return;
    }
    await cookieJar.saveFromResponse(options.uri, cookies);
  }
}
