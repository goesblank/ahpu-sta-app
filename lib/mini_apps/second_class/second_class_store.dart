import 'dart:convert';
import 'dart:io';

import '../../core/app_directories.dart';
import '../../core/logging/app_log.dart';
import 'second_class_models.dart';

/// 第二课堂本地离线缓存；任何存储异常均静默降级为无缓存。
class SecondClassStore {
  SecondClassStore._();
  static final _log = AppLog.logger('second_class.store');

  static Future<Directory> _dir() async {
    final root = await AppDirectories.applicationDocuments();
    return Directory('${root.path}${Platform.pathSeparator}second_class');
  }

  static Future<File> _overviewFile() async {
    final dir = await _dir();
    return File('${dir.path}${Platform.pathSeparator}overview.json');
  }

  static Future<File> _myActivitiesFile() async {
    final dir = await _dir();
    return File('${dir.path}${Platform.pathSeparator}my_activities.json');
  }

  static Future<File> _syncPrefsFile() async {
    final dir = await _dir();
    return File('${dir.path}${Platform.pathSeparator}sync_prefs.json');
  }

  /// 读取「同步二课活动到课表日程」开关状态，默认关闭（`false`）。
  static Future<bool> readSyncToTimetable() async {
    try {
      final file = await _syncPrefsFile();
      if (!await file.exists()) return false;
      final raw = jsonDecode(await file.readAsString());
      return raw is Map && raw['syncToTimetable'] == true;
    } catch (error, stackTrace) {
      _log.warning(
        'sync_prefs.read_failed',
        error: error,
        stackTrace: stackTrace,
      );
      return false;
    }
  }

  /// 持久化「同步二课活动到课表日程」开关状态。
  static Future<void> saveSyncToTimetable(bool enabled) async {
    try {
      final file = await _syncPrefsFile();
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode({'syncToTimetable': enabled}));
    } catch (error, stackTrace) {
      _log.warning(
        'sync_prefs.write_failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  static Future<SecondClassOverview?> readOverview() async {
    try {
      final file = await _overviewFile();
      if (!await file.exists()) return null;
      final raw = jsonDecode(await file.readAsString());
      if (raw is! Map) return null;
      return SecondClassOverview.fromJson(Map<String, dynamic>.from(raw));
    } catch (error, stackTrace) {
      _log.warning('overview.read_failed', error: error, stackTrace: stackTrace);
      return null;
    }
  }

  static Future<void> saveOverview(SecondClassOverview overview) async {
    try {
      final file = await _overviewFile();
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode(overview.toJson()));
    } catch (error, stackTrace) {
      _log.warning('overview.write_failed', error: error, stackTrace: stackTrace);
    }
  }

  static Future<List<SecondClassActivity>> readMyActivities() async {
    try {
      final file = await _myActivitiesFile();
      if (!await file.exists()) return const [];
      final raw = jsonDecode(await file.readAsString());
      if (raw is! List) return const [];
      return [
        for (final item in raw)
          if (item is Map)
            SecondClassActivity.fromJson(Map<String, dynamic>.from(item)),
      ];
    } catch (error, stackTrace) {
      _log.warning(
        'my_activities.read_failed',
        error: error,
        stackTrace: stackTrace,
      );
      return const [];
    }
  }

  static Future<void> saveMyActivities(
    List<SecondClassActivity> activities,
  ) async {
    try {
      final file = await _myActivitiesFile();
      await file.parent.create(recursive: true);
      await file.writeAsString(
        jsonEncode([for (final a in activities) a.toJson()]),
      );
    } catch (error, stackTrace) {
      _log.warning(
        'my_activities.write_failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// 门户解绑或退出账号时清除本机第二课堂缓存。
  static Future<void> clear() async {
    try {
      final dir = await _dir();
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (error, stackTrace) {
      _log.warning('clear.failed', error: error, stackTrace: stackTrace);
    }
  }
}
