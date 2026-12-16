import 'dart:convert';
import 'dart:io';

import '../../core/app_directories.dart';
import '../../core/logging/app_log.dart';
import 'second_class_models.dart';

/// 第二课堂课表同步偏好（全局自动同步开关 + 单活动手动加入/屏蔽名单）。
class SecondClassSyncPrefs {
  const SecondClassSyncPrefs({
    this.syncToTimetable = false,
    this.manualIncluded = const [],
    this.manualExcludedIds = const <String>{},
  });

  factory SecondClassSyncPrefs.fromJson(Map<String, dynamic> json) =>
      SecondClassSyncPrefs(
        syncToTimetable: json['syncToTimetable'] == true,
        manualIncluded: [
          for (final item in (json['manualIncluded'] as List? ?? const []))
            if (item is Map)
              SecondClassActivity.fromJson(Map<String, dynamic>.from(item)),
        ],
        manualExcludedIds: {
          for (final item in (json['manualExcludedIds'] as List? ?? const []))
            if ('$item'.trim().isNotEmpty) '$item'.trim(),
        },
      );

  final bool syncToTimetable;
  final List<SecondClassActivity> manualIncluded;
  final Set<String> manualExcludedIds;

  SecondClassSyncPrefs copyWith({
    bool? syncToTimetable,
    List<SecondClassActivity>? manualIncluded,
    Set<String>? manualExcludedIds,
  }) => SecondClassSyncPrefs(
    syncToTimetable: syncToTimetable ?? this.syncToTimetable,
    manualIncluded: manualIncluded ?? this.manualIncluded,
    manualExcludedIds: manualExcludedIds ?? this.manualExcludedIds,
  );

  Map<String, dynamic> toJson() => {
    'syncToTimetable': syncToTimetable,
    'manualIncluded': [for (final a in manualIncluded) a.toJson()],
    'manualExcludedIds': manualExcludedIds.toList(),
  };
}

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

  static Future<File> _graduationTargetFile() async {
    final dir = await _dir();
    return File('${dir.path}${Platform.pathSeparator}graduation_target.json');
  }

  /// 读取毕业预警自定义标准；文件缺失或损坏时退化为默认 160 学时 / 4 学年标准。
  static Future<SecondClassGraduationTarget> readGraduationTarget() async {
    try {
      final file = await _graduationTargetFile();
      if (!await file.exists()) return const SecondClassGraduationTarget();
      final raw = jsonDecode(await file.readAsString());
      if (raw is! Map) return const SecondClassGraduationTarget();
      return SecondClassGraduationTarget.fromJson(
        Map<String, dynamic>.from(raw),
      );
    } catch (error, stackTrace) {
      _log.warning(
        'graduation_target.read_failed',
        error: error,
        stackTrace: stackTrace,
      );
      return const SecondClassGraduationTarget();
    }
  }

  /// 持久化毕业预警自定义标准。
  static Future<void> saveGraduationTarget(
    SecondClassGraduationTarget target,
  ) async {
    try {
      final file = await _graduationTargetFile();
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode(target.toJson()));
    } catch (error, stackTrace) {
      _log.warning(
        'graduation_target.write_failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// 读取完整的课表同步偏好；文件缺失或损坏时退化为默认关闭且无手动项。
  static Future<SecondClassSyncPrefs> readSyncPrefs() async {
    try {
      final file = await _syncPrefsFile();
      if (!await file.exists()) return const SecondClassSyncPrefs();
      final raw = jsonDecode(await file.readAsString());
      if (raw is! Map) return const SecondClassSyncPrefs();
      return SecondClassSyncPrefs.fromJson(Map<String, dynamic>.from(raw));
    } catch (error, stackTrace) {
      _log.warning(
        'sync_prefs.read_failed',
        error: error,
        stackTrace: stackTrace,
      );
      return const SecondClassSyncPrefs();
    }
  }

  /// 持久化完整的课表同步偏好。
  static Future<void> saveSyncPrefs(SecondClassSyncPrefs prefs) async {
    try {
      final file = await _syncPrefsFile();
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode(prefs.toJson()));
    } catch (error, stackTrace) {
      _log.warning(
        'sync_prefs.write_failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// 读取「同步二课活动到课表日程」开关状态，默认关闭（`false`）。
  static Future<bool> readSyncToTimetable() async =>
      (await readSyncPrefs()).syncToTimetable;

  /// 持久化「同步二课活动到课表日程」开关状态（保留已有手动加入/屏蔽名单）。
  static Future<void> saveSyncToTimetable(bool enabled) async {
    final current = await readSyncPrefs();
    await saveSyncPrefs(current.copyWith(syncToTimetable: enabled));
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
