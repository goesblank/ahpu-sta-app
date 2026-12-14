import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ahpu_campus_app/core/app_directories.dart';
import 'package:ahpu_campus_app/core/auth/campus_transport.dart';
import 'package:ahpu_campus_app/core/auth/cas_session.dart';
import 'package:ahpu_campus_app/core/auth/portal_cookie_store.dart';
import 'package:ahpu_campus_app/core/auth/portal_exceptions.dart';
import 'package:ahpu_campus_app/core/auth/portal_session.dart';
import 'package:ahpu_campus_app/core/auth/service_auth_spec.dart';
import 'package:ahpu_campus_app/core/auth/session_executor.dart';
import 'package:ahpu_campus_app/core/config/campus_config.dart';
import 'package:ahpu_campus_app/core/network/webvpn_url_codec.dart';
import 'package:ahpu_campus_app/core/network/wxsmart_service_hall.dart';
import 'package:ahpu_campus_app/core/ui/campus_portal_webview_page.dart';
import 'package:cookie_jar/cookie_jar.dart';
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
    for (final key in keys) {
      _values.remove(key);
    }
  }
}

void main() {
  group('wxsmart 配置与认证契约', () {
    test('wxsmart 放行校内明文 HTTP 且校外需要经 WebVPN 代理', () {
      expect(kCampusCleartextHosts, contains(CampusHosts.wxsmart));
      expect(
        WebVpnUrlCodec.instance.shouldProxyHost(CampusHosts.wxsmart),
        isTrue,
      );
      expect(
        PortalServices.wxsmart,
        'http://${CampusHosts.wxsmart}/microcampus/api/usercas/wapLogin',
      );
    });

    test('AhpuWxsmartSpec 正确识别 code 2020 与登录重定向失效', () {
      const spec = AhpuWxsmartSpec();
      expect(spec.id, 'ahpu.wxsmart');
      expect(spec.casServiceUrl, PortalServices.wxsmart);
      expect(spec.cookieHosts, [CampusHosts.wxsmart]);

      Response<dynamic> resp(String url, Object? data, {int status = 200}) =>
          Response<dynamic>(
            requestOptions: RequestOptions(path: url),
            statusCode: status,
            data: data,
          );

      expect(
        spec.isSubsystemExpired(
          resp(
            WxsmartServiceHall.functionListUri.toString(),
            '{"code":"2020","message":"not login"}',
          ),
        ),
        isTrue,
      );
      expect(
        spec.isSubsystemExpired(
          resp(
            'http://${CampusHosts.wxsmart}/microcampus/api/usercas/wapLogin',
            '',
          ),
        ),
        isTrue,
      );
      expect(
        spec.isSubsystemExpired(
          resp(
            'https://${CampusHosts.authserver}/authserver/login',
            '<html>login</html>',
          ),
        ),
        isTrue,
      );
      expect(
        spec.isSubsystemExpired(
          resp(
            WxsmartServiceHall.functionListUri.toString(),
            '{"code":"0000","data":{}}',
          ),
        ),
        isFalse,
      );
    });

    test('AhpuWxsmartSpec.normalizeCasLandingUri 将校外 wxy 票据落地还原为 wxsmart', () {
      final wxyLanding = Uri.parse(
        'https://${CampusHosts.wxy}/microcampus/api/usercas/wapLogin?ticket=ST-12345',
      );
      final normalized = AhpuWxsmartSpec.normalizeCasLandingUri(wxyLanding);
      expect(normalized.scheme, 'http');
      expect(normalized.host, CampusHosts.wxsmart);
      expect(normalized.path, '/microcampus/api/usercas/wapLogin');
      expect(normalized.queryParameters['ticket'], 'ST-12345');

      final directLanding = Uri.parse(
        'http://${CampusHosts.wxsmart}/microcampus/api/usercas/wapLogin?ticket=ST-99',
      );
      expect(
        AhpuWxsmartSpec.normalizeCasLandingUri(directLanding),
        directLanding,
      );
    });

    test('AhpuWxsmartSpec.establish 在 CAS 返回 wxy 票据时改由 wxsmart 落地校验', () async {
      final visited = <Uri>[];
      final dio = Dio()
        ..httpClientAdapter = _FakeHttpAdapter((options) {
          visited.add(options.uri);
          return ResponseBody.fromString('<html>服务大厅</html>', 200);
        });
      addTearDown(() => dio.close(force: true));

      final transport = CampusTransport.fromDio(
        dio,
        installInterceptors: false,
      );
      const spec = AhpuWxsmartSpec();
      await spec.establish(
        transport,
        Uri.parse(
          'https://${CampusHosts.wxy}/microcampus/api/usercas/wapLogin?ticket=ST-abc',
        ),
      );

      expect(visited, hasLength(1));
      expect(visited.single.scheme, 'http');
      expect(visited.single.host, CampusHosts.wxsmart);
      expect(visited.single.queryParameters['ticket'], 'ST-abc');
    });
  });

  group('WxsmartServiceHall 目录解析与匹配', () {
    test('parseFunctionListResponse 解析分组目录、过滤占位链接并补全相对路径', () {
      final raw = jsonEncode({
        'code': '0000',
        'data': {
          '教学服务': [
            {
              'functionCode': 'jw_mobile',
              'functionName': '移动教务',
              'webUrl': 'http://${CampusHosts.mobileJwxt}/app-web/#/tabs/home',
              'cardType': 0,
            },
            {
              'functionCode': 'wip_item',
              'functionName': '开发中功能',
              'webUrl': '#',
            },
            {
              'functionCode': 'card_only',
              'functionName': '校园卡充值',
              'webUrl': 'null',
              'cardType': 13,
            },
          ],
          '图书服务': [
            {
              'functionCode': 'lib_seat',
              'functionName': '图书馆座位预约',
              'webUrl': '../html/lib/seat.html',
            },
          ],
        },
      });

      final catalog = WxsmartServiceHall.parseFunctionListResponse(
        raw,
        identity: '1',
      );
      expect(catalog.identity, '1');
      expect(catalog.items, hasLength(4));
      expect(catalog.usableItems, hasLength(2));
      expect(catalog.usableByCategory.keys, ['教学服务', '图书服务']);
      expect(
        catalog.usableItems[1].resolvedWebUri.toString(),
        'http://${CampusHosts.wxsmart}/newpage/html/lib/seat.html',
      );
    });

    test('parseFunctionListResponse 拒绝错误状态码或非 JSON 响应', () {
      expect(
        () => WxsmartServiceHall.parseFunctionListResponse('<html>err</html>'),
        throwsA(isA<PortalLoginError>()),
      );
      expect(
        () => WxsmartServiceHall.parseFunctionListResponse(
          '{"code":"5001","message":"fail"}',
        ),
        throwsA(isA<PortalLoginError>()),
      );
    });

    test('预设规则准确匹配移动教务与图书馆座位预约，并优先尊重用户记忆编码', () {
      final items = [
        WxsmartAppItem(
          category: '资讯',
          functionCode: 'jwc_news',
          functionName: '教务处通知公告',
          webUrl: 'https://${CampusHosts.jwc}/',
        ),
        WxsmartAppItem(
          category: '教学',
          functionCode: 'mobile_jw',
          functionName: '移动教务',
          webUrl: 'http://${CampusHosts.mobileJwxt}/sso/enter',
        ),
        WxsmartAppItem(
          category: '图书',
          functionCode: 'opac_search',
          functionName: '馆藏书目检索',
          webUrl: 'https://${CampusHosts.opac}/',
        ),
        WxsmartAppItem(
          category: '图书',
          functionCode: 'seat_booking',
          functionName: '座位预约',
          webUrl: 'http://${CampusHosts.library}/seat/login',
        ),
        WxsmartAppItem(
          category: '校园',
          functionCode: 'custom_alt',
          functionName: '研学自习空间',
          webUrl: 'http://${CampusHosts.wxsmart}/microcampus/custom',
        ),
      ];

      expect(
        WxsmartAppPreset.mobileJwxt.match(items)?.functionCode,
        'mobile_jw',
      );
      expect(
        WxsmartAppPreset.librarySeat.match(items)?.functionCode,
        'seat_booking',
      );
      // 记忆编码优先生效
      expect(
        WxsmartAppPreset.librarySeat
            .match(items, preferredFunctionCode: 'custom_alt')
            ?.functionCode,
        'custom_alt',
      );
      // 仅含排除项时返回 null，交由原生目录选择器兜底
      expect(
        WxsmartAppPreset.librarySeat.match([items[0], items[2]]),
        isNull,
      );
    });

    test('loadCatalog 支持会话过期自动重登、内存缓存与并发合流', () async {
      var authCalls = 0;
      var listCalls = 0;
      var expiredOnce = false;
      final dio = Dio()
        ..httpClientAdapter = _FakeHttpAdapter((options) {
          final path = options.uri.path;
          if (path.endsWith('/usercas/wapLogin')) {
            return ResponseBody.fromString('ok', 200);
          }
          if (path.endsWith('/api/getUserInfo')) {
            return ResponseBody.fromString(
              jsonEncode({
                'code': '0000',
                'data': {'identity': '1'},
              }),
              200,
              headers: {
                HttpHeaders.contentTypeHeader: ['application/json'],
              },
            );
          }
          if (path.endsWith('/api/functionList')) {
            listCalls++;
            if (!expiredOnce) {
              expiredOnce = true;
              return ResponseBody.fromString(
                jsonEncode({'code': '2020', 'message': 'expired'}),
                200,
                headers: {
                  HttpHeaders.contentTypeHeader: ['application/json'],
                },
              );
            }
            return ResponseBody.fromString(
              jsonEncode({
                'code': '0000',
                'data': {
                  '常用': [
                    {
                      'functionCode': 'mj',
                      'functionName': '移动教务',
                      'webUrl': 'http://${CampusHosts.mobileJwxt}/sso',
                    },
                  ],
                },
              }),
              200,
              headers: {
                HttpHeaders.contentTypeHeader: ['application/json'],
              },
            );
          }
          return ResponseBody.fromString('not found', 404);
        });
      addTearDown(() => dio.close(force: true));

      final cookieStore = PortalCookieStore(storage: _MemoryStorage());
      final transport = CampusTransport.fromDio(
        dio,
        cookieStore: cookieStore,
        installInterceptors: false,
      );
      final executor = SessionExecutor(
        transport: transport,
        cookieStore: cookieStore,
        authenticate: (service, {bool forceFreshWebAuthn = false}) async {
          authCalls++;
          return CasAuthenticationResult(landingUri: Uri.parse(service));
        },
      );
      var currentTime = DateTime(2026, 12, 14, 15, 0);
      final hall = WxsmartServiceHall(
        executor: executor,
        now: () => currentTime,
      );

      final results = await Future.wait([
        hall.loadCatalog(),
        hall.loadCatalog(),
      ]);
      expect(results[0].usableItems.single.functionCode, 'mj');
      expect(results[1].usableItems.single.functionCode, 'mj');
      expect(authCalls, 2); // 首次建立 + 命中 2020 后自动重登一次
      expect(listCalls, 2); // 并发合流，仅实际拉取 1 次过期 + 1 次重放成功

      // 命中缓存不再发起网络请求
      await hall.loadCatalog();
      expect(listCalls, 2);

      // 清空缓存后重新拉取
      hall.clearCache();
      currentTime = currentTime.add(const Duration(minutes: 1));
      await hall.loadCatalog();
      expect(listCalls, 3);
    });

    test('WxsmartSelectionStore 可持久化并清除各模块入口选择', () async {
      final tempDir = await Directory.systemTemp.createTemp('wxsmart_store_');
      AppDirectories.overrideForTesting(
        applicationDocuments: () async => tempDir,
      );
      addTearDown(() async {
        AppDirectories.resetForTesting();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      expect(await WxsmartSelectionStore.read('mobile-jwxt'), isNull);
      await WxsmartSelectionStore.write('mobile-jwxt', 'fn_jw');
      await WxsmartSelectionStore.write('library-seat', 'fn_seat');
      expect(await WxsmartSelectionStore.read('mobile-jwxt'), 'fn_jw');
      expect(await WxsmartSelectionStore.read('library-seat'), 'fn_seat');

      await WxsmartSelectionStore.clearAll();
      expect(await WxsmartSelectionStore.read('mobile-jwxt'), isNull);
      expect(await WxsmartSelectionStore.read('library-seat'), isNull);
    });
  });

  group('CampusPortalWebViewPage 路由与导航规范化', () {
    test('校外自动把校内主机重写为 Enlink WebVPN 并解包被代理的 authserver', () {
      final wxsmartDirect = WxsmartServiceHall.hallIndexUri;
      final routedOffCampus = CampusPortalWebViewPage.resolveRoutedUri(
        wxsmartDirect,
        useWebVpn: true,
      );
      expect(routedOffCampus.scheme, 'https');
      expect(routedOffCampus.host, CampusHosts.webvpn);
      expect(routedOffCampus.port, kWebVpnProxyPort);
      expect(
        routedOffCampus.path,
        '/http/webvpn9a4e7208a302332a8cd0fbbd73e05aaad798d25a4b6084fe88f28efc280a7eb4/newpage/html/index.html',
      );

      final routedOnCampus = CampusPortalWebViewPage.resolveRoutedUri(
        wxsmartDirect,
        useWebVpn: false,
      );
      expect(routedOnCampus, wxsmartDirect);

      // 校外 CAS 跳转落回未加壳的校内主机，应自动重写到 :10443
      final unproxiedMobile =
          'http://${CampusHosts.mobileJwxt}/app-web/#/tabs/home?ticket=ST-1';
      final rewritten = CampusPortalWebViewPage.normalizeNavigationUrl(
        unproxiedMobile,
        useWebVpn: true,
      );
      expect(
        rewritten,
        WebVpnUrlCodec.instance
            .rewriteUri(Uri.parse(unproxiedMobile))
            .toString(),
      );
      // 校内直连无需重写
      expect(
        CampusPortalWebViewPage.normalizeNavigationUrl(
          unproxiedMobile,
          useWebVpn: false,
        ),
        isNull,
      );

      // WebVPN 包装的 authserver 解包回直连 https
      final proxiedAuth = WebVpnUrlCodec.instance.rewriteUri(
        Uri.parse(
          'http://${CampusHosts.authserver}/authserver/login?service=x',
        ),
      );
      expect(
        CampusPortalWebViewPage.normalizeNavigationUrl(
          proxiedAuth.toString(),
          useWebVpn: true,
        ),
        'https://${CampusHosts.authserver}/authserver/login?service=x',
      );
      expect(
        CampusPortalWebViewPage.normalizeNavigationUrl(
          'http://${CampusHosts.authserver}/authserver/login',
          useWebVpn: false,
        ),
        'https://${CampusHosts.authserver}/authserver/login',
      );
      expect(
        CampusPortalWebViewPage.isWeChatOAuthUrl(
          'http://open.weixin.qq.com/connect/oauth2/authorize?appid=1',
        ),
        isTrue,
      );
      expect(
        CampusPortalWebViewPage.isWeChatOAuthUrl(wxsmartDirect.toString()),
        isFalse,
      );

      // wxy 票据落地（直连或 WebVPN 包装）均应还原回 wxsmart 并保留 ticket
      final wxyTicketUrl =
          'https://${CampusHosts.wxy}/microcampus/api/usercas/wapLogin?ticket=ST-77';
      final expectedWxsmartTicket = Uri.parse(
        'http://${CampusHosts.wxsmart}/microcampus/api/usercas/wapLogin?ticket=ST-77',
      );
      expect(
        CampusPortalWebViewPage.normalizeNavigationUrl(
          wxyTicketUrl,
          useWebVpn: false,
        ),
        expectedWxsmartTicket.toString(),
      );
      expect(
        CampusPortalWebViewPage.normalizeNavigationUrl(
          wxyTicketUrl,
          useWebVpn: true,
        ),
        WebVpnUrlCodec.instance.rewriteUri(expectedWxsmartTicket).toString(),
      );
      final proxiedWxyTicket = WebVpnUrlCodec.instance
          .rewriteUri(Uri.parse(wxyTicketUrl))
          .toString();
      expect(
        CampusPortalWebViewPage.normalizeNavigationUrl(
          proxiedWxyTicket,
          useWebVpn: true,
        ),
        WebVpnUrlCodec.instance.rewriteUri(expectedWxsmartTicket).toString(),
      );
    });

    test('CampusTransport.normalizeRedirectTarget 将 wxy 票据跳转还原回 wxsmart 防重定向超限', () {
      final directWxy = Uri.parse(
        'https://${CampusHosts.wxy}/microcampus/api/getUserInfo?ticket=ST-99',
      );
      final normalizedDirect = CampusTransport.normalizeRedirectTarget(
        directWxy,
      );
      expect(normalizedDirect.scheme, 'http');
      expect(normalizedDirect.host, CampusHosts.wxsmart);
      expect(normalizedDirect.path, '/microcampus/api/getUserInfo');
      expect(normalizedDirect.queryParameters['ticket'], 'ST-99');

      final proxiedWxy = WebVpnUrlCodec.instance.rewriteUri(directWxy);
      final normalizedProxied = CampusTransport.normalizeRedirectTarget(
        proxiedWxy,
      );
      expect(normalizedProxied.scheme, 'http');
      expect(normalizedProxied.host, CampusHosts.wxsmart);
      expect(normalizedProxied.path, '/microcampus/api/getUserInfo');
      expect(normalizedProxied.queryParameters['ticket'], 'ST-99');

      final proxiedAuth = WebVpnUrlCodec.instance.rewriteUri(
        Uri.parse('http://${CampusHosts.authserver}/authserver/login?service=x'),
      );
      expect(
        CampusTransport.normalizeRedirectTarget(proxiedAuth).toString(),
        'https://${CampusHosts.authserver}/authserver/login?service=x',
      );

      // 经过 CAS 重定向导致 POST 降级为非 JSON 响应时，识别为会话过期以触发原 POST 重放。
      const spec = AhpuWxsmartSpec();
      final casRedirected = Response<String>(
        requestOptions: RequestOptions(
          path: WxsmartServiceHall.functionListUri.toString(),
          method: 'POST',
        ),
        statusCode: 405,
        data: '<html>Method Not Allowed</html>',
        redirects: [
          RedirectRecord(
            302,
            'POST',
            Uri.parse('https://${CampusHosts.authserver}/authserver/login'),
          ),
        ],
      );
      expect(spec.isSubsystemExpired(casRedirected), isTrue);
    });

    test('WebViewBackTracker 吸收入口自动重定向并阻断返回反弹死循环', () {
      final tracker = WebViewBackTracker();
      final t0 = DateTime(2026, 12, 14, 18, 19, 25);
      const indexUrl = 'https://example.invalid/tsgintf/main2/index';
      const noticeUrl =
          'https://example.invalid/tsgintf/wechat/seat/html/notice.html?version=2.2';
      const myUrl =
          'https://example.invalid/tsgintf/wechat/seat/html/my.html?version=2.2';

      // 入口加载 main2/index 后 13ms 内自动跳到 notice.html：应吸收为落地页，允许一键退出。
      tracker.resetForEntry(indexUrl, at: t0);
      tracker.onPageFinished(indexUrl, at: t0.add(const Duration(milliseconds: 280)));
      tracker.onNavigated(noticeUrl, at: t0.add(const Duration(milliseconds: 295)));
      tracker.onPageFinished(noticeUrl, at: t0.add(const Duration(milliseconds: 560)));
      expect(tracker.canGoBack, isFalse);
      expect(tracker.currentUrl, noticeUrl);

      // 用户停留后主动点击进入「我的」子页：允许退回 notice.html。
      tracker.onNavigated(myUrl, at: t0.add(const Duration(seconds: 8)));
      tracker.onPageFinished(myUrl, at: t0.add(const Duration(seconds: 8, milliseconds: 260)));
      expect(tracker.canGoBack, isTrue);

      // 正常退回 notice.html 后立即恢复可一键退出，不再退入 main2/index。
      expect(
        tracker.recordBackAttempt(at: t0.add(const Duration(seconds: 10))),
        isFalse,
      );
      tracker.onNavigated(
        noticeUrl,
        at: t0.add(const Duration(seconds: 10, milliseconds: 120)),
      );
      expect(tracker.canGoBack, isFalse);

      // 若某子页退回中间页后瞬间被弹回原页，应主动截断死循环历史。
      tracker.onNavigated(myUrl, at: t0.add(const Duration(seconds: 15)));
      expect(tracker.canGoBack, isTrue);
      expect(
        tracker.recordBackAttempt(at: t0.add(const Duration(seconds: 16))),
        isFalse,
      );
      tracker.onNavigated(
        indexUrl,
        at: t0.add(const Duration(seconds: 16, milliseconds: 100)),
      );
      final bounced = tracker.onNavigated(
        myUrl,
        at: t0.add(const Duration(seconds: 16, milliseconds: 250)),
      );
      expect(bounced, isTrue);
      expect(tracker.canGoBack, isFalse);
    });
  });
}
