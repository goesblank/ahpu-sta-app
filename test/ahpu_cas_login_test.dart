import 'package:ahpu_campus_app/core/auth/ahpu_cas_login.dart';
import 'package:ahpu_campus_app/core/auth/service_auth_spec.dart';
import 'package:flutter_test/flutter_test.dart';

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
  });
}
