import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/auth/portal_session.dart';
import '../../core/auth/safe_message.dart';
import '../../core/auth/service_auth_spec.dart';
import '../../core/auth/session_executor.dart';
import '../../core/config/campus_config.dart';
import '../../core/logging/app_log.dart';
import '../../core/logging/diagnostic_error.dart';
import 'second_class_models.dart';

/// 安徽工程大学第二课堂（`2ndc`）原生 REST JSON 接口客户端。
///
/// 全部请求走统一门户 [AhpuSecondClassSpec] 会话执行器，免二次登录；
/// 不依赖 WebView。
class SecondClassApi {
  SecondClassApi._();
  static final _log = AppLog.logger('second_class.api');
  static const _spec = AhpuSecondClassSpec();

  /// 仅供单元测试注入替换统一鉴权执行器。
  @visibleForTesting
  static SessionExecutor? debugExecutor;

  static String get _baseUrl => 'http://${CampusHosts.secondClass}';

  /// 网页版原始单点入口地址（供顶栏「网页版」兜底长尾功能使用）。
  static Uri get webEntryUri => Uri.parse('$_baseUrl/login_ahpu.jsp');

  static SessionExecutor _executor(PortalSession? session) =>
      debugExecutor ?? (session ?? PortalSession.instance).executor;

  /// 拉取第二课堂个人画像、五育学分汇总与明细、本周热门活动与系统公告。
  static Future<SecondClassOverview> fetchOverview({PortalSession? session}) =>
      _log.operation(
        'overview.fetch',
        () async {
          // 首个请求先行建立/核验会话，避免冷启动并发触发重复登录。
          final detailRaw = await _send(
            path: '/userService/userDetail',
            method: 'POST',
            data: const {'orgInfo': '2'},
            userIdParam: 'userId',
            endpoint: 'second_class.user_detail',
            session: session,
          );
          final profile = detailRaw is Map
              ? SecondClassProfile.fromJson(
                  Map<String, dynamic>.from(detailRaw),
                )
              : const SecondClassProfile();

          final creditsRaw = await _send(
            path: '/wxController/getXf',
            method: 'GET',
            userIdParam: 'openid',
            endpoint: 'second_class.credits',
            session: session,
          );
          final creditItems = _parseCreditItems(creditsRaw);

          var qualityTotal = 0.0;
          try {
            final szRaw = await _send(
              path: '/wxController/getMySzxf',
              method: 'POST',
              userIdParam: 'userno',
              endpoint: 'second_class.quality_score',
              session: session,
            );
            if (szRaw is List) {
              for (final row in szRaw) {
                if (row is Map) {
                  final v = double.tryParse('${row['COUNT'] ?? row['count'] ?? ''}');
                  if (v != null && v.isFinite) qualityTotal += v;
                }
              }
            }
          } catch (error, stackTrace) {
            _log.warning(
              'quality_score.fallback',
              error: error,
              stackTrace: stackTrace,
            );
          }

          var weekActivities = const <SecondClassActivity>[];
          var weekActivityCount = 0;
          var weekEnrolCount = 0;
          try {
            final weekRaw = await _send(
              path: '/acinfoService/getWeekAcInfo',
              method: 'POST',
              userIdParam: 'userId',
              endpoint: 'second_class.week_activities',
              session: session,
            );
            if (weekRaw is Map) {
              weekActivityCount =
                  int.tryParse('${weekRaw['acnum'] ?? ''}') ?? 0;
              weekEnrolCount = int.tryParse('${weekRaw['bmnum'] ?? ''}') ?? 0;
              final list = weekRaw['aclist'];
              if (list is List) {
                weekActivities = [
                  for (final item in list)
                    if (item is Map)
                      SecondClassActivity.fromJson(
                        Map<String, dynamic>.from(item),
                      ),
                ];
              }
            }
          } catch (error, stackTrace) {
            _log.warning(
              'week_activities.fallback',
              error: error,
              stackTrace: stackTrace,
            );
          }

          var notices = const <SecondClassNotice>[];
          try {
            final msgRaw = await _send(
              path: '/wxController/messageList',
              method: 'GET',
              query: const {'page': '0', 'rows': '5', 'isxt': '1'},
              userIdParam: 'openId',
              endpoint: 'second_class.notices',
              session: session,
            );
            if (msgRaw is Map && msgRaw['rows'] is List) {
              notices = [
                for (final row in (msgRaw['rows'] as List))
                  if (row is Map)
                    SecondClassNotice.fromJson(Map<String, dynamic>.from(row)),
              ];
            }
          } catch (error, stackTrace) {
            _log.warning(
              'notices.fallback',
              error: error,
              stackTrace: stackTrace,
            );
          }

          return SecondClassOverview(
            profile: profile,
            credits: SecondClassCreditSummary.fromItems(
              creditItems,
              qualityScoreTotal: qualityTotal,
            ),
            weekActivities: weekActivities,
            notices: notices,
            weekActivityCount: weekActivityCount,
            weekEnrolCount: weekEnrolCount,
            fetchedAt: DateTime.now(),
          );
        },
        fields: const {'stage': 'second_class.overview'},
        successLevel: AppLogLevel.debug,
      );

