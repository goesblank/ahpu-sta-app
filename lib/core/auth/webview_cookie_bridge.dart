import 'dart:io';

import 'package:flutter/services.dart';

import 'portal_cookie_store.dart';

/// 从系统 WebView CookieManager 读取（含 HttpOnly）会话 Cookie 并同步到 [PortalCookieStore]。
class WebViewCookieBridge {
  WebViewCookieBridge._();

  static const MethodChannel _channel = MethodChannel('ahpu/webview_cookies');

  /// 读取指定 [url] 在系统 WebView 中生效的原始 `Cookie` 头字符串；不支持或异常时返回 null。
  static Future<String?> getCookieHeader(String url) async {
    try {
      final raw = await _channel.invokeMethod<String>('getCookies', {
        'url': url,
      });
      if (raw == null || raw.trim().isEmpty) return null;
      return raw;
    } catch (_) {
      return null;
    }
  }

  /// 解析浏览器 `document.cookie` / `CookieManager.getCookie` 格式的分号分隔键值串。
  static List<Cookie> parseCookieHeader(String raw) {
    final result = <Cookie>[];
    for (final part in raw.split(';')) {
      final trimmed = part.trim();
      if (trimmed.isEmpty) continue;
      final eq = trimmed.indexOf('=');
      if (eq <= 0) continue;
      final name = trimmed.substring(0, eq).trim();
      final value = trimmed.substring(eq + 1).trim();
      if (name.isEmpty) continue;
      try {
        result.add(Cookie(name, value));
      } catch (_) {
        // 忽略不符合 Cookie 名称或字符集规范的畸形项。
      }
    }
    return result;
  }

  /// 检查指定 [url] 在系统 WebView 中是否存在非空的同名 Cookie（大小写不敏感）。
  static Future<bool> hasCookie(String url, String name) async {
    final header = await getCookieHeader(url);
    if (header == null || header.trim().isEmpty) return false;
    final target = name.trim().toLowerCase();
    return parseCookieHeader(header).any(
      (c) => c.name.toLowerCase() == target && c.value.trim().isNotEmpty,
    );
  }

  /// 将若干目标 URL 下的 WebView 会话 Cookie 批量写入 [PortalCookieStore]，返回写入条数。
  ///
  /// [pathOverrides] 可按 Cookie 名称（大小写不敏感）显式覆写存储 `path`
  /// （例如将 `CASTGC` 规范为 `/authserver`、`JSESSIONID` 规范为 `/`）。
  static Future<int> syncUrlsToPortalStore(
    Iterable<String> urls, {
    PortalCookieStore? store,
    Map<String, String> pathOverrides = const {},
  }) async {
    final jar = (store ?? PortalCookieStore.instance).openJar();
    final lowerOverrides = {
      for (final entry in pathOverrides.entries)
        entry.key.trim().toLowerCase(): entry.value,
    };
    var total = 0;
    for (final url in urls) {
      final uri = Uri.tryParse(url);
      if (uri == null || !uri.hasAuthority) continue;
      final header = await getCookieHeader(url);
      if (header == null || header.isEmpty) continue;
      final cookies = parseCookieHeader(header);
      if (cookies.isEmpty) continue;
      if (lowerOverrides.isNotEmpty) {
        for (final cookie in cookies) {
          final overridePath = lowerOverrides[cookie.name.toLowerCase()];
          if (overridePath != null && overridePath.isNotEmpty) {
            cookie.path = overridePath;
          }
        }
      }
      await jar.saveFromResponse(uri, cookies);
      total += cookies.length;
    }
    return total;
  }
}
