import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../core/config/api_endpoints.dart';
import '../../core/network/owned_api_client.dart';
import 'timetable_import_models.dart';

/// 解析 WakeUp 分享口令；未配置自有服务时可使用独立匿名客户端只读直连 WakeUp 官方分享接口，
/// 绝不携带任何门户凭据、Cookie 或个人学号数据。
class TimetableImportApi {
  TimetableImportApi({
    Dio? dio,
    @visibleForTesting this.forceDirectWakeup,
  }) : _ownsDio = dio == null,
       _dio =
           dio ??
           createOwnedApiDio(
             options: BaseOptions(
               connectTimeout: const Duration(seconds: 10),
               sendTimeout: const Duration(seconds: 20),
               receiveTimeout: const Duration(seconds: 30),
             ),
           );

  /// WakeUp 官方只读分享查询接口（独立匿名调用，不携带任何 Cookie/凭据）。
  static const String directWakeupEndpoint =
      'https://i.wakeup.fun/share_schedule/get';

  final Dio _dio;
  final bool _ownsDio;

  /// 仅供单元测试强制走直连 WakeUp 分支（配合注入的替身 `dio`）。
  @visibleForTesting
  final bool? forceDirectWakeup;
  Dio? _directDio;

  /// 内置演示用 Mock 口令（用于服务端接口未上线前验证完整导入流程）。
  static const String demoShareKey = '00000000000000000000000000000001';
  static const String demoShareText =
      '这是来自「WakeUp课程表」的课表分享，分享口令为「$demoShareKey」';

  static const Set<String> _mockKeys = {
    demoShareKey,
    '11111111111111111111111111111111',
    'mock',
    'demo',
  };

  static bool isMockShareKey(String key) =>
      _mockKeys.contains(key.trim().toLowerCase());