  /// 触发服务端重新汇总成绩单学分（`/userService/countScore`）。
  static Future<void> triggerScoreRecount({PortalSession? session}) =>
      _log.operation(
        'credits.recount',
        () async {
          await _send(
            path: '/userService/countScore',
            method: 'GET',
            studentIdParam: 'xh',
            endpoint: 'second_class.count_score',
            session: session,
          );
        },
        fields: const {'stage': 'second_class.recount'},
        successLevel: AppLogLevel.debug,
      );

  /// 分页查询活动广场列表（`/wxController/ActivityForStu`）。
  ///
  /// 服务端 `pageIndex` 从 `0` 开始，`hdxs` 为每页条数（默认 `10`），
  /// `type` 为榜单编码（`0` 最新、`1` 热门、`2` 即将开始、`3` 推荐、`5` 关注）；
  /// 当查询「即将开始」（`type=2`）且未显式传入 `edt` 时，自动填入当前本地时间。
  static Future<List<SecondClassActivity>> fetchSquareActivities({
    int pageIndex = 0,
    String type = '0',
    String hdxs = '10',
    String? edt,
    PortalSession? session,
  }) => _log.operation(
    'activities.square',
    () async {
      final effectiveType = type.trim().isEmpty ? '0' : type.trim();
      final effectiveHdxs = hdxs.trim().isEmpty ? '10' : hdxs.trim();
      final effectiveEdt =
          edt ??
          (effectiveType == SecondClassChannel.upcoming.typeCode
              ? formatSecondClassEdt(DateTime.now())
              : '');
      final raw = await _send(
        path: '/wxController/ActivityForStu',
        method: 'GET',
        query: {
          'pageIndex': '$pageIndex',
          'type': effectiveType,
          'hdxs': effectiveHdxs,
          'edt': effectiveEdt,
        },
        userIdParam: 'userId',
        endpoint: 'second_class.square',
        session: session,
      );
      return _parseActivityList(raw);
    },
    fields: {
      'stage': 'second_class.square',
      'details': {'page_index': pageIndex, 'type': type},
    },
    successLevel: AppLogLevel.debug,
  );

  /// 获取活动广场官方课程内容分类（`/CylEnumService/getKcnr?flag=1`）。
  static Future<List<SecondClassTopic>> fetchSquareTopics({
    PortalSession? session,
  }) => _log.operation(
    'activities.topics',
    () async {
      final raw = await _send(
        path: '/CylEnumService/getKcnr',
        method: 'GET',
        query: const {'flag': '1'},
        endpoint: 'second_class.topics',
        session: session,
      );
      if (raw is! List) return const [];
      return [
        for (final item in raw)
          if (item is Map)
            SecondClassTopic.fromJson(Map<String, dynamic>.from(item)),
      ].where((t) => t.value.isNotEmpty && t.label.isNotEmpty).toList();
    },
    fields: const {'stage': 'second_class.topics'},
    successLevel: AppLogLevel.debug,
  );

  /// 按课程内容分类分页查询活动（`/kcrepoController/getHdByKcnr`）。
  static Future<List<SecondClassActivity>> fetchActivitiesByTopic(
    String kcnr, {
    int page = 1,
    int rows = 40,
    PortalSession? session,
  }) => _log.operation(
    'activities.by_topic',
    () async {
      final raw = await _send(
        path: '/kcrepoController/getHdByKcnr',
        method: 'GET',
        query: {'page': '$page', 'rows': '$rows', 'kcnr': kcnr},
        endpoint: 'second_class.topic_activities',
        session: session,
      );
      return _parseActivityList(raw);
    },
    fields: {
      'stage': 'second_class.by_topic',
      'details': {'page': page, 'kcnr': kcnr},
    },
    successLevel: AppLogLevel.debug,
  );

