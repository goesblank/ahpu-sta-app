import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';

import '../logging/http_diagnostics.dart';
import 'campus_net_detector.dart';
import 'vpn_gateway.dart';
import 'vpn_http_adapter.dart';
import 'webvpn_routing_interceptor.dart';

export 'vpn_http_adapter.dart'
    show CampusNetworkDetector, CampusNetworkState, VpnConnector, forceVpnKey;

/// 创建支持「校内直连 / 校外 WebVPN」自动切换的校园网络 Dio。
///
/// - [forceVpn] 为 true 或单次请求 `Options(extra: {forceVpnKey: true})` 时强制经 WebVPN 改写；
/// - 否则通过 [detectCampusNetwork] 自动判断在校直连还是校外走 WebVPN；
/// - 若外部测试注入了自定义 [connector]，仍兼容旧 [VpnHttpClientAdapter] 行为。
Dio vpnDio({
  BaseOptions? options,
  bool forceVpn = false,
  VpnConnector? connector,
  CampusNetworkDetector? detectCampusNetwork,
  SecurityContext? securityContext,
  SecurityContext Function()? securityContextProvider,
  bool Function(X509Certificate, String, int)? onBadCertificate,
}) {
  final dio = Dio(options);
  final detector =
      detectCampusNetwork ??
      () async =>
          await VpnGateway.campusNetworkDetector?.call() ??
          await CampusNetDetector.instance.detect();

  if (connector != null) {
    final adapter = VpnHttpClientAdapter(
      connector: connector,
      forceVpn: forceVpn,
      detectCampusNetwork: detector,
      securityContext: securityContext,
      securityContextProvider: securityContextProvider,
      onBadCertificate: onBadCertificate,
      createHttpClient: () =>
          HttpClient(context: securityContextProvider?.call() ?? securityContext)
            ..badCertificateCallback = onBadCertificate,
    );
    dio.httpClientAdapter = adapter;
    dio.interceptors.add(VpnIdempotentRetryInterceptor(dio, adapter));
  } else {
    dio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () =>
          HttpClient(context: securityContextProvider?.call() ?? securityContext)
            ..badCertificateCallback = onBadCertificate,
    );
    dio.interceptors.add(
      WebVpnRoutingInterceptor(
        detectCampusNetwork: detector,
        forceWebVpn: forceVpn,
      ),
    );
  }
  installHttpDiagnostics(dio);
  return dio;
}
