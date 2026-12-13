import 'dart:typed_data';

import 'package:ahpu_campus_app/core/network/campus_net_detector.dart';
import 'package:ahpu_campus_app/core/network/vpn_dio.dart';
import 'package:ahpu_campus_app/core/network/webvpn_routing_interceptor.dart';
import 'package:ahpu_campus_app/core/network/webvpn_url_codec.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _CapturingAdapter implements HttpClientAdapter {
  RequestOptions? lastOptions;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastOptions = options;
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
  });
}