  /// 按名称搜索全校活动（`/acinfoService/searchAcByName`）。
  static Future<List<SecondClassActivity>> searchActivities(
    String keyword, {
    int page = 1,
    String category = '',
    PortalSession? session,
  }) => _log.operation(
    'activities.search',
    () async {
      final raw = await _send(
        path: '/acinfoService/searchAcByName',
        method: 'POST',
        data: {
          'lb': '1',
          'page': '$page',
          'mk': '',
          'submk': category,
          'name': keyword.trim(),
        },
        endpoint: 'second_class.search',
        session: session,
      );
      return _parseActivityList(raw);
    },
    fields: {
      'stage': 'second_class.search',
      'details': {'page': page},
    },
    successLevel: AppLogLevel.debug,
  );

  /// 查询我的活动列表（`/acinfoService/MyActivity`）。
  ///
  /// 服务端 `pageIndex` 从 `0` 开始，`isTeam` 为必填参数（`0` 个人活动，`1` 团队活动）。
  static Future<List<SecondClassActivity>> fetchMyActivities({
    int pageIndex = 0,
    bool isTeam = false,
    String status = '',
    PortalSession? session,
  }) => _log.operation(
    'activities.mine',
    () async {
      final raw = await _send(
        path: '/acinfoService/MyActivity',
        method: 'POST',
        data: {
          'pageIndex': '$pageIndex',
          'isTeam': isTeam ? '1' : '0',
          if (status.isNotEmpty) 'zt': status,
        },
        userIdParam: 'userId',
        endpoint: 'second_class.my_activities',
        session: session,
      );
      return _parseActivityList(raw);
    },
    fields: {
      'stage': 'second_class.mine',
      'details': {'page_index': pageIndex, 'is_team': isTeam},
    },
    successLevel: AppLogLevel.debug,
  );

  /// 查询单个活动完整详情（`/wxController/getActivity`）。
  static Future<SecondClassActivity> fetchActivityDetail(
    String acid, {
    SecondClassActivity? fallback,
    PortalSession? session,
  }) => _log.operation(
    'activity.detail',
    () async {
      final raw = await _send(
        path: '/wxController/getActivity',
        method: 'GET',
        query: {'acid': acid},
        userIdParam: 'openId',
        endpoint: 'second_class.activity_detail',
        session: session,
      );
      if (raw is Map) {
        final map = Map<String, dynamic>.from(raw);
        final inner = map['acinfo'] is Map
            ? Map<String, dynamic>.from(map['acinfo'] as Map)
            : map;
        final merged = <String, dynamic>{
          ...map,
          ...inner,
          if (fallback != null && '${inner['ACID'] ?? inner['acid'] ?? ''}'.isEmpty)
            'ACID': fallback.id,
        };
        return SecondClassActivity.fromJson(merged);
      }
      if (fallback != null) return fallback;
      throw const DiagnosticException(
        '未获取到该活动的详细信息',
        code: 'second_class_detail_empty',
        stage: 'second_class.decode',
      );
    },
    fields: const {'stage': 'second_class.detail'},
    successLevel: AppLogLevel.debug,
  );

  /// 原生报名参加活动（`/wxController/forEnrolAc`）；写入接口不自动重放。
  static Future<String> enrolActivity(
    String acid, {
    PortalSession? session,
  }) => _log.operation(
    'activity.enrol',
    () async {
      final result = await _sendEnvelope(
        path: '/wxController/forEnrolAc',
        method: 'POST',
        data: {'hdbh': acid, 'acid': acid},
        userIdParam: 'openid',
        endpoint: 'second_class.enrol',
        idempotent: false,
        session: session,
      );
      final dataText = '${result['data'] ?? ''}'.trim();
      final msgText = '${result['msg'] ?? ''}'.trim();
      if (dataText.contains('审核') || msgText.contains('审核')) {
        return '报名审核中';
      }
      if (dataText.contains('通过') || msgText.contains('通过')) {
        return '报名通过';
      }
      return dataText.isNotEmpty && dataText != 'null' ? dataText : '报名成功';
    },
    fields: const {'stage': 'second_class.enrol'},
  );

  /// 取消活动报名（`/wxController/cancelEnrol`）；写入接口不自动重放。
  static Future<String> cancelEnrol(
    String acid, {
    PortalSession? session,
  }) => _log.operation(
    'activity.cancel_enrol',
    () async {
      final result = await _sendEnvelope(
        path: '/wxController/cancelEnrol',
        method: 'POST',
        data: {'hdbh': acid},
        userIdParam: 'openid',
        endpoint: 'second_class.cancel_enrol',
        idempotent: false,
        session: session,
      );
      final dataText = '${result['data'] ?? ''}'.trim();
      return dataText.isNotEmpty && dataText != 'null' ? dataText : '已取消报名';
    },
    fields: const {'stage': 'second_class.cancel_enrol'},
  );

