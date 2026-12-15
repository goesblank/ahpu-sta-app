import 'dart:convert';

import 'package:ahpu_campus_app/core/config/campus_config.dart';
import 'package:ahpu_campus_app/core/theme.dart';
import 'package:ahpu_campus_app/mini_apps/campus_net/campus_net_bridge.dart';
import 'package:ahpu_campus_app/mini_apps/campus_net/campus_net_controller.dart';
import 'package:ahpu_campus_app/mini_apps/campus_net/campus_net_models.dart';
import 'package:ahpu_campus_app/mini_apps/campus_net/campus_net_page.dart';
import 'package:ahpu_campus_app/mini_apps/campus_net/campus_net_probe.dart';
import 'package:ahpu_campus_app/mini_apps/campus_net/campus_net_script.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CampusNetProbe & CampusNetScript', () {
    test('extractHtmlRedirectUri 识别 JS location 与 meta refresh 跳转', () {
      final base = Uri.parse('http://connect.rom.miui.com/generate_204');
      expect(
        CampusNetProbe.extractHtmlRedirectUri(
          "<script>window.location.href='https://${CampusHosts.campusNet}/portal/portal-main?sessionId=abc';</script>",
          base,
        ).toString(),
        'https://${CampusHosts.campusNet}/portal/portal-main?sessionId=abc',
      );
      expect(
        CampusNetProbe.extractHtmlRedirectUri(
          '<meta http-equiv="refresh" content="0;url=https://${CampusHosts.campusNet}/portal/entry/pc/finish">',
          base,
        ).toString(),
        'https://${CampusHosts.campusNet}/portal/entry/pc/finish',
      );
      expect(CampusNetProbe.extractHtmlRedirectUri('plain text', base), isNull);
    });

    test('CampusNetProbe 按序尝试探测端点并在首个有效结论短路返回', () async {
      final tried = <String>[];
      final probe = CampusNetProbe(
        probeUrls: const [
          'http://connect.rom.miui.com/generate_204',
          'http://connectivitycheck.platform.hicloud.com/generate_204',
        ],
        singleProbe: (uri) async {
          tried.add(uri.host);
          if (uri.host == 'connect.rom.miui.com') {
            return const CampusNetProbeResult(
              kind: CampusNetProbeKind.unreachable,
            );
          }
          return CampusNetProbeResult(
            kind: CampusNetProbeKind.captivePortal,
            portalUri: CampusNetProbe.defaultPortalUri,
            statusCode: 302,
          );
        },
      );
      final result = await probe.probe();
      expect(result.isCaptivePortal, isTrue);
      expect(result.portalUri, CampusNetProbe.defaultPortalUri);
      expect(tried, [
        'connect.rom.miui.com',
        'connectivitycheck.platform.hicloud.com',
      ]);
    });

    test('CampusNetScript 安全序列化凭据与运营商关键词并绑定 SAM+ 主机', () {
      final script = CampusNetScript.build(
        username: '202512340001',
        password: 'p"w\'d\\123',
        operatorKeywords: CampusNetOperator.telecom.keywords,
        forceRelogin: true,
      );
      expect(script, contains(CampusHosts.campusNet.toLowerCase()));
      expect(script, contains('"202512340001"'));
      expect(script, contains('中国电信'));
      expect(script, contains('"forceRelogin":true'));
      expect(script, contains('(?:e)?portal'));
      expect(kCampusCleartextHosts, contains(CampusHosts.campusNet));
    });

    test('CampusWifiBridge 在 Android 上正确桥接 getWifiStatus/bindToWifi/unbindNetwork', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      const channel = MethodChannel('ahpu/campus_wifi');
      final calls = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'getWifiStatus') {
          return {'connected': true, 'captivePortal': true, 'validated': false, 'bound': false};
        }
        if (call.method == 'bindToWifi') {
          return {'connected': true, 'captivePortal': true, 'validated': false, 'bound': true};
        }
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final status = await CampusWifiBridge.getWifiStatus();
      final bound = await CampusWifiBridge.bindToWifi();
      await CampusWifiBridge.unbindNetwork();

      expect(status.connected, isTrue);
      expect(bound.bound, isTrue);
      expect(calls, containsAll(['getWifiStatus', 'bindToWifi', 'unbindNetwork']));
    });
  });

  group('CampusNetController 状态机', () {
    test('未填凭据或未连 Wi-Fi 时清晰失败且不残留网络绑定', () async {
      var unbindCount = 0;
      final controller = CampusNetController.forTesting(
        bindToWifi: () async => const CampusWifiStatus(connected: false),
        unbindNetwork: () async => unbindCount++,
      );
      addTearDown(controller.dispose);

      await controller.connect();
      expect(controller.phase, CampusNetPhase.failed);
      expect(controller.statusMessage, contains('学号与密码'));

      await controller.updateConfig(
        username: '202512340001',
        password: 'secret',
        operator: CampusNetOperator.mobile,
      );
      await controller.connect();
      expect(controller.phase, CampusNetPhase.failed);
      expect(controller.statusMessage, contains('未检测到已连接的 Wi-Fi'));
      expect(unbindCount, 0);
    });

    test('已在线直接返回、触发认证后支持验证码人工接管与最终 204 核验解绑', () async {
      var probeCalls = 0;
      var unbindCount = 0;
      var networkNotified = 0;
      CampusNetConfig? saved;

      final controller = CampusNetController.forTesting(
        readConfig: () async => const CampusNetConfig(
          username: '202512340001',
          password: 'secret',
          operator: CampusNetOperator.telecom,
        ),
        saveConfig: (c) async => saved = c,
        bindToWifi: () async =>
            const CampusWifiStatus(connected: true, captivePortal: true, bound: true),
        unbindNetwork: () async => unbindCount++,
        notifyNetworkChanged: () async => networkNotified++,
        probe: () async {
          probeCalls++;
          if (probeCalls == 1) {
            return const CampusNetProbeResult(kind: CampusNetProbeKind.online);
          }
          if (probeCalls == 2) {
            return CampusNetProbeResult(
              kind: CampusNetProbeKind.captivePortal,
              portalUri: CampusNetProbe.defaultPortalUri,
            );
          }
          return const CampusNetProbeResult(kind: CampusNetProbeKind.online);
        },
        now: () => DateTime(2026, 12, 15, 17, 30),
      );
      addTearDown(controller.dispose);

      // 第 1 次：已在线秒返
      await controller.connect();
      expect(controller.phase, CampusNetPhase.online);
      expect(unbindCount, 1);
      expect(networkNotified, 1);
      expect(saved?.lastConnectedAt, DateTime(2026, 12, 15, 17, 30));

      // 第 2 次：捕获门户 → 验证码展开网页 → 手动核验通过并解绑
      await controller.connect();
      expect(controller.phase, CampusNetPhase.authenticating);
      expect(controller.activePortalUri, CampusNetProbe.defaultPortalUri);

      await controller.handleScriptMessage(
        jsonEncode({'type': 'captcha', 'message': '需要图形验证码'}),
      );
      expect(controller.phase, CampusNetPhase.needsManualAction);
      expect(controller.showWebView, isTrue);

      await controller.verifyManualCompletion();
      expect(controller.phase, CampusNetPhase.online);
      expect(controller.showWebView, isFalse);
      expect(unbindCount, 2);
      expect(networkNotified, 2);
    });

    test('自动认证主入口失败时回退备用入口，取消时立即解绑', () async {
      var unbindCount = 0;
      final controller = CampusNetController.forTesting(
        readConfig: () async => const CampusNetConfig(
          username: '202512340001',
          password: 'secret',
        ),
        bindToWifi: () async =>
            const CampusWifiStatus(connected: true, bound: true),
        unbindNetwork: () async => unbindCount++,
        probe: () async => CampusNetProbeResult(
          kind: CampusNetProbeKind.captivePortal,
          portalUri: CampusNetProbe.defaultPortalUri,
        ),
      );
      addTearDown(controller.dispose);

      await controller.connect();
      expect(controller.activePortalUri, CampusNetProbe.defaultPortalUri);

      await controller.handleScriptMessage(
        jsonEncode({'type': 'failed', 'message': '主入口未加载'}),
      );
      expect(controller.activePortalUri, CampusNetProbe.fallbackPortalUri);

      await controller.cancel();
      expect(controller.phase, CampusNetPhase.idle);
      expect(unbindCount, 1);
    });

    test('主文档加载错误时优先切换备用入口，备用仍失败则展开网页提示', () async {
      final controller = CampusNetController.forTesting(
        readConfig: () async => const CampusNetConfig(
          username: '202512340001',
          password: 'secret',
        ),
        bindToWifi: () async =>
            const CampusWifiStatus(connected: true, bound: true),
        probe: () async => CampusNetProbeResult(
          kind: CampusNetProbeKind.captivePortal,
          portalUri: CampusNetProbe.defaultPortalUri,
        ),
      );
      addTearDown(controller.dispose);

      await controller.connect();
      expect(controller.activePortalUri, CampusNetProbe.defaultPortalUri);

      controller.handleWebError(
        errorCode: -2,
        description: 'ERR_NAME_NOT_RESOLVED',
        isMainFrame: true,
        failedUri: CampusNetProbe.defaultPortalUri,
      );
      expect(controller.activePortalUri, CampusNetProbe.fallbackPortalUri);
      expect(controller.phase, CampusNetPhase.authenticating);

      controller.handleWebError(
        errorCode: -2,
        description: 'ERR_NAME_NOT_RESOLVED',
        isMainFrame: true,
        failedUri: CampusNetProbe.fallbackPortalUri,
      );
      expect(controller.phase, CampusNetPhase.needsManualAction);
      expect(controller.showWebView, isTrue);
      expect(controller.statusMessage, contains('-2'));
    });
  });

  group('CampusNetPage 交互与窄屏冒烟', () {
    testWidgets('导入门户学号、切换自定义运营商、触发一键连接并在窄屏深色无溢出', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 760);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final controller = CampusNetController.forTesting(
        readPortalStudentId: () async => '202512340001',
        probe: () async =>
            const CampusNetProbeResult(kind: CampusNetProbeKind.online),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: appDarkTheme(),
          home: CampusNetPage(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      final listScrollable = find
          .descendant(
            of: find.byType(ListView).first,
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.byKey(const Key('campus_net_import_id_btn')),
        150,
        scrollable: listScrollable,
      );
      await tester.tap(find.byKey(const Key('campus_net_import_id_btn')));
      await tester.pumpAndSettle();
      expect(find.text('202512340001'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const Key('campus_net_op_custom')),
        150,
        scrollable: listScrollable,
      );
      await tester.tap(find.byKey(const Key('campus_net_op_custom')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('campus_net_custom_op_field')),
        findsOneWidget,
      );

      await tester.scrollUntilVisible(
        find.byKey(const Key('campus_net_password_field')),
        -150,
        scrollable: listScrollable,
      );
      await tester.enterText(
        find.byKey(const Key('campus_net_password_field')),
        'pass1234',
      );
      await tester.drag(find.byType(ListView).first, const Offset(0, 500));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('campus_net_connect_btn')));
      await tester.pumpAndSettle();

      expect(controller.phase, CampusNetPhase.online);
      expect(find.text('校园网已在线'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
