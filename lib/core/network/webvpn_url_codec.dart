import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

import '../config/campus_config.dart';

/// 安徽工程大学 WebVPN URL 编解码器（兼容标准 Wengine AES-128-CFB 网关规则）。
///
/// 典型映射：
/// `https://jwxt.<root>/path?a=1` →
/// `https://webvpn.<root>/https/<hex(iv)><hex(aes_cfb128(host))>/path?a=1`
///
/// 若校方 WebVPN 采用非默认端口，协议段形式为 `http-8080` / `https-8443`。
class WebVpnUrlCodec {
  WebVpnUrlCodec({
    String? webVpnHost,
    String? key,
    String? iv,
    String? campusRootDomain,
  }) : webVpnHost = (webVpnHost ?? CampusHosts.webvpn).toLowerCase(),
       _key = Uint8List.fromList(utf8.encode(key ?? kWebVpnKey)),
       _iv = Uint8List.fromList(utf8.encode(iv ?? kWebVpnIv)),
       _campusRoot = (campusRootDomain ?? kCampusRootDomain).toLowerCase() {
    if (_key.length != 16) {
      throw ArgumentError.value(_key.length, 'key', 'AES-128 密钥长度必须为 16 字节');
    }
    if (_iv.length != 16) {
      throw ArgumentError.value(_iv.length, 'iv', 'AES-128-CFB IV 长度必须为 16 字节');
    }
  }

  /// 全局默认实例（读取 campus_config.dart 中的 hex 配置）。
  static final instance = WebVpnUrlCodec();

  final String webVpnHost;
  final Uint8List _key;
  final Uint8List _iv;
  final String _campusRoot;

  static final _proxiedPathPattern = RegExp(
    r'^/(https?)(?:-(\d+))?/([0-9a-fA-F]{32,})(/.*)?$',
  );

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
    if (_campusRoot.isNotEmpty &&
        (lower == _campusRoot || lower.endsWith('.$_campusRoot'))) {
      return true;
    }
    // RFC1918 校内私有网段（10.x / 172.16-31.x / 192.168.x）与教育网内网 IP
    return RegExp(
      r'^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)',
    ).hasMatch(lower);
  }

  /// 将原始校内 [origin] 改写为 WebVPN 代理地址；非 HTTP(S) 或已是 WebVPN 地址原样返回。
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
    final protoSegment = isDefaultPort ? scheme : '$scheme-${origin.port}';
    final encodedHost = encryptHost(origin.host);
    final rawPath = origin.path.isEmpty
        ? '/'
        : (origin.path.startsWith('/') ? origin.path : '/${origin.path}');
    return Uri(
      scheme: 'https',
      host: webVpnHost,
      path: '/$protoSegment/$encodedHost$rawPath',
      query: origin.hasQuery ? origin.query : null,
      fragment: origin.hasFragment ? origin.fragment : null,
    );
  }

  /// 将 WebVPN 代理地址 [proxied] 还原为原始校内地址；非代理格式原样返回。
  Uri restoreUri(Uri proxied) {
    if (!isWebVpnUri(proxied)) return proxied;
    final match = _proxiedPathPattern.firstMatch(proxied.path);
    if (match == null) return proxied;
    final scheme = match.group(1)!.toLowerCase();
    final portText = match.group(2);
    final encrypted = match.group(3)!;
    final restPath = match.group(4) ?? '/';
    final host = decryptHost(encrypted);
    if (host == null || host.isEmpty) return proxied;
    final port = portText == null ? null : int.tryParse(portText);
    return Uri(
      scheme: scheme,
      host: host,
      port: port,
      path: restPath,
      query: proxied.hasQuery ? proxied.query : null,
      fragment: proxied.hasFragment ? proxied.fragment : null,
    );
  }

  /// 使用 AES-128-CFB（128 位分段）加密主机名，返回 `hex(iv) + hex(ciphertext)`。
  String encryptHost(String host) {
    final plain = Uint8List.fromList(utf8.encode(host));
    final cipherText = _processCfb128(plain, encrypt: true);
    return '${_toHex(_iv)}${_toHex(cipherText)}';
  }

  /// 解密 `hex(iv) + hex(ciphertext)` 为原始主机名；格式异常返回 null。
  String? decryptHost(String hexPayload) {
    if (hexPayload.length < 34 || hexPayload.length.isOdd) return null;
    try {
      final iv = _fromHex(hexPayload.substring(0, 32));
      final cipherBytes = _fromHex(hexPayload.substring(32));
      final plain = _processCfb128(cipherBytes, encrypt: false, ivOverride: iv);
      return utf8.decode(plain);
    } catch (_) {
      return null;
    }
  }

  Uint8List _processCfb128(
    Uint8List input, {
    required bool encrypt,
    Uint8List? ivOverride,
  }) {
    if (input.isEmpty) return Uint8List(0);
    final cipher = CFBBlockCipher(AESEngine(), 128)
      ..init(
        encrypt,
        ParametersWithIV<KeyParameter>(KeyParameter(_key), ivOverride ?? _iv),
      );
    final paddedLen = ((input.length + 15) ~/ 16) * 16;
    final paddedIn = Uint8List(paddedLen)..setRange(0, input.length, input);
    final paddedOut = Uint8List(paddedLen);
    for (var offset = 0; offset < paddedLen; offset += 16) {
      cipher.processBlock(paddedIn, offset, paddedOut, offset);
    }
    return Uint8List.sublistView(paddedOut, 0, input.length);
  }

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
