import 'package:ahpu_campus_app/core/config/campus_config.dart';
import 'package:ahpu_campus_app/core/network/webvpn_url_codec.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('WebVpnUrlCodec (Enlink AES-128-CBC)', () {
    final codec = WebVpnUrlCodec(
      webVpnHost: 'webvpn.example.test',
      webVpnProxyPort: 10443,
      key: 'CASB2021EnLink!!',
      iv: 'CASB2021EnLink!!',
      campusRootDomain: 'example.test',
    );

    test('round-trips standard https campus URL with path, query, and port 10443', () {
      final origin = Uri.parse(
        'https://xjwxt.example.test/ahpu/courseTableForStd.action?xnm=2025#top',
      );
      final proxied = codec.rewriteUri(origin);

      expect(proxied.scheme, 'https');
      expect(proxied.host, 'webvpn.example.test');
      expect(proxied.port, 10443);
      expect(proxied.path, startsWith('/https/webvpn'));
      expect(proxied.query, 'xnm=2025');
      expect(proxied.fragment, 'top');
      expect(codec.proxyOrigin, 'https://webvpn.example.test:10443');

      final restored = codec.restoreUri(proxied);
      expect(restored.toString(), origin.toString());
    });

    test('preserves non-default port inside encrypted host segment', () {
      final origin = Uri.parse('http://10.10.2.3:8080/portal/home');
      final proxied = codec.rewriteUri(origin);

      expect(proxied.port, 10443);
      expect(proxied.path, startsWith('/http/webvpn'));
      final restored = codec.restoreUri(proxied);
      expect(restored.scheme, 'http');
      expect(restored.host, '10.10.2.3');
      expect(restored.port, 8080);
      expect(restored.path, '/portal/home');
    });

    test('handles hostnames shorter, equal to, and longer than 16 bytes', () {
      for (final host in [
        'a.b',
        '1234567890123456',
        'very-long-subsystem.campus.example.test',
      ]) {
        final encrypted = codec.encryptHost(host);
        expect(encrypted, startsWith('webvpn'));
        expect(codec.decryptHost(encrypted), host);
      }
    });

    test('matches live AHPU Enlink WebVPN host ciphertext vectors', () {
      final live = WebVpnUrlCodec.instance;
      expect(
        live.encryptHost(CampusHosts.authserver),
        'webvpn40a1cc242791dfe16b3115ea5846a65e',
      );
      expect(
        live.encryptHost(CampusHosts.jwxt),
        'webvpnd0b10bdb350bb9543ce925f1f45f7a8d037396bf3b450ddbbfbddfc8f5414a4c',
      );
      expect(
        live.encryptHost(CampusHosts.ehall),
        'webvpn2c4498998c5db684fa7b231c6928839d',
      );
      expect(
        live.encryptHost(CampusHosts.secondClass),
        'webvpn843f75477cbacecf014a73df7bd3dcfb57471a052cc3986f7852cd87c7e8bbf5',
      );
    });

    test('does not double-rewrite an existing WebVPN URL', () {
      final proxied = codec.rewriteUri(Uri.parse('http://xjwxt.example.test/'));
      expect(codec.rewriteUri(proxied).toString(), proxied.toString());
    });

    test('identifies campus subdomains and private IPs for proxying', () {
      expect(codec.shouldProxyHost('xjwxt.example.test'), isTrue);
      expect(codec.shouldProxyHost('i.example.test'), isTrue);
      expect(codec.shouldProxyHost('10.20.30.40'), isTrue);
      expect(codec.shouldProxyHost('192.168.1.10'), isTrue);
      expect(codec.shouldProxyHost('ids.example.test'), isFalse);
      expect(codec.shouldProxyHost('www.example.test'), isFalse);
      expect(codec.shouldProxyHost('jwc.example.test'), isFalse);
      expect(codec.shouldProxyHost('opac.example.test'), isFalse);
      expect(codec.shouldProxyHost('lib.example.test'), isFalse);
      expect(codec.shouldProxyHost('2ndc.example.test'), isFalse);
      expect(codec.shouldProxyHost('tysf.example.test'), isFalse);
      expect(codec.shouldProxyHost('webvpn.example.test'), isFalse);
      expect(codec.shouldProxyHost('127.0.0.1'), isFalse);
      expect(codec.shouldProxyHost('github.com'), isFalse);
    });
  });
}
