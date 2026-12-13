import 'package:ahpu_campus_app/core/network/campus_net_detector.dart';
import 'package:ahpu_campus_app/core/network/campus_web_vpn.dart';
import 'package:ahpu_campus_app/core/network/vpn_gateway.dart';
import 'package:ahpu_campus_app/core/network/webvpn_url_codec.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CampusWebVpn (纯 Dart WebVPN URL 改写)', () {
    final codec = WebVpnUrlCodec(
      webVpnHost: 'webvpn.example.test',
      webVpnProxyPort: 10443,
      key: 'CASB2021EnLink!!',
      iv: 'CASB2021EnLink!!',
      campusRootDomain: 'example.test',
    );

    test('校外访问且启用 useCampusVpn 时改写为 WebVPN 地址', () async {
      final detector = CampusNetDetector(probe: () async => false);
      final gateway = VpnGateway(detector: detector, codec: codec);
      final vpn = CampusWebVpn(tunnel: gateway);
      addTearDown(vpn.dispose);
      addTearDown(gateway.dispose);

      final lease = vpn.register(useCampusVpn: true);
      await lease.prepare();
      expect(lease.prepared, isTrue);

      final resolved = await lease.resolveUrl(
        'http://xjwxt.example.test/ahpu/login.action',
      );
      expect(resolved, startsWith('https://webvpn.example.test:10443/http/webvpn'));
      expect(
        codec.restoreUri(Uri.parse(resolved)).toString(),
        'http://xjwxt.example.test/ahpu/login.action',
      );
      await lease.release();
    });

    test('校内直连或关闭 useCampusVpn 时保持原始地址不变', () async {
      final detector = CampusNetDetector(probe: () async => true);
      final gateway = VpnGateway(detector: detector, codec: codec);
      final vpn = CampusWebVpn(tunnel: gateway);
      addTearDown(vpn.dispose);
      addTearDown(gateway.dispose);

      const raw = 'https://jwxt.example.test/jwglxt/index.html';
      final onCampusLease = vpn.register(useCampusVpn: true);
      await onCampusLease.prepare();
      expect(await onCampusLease.resolveUrl(raw), raw);
      await onCampusLease.release();

      detector.mode.value = CampusNetworkMode.webVpnOnly;
      final directLease = vpn.register(useCampusVpn: false);
      await directLease.prepare();
      expect(await directLease.resolveUrl(raw), raw);
      await directLease.release();
    });
  });
}
