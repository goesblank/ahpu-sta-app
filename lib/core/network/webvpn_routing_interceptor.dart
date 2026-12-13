import 'package:dio/dio.dart';

import 'campus_net_detector.dart';
import 'vpn_http_adapter.dart' show CampusNetworkDetector, CampusNetworkState, forceVpnKey;
import 'webvpn_url_codec.dart';

/// 记录被 WebVPN 重写前的原始 URI，供日志与重定向还原使用。
const webVpnOriginalUriKey = 'webvpn.originalUri';

/// 透明 WebVPN 路由拦截器：
/// - 校内环境：原样直连，零额外开销；
/// - 校外环境（或强制 WebVPN）：自动把校内域名请求及 Referer/Origin 重写为
///   `webvpn.<校园根域>` 代理路径。
class WebVpnRoutingInterceptor extends Interceptor {
  WebVpnRoutingInterceptor({
    WebVpnUrlCodec? codec,
    CampusNetworkDetector? detectCampusNetwork,
    this.forceWebVpn = false,
  }) : _codec = codec ?? WebVpnUrlCodec.instance,
       _detectCampusNetwork =
           detectCampusNetwork ?? CampusNetDetector.instance.detect;

  final WebVpnUrlCodec _codec;
  final CampusNetworkDetector _detectCampusNetwork;
  final bool forceWebVpn;

  @override
  void onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    try {
      final uri = options.uri;
      if (!_codec.shouldProxyHost(uri.host)) {
        options.extra['vpnDio.usedVpn'] = false;
        handler.next(options);
        return;
      }

      final forced = options.extra[forceVpnKey] as bool? ?? forceWebVpn;
      final useWebVpn =
          forced || await _detectCampusNetwork() != CampusNetworkState.onCampus;
      options.extra['vpnDio.usedVpn'] = useWebVpn;
      if (!useWebVpn) {
        handler.next(options);
        return;
      }

      options.extra[webVpnOriginalUriKey] = uri;
      final rewritten = _codec.rewriteUri(uri);
      options.baseUrl = '';
      options.path = rewritten.toString();

      // 同步重写 Referer / Origin，避免校内反跨站校验拒绝 WebVPN 代理请求。
      _rewriteHeaderUri(options.headers, 'Referer');
      _rewriteHeaderUri(options.headers, 'referer');
      _rewriteHeaderOrigin(options.headers, 'Origin');
      _rewriteHeaderOrigin(options.headers, 'origin');

      handler.next(options);
    } catch (error, stackTrace) {
      handler.reject(
        DioException(
          requestOptions: options,
          error: error,
          stackTrace: stackTrace,
        ),
        true,
      );
    }
  }

  void _rewriteHeaderUri(Map<String, dynamic> headers, String key) {
    final value = headers[key];
    if (value is! String || value.isEmpty) return;
    final parsed = Uri.tryParse(value);
    if (parsed == null || !_codec.shouldProxyHost(parsed.host)) return;
    headers[key] = _codec.rewriteUri(parsed).toString();
  }

  void _rewriteHeaderOrigin(Map<String, dynamic> headers, String key) {
    final value = headers[key];
    if (value is! String || value.isEmpty) return;
    final parsed = Uri.tryParse(value);
    if (parsed == null || !_codec.shouldProxyHost(parsed.host)) return;
    headers[key] = 'https://${_codec.webVpnHost}';
  }
}
