import 'dart:convert';

import 'package:dio/dio.dart';

import '../config/api_endpoints.dart';
import '../logging/app_log.dart';
import 'weather_models.dart';

/// 校园天气只读公开接口（Open-Meteo）：仅传校区固定经纬度，不携带任何门户凭据、Cookie 或学号。
class WeatherApi {
  WeatherApi._();

  static final _log = AppLog.logger('weather.api');

  static Dio _buildDefaultDio() => Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 8),
      sendTimeout: const Duration(seconds: 8),
      headers: const {'Accept': 'application/json'},
    ),
  );

  /// 拉取指定校区的实时天气、逐小时预报与未来 5 天预报。
  static Future<CampusWeatherSnapshot> fetchForecast(
    CampusZone campus, {
    Dio? dio,
    DateTime Function()? now,
  }) async {
    final ownsDio = dio == null;
    final client = dio ?? _buildDefaultDio();
    final startedAt = DateTime.now();
    try {
      final response = await client.get<dynamic>(
        kOpenMeteoForecastEndpoint,
        queryParameters: {
          'latitude': campus.latitude,
          'longitude': campus.longitude,
          'current':
              'temperature_2m,apparent_temperature,weather_code,wind_speed_10m',
          'hourly':
              'temperature_2m,precipitation_probability,precipitation,weather_code,wind_speed_10m',
          'daily':
              'weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,wind_speed_10m_max',
          'timezone': 'Asia/Shanghai',
          'forecast_days': 5,
        },
      );
      final raw = response.data;
      final data = raw is String ? jsonDecode(raw) : raw;
      if (data is! Map) {
        throw const FormatException('天气接口返回格式异常');
      }
      final snapshot = CampusWeatherSnapshot.fromOpenMeteoJson(
        Map<String, dynamic>.from(data),
        campus: campus,
        fetchedAt: (now ?? DateTime.now)(),
      );
      _log.info(
        'forecast.fetched',
        fields: {
          'campus': campus.id,
          'status': response.statusCode,
          'duration_ms': DateTime.now().difference(startedAt).inMilliseconds,
          'hourly_count': snapshot.hourly.length,
          'daily_count': snapshot.daily.length,
        },
      );
      return snapshot;
    } catch (error, stackTrace) {
      _log.warning(
        'forecast.failed',
        fields: {
          'campus': campus.id,
          'duration_ms': DateTime.now().difference(startedAt).inMilliseconds,
        },
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    } finally {
      if (ownsDio) client.close(force: true);
    }
  }
}
