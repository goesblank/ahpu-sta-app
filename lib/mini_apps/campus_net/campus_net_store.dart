import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../core/app_directories.dart';
import '../../core/logging/app_log.dart';
import 'campus_net_models.dart';

/// 校园网配置存储：账号密码加密存于系统安全存储，非敏感偏好存于本地 JSON。
///
/// 所有读写均做 `try/catch` 安全降级，确保无平台通道的 widget 测试正常运行。
class CampusNetStore {
  CampusNetStore._();
  static final _log = AppLog.logger('campus_net.store');

  static const _credKey = 'ahpu_campus_net_credential_v1';
  static const _secure = FlutterSecureStorage();

  static Future<File> _prefsFile() async {
    final root = await AppDirectories.applicationDocuments();
    return File(
      '${root.path}${Platform.pathSeparator}campus_net${Platform.pathSeparator}prefs.json',
    );
  }

  /// 读取完整校园网配置（合并安全凭据与本地偏好）。
  static Future<CampusNetConfig> read() async {
    var username = '';
    var password = '';
    try {
      final raw = await _secure.read(key: _credKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          username = '${decoded['username'] ?? ''}'.trim();
          password = '${decoded['password'] ?? ''}';
        }
      }
    } catch (error, stackTrace) {
      _log.warning('credential.read_failed', error: error, stackTrace: stackTrace);
    }

    var operator = CampusNetOperator.telecom;
    var customKeyword = '';
    DateTime? lastConnectedAt;
    var lastResultMessage = '';
    try {
      final file = await _prefsFile();
      if (await file.exists()) {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map) {
          operator = CampusNetOperator.fromName('${decoded['operator'] ?? ''}');
          customKeyword = '${decoded['customOperatorKeyword'] ?? ''}'.trim();
          lastConnectedAt = DateTime.tryParse('${decoded['lastConnectedAt'] ?? ''}');
          lastResultMessage = '${decoded['lastResultMessage'] ?? ''}'.trim();
        }
      }
    } catch (error, stackTrace) {
      _log.warning('prefs.read_failed', error: error, stackTrace: stackTrace);
    }

    return CampusNetConfig(
      username: username,
      password: password,
      operator: operator,
      customOperatorKeyword: customKeyword,
      lastConnectedAt: lastConnectedAt,
      lastResultMessage: lastResultMessage,
    );
  }

  /// 保存校园网账号密码与偏好配置。
  static Future<void> save(CampusNetConfig config) async {
    try {
      await _secure.write(
        key: _credKey,
        value: jsonEncode({
          'username': config.username.trim(),
          'password': config.password,
        }),
      );
    } catch (error, stackTrace) {
      _log.warning(
        'credential.write_failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
    try {
      final file = await _prefsFile();
      await file.parent.create(recursive: true);
      await file.writeAsString(
        jsonEncode({
          'operator': config.operator.name,
          'customOperatorKeyword': config.customOperatorKeyword.trim(),
          'lastConnectedAt': config.lastConnectedAt?.toIso8601String(),
          'lastResultMessage': config.lastResultMessage,
        }),
      );
    } catch (error, stackTrace) {
      _log.warning('prefs.write_failed', error: error, stackTrace: stackTrace);
    }
  }

  /// 清除已保存的校园网账号密码与记录。
  static Future<void> clear() async {
    try {
      await _secure.delete(key: _credKey);
    } catch (error, stackTrace) {
      _log.warning('credential.clear_failed', error: error, stackTrace: stackTrace);
    }
    try {
      final file = await _prefsFile();
      if (await file.exists()) await file.delete();
    } catch (error, stackTrace) {
      _log.warning('prefs.clear_failed', error: error, stackTrace: stackTrace);
    }
  }
}
