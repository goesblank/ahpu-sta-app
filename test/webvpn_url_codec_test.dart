import 'package:ahpu_campus_app/core/network/webvpn_url_codec.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('WebVpnUrlCodec', () {
    final codec = WebVpnUrlCodec(
      webVpnHost: 'webvpn.example.test',
      key: 'wrdvpnisthebest!',
      iv: 'wrdvpnisthebest!',
      campusRootDomain: 'example.test',
    );

    test('round-trips standard https campus URL with path and query', () {
      final origin = Uri.parse(
        'https://jwxt.example.test/jwglxt/kbcx/index.html?xnm=2025&xqm=3#top',
      );
      final proxied = codec.rewriteUri(origin);

      expect(proxied.scheme, 'https');
      expect(proxied.host, 'webvpn.example.test');
      expect(proxied.path, startsWith('/https/'));
      expect(proxied.query, 'xnm=2025&xqm=3');
      expect(proxied.fragment, 'top');

      final restored = codec.restoreUri(proxied);
      expect(restored.toString(), origin.toString());
    });

    test('preserves non-default port for http and https URLs', () {
      final origin = Uri.parse('http://10.10.2.3:8080/portal/home');
      final proxied = codec.rewriteUri(origin);

      expect(proxied.path, startsWith('/http-8080/'));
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
        expect(codec.decryptHost(encrypted), host);
      }
    });

    test('does not double-rewrite an existing WebVPN URL', () {
      final proxied = codec.rewriteUri(Uri.parse('https://jwxt.example.test/'));
      expect(codec.rewriteUri(proxied).toString(), proxied.toString());
    });

    test('identifies campus subdomains and private IPs for proxying', () {
      expect(codec.shouldProxyHost('jwxt.example.test'), isTrue);
      expect(codec.shouldProxyHost('10.20.30.40'), isTrue);
      expect(codec.shouldProxyHost('192.168.1.10'), isTrue);
      expect(codec.shouldProxyHost('webvpn.example.test'), isFalse);
      expect(codec.shouldProxyHost('127.0.0.1'), isFalse);
      expect(codec.shouldProxyHost('github.com'), isFalse);
    });
  });
}
