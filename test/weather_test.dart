import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ahpu_campus_app/core/theme.dart';
import 'package:ahpu_campus_app/core/weather/weather_api.dart';
import 'package:ahpu_campus_app/core/weather/weather_controller.dart';
import 'package:ahpu_campus_app/core/weather/weather_models.dart';
import 'package:ahpu_campus_app/core/weather/weather_store.dart';
import 'package:ahpu_campus_app/mini_apps/timetable/timetable_controller.dart';
import 'package:ahpu_campus_app/mini_apps/timetable/timetable_home_card.dart';
import 'package:ahpu_campus_app/mini_apps/timetable/timetable_models.dart';
import 'package:ahpu_campus_app/mini_apps/timetable/timetable_store.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.handler);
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

CampusWeatherSnapshot _sampleWeather({
  CampusZone campus = CampusZone.main,
  DateTime? fetchedAt,
  int rainHour = 14,
  int rainProb = 75,
  int rainCode = 61,
  double tempC = 14,
  double tomorrowMin = 8,
  double tomorrowMax = 15,
  int tomorrowRainProb = 65,
  int tomorrowCode = 61,
}) {
  final base = DateTime(2026, 10, 20);
  return CampusWeatherSnapshot(
    campus: campus,
    fetchedAt: fetchedAt ?? DateTime(2026, 10, 20, 8, 0),
    currentTempC: tempC,
    apparentTempC: tempC - 1,
    currentWeatherCode: rainProb >= 40 ? rainCode : 0,
    currentWindSpeedKmh: 12,
    hourly: [
      for (var h = 0; h < 24; h++)
        HourlyWeather(
          time: DateTime(base.year, base.month, base.day, h),
          temperatureC: tempC,
          precipitationProbability: h == rainHour ? rainProb : 5,
          precipitationMm: h == rainHour && rainProb >= 40 ? 1.5 : 0,
          weatherCode: h == rainHour ? rainCode : 0,
          windSpeedKmh: 10,
        ),
      for (var h = 0; h < 24; h++)
        HourlyWeather(
          time: DateTime(base.year, base.month, base.day + 1, h),
          temperatureC: h <= 9 ? tomorrowMin : tomorrowMax,
          precipitationProbability: tomorrowRainProb,
          precipitationMm: tomorrowRainProb >= 40 ? 1.0 : 0,
          weatherCode: tomorrowCode,
          windSpeedKmh: 12,
        ),
    ],
    daily: [
      DailyWeather(
        date: base,
        weatherCode: rainProb >= 40 ? rainCode : 0,
        tempMaxC: 20,
        tempMinC: 12,
        precipitationProbabilityMax: rainProb,
        windSpeedMaxKmh: 18,
      ),
      DailyWeather(
        date: DateTime(base.year, base.month, base.day + 1),
        weatherCode: tomorrowCode,
        tempMaxC: tomorrowMax,
        tempMinC: tomorrowMin,
        precipitationProbabilityMax: tomorrowRainProb,
        windSpeedMaxKmh: 16,
      ),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('WeatherModels 与出行联动纯逻辑', () {
    test('Open-Meteo JSON 解析、本地序列化往返与 WMO 描述正确', () {
      final raw = {
        'current': {
          'temperature_2m': 12.6,
          'apparent_temperature': 10.2,
          'weather_code': 61,
          'wind_speed_10m': 14.5,
        },
        'hourly': {
          'time': ['2026-10-20T08:00', '2026-10-20T09:00'],
          'temperature_2m': [11.0, 12.5],
          'precipitation_probability': [20, 65],
          'precipitation': [0.0, 1.2],
          'weather_code': [2, 61],
          'wind_speed_10m': [9.0, 15.0],
        },
        'daily': {
          'time': ['2026-10-20', '2026-10-21'],
          'weather_code': [61, 0],
          'temperature_2m_max': [16.0, 19.0],
          'temperature_2m_min': [9.0, 8.0],
          'precipitation_probability_max': [70, 10],
          'wind_speed_10m_max': [18.0, 11.0],
        },
      };
      final snap = CampusWeatherSnapshot.fromOpenMeteoJson(
        raw,
        campus: CampusZone.iec,
        fetchedAt: DateTime(2026, 10, 20, 8, 15),
      );
      expect(snap.campus, CampusZone.iec);
      expect(snap.currentInfo.label, '小雨');
      expect(snap.currentInfo.isPrecipitation, isTrue);
      expect(snap.hourly, hasLength(2));
      expect(snap.daily, hasLength(2));

      final restored = CampusWeatherSnapshot.fromJson(snap.toJson());
      expect(restored.campus, CampusZone.iec);
      expect(restored.currentTempC, closeTo(12.6, 0.001));
      expect(restored.hourly[1].precipitationProbability, 65);
      expect(restored.daily[1].info.label, '晴');
    });

    test('buildTimetableWeatherTip 晴天返回 null，课前有雨/早课低温/降温返回精准提示', () {
      final clear = _sampleWeather(
        rainProb: 5,
        rainCode: 0,
        tomorrowRainProb: 0,
        tomorrowCode: 0,
        tomorrowMin: 12,
        tomorrowMax: 20,
      );
      expect(
        buildTimetableWeatherTip(
          weather: clear,
          now: DateTime(2026, 10, 20, 10, 0),
          windows: [
            (
              start: DateTime(2026, 10, 20, 14, 30),
              end: DateTime(2026, 10, 20, 16, 5),
            ),
          ],
          isTomorrow: false,
        ),
        isNull,
      );

      final rainy = _sampleWeather(rainHour: 14, rainProb: 80, rainCode: 61);
      final rainTip = buildTimetableWeatherTip(
        weather: rainy,
        now: DateTime(2026, 10, 20, 10, 0),
        windows: [
          (
            start: DateTime(2026, 10, 20, 14, 30),
            end: DateTime(2026, 10, 20, 16, 5),
          ),
        ],
        isTomorrow: false,
      );
      expect(rainTip, isNotNull);
      expect(rainTip!.message, contains('14:00'));
      expect(rainTip.message, contains('带伞'));

      final coldMorning = _sampleWeather(
        rainProb: 0,
        rainCode: 0,
        tomorrowRainProb: 0,
        tomorrowCode: 0,
        tomorrowMin: 2,
        tomorrowMax: 14,
      );
      final coldTip = buildTimetableWeatherTip(
        weather: coldMorning,
        now: DateTime(2026, 10, 20, 21, 0),
        windows: [
          (
            start: DateTime(2026, 10, 21, 8, 0),
            end: DateTime(2026, 10, 21, 9, 40),
          ),
        ],
        isTomorrow: true,
      );
      expect(coldTip, isNotNull);
      expect(coldTip!.message, contains('明日早课'));
      expect(coldTip.message, contains('添衣'));
    });

    test('明日提醒后缀与第二课堂 5 天窗口天气提示按阈值生效', () {
      final rainy = _sampleWeather(tomorrowRainProb: 70, tomorrowCode: 63);
      final suffix = buildNextDayReminderWeatherSuffix(
        weather: rainy,
        tomorrow: DateTime(2026, 10, 21),
      );
      expect(suffix, contains('明日中雨'));
      expect(suffix, contains('带伞'));

      final clear = _sampleWeather(
        rainProb: 0,
        rainCode: 0,
        tomorrowRainProb: 0,
        tomorrowCode: 0,
        tomorrowMin: 12,
        tomorrowMax: 20,
      );
      expect(
        buildNextDayReminderWeatherSuffix(
          weather: clear,
          tomorrow: DateTime(2026, 10, 21),
        ),
        isNull,
      );

      final hint = buildActivityWeatherHint(
        weather: rainy,
        start: DateTime(2026, 10, 20, 14, 0),
        end: DateTime(2026, 10, 20, 16, 0),
        now: DateTime(2026, 10, 20, 9, 0),
      );
      expect(hint, contains('备伞'));
      // 超过 5 天的远期活动不显示无依据提示。
      expect(
        buildActivityWeatherHint(
          weather: rainy,
          start: DateTime(2026, 10, 30, 14, 0),
          end: DateTime(2026, 10, 30, 16, 0),
          now: DateTime(2026, 10, 20, 9, 0),
        ),
        isNull,
      );
    });
  });

  group('WeatherApi / WeatherStore / WeatherController', () {
    test('WeatherApi 仅携带固定校区坐标，不携带凭据与个人字段', () async {
      late RequestOptions captured;
      final dio = Dio()
        ..httpClientAdapter = _StubAdapter((options) {
          captured = options;
          return ResponseBody.fromString(
            jsonEncode({
              'current': {
                'temperature_2m': 15.0,
                'apparent_temperature': 14.0,
                'weather_code': 0,
                'wind_speed_10m': 8.0,
              },
              'hourly': {'time': const []},
              'daily': {'time': const []},
            }),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        });
      addTearDown(() => dio.close(force: true));

      final snap = await WeatherApi.fetchForecast(
        CampusZone.main,
        dio: dio,
        now: () => DateTime(2026, 10, 20, 9, 0),
      );
      expect(snap.campus, CampusZone.main);
      expect(captured.queryParameters['latitude'], CampusZone.main.latitude);
      expect(captured.queryParameters['longitude'], CampusZone.main.longitude);
      expect(captured.headers.containsKey('Cookie'), isFalse);
      expect(captured.headers.containsKey('Authorization'), isFalse);
    });

    test('WeatherController 30 分钟缓存命中、双校区切换、总开关与离线静默降级', () async {
      final tmp = Directory.systemTemp.createTempSync('ahpu_weather_test');
      WeatherStore.debugDirectory = tmp;
      addTearDown(() {
        WeatherStore.debugDirectory = null;
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });

      var fetches = 0;
      var failNext = false;
      var now = DateTime(2026, 10, 20, 8, 10);
      final cachedMain = _sampleWeather(
        campus: CampusZone.main,
        fetchedAt: DateTime(2026, 10, 20, 8, 0),
      );
      await WeatherStore.saveCache(cachedMain);

      final controller = WeatherController.forTesting(
        readPrefs: WeatherStore.readPrefs,
        savePrefs: WeatherStore.savePrefs,
        readCache: WeatherStore.readCache,
        saveCache: WeatherStore.saveCache,
        fetchForecast: (zone) async {
          fetches++;
          if (failNext) throw StateError('offline');
          return _sampleWeather(campus: zone, fetchedAt: now);
        },
        now: () => now,
      );
      addTearDown(controller.dispose);

      // 10 分钟内的磁盘缓存直接复用，不触发网络请求。
      await controller.ensureStarted();
      expect(controller.current?.campus, CampusZone.main);
      expect(fetches, 0);

      // 切换国工院后触发拉取并落盘。
      await controller.selectCampus(CampusZone.iec);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(controller.campus, CampusZone.iec);
      expect(controller.current?.campus, CampusZone.iec);
      expect(fetches, 1);

      // 离线失败时静默降级，不抛异常并保留已有缓存。
      failNext = true;
      now = now.add(const Duration(minutes: 40));
      await controller.refresh(force: true);
      expect(controller.current?.campus, CampusZone.iec);
      expect(controller.error, isNotNull);

      // 关闭开关后立刻隐藏当前快照。
      await controller.setEnabled(false);
      expect(controller.enabled, isFalse);
      expect(controller.current, isNull);
    });
  });

  group('首页课表卡片与天气弹层联动（320px 窄屏冒烟）', () {
    late Directory tmp;
    final c = TimetableController.instance;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('tt_weather_card');
      TimetableStore.debugDirectory = tmp;
      c.debugReset();
      c.debugSetSnapshot(
        TimetableSnapshot(
          courses: [
            Course(
              id: 'c1',
              name: '自动控制原理',
              slots: [
                CourseSlot(
                  day: 2,
                  startNode: 6,
                  endNode: 7,
                  weeks: '1' * 20,
                  location: '5J201',
                ),
              ],
            ),
          ],
          periods: TimetableController.legacyDefaultPeriods(),
          settings: TimetableSettings(termStartDate: DateTime(2026, 8, 31)),
        ),
        viewingWeek: 8,
      );
    });

    tearDown(() {
      TimetableStore.debugDirectory = null;
      c.debugReset();
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    testWidgets('有雨时段展示微胶囊与单行出行提示，点击展开双校区弹层，关闭开关后静默隐藏', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 760);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final weather = WeatherController.forTesting(
        fetchForecast: (zone) async => _sampleWeather(campus: zone),
        now: () => DateTime(2026, 10, 20, 10, 0),
      );
      addTearDown(weather.dispose);
      weather.debugSetState(
        enabled: true,
        campus: CampusZone.main,
        snapshot: _sampleWeather(
          campus: CampusZone.main,
          rainHour: 14,
          rainProb: 80,
          rainCode: 61,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: appDarkTheme(),
          home: Scaffold(
            body: TimetableHomeCard(
              now: () => DateTime(2026, 10, 20, 10, 0),
              weatherController: weather,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('home_weather_pill')), findsOneWidget);
      expect(find.byKey(const Key('home_weather_tip')), findsOneWidget);
      expect(find.textContaining('带伞'), findsOneWidget);

      // 点击微胶囊展开双校区天气半屏弹层并切换校区。
      await tester.tap(find.byKey(const Key('home_weather_pill')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('weather_detail_sheet')), findsOneWidget);
      await tester.tap(find.byKey(const Key('weather_campus_iec')));
      await tester.pumpAndSettle();
      expect(weather.campus, CampusZone.iec);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      // 关闭天气开关后彻底静默隐藏微胶囊与提示。
      await weather.setEnabled(false);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('home_weather_pill')), findsNothing);
      expect(find.byKey(const Key('home_weather_tip')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    test('buildWidgetWeatherPayloadJson 仅对异常天气输出短提示，晴好留空且关闭开关返回 null', () {
      final now = DateTime(2026, 10, 20, 10, 0);
      final calm = _sampleWeather(
        campus: CampusZone.main,
        rainProb: 10,
        tomorrowCode: 0,
        tomorrowRainProb: 5,
      );
      final calmPayload = buildWidgetWeatherPayloadJson(
        weather: calm,
        now: now,
      );
      expect(calmPayload['campus'], '本部');
      expect(calmPayload['currentLabel'], '晴');
      final calmDays = calmPayload['days'] as Map<String, Map<String, Object?>>;
      expect(calmDays['2026-10-20']?['advisory'], isNull);
      expect(calmDays['2026-10-21']?['advisory'], isNull);

      final rainy = _sampleWeather(
        campus: CampusZone.iec,
        tomorrowCode: 61,
        tomorrowRainProb: 75,
      );
      final rainyPayload = buildWidgetWeatherPayloadJson(
        weather: rainy,
        now: now,
      );
      final rainyDays =
          rainyPayload['days'] as Map<String, Map<String, Object?>>;
      expect(rainyDays['2026-10-21']?['advisory'], contains('明日小雨'));
      expect(rainyDays['2026-10-21']?['advisory'], contains('带伞'));

      final ctl = WeatherController.forTesting(
        fetchForecast: (z) async => rainy,
        now: () => now,
      );
      addTearDown(ctl.dispose);
      ctl.debugSetState(enabled: true, campus: CampusZone.iec, snapshot: rainy);
      expect(ctl.buildWidgetWeatherPayload(now: now), isNotNull);
      ctl.debugSetState(
        enabled: false,
        campus: CampusZone.iec,
        snapshot: rainy,
      );
      expect(ctl.buildWidgetWeatherPayload(now: now), isNull);
    });
  });
}
