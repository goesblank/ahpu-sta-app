import 'dart:convert';
import 'dart:io';

import 'package:ahpu_campus_app/core/app_directories.dart';
import 'package:ahpu_campus_app/core/auth/portal_cookie_store.dart';
import 'package:ahpu_campus_app/core/auth/portal_exceptions.dart';
import 'package:ahpu_campus_app/core/auth/webview_cookie_bridge.dart';
import 'package:ahpu_campus_app/core/config/campus_config.dart';
import 'package:ahpu_campus_app/core/logging/diagnostic_error.dart';
import 'package:ahpu_campus_app/core/theme.dart';
import 'package:ahpu_campus_app/mini_apps/electricity/electricity_api.dart';
import 'package:ahpu_campus_app/mini_apps/electricity/electricity_auth_page.dart';
import 'package:ahpu_campus_app/mini_apps/electricity/electricity_controller.dart';
import 'package:ahpu_campus_app/mini_apps/electricity/electricity_history_chart.dart';
import 'package:ahpu_campus_app/mini_apps/electricity/electricity_home_card.dart';
import 'package:ahpu_campus_app/mini_apps/electricity/electricity_models.dart';
import 'package:ahpu_campus_app/mini_apps/electricity/electricity_store.dart';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _StubElecAdapter implements HttpClientAdapter {
  _StubElecAdapter(this.handler);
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
  Future<void> write(String key, String value) async => _values[key] = value;
  @override
  Future<void> delete(String key) async => _values.remove(key);
  @override
  Future<void> deleteAll(List<String> keys) async {
    for (final k in keys) {
      _values.remove(k);
    }
  }
}

