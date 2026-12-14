import 'dart:io';
import 'dart:typed_data';

import 'package:ahpu_campus_app/core/network/campus_net_detector.dart';
import 'package:ahpu_campus_app/core/network/vpn_dio.dart';
import 'package:ahpu_campus_app/core/network/webvpn_routing_interceptor.dart';
import 'package:ahpu_campus_app/core/network/webvpn_url_codec.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _CapturingAdapter implements HttpClientAdapter {
  RequestOptions? lastOptions;
  DioException? nextError;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastOptions = options;
    if (nextError case final error?) {
      throw DioException(
        requestOptions: options,
        type: error.type,
        error: error.error,
        message: error.message,
      );
    }
    return ResponseBody.fromString('ok', 200);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('WebVpnRoutingInterceptor & vpnDio', () {
    final codec = WebVpnUrlCodec(
      webVpnHost: 'webvpn.example.test',
      webVpnProxyPort: 10443,
      key: 'CASB2021EnLink!!',
      iv: 'CASB2021EnLink!!',
      campusRootDomain: 'example.test',
    );

    test('passes through directly when on campus', () async {
      final adapter = _CapturingAdapter();
      final dio = Dio()
        ..httpClientAdapter = adapter
        ..interceptors.add(
          WebVpnRoutingInterceptor(
            codec: codec,
            detectCampusNetwork: () async => CampusNetworkState.onCampus,
          ),
        );

      await dio.get<String>('https://jwxt.example.test/index.html');
      expect(adapter.lastOptions?.uri.host, 'jwxt.example.test');
      expect(adapter.lastOptions?.extra['vpnDio.usedVpn'], isFalse);
    });

    test('rewrites campus URL and Referer when off campus', () async {
      final adapter = _CapturingAdapter();
      final dio = Dio()
        ..httpClientAdapter = adapter
        ..interceptors.add(
          WebVpnRoutingInterceptor(
            codec: codec,
            detectCampusNetwork: () async => CampusNetworkState.offCampus,
          ),
        );

      await dio.get<String>(
        'https://jwxt.example.test/kbcx/list?xnm=2025',
        options: Options(
          headers: {
            'Referer': 'https://jwxt.example.test/kbcx/index',
            'Origin': 'https://jwxt.example.test',
          },
        ),
      );

      final captured = adapter.lastOptions!;
      expect(captured.uri.host, 'webvpn.example.test');
      expect(captured.uri.port, 10443);
      expect(captured.uri.path, startsWith('/https/webvpn'));
      expect(captured.extra['vpnDio.usedVpn'], isTrue);
      expect(
        codec.restoreUri(captured.uri).toString(),
        'https://jwxt.example.test/kbcx/list?xnm=2025',
      );
      expect(captured.headers['Referer'], contains('webvpn.example.test:10443'));
      expect(captured.headers['Origin'], 'https://webvpn.example.test:10443');
    });

    test('CampusNetDetector respects directOnly and webVpnOnly overrides', () async {
      final detector = CampusNetDetector(probe: () async => false);
      expect(await detector.detect(), CampusNetworkState.offCampus);

      detector.mode.value = CampusNetworkMode.directOnly;
      expect(await detector.detect(), CampusNetworkState.onCampus);

      detector.mode.value = CampusNetworkMode.webVpnOnly;
      expect(await detector.detect(), CampusNetworkState.offCampus);
    });

    test('onError triggers fallback callback only on failed direct campus request', () async {
      var fallbackCalls = 0;
      final adapter = _CapturingAdapter();

      Future<void> triggerError({
        required String url,
        required CampusNetworkState netState,
        required DioExceptionType type,
        Object? inner,
      }) async {
        adapter.nextError = DioException(
          requestOptions: RequestOptions(path: url),
          type: type,
          error: inner,
        );
        final dio = Dio()
          ..httpClientAdapter = adapter
          ..interceptors.add(
            WebVpnRoutingInterceptor(
              codec: codec,
              detectCampusNetwork: () async => netState,
              onDirectConnectionFailed: () => fallbackCalls++,
            ),
          );
        await expectLater(dio.get<String>(url), throwsA(isA<DioException>()));
      }

      // 校内直连校内受代理域名且连接报错 -> 触发失效回调
      await triggerError(
        url: 'https://jwxt.example.test/ahpu/login.action',
        netState: CampusNetworkState.onCampus,
        type: DioExceptionType.connectionError,
        inner: const SocketException('closed'),
      );
      expect(fallbackCalls, 1);

      // 已走 WebVPN 的校内域名报错 -> 不重复触发直连失效回调
      await triggerError(
        url: 'https://jwxt.example.test/ahpu/login.action',
        netState: CampusNetworkState.offCampus,
        type: DioExceptionType.connectionError,
      );
      expect(fallbackCalls, 1);

      // 公网外域名报错 -> 不触发直连失效回调
      await triggerError(
        url: 'https://api.github.com/releases/latest',
        netState: CampusNetworkState.onCampus,
        type: DioExceptionType.connectionTimeout,
      );
      expect(fallbackCalls, 1);
    });
  });
}
