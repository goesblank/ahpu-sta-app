import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ahpu_campus_app/core/auth/ahpu_cas_login.dart';
import 'package:ahpu_campus_app/core/auth/campus_transport.dart';
import 'package:ahpu_campus_app/core/auth/service_auth_spec.dart';
import 'package:ahpu_campus_app/core/config/campus_config.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeHttpAdapter implements HttpClientAdapter {
  _FakeHttpAdapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => handler(options);

  @override
  void close({bool force = false}) {}
}

void main() {
  group('AhpuCasLogin', () {
    test('parses execution and pwdEncryptSalt regardless of HTML attribute order', () {
      const html = '''
      <form id="pwdFromId">
        <input value="e1s1&#x2F;abc" name="execution" type="hidden" />
        <input type="hidden" id="pwdEncryptSalt" value="AbCdEfGh12345678" />
        <input type="hidden" name="dllt" value="generalLogin" />
        <input type="hidden" name="cllt" value="userNameLogin" />
      </form>
      ''';

      final params = AhpuCasLogin.parseLoginForm(html);
      expect(params, isNotNull);
      expect(params!.execution, 'e1s1/abc');
      expect(params.salt, 'AbCdEfGh12345678');
      expect(params.dllt, 'generalLogin');
      expect(params.cllt, 'userNameLogin');
    });

    test('falls back to JS variable pwdDefaultEncryptSalt when hidden input missing', () {
      const html = '''
      <script>var pwdDefaultEncryptSalt = "XyZ0123456789012";</script>
      <input type="hidden" name="execution" value="e2s1" />
      ''';

      final params = AhpuCasLogin.parseLoginForm(html);
      expect(params, isNotNull);
      expect(params!.execution, 'e2s1');
      expect(params.salt, 'XyZ0123456789012');
    });

    test('builds CAS login URL preserving : and / in service parameter', () {
      final url = AhpuCasLogin.buildLoginUrl(
        'https://authserver.example.test',
        'https://ehall.example.test/login?foo=1&bar=2',
      );
      expect(
        url,
        'https://authserver.example.test/authserver/login'
        '?service=https://ehall.example.test/login%3Ffoo%3D1%26bar%3D2',
      );
    });

    test('extracts Enlink WebVPN accessToken from hash fragment or query', () {
      final hashUri = Uri.parse(
        'https://webvpn.example.test/enclient/start.html'
        '#/login/wxLoginLoading?accessToken=MOCK_TOKEN_123&ssoLogoutUri=https://x',
      );
      expect(AhpuWebVpnSpec.extractAccessToken(hashUri), 'MOCK_TOKEN_123');

      final queryUri = Uri.parse(
        'https://webvpn.example.test/enclient/callback?accessToken=DIRECT_456',
      );
      expect(AhpuWebVpnSpec.extractAccessToken(queryUri), 'DIRECT_456');
    });

    test('prefers #pwdFromId form over preceding qrLogin/fidoLogin/dynamicLogin forms', () {
      const html = '''
      <form id="qrFormId" action="/authserver/login">
        <input type="hidden" name="cllt" value="qrLogin" />
        <input type="hidden" name="dllt" value="generalLogin" />
        <input type="hidden" name="execution" value="e1s1" />
      </form>
      <form id="fidoFormId">
        <input type="hidden" name="cllt" value="fidoLogin" />
        <input type="hidden" name="execution" value="e1s1" />
      </form>
      <form class="loginFromClass" method="post" id="pwdFromId" action="/authserver/login">
        <input type="hidden" id="cllt" name="cllt" value="userNameLogin" />
        <input type="hidden" id="dllt" name="dllt" value="generalLogin" />
        <input type="hidden" id="lt" name="lt" value="" />
        <input type="hidden" id="pwdEncryptSalt" value="LiveSalt12345678" />
        <input type="hidden" id="execution" name="execution" value="e1s2" />
      </form>
      ''';

      final params = AhpuCasLogin.parseLoginForm(html);
      expect(params, isNotNull);
      expect(params!.execution, 'e1s2');
      expect(params.salt, 'LiveSalt12345678');
      expect(params.cllt, 'userNameLogin');
      expect(params.dllt, 'generalLogin');
    });

    test('detects CAS unauthorized service error page', () {
      const unauthorizedHtml =
          '<html><title>统一身份认证</title><body>未认证服务</body></html>';
      expect(AhpuCasLogin.isUnauthorizedServicePage(unauthorizedHtml), isTrue);
      expect(AhpuCasLogin.isUnauthorizedServicePage('<form id="pwdFromId">'), isFalse);
    });

    test('decodes Base64 Enlink accessToken (standard, URL-safe, unpadded, invalid)', () {
      final std = base64.encode(utf8.encode('RAW_TOKEN_123'));
      expect(AhpuWebVpnSpec.decodeEnToken(std), 'RAW_TOKEN_123');

      final unpaddedUrl = base64Url
          .encode(utf8.encode('token-with+special/chars=='))
          .replaceAll('=', '');
      expect(
        AhpuWebVpnSpec.decodeEnToken(unpaddedUrl),
        'token-with+special/chars==',
      );

      expect(AhpuWebVpnSpec.decodeEnToken('not!base64'), 'not!base64');
      expect(AhpuWebVpnSpec.decodeEnToken('  '), '');
    });

    test('landWithEnlinkFallback exchanges decoded entoken even after CAS SSO hop', () async {
      final rawToken = 'ENLINK_RAW_ABC_987';
      final encodedToken = base64.encode(utf8.encode(rawToken));
      final requested = <Uri>[];
      final dio = Dio()
        ..httpClientAdapter = _FakeHttpAdapter((options) {
          requested.add(options.uri);
          if (options.uri.path == '/enclient/api/users/url/open') {
            expect(options.uri.host, CampusHosts.webvpn);
            expect(options.uri.queryParameters['entoken'], rawToken);
            return ResponseBody.fromString(
              '',
              302,
              headers: {
                HttpHeaders.locationHeader: [
                  'https://${CampusHosts.webvpn}:10443'
                      '/http/webvpn1234/ahpu/home.action',
                ],
              },
            );
          }
          if (options.uri.path == '/http/webvpn1234/ahpu/home.action') {
            return ResponseBody.fromString('<html>课程表主页</html>', 200);
          }
          if (options.uri.host == CampusHosts.jwxt) {
            return ResponseBody.fromString(
              '',
              302,
              headers: {
                HttpHeaders.locationHeader: [
                  'https://${CampusHosts.authserver}/authserver/login?service=x',
                ],
              },
            );
          }
          if (options.uri.host == CampusHosts.authserver) {
            return ResponseBody.fromString(
              '',
              302,
              headers: {
                HttpHeaders.locationHeader: [
                  'https://${CampusHosts.webvpn}/enclient/start.html'
                      '#/login/wxLoginLoading?accessToken=$encodedToken',
                ],
              },
            );
          }
          return ResponseBody.fromString('ok', 200);
        });
      addTearDown(() => dio.close(force: true));

      final transport = CampusTransport.fromDio(dio, installInterceptors: true);
      final response = await AhpuWebVpnSpec.landWithEnlinkFallback(
        transport,
        Uri.parse('http://${CampusHosts.jwxt}/ahpu/login.action'),
      );

      expect(response.statusCode, 200);
      expect(response.data, '<html>课程表主页</html>');
      expect(
        requested.any((u) => u.path == '/enclient/api/users/url/open'),
        isTrue,
      );
    });

    test('AhpuJwxtSpec detects localLogin.action and /enclient/ as expired', () {
      const spec = AhpuJwxtSpec();
      expect(
        spec.isSubsystemExpired(
          Response<dynamic>(
            requestOptions: RequestOptions(
              path: 'http://${CampusHosts.jwxt}/ahpu/localLogin.action',
            ),
            statusCode: 200,
            data: '<html>登录</html>',
          ),
        ),
        isTrue,
      );
      expect(
        spec.isSubsystemExpired(
          Response<dynamic>(
            requestOptions: RequestOptions(
              path: 'https://${CampusHosts.webvpn}/enclient/start.html',
            ),
            statusCode: 200,
            data: '<html>loading</html>',
          ),
        ),
        isTrue,
      );
      expect(
        spec.isSubsystemExpired(
          Response<dynamic>(
            requestOptions: RequestOptions(
              path: 'http://${CampusHosts.jwxt}/ahpu/home.action',
            ),
            statusCode: 200,
            data: '<html><form action="localLogin.action"></form></html>',
          ),
        ),
        isTrue,
      );
      expect(
        spec.isSubsystemExpired(
          Response<dynamic>(
            requestOptions: RequestOptions(
              path: 'http://${CampusHosts.jwxt}/ahpu/stdExamTable!examTable.action',
            ),
            statusCode: 200,
            data: '<table><tr><th>课程名称</th></tr></table>',
          ),
        ),
        isFalse,
      );
    });
  });
}
