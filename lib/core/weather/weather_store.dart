import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../app_directories.dart';
import '../logging/app_log.dart';
import 'weather_models.dart';

/// 校园天气用户偏好（总开关与默认展示校区）。
class WeatherPrefs {
  const WeatherPrefs({
    this.enabled = true,
    this.campus = CampusZone.main,
  });

  factory WeatherPrefs.fromJson(Map<String, dynamic> json) => WeatherPrefs(
    enabled: json['enabled'] != false,
    campus: CampusZone.fromId(json['campus']),
  );

  final bool enabled;
  final CampusZone campus;

  WeatherPrefs copyWith({bool? enabled, CampusZone? campus}) => WeatherPrefs(
    enabled: enabled ?? this.enabled,
    campus: campus ?? this.campus,
  );

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'campus': campus.id,
  };
}

/// 校园天气本地缓存与偏好存储；异常静默降级为无缓存（兼容无平台通道的 Widget 测试）。
class WeatherStore {
  WeatherStore._();
  static final _log = AppLog.logger('weather.store');

  @visibleForTesting
  static Directory? debugDirectory;

  static Future<Directory> _dir() async {
    final root = debugDirectory ?? await AppDirectories.applicationDocuments();
    return Directory('${root.path}${Platform.pathSeparator}weather');
  }

  static Future<File> _prefsFile() async {
    final dir = await _dir();
    return File('${dir.path}${Platform.pathSeparator}prefs.json');
  }

  static Future<File> _cacheFile(CampusZone campus) async {
    final dir = await _dir();
    return File('${dir.path}${Platform.pathSeparator}cache_${campus.id}.json');
  }

  static Future<WeatherPrefs> readPrefs() async {
    try {
      final file = await _prefsFile();
      if (!await file.exists()) return const WeatherPrefs();
      final raw = jsonDecode(await file.readAsString());
      if (raw is! Map) return const WeatherPrefs();
      return WeatherPrefs.fromJson(Map<String, dynamic>.from(raw));
    } catch (error, stackTrace) {
      _log.warning('prefs.read_failed', error: error, stackTrace: stackTrace);
      return const WeatherPrefs();
    }
  }

  static Future<void> savePrefs(WeatherPrefs prefs) async {
    try {
      final file = await _prefsFile();
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode(prefs.toJson()));
    } catch (error, stackTrace) {
      _log.warning('prefs.write_failed', error: error, stackTrace: stackTrace);
    }
  }

  static Future<CampusWeatherSnapshot?> readCache(CampusZone campus) async {
    try {
      final file = await _cacheFile(campus);
      if (!await file.exists()) return null;
      final raw = jsonDecode(await file.readAsString());
      if (raw is! Map) return null;
      return CampusWeatherSnapshot.fromJson(Map<String, dynamic>.from(raw));
    } catch (error, stackTrace) {
      _log.warning(
        'cache.read_failed',
        fields: {'campus': campus.id},
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  static Future<void> saveCache(CampusWeatherSnapshot snapshot) async {
    try {
      final file = await _cacheFile(snapshot.campus);
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode(snapshot.toJson()));
    } catch (error, stackTrace) {
      _log.warning(
        'cache.write_failed',
        fields: {'campus': snapshot.campus.id},
        error: error,
        stackTrace: stackTrace,
      );
    }
  }
}