void main() {
  group('AHPU Electricity API (Synjones TSM)', () {
    test('provides default campus and 43 verified dorm buildings', () async {
      final campuses = await ElectricityApi.listCampuses();
      expect(campuses, [ElectricityApi.ahpuDefaultArea]);

      final buildings = await ElectricityApi.listBuildings(campuses.first);
      expect(buildings.length, 43);
      expect(
        buildings,
        contains(const ElecOption(name: '男25#楼', value: '6')),
      );
      expect(
        buildings,
        contains(const ElecOption(name: '梦溪7-5栋', value: '69')),
      );

      final rooms = await ElectricityApi.listRooms(
        campuses.first,
        buildings.first,
      );
      expect(rooms, isEmpty);
    });

    test('builds Synjones query_elec_roominfo form payload', () {
      const room = ElecRoom(
        campus: ElectricityApi.ahpuDefaultArea,
        building: ElecOption(name: '梦溪7-5栋', value: '69'),
        room: ElecOption(name: '312', value: '312'),
      );
      final form = ElectricityApi.buildAhpuRoomInfoForm(
        room,
        account: '52885',
      );
      expect(form['funname'], 'synjones.onecard.query.elec.roominfo');
      expect(form['json'], 'true');

      final decoded = jsonDecode(form['jsondata']!) as Map<String, dynamic>;
      final inner = decoded['query_elec_roominfo'] as Map<String, dynamic>;
      expect(inner['aid'], ElectricityApi.ahpuAid);
      expect(inner['account'], '52885');
      expect((inner['building'] as Map)['buildingid'], '69');
      expect((inner['room'] as Map)['roomid'], '312');
    });

    test('parses normal, overdue, unauthenticated, and error responses', () {
      expect(
        ElectricityApi.parseAhpuRoomInfoResponse(
          jsonEncode({
            'query_elec_roominfo': {
              'retcode': '0',
              'errmsg': '剩余电量123.45度',
            },
          }),
        ),
        123.45,
      );

      expect(
        ElectricityApi.parseAhpuRoomInfoResponse(
          jsonEncode({
            'query_elec_roominfo': {
              'retcode': '0',
              'errmsg': '剩余电量-0.75度',
            },
          }),
        ),
        -0.75,
      );

      expect(
        ElectricityApi.parseAhpuRoomInfoResponse(
          jsonEncode({
            'query_elec_roominfo': {'retcode': '0', 'errmsg': '剩余电量50'},
          }),
        ),
        50.0,
      );

      expect(
        ElectricityApi.parseAhpuRoomInfoResponse(
          jsonEncode({
            'query_elec_roominfo': {'retcode': '0', 'errmsg': '剩余金额48.50元'},
          }),
        ),
        48.5,
      );

      expect(
        ElectricityApi.parseAhpuRoomInfoResponse(
          jsonEncode({
            'query_elec_roominfo': {'retcode': '0', 'errmsg': '余额:-1.25元'},
          }),
        ),
        -1.25,
      );

      expect(
        () => ElectricityApi.parseAhpuRoomInfoResponse('系统异常!'),
        throwsA(
          isA<PortalLoginError>().having(
            (e) => e.code,
            'code',
            'elec_session_required',
          ),
        ),
      );

      expect(
        () => ElectricityApi.parseAhpuRoomInfoResponse('', statusCode: 302),
        throwsA(isA<PortalLoginError>()),
      );

      expect(
        () => ElectricityApi.parseAhpuRoomInfoResponse(
          jsonEncode({
            'query_elec_roominfo': {'retcode': '100', 'errmsg': '房间不存在'},
          }),
        ),
        throwsA(
          isA<DiagnosticException>().having(
            (e) => e.code,
            'code',
            'elec_room_query_failed',
          ),
        ),
      );

      expect(
        () => ElectricityApi.parseAhpuRoomInfoResponse(
          jsonEncode({
            'query_elec_roominfo': {'retcode': '60037', 'errmsg': '帐户不存在！'},
          }),
        ),
        throwsA(
          isA<PortalLoginError>().having(
            (e) => e.code,
            'code',
            'elec_account_invalid',
          ),
        ),
      );
    });

    test('extracts Synjones card account from Tsm payloads and checkEle HTML', () {
      expect(
        ElectricityApi.extractCardAccountFromText(
          '{"query_accinfo":{"retcode":"0","account":"123456"}}',
        ),
        '123456',
      );
      expect(
        ElectricityApi.extractCardAccountFromText(
          'jsondata=%7B%22query_elec_area%22%3A%7B%22account%22%3A%22654321%22%7D%7D',
        ),
        '654321',
      );
      expect(
        ElectricityApi.extractCardAccountFromText(
          '<input type="hidden" id="account" value="98765" />',
        ),
        '98765',
      );
      expect(ElectricityApi.extractCardAccountFromText('no account'), isNull);
    });

    test('recovers from 60037 by discovering card account from checkEle.html and retrying', () async {
      final queriedAccounts = <String>[];
      final dio = Dio()
        ..httpClientAdapter = _StubElecAdapter((options) {
          if (options.uri.path.endsWith('/checkEle.html')) {
            return ResponseBody.fromString(
              '<script>var account = "52885";</script>',
              200,
            );
          }
          final body = options.data;
          final jsondata = body is Map ? '${body['jsondata'] ?? ''}' : '';
          final decoded = jsonDecode(jsondata) as Map<String, dynamic>;
          final acc =
              '${(decoded['query_elec_roominfo'] as Map)['account'] ?? ''}';
          queriedAccounts.add(acc);
          if (acc != '52885') {
            return ResponseBody.fromString(
              jsonEncode({
                'query_elec_roominfo': {
                  'retcode': '60037',
                  'errmsg': '帐户不存在！',
                },
              }),
              200,
            );
          }
          return ResponseBody.fromString(
            jsonEncode({
              'query_elec_roominfo': {
                'retcode': '0',
                'errmsg': '剩余电量88.50度',
              },
            }),
            200,
          );
        });
      ElectricityApi.debugAhpuDio = dio;
      addTearDown(() {
        ElectricityApi.debugAhpuDio = null;
        dio.close(force: true);
      });

      const room = ElecRoom(
        campus: ElectricityApi.ahpuDefaultArea,
        building: ElecOption(name: '梦溪7-5栋', value: '69'),
        room: ElecOption(name: '312', value: '312'),
      );
      final kwh = await ElectricityApi.queryBalance(
        room,
        cardAccount: '999999999',
      );
      expect(kwh, 88.5);
      expect(queriedAccounts, ['999999999', '52885']);
    });
  });

  group('WebViewCookieBridge', () {
    test('parses multi-cookie header into Cookie instances', () {
      final cookies = WebViewCookieBridge.parseCookieHeader(
        'CASTGC=TGT-123-abc=; JSESSIONID=ABC123; route=xyz',
      );
      expect(cookies.length, 3);
      expect(cookies[0].name, 'CASTGC');
      expect(cookies[0].value, 'TGT-123-abc=');
      expect(cookies[1].name, 'JSESSIONID');
      expect(cookies[1].value, 'ABC123');
      expect(cookies[2].name, 'route');
      expect(cookies[2].value, 'xyz');
    });

    test('validates non-empty JSESSIONID for :8063 electricity auth', () {
      expect(ElectricityAuthPage.hasElecJsessionId(null), isFalse);
      expect(ElectricityAuthPage.hasElecJsessionId('ASP.NET_SessionId=abc'), isFalse);
      expect(ElectricityAuthPage.hasElecJsessionId('JSESSIONID= ; route=1'), isFalse);
      expect(
        ElectricityAuthPage.hasElecJsessionId('ASP.NET_SessionId=abc; JSESSIONID=xyz123'),
        isTrue,
      );
    });

    test('syncs :8063 JSESSIONID with root path so Tsm.html receives it', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const channel = MethodChannel('ahpu/webview_cookies');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method != 'getCookies') return null;
        final url = (call.arguments as Map)['url'] as String;
        if (url.contains(':8063')) return 'JSESSIONID=elec_8063_ok';
        return 'ASP.NET_SessionId=portal_8053';
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final store = PortalCookieStore(storage: _MemoryStorage());
      final webUrl = 'http://${CampusHosts.tysf}:8063/web/';
      final count = await WebViewCookieBridge.syncUrlsToPortalStore(
        [ElectricityApi.ahpuTsmApi.toString(), webUrl],
        store: store,
        pathOverrides: const {'JSESSIONID': '/'},
      );
      expect(count, 2);

      final cookies = await store.openJar().loadForRequest(
        ElectricityApi.ahpuTsmApi,
      );
      expect(
        cookies.any((c) => c.name == 'JSESSIONID' && c.value == 'elec_8063_ok'),
        isTrue,
      );
    });
  });

  group('ElectricityHistoryChart & Store', () {
    final now = DateTime(2026, 12, 14, 16, 30);

    test('无记录与超出窗口记录分别给出明确状态', () {
      final empty = ElectricityChartSeries.build(const [], days: 7, now: now);
      expect(empty.mode, ElectricityChartMode.empty);
      expect(empty.hasOlderReadings, isFalse);

      final older = ElectricityChartSeries.build(
        [ElecReading(time: DateTime(2026, 11, 1, 10, 0), kwh: 42.5)],
        days: 7,
        now: now,
      );
      expect(older.mode, ElectricityChartMode.empty);
      expect(older.hasOlderReadings, isTrue);
    });

    test('始终按自然日聚合且固定展开近 7 天 / 近 30 天日期轴', () {
      // 同日多次刷新也只按天取当日最新值，不切回按小时展示。
      final sameDay7 = ElectricityChartSeries.build(
        [
          ElecReading(time: DateTime(2026, 12, 14, 8, 0), kwh: 90.0),
          ElecReading(time: DateTime(2026, 12, 14, 12, 30), kwh: 87.5),
          ElecReading(time: DateTime(2026, 12, 14, 16, 20), kwh: 85.2),
        ],
        days: 7,
        now: now,
      );
      expect(sameDay7.mode, ElectricityChartMode.daily);
      expect(sameDay7.isSingleDay, isTrue);
      expect(sameDay7.spots, hasLength(1));
      expect(sameDay7.spots.first.x, 6.0);
      expect(sameDay7.spots.first.y, 85.2);
      expect(sameDay7.xLabels[0], '12-08');
      expect(sameDay7.xLabels[6], '12-14');
      expect(sameDay7.xLabels.values.every((v) => !v.contains(':')), isTrue);

      // 切换到近 30 天后，X 轴起点、跨度与数据点横坐标立刻变化。
      final sameDay30 = ElectricityChartSeries.build(
        [
          ElecReading(time: DateTime(2026, 12, 14, 8, 0), kwh: 90.0),
          ElecReading(time: DateTime(2026, 12, 14, 16, 20), kwh: 85.2),
        ],
        days: 30,
        now: now,
      );
      expect(sameDay30.mode, ElectricityChartMode.daily);
      expect(sameDay30.spots.first.x, 29.0);
      expect(sameDay30.xLabels[0], '11-15');
      expect(sameDay30.xLabels[29], '12-14');
      expect(sameDay30.maxX, greaterThan(sameDay7.maxX));

      final daily7 = ElectricityChartSeries.build(
        [
          ElecReading(time: DateTime(2026, 12, 12, 10, 0), kwh: 95.0),
          ElecReading(time: DateTime(2026, 12, 12, 20, 0), kwh: 91.0),
          ElecReading(time: DateTime(2026, 12, 14, 15, 0), kwh: 82.0),
        ],
        days: 7,
        now: now,
      );
      expect(daily7.mode, ElectricityChartMode.daily);
      expect(daily7.isSingleDay, isFalse);
      expect(daily7.spots, hasLength(2));
      expect(daily7.spots.first.x, 4.0);
      expect(daily7.spots.last.x, 6.0);
      expect(daily7.points.first.kwh, 91.0);
      expect(daily7.points.last.kwh, 82.0);
      expect(daily7.xLabels[0], '12-08');
      expect(daily7.xLabels[6], '12-14');

      // 未来时间（时钟回拨）不应导致 maxX < minX 或 interval == 0。
      final futureSkew = ElectricityChartSeries.build(
        [
          ElecReading(time: DateTime(2026, 12, 15, 10, 0), kwh: -2.5),
          ElecReading(time: DateTime(2026, 12, 16, 10, 0), kwh: -4.0),
        ],
        days: 7,
        now: now,
      );
      expect(futureSkew.mode, ElectricityChartMode.daily);
      expect(futureSkew.maxX, greaterThan(futureSkew.minX));
      expect(futureSkew.xInterval, greaterThanOrEqualTo(1));
      expect(futureSkew.minY, lessThan(0));
    });

    test('ElectricityStore 兼容旧版 HH:mm 并按秒级写入完整历史', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final tempDir = await Directory.systemTemp.createTemp('elec-store-test-');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'getApplicationDocumentsDirectory') {
          return tempDir.path;
        }
        return null;
      });
      AppDirectories.resetForTesting();
      addTearDown(() async {
        messenger.setMockMethodCallHandler(channel, null);
        AppDirectories.resetForTesting();
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });

      const room = ElecRoom(
        campus: ElectricityApi.ahpuDefaultArea,
        building: ElecOption(name: '梦溪7-5栋', value: '69'),
        room: ElecOption(name: '312', value: '312'),
      );
      final elecDir = Directory(
        '${tempDir.path}${Platform.pathSeparator}electricity',
      )..createSync(recursive: true);
      File('${elecDir.path}${Platform.pathSeparator}history.json')
          .writeAsStringSync(
            jsonEncode({
              room.key: {
                '2026-12-13': [
                  {'t': '09:30', 'kwh': 65.5},
                ],
              },
            }),
          );

      await ElectricityStore.appendReading(
        room,
        ElecReading(time: DateTime(2026, 12, 14, 10, 0, 5), kwh: 61.2),
      );
      await ElectricityStore.appendReading(
        room,
        ElecReading(time: DateTime(2026, 12, 14, 10, 0, 45), kwh: 60.8),
      );

      final history = await ElectricityStore.readHistory(room);
      expect(history, hasLength(3));
      expect(history[0].kwh, 65.5);
      expect(history[1].kwh, 61.2);
      expect(history[2].kwh, 60.8);
    });

    test('ElectricityController 刷新后实时同步 cachedHistory，不与余额脱节', () async {
      const room = ElecRoom(
        campus: ElectricityApi.ahpuDefaultArea,
        building: ElecOption(name: '梦溪7-5栋', value: '69'),
        room: ElecOption(name: '312', value: '312'),
      );
      var tick = 0;
      final controller = ElectricityController.forTesting(
        bindingCheck: () async => true,
        readRoom: () async => room,
        readLatest: (_) async => null,
        readHistory: (_) async => [
          ElecReading(time: DateTime(2026, 12, 13, 18, 0), kwh: 70.0),
        ],
        queryBalance: (_) async => 64.5,
        appendReading: (_, _) async {},
        now: () => DateTime(2026, 12, 14, 12, tick++),
      );
      addTearDown(controller.dispose);

      await controller.ensureStarted();
      expect(controller.cachedHistory.map((r) => r.kwh), [70.0, 64.5]);
      expect(controller.latest?.kwh, 64.5);
    });

    testWidgets('ElectricityHistoryChart 空态、单日、多日与 7/30 天切换正常渲染', (
      tester,
    ) async {
      Future<void> pumpChart(List<ElecReading> readings, {int days = 7}) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: appDarkTheme(),
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(16),
                child: ElectricityHistoryChart(
                  readings: readings,
                  days: days,
                  now: now,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await pumpChart(const []);
      expect(find.text('暂无记录，刷新后再来看'), findsOneWidget);

      await pumpChart([
        ElecReading(time: DateTime(2026, 12, 14, 8, 0), kwh: 125.0),
        ElecReading(time: DateTime(2026, 12, 14, 16, 0), kwh: 120.5),
      ], days: 7);
      expect(find.byType(LineChart), findsOneWidget);
      expect(find.textContaining('近 7 天（12-08 ~ 12-14）'), findsOneWidget);
      expect(find.textContaining('已有 1 天记录（120.5 元）'), findsOneWidget);
      expect(find.textContaining('度'), findsNothing);

      await pumpChart([
        ElecReading(time: DateTime(2026, 12, 14, 16, 0), kwh: 120.5),
      ], days: 30);
      expect(find.byType(LineChart), findsOneWidget);
      expect(find.textContaining('近 30 天（11-15 ~ 12-14）'), findsOneWidget);

      await pumpChart([
        ElecReading(time: DateTime(2026, 12, 12, 12, 0), kwh: 130.0),
        ElecReading(time: DateTime(2026, 12, 14, 12, 0), kwh: 118.5),
      ], days: 7);
      expect(find.byType(LineChart), findsOneWidget);
      expect(find.textContaining('已有 2 天记录'), findsOneWidget);
      expect(find.textContaining('最高 130 / 最低 118.5 元'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ElectricityHomeCard 展示电费余额单位为元', (tester) async {
      const room = ElecRoom(
        campus: ElectricityApi.ahpuDefaultArea,
        building: ElecOption(name: '梦溪7-5栋', value: '69'),
        room: ElecOption(name: '312', value: '312'),
      );
      final controller = ElectricityController.forTesting(
        bindingCheck: () async => true,
        readRoom: () async => room,
        readLatest: (_) async =>
            ElecReading(time: DateTime(2026, 12, 14, 12, 0), kwh: 56.8),
        queryBalance: (_) async => 56.8,
        appendReading: (_, _) async {},
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: appLightTheme(),
          home: Scaffold(body: ElectricityHomeCard(controller: controller)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('56.8'), findsOneWidget);
      expect(find.textContaining('元'), findsOneWidget);
      expect(find.textContaining('度'), findsNothing);
    });
  });
}
