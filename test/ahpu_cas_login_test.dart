import 'dart:convert';
import 'dart:io';

import 'package:ahpu_campus_app/core/auth/ahpu_cas_login.dart';
import 'package:ahpu_campus_app/core/auth/campus_transport.dart';
import 'package:ahpu_campus_app/core/auth/cas_session.dart';
import 'package:ahpu_campus_app/core/auth/passkey_bundle.dart';
import 'package:ahpu_campus_app/core/auth/portal_cookie_manager.dart';
import 'package:ahpu_campus_app/core/auth/portal_cookie_store.dart';
import 'package:ahpu_campus_app/core/auth/portal_exceptions.dart';
import 'package:ahpu_campus_app/core/auth/portal_http.dart';
import 'package:ahpu_campus_app/core/auth/service_auth_spec.dart';
import 'package:ahpu_campus_app/core/auth/webview_cookie_bridge.dart';
import 'package:ahpu_campus_app/core/config/campus_config.dart';
import 'package:ahpu_campus_app/core/network/webvpn_url_codec.dart';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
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

class _MemoryStorage implements Storage {
  final Map<String, String> _values = {};

  @override
  Future<void> init(bool persistSession, bool ignoreExpires) async {}

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async {
    _values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _values.remove(key);
  }

  @override
  Future<void> deleteAll(List<String> keys) async {
    for (final k in keys) {
      _values.remove(k);
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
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

    test(
      'landWithEnlinkFallback triggers :10443 GUESTSESSIONID handshake then sso/login -> authorized',
      () async {
        final encodedToken = base64.encode(utf8.encode('ENLINK_RAW_ABC_987'));
        final visitedPaths = <String>[];
        final proxiedTarget = WebVpnUrlCodec.instance.rewriteUri(
          Uri.parse('http://${CampusHosts.jwxt}/ahpu/login.action'),
        );
        final ssoLoginUri = AhpuWebVpnSpec.buildEnlinkSsoLoginUri(
          Uri.parse('http://${CampusHosts.jwxt}/ahpu/login.action'),
        );
        var proxiedHits = 0;
        final dio = Dio()
          ..httpClientAdapter = _FakeHttpAdapter((options) {
            visitedPaths.add(options.uri.path);
            if (options.uri.host == CampusHosts.webvpn &&
                options.uri.port == kWebVpnProxyPort &&
                options.uri.path == proxiedTarget.path) {
              proxiedHits++;
              if (proxiedHits == 1) {
                return ResponseBody.fromString(
                  '',
                  302,
                  headers: {
                    HttpHeaders.setCookieHeader: ['GUESTSESSIONID=guest-1; Path=/'],
                    HttpHeaders.locationHeader: [proxiedTarget.toString()],
                  },
                );
              }
              if (proxiedHits == 2) {
                return ResponseBody.fromString(
                  '',
                  302,
                  headers: {
                    HttpHeaders.locationHeader: [ssoLoginUri.toString()],
                  },
                );
              }
              return ResponseBody.fromString('<html>课程表主页</html>', 200);
            }
            if (options.uri.path == '/enclient/api/users/sso/login') {
              return ResponseBody.fromString(
                '',
                302,
                headers: {
                  HttpHeaders.locationHeader: [
                    'https://${CampusHosts.webvpn}:$kWebVpnProxyPort'
                        '/engateway/api/sso/authorized'
                        '?redirect_url=${Uri.encodeQueryComponent(proxiedTarget.toString())}'
                        '&entoken=GATEWAY_ONE_TIME_TOKEN',
                  ],
                },
              );
            }
            if (options.uri.path == '/engateway/api/sso/authorized') {
              return ResponseBody.fromString(
                '',
                302,
                headers: {
                  HttpHeaders.locationHeader: [proxiedTarget.toString()],
                },
              );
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
          visitedPaths,
          containsAllInOrder([
            proxiedTarget.path,
            proxiedTarget.path,
            '/enclient/api/users/sso/login',
            '/engateway/api/sso/authorized',
            proxiedTarget.path,
          ]),
        );
      },
    );

    test(
      'completeEnlinkExchange runs :10443 cookie hop -> sso/login -> :10443 authorized and stops before backend',
      () async {
        final seenPaths = <String>[];
        final proxiedTarget = WebVpnUrlCodec.instance.rewriteUri(
          Uri.parse('http://${CampusHosts.jwxt}/ahpu/login.action'),
        );
        final ssoLoginUri = AhpuWebVpnSpec.buildEnlinkSsoLoginUri(
          Uri.parse('http://${CampusHosts.jwxt}/ahpu/login.action'),
        );
        var proxiedHits = 0;
        final dio = Dio()
          ..httpClientAdapter = _FakeHttpAdapter((options) {
            seenPaths.add(options.uri.path);
            if (options.uri.host == CampusHosts.webvpn &&
                options.uri.port == kWebVpnProxyPort &&
                options.uri.path == proxiedTarget.path) {
              proxiedHits++;
              if (proxiedHits == 1) {
                return ResponseBody.fromString(
                  '',
                  302,
                  headers: {
                    HttpHeaders.setCookieHeader: ['GUESTSESSIONID=guest-2; Path=/'],
                    HttpHeaders.locationHeader: [proxiedTarget.toString()],
                  },
                );
              }
              if (proxiedHits == 2) {
                return ResponseBody.fromString(
                  '',
                  302,
                  headers: {
                    HttpHeaders.locationHeader: [ssoLoginUri.toString()],
                  },
                );
              }
              fail('完成 /engateway/api/sso/authorized 后不应再强依赖后端代理路径响应');
            }
            if (options.uri.path == '/enclient/api/users/sso/login') {
              return ResponseBody.fromString(
                '',
                302,
                headers: {
                  HttpHeaders.locationHeader: [
                    'https://${CampusHosts.webvpn}:$kWebVpnProxyPort'
                        '/engateway/api/sso/authorized'
                        '?redirect_url=${Uri.encodeQueryComponent(proxiedTarget.toString())}'
                        '&entoken=GATEWAY_TOKEN_2',
                  ],
                },
              );
            }
            if (options.uri.path == '/engateway/api/sso/authorized') {
              return ResponseBody.fromString(
                '',
                302,
                headers: {
                  HttpHeaders.locationHeader: [proxiedTarget.toString()],
                },
              );
            }
            fail('意外请求：${options.uri}');
          });
        addTearDown(() => dio.close(force: true));

        final transport = CampusTransport.fromDio(dio, installInterceptors: true);
        final landed = Response<dynamic>(
          requestOptions: RequestOptions(
            path:
                'https://${CampusHosts.webvpn}/enclient/start.html'
                '#/login/wxLoginLoading?accessToken=TOKEN_OK',
          ),
          statusCode: 200,
          data: '<html>loading</html>',
        );

        final res = await AhpuWebVpnSpec.completeEnlinkExchange(
          transport,
          landed,
        );
        expect(res, isNotNull);
        expect(res!.statusCode, 302);
        expect(seenPaths, [
          proxiedTarget.path,
          proxiedTarget.path,
          '/enclient/api/users/sso/login',
          '/engateway/api/sso/authorized',
        ]);
      },
    );

    test(
      'completeEnlinkExchange throws webvpn_exchange_rejected when sso/login bounces to /enclient login',
      () async {
        final proxiedTarget = WebVpnUrlCodec.instance.rewriteUri(
          Uri.parse('http://${CampusHosts.jwxt}/ahpu/login.action'),
        );
        final ssoLoginUri = AhpuWebVpnSpec.buildEnlinkSsoLoginUri(
          Uri.parse('http://${CampusHosts.jwxt}/ahpu/login.action'),
        );
        final dio = Dio()
          ..httpClientAdapter = _FakeHttpAdapter((options) {
            if (options.uri.path == proxiedTarget.path) {
              return ResponseBody.fromString(
                '',
                302,
                headers: {
                  HttpHeaders.locationHeader: [ssoLoginUri.toString()],
                },
              );
            }
            return ResponseBody.fromString(
              '',
              302,
              headers: {
                HttpHeaders.locationHeader: [
                  'https://${CampusHosts.webvpn}/enclient/api/users/admin/custom/page/login/sso/cas',
                ],
              },
            );
          });
        addTearDown(() => dio.close(force: true));

        final transport = CampusTransport.fromDio(dio, installInterceptors: true);
        final landed = Response<dynamic>(
          requestOptions: RequestOptions(
            path: 'https://${CampusHosts.webvpn}/enclient/start.html#/home',
          ),
          statusCode: 200,
          data: '<html>loading</html>',
        );

        await expectLater(
          AhpuWebVpnSpec.completeEnlinkExchange(transport, landed),
          throwsA(
            isA<PortalLoginError>().having(
              (e) => e.code,
              'code',
              'webvpn_exchange_rejected',
            ),
          ),
        );
      },
    );

    test('CampusTransport unwraps WebVPN-proxied authserver redirect to direct HTTPS', () async {
      final seenHosts = <String>[];
      final proxiedAuth = WebVpnUrlCodec.instance.rewriteUri(
        Uri.parse(
          'http://${CampusHosts.authserver}/authserver/login'
          '?service=https://${CampusHosts.webvpn}/enclient/api/users/auth/cas/callback',
        ),
      );
      final dio = Dio()
        ..httpClientAdapter = _FakeHttpAdapter((options) {
          seenHosts.add('${options.uri.scheme}://${options.uri.host}${options.uri.path}');
          if (options.uri.host == CampusHosts.webvpn) {
            return ResponseBody.fromString(
              '',
              302,
              headers: {
                HttpHeaders.locationHeader: [proxiedAuth.toString()],
              },
            );
          }
          return ResponseBody.fromString('cas-ok', 200);
        });
      addTearDown(() => dio.close(force: true));

      final transport = CampusTransport.fromDio(dio, installInterceptors: true);
      final res = await transport.get(
        Uri.https(
          CampusHosts.webvpn,
          '/enclient/api/users/admin/custom/page/login/sso/cas',
        ),
      );
      expect(res.statusCode, 200);
      expect(res.data, 'cas-ok');
      expect(
        seenHosts.last,
        'https://${CampusHosts.authserver}/authserver/login',
      );
    });

    test('WebViewCookieBridge applies pathOverrides for CASTGC and access_token', () async {
      const channel = MethodChannel('ahpu/webview_cookies');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method != 'getCookies') return null;
        final url = (call.arguments as Map)['url'] as String;
        if (url.contains(CampusHosts.authserver)) {
          return 'CASTGC=TGT-999-XYZ; route=r1';
        }
        if (url.contains(CampusHosts.webvpn)) {
          return 'access_token=vpn_tok_1';
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final store = PortalCookieStore(storage: _MemoryStorage());
      final authUrl = 'https://${CampusHosts.authserver}/authserver/login';
      final vpnUrl = 'https://${CampusHosts.webvpn}:$kWebVpnProxyPort/';
      expect(await WebViewCookieBridge.hasCookie(authUrl, 'CASTGC'), isTrue);
      expect(await WebViewCookieBridge.hasCookie(authUrl, 'MISSING'), isFalse);

      final count = await WebViewCookieBridge.syncUrlsToPortalStore(
        [authUrl, vpnUrl],
        store: store,
        pathOverrides: const {'CASTGC': '/authserver', 'access_token': '/'},
      );
      expect(count, 3);

      final jar = store.openJar();
      final authCookies = await jar.loadForRequest(Uri.parse(authUrl));
      expect(
        authCookies.any((c) => c.name == 'CASTGC' && c.value == 'TGT-999-XYZ'),
        isTrue,
      );
      final vpnCookies = await jar.loadForRequest(Uri.parse(vpnUrl));
      expect(
        vpnCookies.any((c) => c.name == 'access_token' && c.value == 'vpn_tok_1'),
        isTrue,
      );
    });

    test('CasSession preserves CASTGC in webSession mode when forceFreshWebAuthn is true', () async {
      final store = PortalCookieStore(storage: _MemoryStorage());
      final authUri = Uri.parse('https://${CampusHosts.authserver}/authserver/login');
      await store.openJar().saveFromResponse(authUri, [
        Cookie('CASTGC', 'KEEP-THIS-TGT')..path = '/authserver',
      ]);

      String? seenCookieHeader;
      final session = CasSession(
        cookies: store,
        readCredential: () async => PasskeyBundle.webSession(
          studentId: '202512340001',
          rpId: CampusHosts.authserver,
        ),
        createHttp: (jar) {
          final dio = Dio()
            ..httpClientAdapter = _FakeHttpAdapter((options) {
              seenCookieHeader = options.headers['cookie']?.toString();
              return ResponseBody.fromString(
                '',
                302,
                headers: {
                  HttpHeaders.locationHeader: [
                    'http://${CampusHosts.jwxt}/ahpu/login.action?ticket=ST-1',
                  ],
                },
              );
            })
            ..interceptors.add(PortalCookieManager(jar, store: store));
          addTearDown(() => dio.close(force: true));
          return PortalHttp(dio);
        },
      );

      final result = await session.authenticateResult(
        'http://${CampusHosts.jwxt}/ahpu/login.action',
        forceFreshWebAuthn: true,
      );
      expect(result.ssoReused, isTrue);
      expect(result.landingUri.queryParameters['ticket'], 'ST-1');
      expect(seenCookieHeader, contains('CASTGC=KEEP-THIS-TGT'));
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