  /// 判断输入是否为本地 WakeUp `.wakeup_schedule` 五行导出文本或 JSON 课表数据。
  static bool looksLikeLocalScheduleData(String rawInput) {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) return false;
    final first = trimmed[0];
    if (first != '{' && first != '[') return false;
    final nonEmptyLines = trimmed
        .split(RegExp(r'\r?\n'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    if (nonEmptyLines.length >= 4 &&
        nonEmptyLines.every(
          (line) =>
              (line.startsWith('{') && line.endsWith('}')) ||
              (line.startsWith('[') && line.endsWith(']')),
        )) {
      return true;
    }
    return trimmed.startsWith('{') && trimmed.endsWith('}');
  }

  /// 离线解析 WakeUp `.wakeup_schedule` 文件或粘贴的 JSON 课表内容（零网络请求）。
  static WakeupImportResult parseLocalScheduleText(String rawInput) {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) {
      throw const TimetableImportException(
        '所选文件为空，请选择有效的 .wakeup_schedule 导出文件',
        code: 'import_empty_input',
      );
    }
    try {
      final nonEmptyLines = trimmed
          .split(RegExp(r'\r?\n'))
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty)
          .toList();
      if (nonEmptyLines.length >= 4) {
        return WakeupImportParser.parsePayload({'shareData': trimmed});
      }
      final decoded = jsonDecode(trimmed);
      if (decoded is Map) {
        return WakeupImportParser.parsePayload(
          Map<String, dynamic>.from(decoded),
        );
      }
      throw const TimetableImportException(
        '文件格式无效，请选择 WakeUp 导出的 .wakeup_schedule 文件',
        code: 'import_invalid_data',
      );
    } on TimetableImportException {
      rethrow;
    } on FormatException catch (error, stackTrace) {
      throw TimetableImportException(
        '无法解析该文件内容，请确认是由 WakeUp 导出的 .wakeup_schedule 文件',
        code: 'import_invalid_data',
        cause: error,
        causeStackTrace: stackTrace,
      );
    }
  }

  /// 根据粘贴文本提取口令并拉取解析后的课表结构；若粘贴内容本身就是 `.wakeup_schedule` 文本则离线解析。
  Future<WakeupImportResult> fetchByShareText(
    String rawInput, {
    CancelToken? cancelToken,
  }) async {
    if (looksLikeLocalScheduleData(rawInput)) {
      return parseLocalScheduleText(rawInput);
    }
    final shareKey = extractWakeupShareKey(rawInput);
    if (isMockShareKey(shareKey)) {
      return WakeupImportParser.parsePayload(
        _mockPayloadFor(shareKey),
        isMock: true,
      );
    }
    final useDirectWakeup =
        forceDirectWakeup ??
        (_ownsDio && kTimetableWakeupImportEndpoint.trim().isEmpty);
    if (useDirectWakeup) {
      return _fetchDirectWakeup(shareKey, cancelToken: cancelToken);
    }
    try {
      final response = await _dio.post<Object?>(
        kTimetableWakeupImportEndpoint,
        data: {'code': shareKey},
        cancelToken: cancelToken,
      );
      final body = response.data;
      if (body is Map && body['code'] == 0 && body['data'] is Map) {
        final data = Map<String, dynamic>.from(body['data'] as Map);
        return WakeupImportParser.parsePayload(data);
      }
      if (body is Map && body['message'] is String) {
        throw TimetableImportException(
          body['message'] as String,
          code: 'import_server_rejected',
        );
      }
      throw const TimetableImportException(
        '解析口令失败，服务器返回了无效数据',
        code: 'import_invalid_response',
      );
    } on DioException catch (error, stackTrace) {
      if (CancelToken.isCancel(error)) rethrow;
      final status = error.response?.statusCode;
      final body = error.response?.data;
      if (body is Map && body['message'] is String) {
        throw TimetableImportException(
          body['message'] as String,
          code: 'import_request_failed',
          cause: error,
          causeStackTrace: stackTrace,
        );
      }
      if (status == 404 || status == 501) {
        throw TimetableImportException(
          '服务端分享口令解析接口暂未上线，可先点击「填入示例口令」体验 Mock 导入',
          code: 'import_endpoint_not_implemented',
          mockSupported: true,
          cause: error,
          causeStackTrace: stackTrace,
        );
      }
      throw TimetableImportException(
        '无法解析口令，请检查网络或稍后重试',
        code: 'import_request_failed',
        cause: error,
        causeStackTrace: stackTrace,
      );
    }
  }

  /// 生成一份脱敏的本地 Mock WakeUp 课表，覆盖多时段、单双周与自定义颜色。
  static Map<String, dynamic> _mockPayloadFor(String key) {
    final alt = key.trim().toLowerCase() == '11111111111111111111111111111111';
    return {
      'name': alt ? '计算机同学的课表 (Mock)' : '测试导入课表 (Mock)',
      'startDate': '2026-08-31',
      'maxWeeks': 20,
      'periods': [
        {'node': 1, 'startTime': '08:00', 'endTime': '08:45'},
        {'node': 2, 'startTime': '08:55', 'endTime': '09:40'},
        {'node': 3, 'startTime': '10:10', 'endTime': '10:55'},
        {'node': 4, 'startTime': '11:05', 'endTime': '11:50'},
        {'node': 5, 'startTime': '13:45', 'endTime': '14:30'},
        {'node': 6, 'startTime': '14:40', 'endTime': '15:25'},
        {'node': 7, 'startTime': '15:55', 'endTime': '16:40'},
        {'node': 8, 'startTime': '16:50', 'endTime': '17:35'},
        {'node': 9, 'startTime': '18:30', 'endTime': '19:15'},
        {'node': 10, 'startTime': '19:25', 'endTime': '20:10'},
        {'node': 11, 'startTime': '20:20', 'endTime': '21:05'},
      ],
      'courses': [
        {
          'name': '数据结构与算法',
          'credit': 4.0,
          'color': '#3B82F6',
          'slots': [
            {
              'day': 1,
              'startNode': 1,
              'endNode': 2,
              'startWeek': 1,
              'endWeek': 16,
              'type': 0,
              'teacher': '王老师',
              'location': '揽江楼 N302',
            },
            {
              'day': 3,
              'startNode': 3,
              'endNode': 4,
              'startWeek': 1,
              'endWeek': 16,
              'type': 1,
              'teacher': '王老师',
              'location': '揽江楼 N302',
              'note': '单周上机',
            },
          ],
        },
        {
          'name': '操作系统',
          'credit': 3.5,
          'color': '#10B981',
          'slots': [
            {
              'day': 2,
              'startNode': 5,
              'endNode': 6,
              'startWeek': 1,
              'endWeek': 16,
              'type': 0,
              'teacher': '李老师',
              'location': '明德楼 S208',
            },
          ],
        },
        {
          'name': '软件工程导论',
          'credit': 2.0,
          'color': '#F59E0B',
          'slots': [
            {
              'day': 4,
              'startNode': 7,
              'endNode': 8,
              'startWeek': 2,
              'endWeek': 16,
              'type': 2,
              'teacher': '周老师',
              'location': '逸夫楼 104',
              'note': '双周实验',
            },
          ],
        },
      ],
    };
  }

  Future<WakeupImportResult> _fetchDirectWakeup(
    String shareKey, {
    CancelToken? cancelToken,
  }) async {
    final client = _ownsDio
        ? (_directDio ??= Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              sendTimeout: const Duration(seconds: 20),
              receiveTimeout: const Duration(seconds: 30),
            ),
          ))
        : _dio;
    try {
      final response = await client.get<Object?>(
        directWakeupEndpoint,
        queryParameters: {'key': shareKey},
        options: Options(
          headers: const {
            'version': '248',
            'Accept': 'application/json, text/plain, */*',
          },
          responseType: ResponseType.plain,
        ),
        cancelToken: cancelToken,
      );
      final raw = response.data;
      final Object? body = raw is String && raw.trim().isNotEmpty
          ? jsonDecode(raw)
          : raw;
      if (body is Map) {
        final status = body['status'];
        final message = '${body['message'] ?? ''}'.trim();
        if (status == 1 || body['code'] == 0) {
          final payload = body['data'];
          if (payload is String && payload.trim().isNotEmpty) {
            return WakeupImportParser.parsePayload({'shareData': payload});
          }
          if (payload is Map) {
            return WakeupImportParser.parsePayload(
              Map<String, dynamic>.from(payload),
            );
          }
        }
        if (status == 5000004 || message.contains('版本过低')) {
          throw const TimetableImportException(
            'WakeUp 已停用旧版口令直连接口。请在 WakeUp 中导出「.wakeup_schedule」文件后点击「导入文件」，或直接下拉同步教务课表。',
            code: 'import_wakeup_legacy_retired',
          );
        }
        if (message.isNotEmpty) {
          throw TimetableImportException(
            message,
            code: 'import_server_rejected',
          );
        }
      }
      throw const TimetableImportException(
        '解析口令失败，WakeUp 服务返回了无效数据',
        code: 'import_invalid_response',
      );
    } on TimetableImportException {
      rethrow;
    } on FormatException catch (error, stackTrace) {
      throw TimetableImportException(
        '解析口令失败，WakeUp 返回格式异常',
        code: 'import_invalid_response',
        cause: error,
        causeStackTrace: stackTrace,
      );
    } on DioException catch (error, stackTrace) {
      if (CancelToken.isCancel(error)) rethrow;
      final status = error.response?.statusCode;
      final raw = error.response?.data;
      if (raw is String && raw.trim().isNotEmpty) {
        try {
          final decoded = jsonDecode(raw);
          if (decoded is Map && decoded['message'] is String) {
            throw TimetableImportException(
              decoded['message'] as String,
              code: 'import_request_failed',
              cause: error,
              causeStackTrace: stackTrace,
            );
          }
        } catch (e) {
          if (e is TimetableImportException) rethrow;
        }
      }
      throw TimetableImportException(
        status == 404
            ? '未找到对应分享口令的课表，请确认口令已分享且未过期'
            : '无法连接 WakeUp 解析口令，请检查网络或稍后重试',
        code: 'import_request_failed',
        cause: error,
        causeStackTrace: stackTrace,
      );
    }
  }

  /// 释放本类创建的网络客户端。
  void close() {
    if (_ownsDio) {
      _dio.close(force: true);
      _directDio?.close(force: true);
    }
  }
}
