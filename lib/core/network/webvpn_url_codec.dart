import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

import '../config/campus_config.dart';

/// 安徽工程大学 Enlink WebVPN URL 编解码器（AES-128-CBC + PKCS7）。
///
/// 典型映射：
/// `http://xjwxt.<root>/ahpu/login.action` →
/// `https://webvpn.<root>:10443/http/webvpn<hex(aes_cbc_pkcs7(host))>/ahpu/login.action`
///
/// 非默认端口直接拼在明文主机段中（如 `host:8080`）再执行 AES-128-CBC 加密。
class WebVpnUrlCodec {
  WebVpnUrlCodec({
    String? webVpnHost,
    int? webVpnProxyPort,
    String? key,
    String? iv,
    String? campusRootDomain,
    Set<String>? directHosts,
  }) : webVpnHost = (webVpnHost ?? CampusHosts.webvpn).toLowerCase(),
       webVpnProxyPort = webVpnProxyPort ?? kWebVpnProxyPort,
       _key = Uint8List.fromList(utf8.encode(key ?? kWebVpnKey)),
       _iv = Uint8List.fromList(utf8.encode(iv ?? kWebVpnIv)),
       _campusRoot = (campusRootDomain ?? kCampusRootDomain).toLowerCase(),
       _directHosts = _resolveDirectHosts(
         (campusRootDomain ?? kCampusRootDomain).toLowerCase(),
         directHosts,
       ) {
    if (_key.length != 16) {
      throw ArgumentError.value(_key.length, 'key', 'AES-128 密钥长度必须为 16 字节');
    }
    if (_iv.length != 16) {
      throw ArgumentError.value(_iv.length, 'iv', 'AES-128-CBC IV 长度必须为 16 字节');
    }
  }

  /// 全局默认实例（读取 campus_config.dart 中的 hex 配置）。
  static final instance = WebVpnUrlCodec();

  static const _hostPrefix = 'webvpn';

  /// Enlink WebVPN 网关自身维护的根路径 Cookie 名称（小写）。
  ///
  /// 这些 Cookie 属于 `webvpn.<root>` 网关全局会话，绝不能被改写到
  /// `/<scheme>/webvpn<hex>/` 子路径下，否则 `:10443` 下发新的 `GUESTSESSIONID`
  /// 时无法覆盖根路径旧值，从而引发 302 死循环。
  static const Set<String> gatewayCookieNames = {
    'guestsessionid',
    'access_token',
    'rurl',
    'gate',
    'wengine_vpn_ticket',
    'show_vpn',
    'refresh',
    'entoken',
  };

  /// 判断 Cookie 名称是否属于 Enlink WebVPN 网关全局 Cookie。
  static bool isGatewayCookieName(String name) =>
      gatewayCookieNames.contains(name.trim().toLowerCase());

  final String webVpnHost;
  final int webVpnProxyPort;
  final Uint8List _key;
  final Uint8List _iv;
  final String _campusRoot;
  final Set<String> _directHosts;
  static const _hostCacheLimit = 64;
  final Map<String, String> _encryptCache = {};
  final Map<String, String?> _decryptCache = {};

  static Set<String> _resolveDirectHosts(
    String campusRoot,
    Set<String>? directHosts,
  ) {
    if (directHosts != null) {
      return {for (final host in directHosts) host.toLowerCase()};
    }
    if (campusRoot.isEmpty) return const {};
    return {
      'ids.$campusRoot',
      'www.$campusRoot',
      'jwc.$campusRoot',
      'opac.$campusRoot',
      'lib.$campusRoot',
      '2ndc.$campusRoot',
      'tysf.$campusRoot',
    };
  }

  static final _proxiedPathPattern = RegExp(
    r'^/(https?)/(webvpn[0-9a-fA-F]{32,})(/.*)?$',
  );

  /// 代理服务源地址（例如 `https://webvpn.<root>:10443`）。
  String get proxyOrigin => webVpnProxyPort == 443
      ? 'https://$webVpnHost'
      : 'https://$webVpnHost:$webVpnProxyPort';

  /// 判断 [uri] 是否已经是 WebVPN 网关地址。
  bool isWebVpnUri(Uri uri) => uri.host.toLowerCase() == webVpnHost;

  /// 判断目标主机是否需要经校园 WebVPN 代理（校内子域或私有网段 IP）。
  bool shouldProxyHost(String host) {
    final lower = host.toLowerCase();
    if (lower.isEmpty ||
        lower == webVpnHost ||
        lower == 'localhost' ||
        lower == '127.0.0.1') {
      return false;
    }
    if (_directHosts.contains(lower)) {
      return false;
    }
    if (_campusRoot.isNotEmpty &&
        (lower == _campusRoot || lower.endsWith('.$_campusRoot'))) {
      return true;
    }
    // RFC1918 校内私有网段（10.x / 172.16-31.x / 192.168.x）
    return RegExp(
      r'^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)',
    ).hasMatch(lower);
  }