  /// 收藏 / 取消收藏活动（`/hdinfo/subcribeHd`）。
  static Future<void> toggleCollect(
    String acid, {
    PortalSession? session,
  }) => _log.operation(
    'activity.collect',
    () async {
      await _sendEnvelope(
        path: '/hdinfo/subcribeHd',
        method: 'POST',
        data: {'acid': acid, 'hdbh': acid},
        userIdParam: 'openid',
        endpoint: 'second_class.collect',
        idempotent: false,
        session: session,
      );
    },
    fields: const {'stage': 'second_class.collect'},
  );

  static Future<Object?> _send({
    required String path,
    required String method,
    Map<String, dynamic>? query,
    Map<String, dynamic>? data,
    String? userIdParam,
    String? studentIdParam,
    required String endpoint,
    bool idempotent = true,
    PortalSession? session,
  }) async {
    final envelope = await _sendEnvelope(
      path: path,
      method: method,
      query: query,
      data: data,
      userIdParam: userIdParam,
      studentIdParam: studentIdParam,
      endpoint: endpoint,
      idempotent: idempotent,
      session: session,
    );
    return envelope['data'];
  }

  static Future<Map<String, dynamic>> _sendEnvelope({
    required String path,
    required String method,
    Map<String, dynamic>? query,
    Map<String, dynamic>? data,
    String? userIdParam,
    String? studentIdParam,
    required String endpoint,
    bool idempotent = true,
    PortalSession? session,
  }) async {
    final response = await _executor(session).execute(
      _spec,
      () => RequestOptions(
        path: '$_baseUrl$path',
        method: method,
        queryParameters: query == null ? null : Map<String, dynamic>.from(query),
        data: data == null ? null : Map<String, dynamic>.from(data),
        contentType: Headers.formUrlEncodedContentType,
        responseType: ResponseType.plain,
        extra: {
          AhpuSecondClassSpec.userIdParamExtraKey: ?userIdParam,
          AhpuSecondClassSpec.studentIdParamExtraKey: ?studentIdParam,
        },
      ),
      idempotent: idempotent,
    );
    requireServiceSuccess(
      response,
      endpoint: endpoint,
      service: 'second_class',
    );
    final raw = response.data;
    final Object? decoded;
    try {
      decoded = raw is String ? jsonDecode(raw) : raw;
    } on FormatException catch (error, stackTrace) {
      Error.throwWithStackTrace(
        DiagnosticException(
          '第二课堂返回了无法解析的内容',
          code: 'second_class_json_invalid',
          stage: 'second_class.decode',
          cause: error,
          causeStackTrace: stackTrace,
          context: {
            'service': 'second_class',
            'endpoint': endpoint,
            'status_code': response.statusCode,
          },
        ),
        stackTrace,
      );
    }
    if (decoded is! Map) {
      throw DiagnosticException(
        '第二课堂返回了无法识别的内容',
        code: 'second_class_response_not_object',
        stage: 'second_class.decode',
        context: {
          'service': 'second_class',
          'endpoint': endpoint,
          'status_code': response.statusCode,
        },
      );
    }
    final map = Map<String, dynamic>.from(decoded);
    final code = '${map['code'] ?? ''}';
    if (code != '200') {
      throw DiagnosticException(
        prefixedServerMessage(
          '第二课堂操作失败：',
          map['msg'],
          fallback: '第二课堂服务暂不可用，请稍后重试',
        ),
        code: 'second_class_rejected',
        stage: 'second_class.response',
        context: {
          'service': 'second_class',
          'endpoint': endpoint,
          'response_code': code,
        },
      );
    }
    return map;
  }

  static List<SecondClassCreditItem> _parseCreditItems(Object? raw) {
    if (raw is! List) return const [];
    final items = <SecondClassCreditItem>[];
    for (final entry in raw) {
      if (entry is! Map) continue;
      final map = Map<String, dynamic>.from(entry);
      if (map['ekey'] == null &&
          map['submk'] == null &&
          map['category'] == null &&
          map['name'] == null) {
        continue;
      }
      items.add(SecondClassCreditItem.fromJson(map));
    }
    return items;
  }

  static List<SecondClassActivity> _parseActivityList(Object? raw) {
    final List<dynamic>? list;
    if (raw is List) {
      list = raw;
    } else if (raw is Map) {
      final candidate = raw['rows'] ?? raw['aclist'] ?? raw['list'] ?? raw['data'];
      list = candidate is List ? candidate : null;
    } else {
      list = null;
    }
    if (list == null) return const [];
    return [
      for (final item in list)
        if (item is Map)
          SecondClassActivity.fromJson(Map<String, dynamic>.from(item)),
    ];
  }
}
