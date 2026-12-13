import 'dart:convert';
import 'dart:typed_data';

import 'package:ahpu_campus_app/core/auth/ahpu_cas_login.dart';
import 'package:ahpu_campus_app/core/auth/cas_session.dart';
import 'package:ahpu_campus_app/core/auth/passkey_bundle.dart';
import 'package:ahpu_campus_app/core/auth/portal_cookie_manager.dart';
import 'package:ahpu_campus_app/core/auth/portal_cookie_store.dart';
import 'package:ahpu_campus_app/core/auth/portal_exceptions.dart';
import 'package:ahpu_campus_app/core/auth/portal_http.dart';
import 'package:ahpu_campus_app/core/auth/portal_session.dart';
import 'package:ahpu_campus_app/core/config/campus_config.dart';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemoryCookieStorage implements Storage {
  final _data = <String, String>{};
  @override
  Future<void> init(bool persistSession, bool ignoreExpires) async {}
  @override
  Future<String?> read(String key) async => _data[key];
  @override
  Future<void> write(String key, String value) async => _data[key] = value;
  @override
  Future<void> delete(String key) async => _data.remove(key);
  @override
  Future<void> deleteAll(List<String> keys) async => keys.forEach(_data.remove);
}

class _FakeCasAdapter implements HttpClientAdapter {
  _FakeCasAdapter({this.rejectPassword = false, this.requireCaptcha = false});

  final bool rejectPassword;
  final bool requireCaptcha;
  int loginPosts = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final uri = options.uri;
    if (uri.path == AhpuCasLogin.checkCaptchaPath) {
      return ResponseBody.fromString(
        jsonEncode({'isNeed': requireCaptcha}),
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    }
    if (uri.path == AhpuCasLogin.loginPath && options.method == 'GET') {
      final cookie = '${options.headers['cookie'] ?? ''}';
      if (cookie.contains('CASTGC=TGT-OK')) {
        final service = uri.queryParameters['service'] ?? 'https://${CampusHosts.ehall}/login';
        return ResponseBody.fromString(
          '',
          302,
          headers: {
            'location': ['$service?ticket=ST-SSO-REUSED'],
          },
        );
      }
      return ResponseBody.fromString(
        '<form><input name="execution" value="e1s1"/>'
        '<input id="pwdEncryptSalt" value="1234567890abcdef"/></form>',
        200,
        headers: {
          Headers.contentTypeHeader: ['text/html; charset=utf-8'],
        },
      );
    }
    if (uri.path == AhpuCasLogin.loginPath && options.method == 'POST') {
      loginPosts++;
      if (rejectPassword) {
        return ResponseBody.fromString(
          '<span>用户名或者密码有误</span>',
          200,
          headers: {
            Headers.contentTypeHeader: ['text/html; charset=utf-8'],
          },
        );
      }
      final service = uri.queryParameters['service'] ?? 'https://${CampusHosts.ehall}/login';
      return ResponseBody.fromString(
        '',
        302,
        headers: {
          'set-cookie': ['CASTGC=TGT-OK; Path=/authserver; Secure; HttpOnly'],
          'location': ['$service?ticket=ST-FRESH'],
        },
      );
    }
    return ResponseBody.fromString('ok', 200);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('CasSession & PortalSession (安工程金智 CAS 模式)', () {
    PortalCookieStore memoryStore() =>
        PortalCookieStore(storage: _MemoryCookieStorage());

    PortalHttp buildHttp(CookieJar jar, HttpClientAdapter adapter) {
      final dio = Dio(BaseOptions(validateStatus: (_) => true))
        ..httpClientAdapter = adapter
        ..interceptors.add(PortalCookieManager(jar));
      return PortalHttp(dio);
    }

    test('账密模式首次登录获取 CASTGC，第二次换服务自动复用 SSO 票根', () async {
      final adapter = _FakeCasAdapter();
      final cookies = memoryStore();
      final bundle = PasskeyBundle.password(
        studentId: '202512340001',
        password: 'TestPassword!1',
        rpId: CampusHosts.authserver,
      );
      final cas = CasSession(
        cookies: cookies,
        readCredential: () async => bundle,
        createHttp: (jar) => buildHttp(jar, adapter),
      );
      addTearDown(() => cas.closeClient(resetQueue: true));

      final first = await cas.authenticateResult(PortalServices.ehall);
      expect(first.ssoReused, isFalse);
      expect(first.landingUri.toString(), contains('ST-FRESH'));
      expect(adapter.loginPosts, 1);

      final second = await cas.authenticateResult(PortalServices.jwxt);
      expect(second.ssoReused, isTrue);
      expect(second.landingUri.toString(), contains('ST-SSO-REUSED'));
      expect(adapter.loginPosts, 1);
    });

    test('密码错误精确归类为 PortalCredentialError 并更新 credentialError 状态', () async {
      final adapter = _FakeCasAdapter(rejectPassword: true);
      final cookies = memoryStore();
      final bundle = PasskeyBundle.password(
        studentId: '202512340001',
        password: 'WrongPassword',
        rpId: CampusHosts.authserver,
      );
      final cas = CasSession(
        cookies: cookies,
        readCredential: () async => bundle,
        createHttp: (jar) => buildHttp(jar, adapter),
      );
      addTearDown(() => cas.closeClient(resetQueue: true));

      await expectLater(
        cas.authenticateResult(PortalServices.ehall),
        throwsA(
          isA<PortalCredentialError>().having(
            (e) => e.code,
            'code',
            'invalid_credentials',
          ),
        ),
      );
      expect(cas.credentialError.value?.code, 'invalid_credentials');
    });

    test('触发验证码时抛出 captcha_required 而非误判凭据吊销', () async {
      final adapter = _FakeCasAdapter(requireCaptcha: true);
      final cookies = memoryStore();
      final bundle = PasskeyBundle.password(
        studentId: '202512340001',
        password: 'TestPassword!1',
        rpId: CampusHosts.authserver,
      );
      final cas = CasSession(
        cookies: cookies,
        readCredential: () async => bundle,
        createHttp: (jar) => buildHttp(jar, adapter),
      );
      addTearDown(() => cas.closeClient(resetQueue: true));

      await expectLater(
        cas.authenticateResult(PortalServices.ehall),
        throwsA(
          isA<PortalLoginError>().having(
            (e) => e.code,
            'code',
            'captcha_required',
          ),
        ),
      );
      expect(cas.credentialError.value, isNull);
    });

    test('PortalSession.forTesting 完成服务落地与会话清理', () async {
      final adapter = _FakeCasAdapter();
      final cookies = memoryStore();
      final bundle = PasskeyBundle.password(
        studentId: '202512340001',
        password: 'TestPassword!1',
        rpId: CampusHosts.authserver,
      );
      final cas = CasSession(
        cookies: cookies,
        readCredential: () async => bundle,
        createHttp: (jar) => buildHttp(jar, adapter),
      );
      final session = PortalSession.forTesting(
        cas: cas,
        createHttp: (jar) => buildHttp(jar, adapter),
      );
      addTearDown(() => session.clear(includeWebView: false));

      final landing = await session.ensureLoggedIn(PortalServices.ehall);
      expect(landing, contains(CampusHosts.ehall));
      expect(session.debugEstablishedCount, 1);

      await session.clear(includeWebView: false);
      expect(session.debugEstablishedCount, 0);
    });
  });
}