  /// 将原始校内 [origin] 改写为 Enlink WebVPN 代理地址；非 HTTP(S) 或已是 WebVPN 地址原样返回。
  Uri rewriteUri(Uri origin) {
    final scheme = origin.scheme.toLowerCase();
    if ((scheme != 'http' && scheme != 'https') ||
        origin.host.isEmpty ||
        isWebVpnUri(origin)) {
      return origin;
    }
    final isDefaultPort =
        !origin.hasPort ||
        (scheme == 'http' && origin.port == 80) ||
        (scheme == 'https' && origin.port == 443);
    final hostTarget = isDefaultPort
        ? origin.host
        : '${origin.host}:${origin.port}';
    final encodedHost = encryptHost(hostTarget);
    final rawPath = origin.path.isEmpty
        ? '/'
        : (origin.path.startsWith('/') ? origin.path : '/${origin.path}');
    return Uri(
      scheme: 'https',
      host: webVpnHost,
      port: webVpnProxyPort == 443 ? null : webVpnProxyPort,
      path: '/$scheme/$encodedHost$rawPath',
      query: origin.hasQuery ? origin.query : null,
      fragment: origin.hasFragment ? origin.fragment : null,
    );
  }

  /// 将 Enlink WebVPN 代理地址 [proxied] 还原为原始校内地址；非代理格式原样返回。
  Uri restoreUri(Uri proxied) {
    if (!isWebVpnUri(proxied)) return proxied;
    final match = _proxiedPathPattern.firstMatch(proxied.path);
    if (match == null) return proxied;
    final scheme = match.group(1)!.toLowerCase();
    final encrypted = match.group(2)!;
    final restPath = match.group(3) ?? '/';
    final hostTarget = decryptHost(encrypted);
    if (hostTarget == null || hostTarget.isEmpty) return proxied;

    String host = hostTarget;
    int? port;
    final colonIndex = hostTarget.lastIndexOf(':');
    if (colonIndex > 0) {
      final parsedPort = int.tryParse(hostTarget.substring(colonIndex + 1));
      if (parsedPort != null) {
        host = hostTarget.substring(0, colonIndex);
        port = parsedPort;
      }
    }
    return Uri(
      scheme: scheme,
      host: host,
      port: port,
      path: restPath,
      query: proxied.hasQuery ? proxied.query : null,
      fragment: proxied.hasFragment ? proxied.fragment : null,
    );
  }

  /// 使用 Enlink AES-128-CBC + PKCS7 加密主机段（`host` 或 `host:port`），
  /// 返回 `webvpn` + 小写十六进制密文。
  String encryptHost(String hostTarget) {
    final cached = _encryptCache[hostTarget];
    if (cached != null) return cached;
    final plain = Uint8List.fromList(utf8.encode(hostTarget));
    final cipher = _createCipher(encrypt: true);
    final cipherText = cipher.process(plain);
    final encoded = '$_hostPrefix${_toHex(cipherText)}';
    if (_encryptCache.length >= _hostCacheLimit) {
      _encryptCache.remove(_encryptCache.keys.first);
    }
    _encryptCache[hostTarget] = encoded;
    return encoded;
  }

  /// 解密 `webvpn<hex>`（或纯 `<hex>`）为原始主机段；格式或填充异常返回 null。
  String? decryptHost(String encoded) {
    if (_decryptCache.containsKey(encoded)) return _decryptCache[encoded];
    final rawHex = encoded.startsWith(_hostPrefix)
        ? encoded.substring(_hostPrefix.length)
        : encoded;
    if (rawHex.length < 32 || rawHex.length % 32 != 0) return null;
    try {
      final cipherBytes = _fromHex(rawHex);
      final cipher = _createCipher(encrypt: false);
      final plain = cipher.process(cipherBytes);
      final decoded = utf8.decode(plain);
      if (_decryptCache.length >= _hostCacheLimit) {
        _decryptCache.remove(_decryptCache.keys.first);
      }
      _decryptCache[encoded] = decoded;
      return decoded;
    } catch (_) {
      return null;
    }
  }

  PaddedBlockCipherImpl _createCipher({required bool encrypt}) =>
      PaddedBlockCipherImpl(PKCS7Padding(), CBCBlockCipher(AESEngine()))
        ..init(
          encrypt,
          PaddedBlockCipherParameters<ParametersWithIV<KeyParameter>, Null>(
            ParametersWithIV<KeyParameter>(KeyParameter(_key), _iv),
            null,
          ),
        );

  static String _toHex(Uint8List bytes) {
    final buf = StringBuffer();
    for (final b in bytes) {
      buf.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return buf.toString();
  }

  static Uint8List _fromHex(String hex) => Uint8List.fromList([
    for (var i = 0; i < hex.length; i += 2)
      int.parse(hex.substring(i, i + 2), radix: 16),
  ]);
}
