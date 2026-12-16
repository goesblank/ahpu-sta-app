import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/app_directories.dart';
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

  /// 构造单条活动在官方网页端的 `/yb/#` 路由（匹配 `page_hd/detail/detail` 参数规范）。
  ///
  /// 官方详情页在 `onLoad(e)` 中读取 `JSON.parse(decodeURIComponent(e.info))`
  /// 解析 `acid` 与 `sqdw`，直接传 `?acid=...` 会触发脚本异常导致页面无信息。
  static String activityDetailHashRoute(SecondClassActivity activity) {
    if (activity.id.isEmpty) return '';
    final payload = jsonEncode(<String, String>{
      'acid': activity.id,
      if (activity.orgCode.isNotEmpty) 'sqdw': activity.orgCode,
    }).replaceAll('%', '%25');
    return '/page_hd/detail/detail?info=${Uri.encodeComponent(payload)}';
  }

  /// 构造单条审批在官方网页端的详情地址（用于需手写电子签名或特殊表单附件时兜底）。
  static Uri approvalWebUri(SecondClassApprovalItem item) {
    if (item.webPath.isEmpty) return webEntryUri;
    final query = Uri(
      queryParameters: {
        'id': item.relativeId,
        'type': '${item.apType}',
        'spzt': '${item.status.code}',
        'nodeid': item.nodeId,
        'zzbh': item.orgId,
      },
    ).query;
    return Uri.parse(
      '$_baseUrl/yb/#/page_sy/approveDetails${item.webPath}?$query',
    );
  }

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

          var pendingApprovalCount = 0;
          try {
            final pendingList = await fetchApprovals(
              pageIndex: 0,
              spzt: SecondClassApprovalStatus.pending.code,
              session: session,
            );
            pendingApprovalCount = pendingList.length;
          } catch (error, stackTrace) {
            _log.warning(
              'approvals.count_fallback',
              error: error,
              stackTrace: stackTrace,
            );
          }

          var serverWarnings = const <SecondClassServerWarning>[];
          try {
            serverWarnings = await fetchServerWarnings(session: session);
          } catch (error, stackTrace) {
            _log.warning(
              'warnings.fallback',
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
            pendingApprovalCount: pendingApprovalCount,
            serverWarnings: serverWarnings,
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
  /// `type` 为榜单编码（`0` 最新活动、`1` 最热活动、`2` 正在报名、`3` 可报名、`5` 我的关注）；
  /// 当查询「正在报名」（`type=2`）且未显式传入 `edt` 时，自动填入当前本地时间。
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
          (effectiveType == SecondClassChannel.enrolling.typeCode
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
  ///
  /// 服务端主体位于 `data.ac`（其中 `ACIDS` 为明文 ID，`ACID` 为加密串），
  /// 外层携带 `canEnroll`、`SUBSCRIBE`、`target`、`member` 与 `fqr`/`zdls`。
  static Future<SecondClassActivity> fetchActivityDetail(
    String acid, {
    SecondClassActivity? fallback,
    String? studentId,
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
        final inner = map['ac'] is Map
            ? Map<String, dynamic>.from(map['ac'] as Map)
            : map['acinfo'] is Map
            ? Map<String, dynamic>.from(map['acinfo'] as Map)
            : map;
        final merged = <String, dynamic>{...map, ...inner};
        // 确保明文活动 ID 不被 data.ac.ACID 的加密串覆盖。
        final plainId = '${inner['ACIDS'] ?? inner['acids'] ?? ''}'.trim();
        merged['ACIDS'] = plainId.isNotEmpty
            ? plainId
            : (fallback != null && fallback.id.isNotEmpty ? fallback.id : acid);

        // 根据 member 列表同步本人的报名审核状态（对齐官方详情页逻辑）。
        final xh = studentId?.trim() ?? '';
        final members = map['member'];
        if (xh.isNotEmpty && members is List) {
          for (final entry in members) {
            if (entry is! Map) continue;
            if ('${entry['XH'] ?? entry['xh'] ?? ''}'.trim() != xh) continue;
            final spztm = '${entry['SPZTM'] ?? entry['spztm'] ?? ''}'.trim();
            if (spztm == '0') {
              merged['enrolled'] = true;
              merged['enrolStatusText'] = '报名审核中';
            } else if (spztm == '1') {
              merged['enrolled'] = true;
              merged['enrolStatusText'] = '报名通过';
              merged['canEvaluate'] = true;
            } else if (spztm == '2') {
              merged['enrolled'] = false;
              merged['enrolStatusText'] = '报名被拒';
            }
            break;
          }
        }
        final parsed = SecondClassActivity.fromJson(merged);
        if (fallback == null) return parsed;
        return SecondClassActivity(
          id: parsed.id.isNotEmpty ? parsed.id : fallback.id,
          name: parsed.name != '未命名活动' ? parsed.name : fallback.name,
          category: parsed.category.isNotEmpty
              ? parsed.category
              : fallback.category,
          organizer: parsed.organizer.isNotEmpty
              ? parsed.organizer
              : fallback.organizer,
          location: parsed.location.isNotEmpty
              ? parsed.location
              : fallback.location,
          startTime: parsed.startTime.isNotEmpty
              ? parsed.startTime
              : fallback.startTime,
          endTime: parsed.endTime.isNotEmpty ? parsed.endTime : fallback.endTime,
          enrolStartTime: parsed.enrolStartTime.isNotEmpty
              ? parsed.enrolStartTime
              : fallback.enrolStartTime,
          enrolEndTime: parsed.enrolEndTime.isNotEmpty
              ? parsed.enrolEndTime
              : fallback.enrolEndTime,
          coverUrl: parsed.coverUrl.isNotEmpty
              ? parsed.coverUrl
              : fallback.coverUrl,
          creditsText: parsed.creditsText.isNotEmpty
              ? parsed.creditsText
              : fallback.creditsText,
          description: parsed.description.isNotEmpty
              ? parsed.description
              : fallback.description,
          contact: parsed.contact.isNotEmpty ? parsed.contact : fallback.contact,
          levelText: parsed.levelText.isNotEmpty
              ? parsed.levelText
              : fallback.levelText,
          audience: parsed.audience.isNotEmpty
              ? parsed.audience
              : fallback.audience,
          topicLabel: parsed.topicLabel.isNotEmpty
              ? parsed.topicLabel
              : fallback.topicLabel,
          canEnrollMessage: parsed.canEnrollMessage,
          signInMode: parsed.signInMode.isNotEmpty
              ? parsed.signInMode
              : fallback.signInMode,
          requiresMaterial: parsed.requiresMaterial,
          statusCode: parsed.statusCode ?? fallback.statusCode,
          enrolledCount: parsed.enrolledCount ?? fallback.enrolledCount,
          maxCount: parsed.maxCount ?? fallback.maxCount,
          enrolled: parsed.enrolled || fallback.enrolled,
          collected: parsed.collected,
          enrolStatusText: parsed.enrolStatusText.isNotEmpty
              ? parsed.enrolStatusText
              : fallback.enrolStatusText,
          needsApproval: parsed.needsApproval,
          creditTiers: parsed.creditTiers.isNotEmpty
              ? parsed.creditTiers
              : fallback.creditTiers,
          activityForm: parsed.activityForm.isNotEmpty
              ? parsed.activityForm
              : fallback.activityForm,
          courseTypeText: parsed.courseTypeText.isNotEmpty
              ? parsed.courseTypeText
              : fallback.courseTypeText,
          campus: parsed.campus.isNotEmpty ? parsed.campus : fallback.campus,
          contactPhone: parsed.contactPhone.isNotEmpty
              ? parsed.contactPhone
              : fallback.contactPhone,
          signInLimit: parsed.signInLimit ?? fallback.signInLimit,
          expectedOutcome: parsed.expectedOutcome.isNotEmpty
              ? parsed.expectedOutcome
              : fallback.expectedOutcome,
          requiredPoints: parsed.requiredPoints.isNotEmpty
              ? parsed.requiredPoints
              : fallback.requiredPoints,
          advisors: parsed.advisors.isNotEmpty
              ? parsed.advisors
              : fallback.advisors,
          initiators: parsed.initiators.isNotEmpty
              ? parsed.initiators
              : fallback.initiators,
          orgCode: parsed.orgCode.isNotEmpty ? parsed.orgCode : fallback.orgCode,
          activityFormCode:
              parsed.activityFormCode ?? fallback.activityFormCode,
          starRating: parsed.starRating > 0
              ? parsed.starRating
              : fallback.starRating,
          canEvaluate: parsed.canEvaluate || fallback.canEvaluate,
        );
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
  ///
  /// 官方前端契约：`POST {userno: userId, relativeID: acid}`。
  static Future<String> enrolActivity(
    String acid, {
    bool needsApproval = false,
    PortalSession? session,
  }) => _log.operation(
    'activity.enrol',
    () async {
      final result = await _sendEnvelope(
        path: '/wxController/forEnrolAc',
        method: 'POST',
        data: {'relativeID': acid},
        userIdParam: 'userno',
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
      if (dataText.isNotEmpty && dataText != 'null' && dataText != 'ok') {
        return dataText;
      }
      return needsApproval ? '报名审核中' : '报名通过';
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
  ///
  /// 官方前端契约：`POST {openid: userId, hdbh: acid, optype: 1/0}`。
  static Future<void> toggleCollect(
    String acid, {
    bool collect = true,
    PortalSession? session,
  }) => _log.operation(
    'activity.collect',
    () async {
      await _sendEnvelope(
        path: '/hdinfo/subcribeHd',
        method: 'POST',
        data: {'hdbh': acid, 'optype': collect ? '1' : '0'},
        userIdParam: 'openid',
        endpoint: 'second_class.collect',
        idempotent: false,
        session: session,
      );
    },
    fields: const {'stage': 'second_class.collect'},
  );

  // ────────────────────────── 官方预警接口 ──────────────────────────

  /// 查询服务端下发的第二课堂成绩预警列表（`GET /userService/getStuYjsh`）。
  static Future<List<SecondClassServerWarning>> fetchServerWarnings({
    PortalSession? session,
  }) => _log.operation(
    'warnings.fetch',
    () async {
      final raw = await _send(
        path: '/userService/getStuYjsh',
        method: 'GET',
        userIdParam: 'openId',
        endpoint: 'second_class.warnings',
        session: session,
      );
      if (raw is! List) return const [];
      return [
        for (final entry in raw)
          if (entry is Map)
            SecondClassServerWarning.fromJson(Map<String, dynamic>.from(entry)),
      ];
    },
    fields: const {'stage': 'second_class.warnings'},
    successLevel: AppLogLevel.debug,
  );

  // ────────────────────────── 二课审批接口 ──────────────────────────

  /// 分页查询二课审批列表（`GET /wxController/flow`）。
  ///
  /// `spzt`: `0` 待办、`1` 已通过、`2` 未通过；服务端每页最多返回 100 条。
  static Future<List<SecondClassApprovalItem>> fetchApprovals({
    int pageIndex = 0,
    int spzt = 0,
    PortalSession? session,
  }) => _log.operation(
    'approvals.list',
    () async {
      final raw = await _send(
        path: '/wxController/flow',
        method: 'GET',
        query: {'pageIndex': '$pageIndex', 'spzt': '$spzt'},
        userIdParam: 'openId',
        endpoint: 'second_class.approvals',
        session: session,
      );
      if (raw is! List) return const [];
      return [
        for (final entry in raw)
          if (entry is Map)
            SecondClassApprovalItem.fromJson(Map<String, dynamic>.from(entry)),
      ];
    },
    fields: {
      'stage': 'second_class.approvals',
      'details': {'page_index': pageIndex, 'spzt': spzt},
    },
    successLevel: AppLogLevel.debug,
  );

  /// 拉取单条审批的详情与流程进度（自动按 `apType` 聚合活动 / 自主申报 / 组织变动详情）。
  static Future<SecondClassApprovalDetail> fetchApprovalDetail(
    SecondClassApprovalItem item, {
    PortalSession? session,
  }) => _log.operation(
    'approvals.detail',
    () async {
      final summaryFields = <({String label, String value})>[];
      var description = '';
      final imageUrls = <String>[];
      var processNodes = const <SecondClassApprovalProcessNode>[];
      var memberChanges = const <SecondClassApprovalMemberChange>[];
      SecondClassActivity? activity;

      // 1. 通用审批流程历史
      if (item.relativeId.isNotEmpty) {
        try {
          final procRaw = await _send(
            path: '/wxController/processInfo',
            method: 'GET',
            query: {'type': '${item.apType}', 'rId': item.relativeId},
            endpoint: 'second_class.approval_process',
            session: session,
          );
          if (procRaw is List) {
            processNodes = [
              for (final entry in procRaw.reversed)
                if (entry is Map)
                  SecondClassApprovalProcessNode.fromJson(
                    Map<String, dynamic>.from(entry),
                  ),
            ];
          }
        } catch (error, stackTrace) {
          _log.warning(
            'approvals.process_fallback',
            error: error,
            stackTrace: stackTrace,
          );
        }
      }

      // 2. 按类型拉取业务详情
      if (item.relativeId.isNotEmpty &&
          (item.apType == 0 ||
              item.apType == 2 ||
              item.apType == 30 ||
              item.apType == 32)) {
        try {
          final act = await fetchActivityDetail(
            item.relativeId,
            session: session,
          );
          activity = act;
          if (act.category.isNotEmpty) {
            summaryFields.add((label: '活动模块', value: '${act.category}育'));
          }
          if (act.organizer.isNotEmpty) {
            summaryFields.add((label: '主办组织', value: act.organizer));
          }
          if (act.location.isNotEmpty) {
            summaryFields.add((label: '活动地点', value: act.location));
          }
          if (act.startTime.isNotEmpty || act.endTime.isNotEmpty) {
            summaryFields.add((
              label: '活动时间',
              value: [
                act.startTime,
                act.endTime,
              ].where((s) => s.isNotEmpty).join(' ~ '),
            ));
          }
          if (act.creditsText.isNotEmpty) {
            summaryFields.add((label: '拟定学时', value: act.creditsText));
          }
          if (act.audience.isNotEmpty) {
            summaryFields.add((label: '面向群体', value: act.audience));
          }
          if (act.description.isNotEmpty) {
            description = act.description;
          }
          if (act.coverUrl.isNotEmpty) {
            imageUrls.add(act.coverUrl);
          }
        } catch (error, stackTrace) {
          _log.warning(
            'approvals.activity_fallback',
            error: error,
            stackTrace: stackTrace,
          );
        }

        if (item.apType == 2) {
          try {
            final summaryRaw = await _send(
              path: '/acinfoService/getHdzjForSp',
              method: 'GET',
              query: {'hdbh': item.relativeId},
              endpoint: 'second_class.approval_summary',
              session: session,
            );
            if (summaryRaw is Map) {
              final content = '${summaryRaw['CONTENT'] ?? ''}'.trim();
              if (content.isNotEmpty) {
                description = description.isEmpty
                    ? content
                    : '$description\n\n活动总结：$content';
              }
              _appendMediaUrls(
                imageUrls,
                summaryRaw['hdtp'],
                '${summaryRaw['file_sev_domain'] ?? ''}',
              );
            }
          } catch (error, stackTrace) {
            _log.warning(
              'approvals.hdzj_fallback',
              error: error,
              stackTrace: stackTrace,
            );
          }
        }
      } else if (item.relativeId.isNotEmpty &&
          (item.apType == 4 || item.apType == 16)) {
        try {
          final xfsqRaw = await _send(
            path: '/wxController/getXfsq',
            method: 'GET',
            query: {'gcid': item.relativeId},
            endpoint: 'second_class.approval_xfsq',
            session: session,
          );
          if (xfsqRaw is Map) {
            final infoList = xfsqRaw['info'];
            if (infoList is List &&
                infoList.isNotEmpty &&
                infoList.first is Map) {
              final info = Map<String, dynamic>.from(infoList.first as Map);
              void addField(String label, List<String> keys) {
                for (final k in keys) {
                  final v = '${info[k] ?? ''}'.trim();
                  if (v.isNotEmpty && v != 'null') {
                    summaryFields.add((label: label, value: v));
                    return;
                  }
                }
              }

              addField('认定项', const ['SBJX', 'sbjx', 'HDMC', 'hdmc']);
              addField('发生时间', const ['HJSJ', 'hjsj']);
              addField('申报学时', const ['ALLXS', 'allxs', 'XS', 'xs']);
              addField('所属模块', const ['SUBMK', 'submk', 'MK', 'mk']);
              final intro = '${info['INTRO'] ?? info['intro'] ?? ''}'.trim();
              if (intro.isNotEmpty && intro != 'null') {
                description = intro;
              }
            }
            _appendMediaUrls(
              imageUrls,
              xfsqRaw['media'],
              '${xfsqRaw['file_sev_domain'] ?? ''}',
            );
          }
        } catch (error, stackTrace) {
          _log.warning(
            'approvals.xfsq_fallback',
            error: error,
            stackTrace: stackTrace,
          );
        }
      } else if (item.relativeId.isNotEmpty &&
          (item.apType == 1 ||
              item.apType == 3 ||
              item.apType == 7 ||
              item.apType == 8)) {
        try {
          final actRaw = await _send(
            path: '/wxController/actionDetail',
            method: 'GET',
            query: {'gcId': item.relativeId, 'type': '${item.apType}'},
            endpoint: 'second_class.approval_org_action',
            session: session,
          );
          if (actRaw is List) {
            memberChanges = [
              for (final entry in actRaw)
                if (entry is Map)
                  SecondClassApprovalMemberChange.fromJson(
                    Map<String, dynamic>.from(entry),
                  ),
            ];
          }
        } catch (error, stackTrace) {
          _log.warning(
            'approvals.org_action_fallback',
            error: error,
            stackTrace: stackTrace,
          );
        }
      }

      return SecondClassApprovalDetail(
        item: item,
        summaryFields: List.unmodifiable(summaryFields),
        description: description,
        imageUrls: List.unmodifiable(imageUrls),
        processNodes: List.unmodifiable(processNodes),
        memberChanges: List.unmodifiable(memberChanges),
        activity: activity,
      );
    },
    fields: {
      'stage': 'second_class.approval_detail',
      'details': {'ap_type': item.apType},
    },
    successLevel: AppLogLevel.debug,
  );

  /// 提交审批意见（`POST /wxController/flow`）；写入接口不自动重放。
  ///
  /// `status`: `1` 同意 / `2` 拒绝（拒绝时 `advice` 必填）。
  static Future<String> submitApproval({
    required String nodeId,
    required int status,
    required String advice,
    required int type,
    String? signature,
    PortalSession? session,
  }) => _log.operation(
    'approvals.submit',
    () async {
      final result = await _sendEnvelope(
        path: '/wxController/flow',
        method: 'POST',
        data: {
          'nodeId': nodeId,
          'status': '$status',
          'advice': advice.trim(),
          'type': '$type',
          if (signature != null && signature.isNotEmpty) 'qm': signature,
        },
        userIdParam: 'openId',
        endpoint: 'second_class.approval_submit',
        idempotent: false,
        session: session,
      );
      final msg = '${result['msg'] ?? ''}'.trim();
      return msg.isNotEmpty && msg != 'ok' ? msg : '提交成功';
    },
    fields: {
      'stage': 'second_class.approval_submit',
      'details': {'status': status, 'type': type},
    },
  );

  // ────────────────────────── 二课成绩单接口 ──────────────────────────

  /// 生成完整版官方二课成绩单 PDF 下载地址或发送至邮箱（`POST /userService/sendMail`）。
  ///
  /// `email` 为空时直接返回官方 PDF 下载链接；填写邮箱时服务端同时发送邮件并返回链接。
  static Future<String> requestOfficialTranscriptUrl({
    String email = '',
    PortalSession? session,
  }) => _log.operation(
    'transcript.official_url',
    () async {
      final raw = await _send(
        path: '/userService/sendMail',
        method: 'POST',
        data: {'email': email.trim()},
        userIdParam: 'userId',
        endpoint: 'second_class.transcript_official',
        idempotent: false,
        session: session,
      );
      return _resolveAbsoluteUrl('$raw');
    },
    fields: {
      'stage': 'second_class.transcript_official',
      'details': {'has_email': email.trim().isNotEmpty},
    },
  );

  /// 查询自选成绩单候选列表（`GET /wxController/getGrcjList`）。
  ///
  /// `isPosition`: `false` 竞赛获奖（`type=0`），`true` 任职经历（`type=1`）。
  static Future<List<SecondClassTranscriptRecord>>
  fetchOptionalTranscriptItems({
    required bool isPosition,
    PortalSession? session,
  }) => _log.operation(
    'transcript.optional_list',
    () async {
      final raw = await _send(
        path: '/wxController/getGrcjList',
        method: 'GET',
        query: {'type': isPosition ? '1' : '0'},
        userIdParam: 'openId',
        endpoint: 'second_class.transcript_optional_list',
        session: session,
      );
      if (raw is! List) return const [];
      return [
        for (final entry in raw)
          if (entry is Map)
            SecondClassTranscriptRecord.fromJson(
              Map<String, dynamic>.from(entry),
            ),
      ];
    },
    fields: {
      'stage': 'second_class.transcript_optional_list',
      'details': {'is_position': isPosition},
    },
    successLevel: AppLogLevel.debug,
  );

  /// 保存自选成绩单的竞赛/任职条目与展示顺序（`POST /wxController/zxcjd`，最多 5 条）。
  static Future<void> saveOptionalTranscriptSelection({
    required List<String> ids,
    required bool isPosition,
    PortalSession? session,
  }) => _log.operation(
    'transcript.optional_save',
    () async {
      final trimmed = ids.take(5).toList();
      final order = [for (var i = 0; i < trimmed.length; i++) '$i'];
      await _sendEnvelope(
        path: '/wxController/zxcjd',
        method: 'POST',
        data: {
          'cjids': trimmed.join(','),
          'type': isPosition ? '1' : '0',
          'pxs': order.join(','),
        },
        userIdParam: 'openId',
        endpoint: 'second_class.transcript_optional_save',
        idempotent: false,
        session: session,
      );
    },
    fields: {
      'stage': 'second_class.transcript_optional_save',
      'details': {'count': ids.length, 'is_position': isPosition},
    },
  );

  /// 生成自选版官方二课成绩单 PDF 下载地址（`POST /userService/generateOptionalReport`）。
  static Future<String> requestOptionalTranscriptUrl({
    PortalSession? session,
  }) => _log.operation(
    'transcript.optional_url',
    () async {
      final raw = await _send(
        path: '/userService/generateOptionalReport',
        method: 'POST',
        data: const {'arr': '1'},
        endpoint: 'second_class.transcript_optional_url',
        idempotent: false,
        session: session,
      );
      return _resolveAbsoluteUrl('$raw');
    },
    fields: const {'stage': 'second_class.transcript_optional_url'},
  );

  /// 经统一会话下载官方成绩单 PDF 文件到本地缓存目录，供系统分享、保存或外部应用打开。
  static Future<File> downloadTranscriptPdf(
    String url, {
    String fileName = 'ahpu-second-class-transcript.pdf',
    PortalSession? session,
  }) => _log.operation(
    'transcript.download_pdf',
    () async {
      final resolved = _resolveAbsoluteUrl(url);
      if (resolved.isEmpty) {
        throw const DiagnosticException(
          '服务端未返回有效的成绩单下载地址',
          code: 'second_class_transcript_url_empty',
          stage: 'second_class.transcript',
        );
      }
      final response = await _executor(session).execute(
        _spec,
        () => RequestOptions(
          path: resolved,
          method: 'GET',
          responseType: ResponseType.bytes,
        ),
        idempotent: true,
      );
      requireServiceSuccess(
        response,
        endpoint: 'second_class.transcript_download',
        service: 'second_class',
      );
      final bytes = response.data;
      if (bytes is! List<int> || bytes.isEmpty) {
        throw const DiagnosticException(
          '成绩单文件下载为空，请稍后重试',
          code: 'second_class_transcript_empty',
          stage: 'second_class.transcript',
        );
      }
      final tempDir = await AppDirectories.temporary();
      final outDir = Directory(
        '${tempDir.path}${Platform.pathSeparator}second_class_transcript',
      );
      await outDir.create(recursive: true);
      final safeName = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._\-]'), '_');
      final file = File('${outDir.path}${Platform.pathSeparator}$safeName');
      await file.writeAsBytes(bytes, flush: true);
      return file;
    },
    fields: const {'stage': 'second_class.transcript_download'},
  );

  // ────────────────── 课程记录、课程评价与系统通知详情接口 ──────────────────

  /// 分页查询活动报名记录（`POST /acinfoService/getActivityEnrol`）。
  static Future<List<SecondClassEnrolRecord>> fetchEnrolRecords({
    required String acid,
    int pageIndex = 0,
    int rows = 20,
    String keyword = '',
    PortalSession? session,
  }) => _log.operation(
    'activity.enrol_records',
    () async {
      final raw = await _send(
        path: '/acinfoService/getActivityEnrol',
        method: 'POST',
        data: {
          'hdbh': acid,
          'pageIndex': '$pageIndex',
          'rows': '$rows',
          'xmxh': keyword.trim(),
        },
        userIdParam: 'userId',
        endpoint: 'second_class.enrol_records',
        session: session,
      );
      if (raw is! List) return const [];
      return [
        for (final entry in raw)
          if (entry is Map)
            SecondClassEnrolRecord.fromJson(Map<String, dynamic>.from(entry)),
      ].where((r) => r.label.isNotEmpty).toList();
    },
    fields: {
      'stage': 'second_class.enrol_records',
      'details': {'page_index': pageIndex},
    },
    successLevel: AppLogLevel.debug,
  );

  /// 分页查询活动签到记录与本人签到次数（`POST /acinfoService/getPersonQdJl`）。
  static Future<SecondClassSignInPage> fetchSignInRecords({
    required String acid,
    String orgCode = '',
    int page = 1,
    PortalSession? session,
  }) => _log.operation(
    'activity.signin_records',
    () async {
      final raw = await _send(
        path: '/acinfoService/getPersonQdJl',
        method: 'POST',
        data: {'hdbh': acid, 'page': '$page', 'zzbh': orgCode},
        userIdParam: 'userId',
        endpoint: 'second_class.signin_records',
        session: session,
      );
      if (raw is! Map) return const SecondClassSignInPage();
      final map = Map<String, dynamic>.from(raw);
      final count = int.tryParse('${map['qdcs'] ?? ''}') ?? 0;
      final list = map['qddata'];
      final records = <SecondClassSignInRecord>[
        if (list is List)
          for (final entry in list)
            if (entry is Map)
              SecondClassSignInRecord.fromJson(
                Map<String, dynamic>.from(entry),
              ),
      ].where((r) => r.name.isNotEmpty || r.time.isNotEmpty).toList();
      return SecondClassSignInPage(mySignInCount: count, records: records);
    },
    fields: {
      'stage': 'second_class.signin_records',
      'details': {'page': page},
    },
    successLevel: AppLogLevel.debug,
  );

  /// 分页查询活动成绩公示（`POST /acinfoService/getAcCj`）。
  static Future<List<SecondClassGradeRecord>> fetchGradePublicity({
    required String acid,
    int pageIndex = 0,
    int rows = 20,
    String keyword = '',
    PortalSession? session,
  }) => _log.operation(
    'activity.grade_publicity',
    () async {
      final raw = await _send(
        path: '/acinfoService/getAcCj',
        method: 'POST',
        data: {
          'hdbh': acid,
          'pageIndex': '$pageIndex',
          'rows': '$rows',
          'xmxh': keyword.trim(),
        },
        userIdParam: 'userId',
        endpoint: 'second_class.grade_publicity',
        session: session,
      );
      if (raw is! List) return const [];
      return [
        for (final entry in raw)
          if (entry is Map)
            SecondClassGradeRecord.fromJson(Map<String, dynamic>.from(entry)),
      ].where((r) => r.name.isNotEmpty || r.award.isNotEmpty).toList();
    },
    fields: {
      'stage': 'second_class.grade_publicity',
      'details': {'page_index': pageIndex},
    },
    successLevel: AppLogLevel.debug,
  );

  /// 查询活动评价列表（`POST /wxController/getAEvaluate`：`mineOnly=true` 传 `type=3`，否则 `type=2`）。
  static Future<List<SecondClassEvaluationItem>> fetchEvaluations({
    required String acid,
    required bool mineOnly,
    PortalSession? session,
  }) => _log.operation(
    'activity.evaluations',
    () async {
      final raw = await _send(
        path: '/wxController/getAEvaluate',
        method: 'POST',
        data: {'acid': acid, 'type': mineOnly ? '3' : '2'},
        userIdParam: 'openid',
        endpoint: 'second_class.evaluations',
        session: session,
      );
      if (raw is! List) return const [];
      return [
        for (final entry in raw)
          if (entry is Map)
            SecondClassEvaluationItem.fromJson(
              Map<String, dynamic>.from(entry),
            ),
      ].where((e) => e.content.isNotEmpty).toList();
    },
    fields: {
      'stage': 'second_class.evaluations',
      'details': {'mine_only': mineOnly},
    },
    successLevel: AppLogLevel.debug,
  );

  /// 拉取提交课程评价所需的评价标签（`getPjBq`）与课程标签（`getKcBq`）。
  static Future<
    ({List<SecondClassEvalTag> evalTags, List<SecondClassEvalTag> courseTags})
  >
  fetchEvaluationTags({required String acid, PortalSession? session}) =>
      _log.operation(
        'activity.eval_tags',
        () async {
          List<SecondClassEvalTag> parseTags(Object? raw) {
            if (raw is! List) return const [];
            return [
              for (final entry in raw)
                if (entry is Map)
                  SecondClassEvalTag.fromJson(Map<String, dynamic>.from(entry)),
            ].where((t) => t.key.isNotEmpty && t.label.isNotEmpty).toList();
          }

          var evalTags = const <SecondClassEvalTag>[];
          try {
            final rawPj = await _send(
              path: '/acinfoService/getPjBq',
              method: 'POST',
              data: const <String, dynamic>{},
              userIdParam: 'userId',
              endpoint: 'second_class.eval_tags',
              session: session,
            );
            evalTags = parseTags(rawPj);
          } catch (error, stackTrace) {
            _log.warning(
              'eval_tags.pj_fallback',
              error: error,
              stackTrace: stackTrace,
            );
          }

          var courseTags = const <SecondClassEvalTag>[];
          try {
            final rawKc = await _send(
              path: '/acinfoService/getKcBq',
              method: 'POST',
              data: {'hdbh': acid},
              endpoint: 'second_class.course_tags',
              session: session,
            );
            courseTags = parseTags(rawKc);
          } catch (error, stackTrace) {
            _log.warning(
              'eval_tags.kc_fallback',
              error: error,
              stackTrace: stackTrace,
            );
          }

          return (evalTags: evalTags, courseTags: courseTags);
        },
        fields: const {'stage': 'second_class.eval_tags'},
        successLevel: AppLogLevel.debug,
      );

  /// 提交课程评价（`POST /wxController/submitEvaluate`）；写入操作不自动重放。
  static Future<String> submitEvaluation({
    required String acid,
    required int star,
    required String content,
    required List<String> evalTagKeys,
    List<String> courseTagKeys = const [],
    PortalSession? session,
  }) => _log.operation(
    'activity.submit_evaluation',
    () async {
      final envelope = await _sendEnvelope(
        path: '/wxController/submitEvaluate',
        method: 'POST',
        data: {
          'evaluate': content.trim(),
          'star': '$star',
          'acid': acid,
          'bq': courseTagKeys.join(','),
          'pjbq': evalTagKeys.join(','),
        },
        userIdParam: 'openid',
        endpoint: 'second_class.submit_evaluation',
        idempotent: false,
        session: session,
      );
      final msg = '${envelope['msg'] ?? ''}'.trim();
      return msg.isNotEmpty && msg != 'null' ? msg : '评价提交成功';
    },
    fields: {
      'stage': 'second_class.submit_evaluation',
      'details': {'star': star},
    },
  );

  /// 分页查询系统通知列表（`GET /wxController/messageList`）。
  static Future<List<SecondClassNotice>> fetchNotices({
    int page = 0,
    int rows = 20,
    PortalSession? session,
  }) => _log.operation(
    'notices.list',
    () async {
      final raw = await _send(
        path: '/wxController/messageList',
        method: 'GET',
        query: {'page': '$page', 'rows': '$rows', 'isxt': '1'},
        userIdParam: 'openId',
        endpoint: 'second_class.notices_list',
        session: session,
      );
      if (raw is! Map || raw['rows'] is! List) return const [];
      return [
        for (final row in (raw['rows'] as List))
          if (row is Map)
            SecondClassNotice.fromJson(Map<String, dynamic>.from(row)),
      ];
    },
    fields: {
      'stage': 'second_class.notices_list',
      'details': {'page': page},
    },
    successLevel: AppLogLevel.debug,
  );

  /// 查询单条系统通知正文详情（`GET /wxController/getMessageById`）。
  static Future<SecondClassNoticeDetail> fetchNoticeDetail(
    String noticeId, {
    SecondClassNotice? fallback,
    PortalSession? session,
  }) => _log.operation(
    'notices.detail',
    () async {
      final raw = await _send(
        path: '/wxController/getMessageById',
        method: 'GET',
        query: {'id': noticeId},
        endpoint: 'second_class.notice_detail',
        session: session,
      );
      if (raw is Map) {
        final detail = SecondClassNoticeDetail.fromJson(
          Map<String, dynamic>.from(raw),
          fallbackId: noticeId,
        );
        return SecondClassNoticeDetail(
          id: detail.id.isNotEmpty ? detail.id : (fallback?.id ?? noticeId),
          title: detail.title.isNotEmpty
              ? detail.title
              : (fallback?.title ?? '系统通知'),
          publisher: detail.publisher.isNotEmpty
              ? detail.publisher
              : (fallback?.publisher ?? ''),
          publishedAt: detail.publishedAt.isNotEmpty
              ? detail.publishedAt
              : (fallback?.publishedAt ?? ''),
          htmlContent: detail.htmlContent,
        );
      }
      throw const DiagnosticException(
        '未获取到该系统通知的正文内容',
        code: 'second_class_notice_empty',
        stage: 'second_class.notice_detail',
      );
    },
    fields: const {'stage': 'second_class.notice_detail'},
    successLevel: AppLogLevel.debug,
  );

  /// 将第二课堂相对资源路径补全为可访问的绝对地址（供通知内联图片渲染）。
  static String resolveMediaUrl(String raw) => _resolveAbsoluteUrl(raw);

  static String _resolveAbsoluteUrl(String raw) {
    final text = raw.trim();
    if (text.isEmpty || text == 'null') return '';
    if (text.startsWith('http://') || text.startsWith('https://')) return text;
    if (text.startsWith('/')) return '$_baseUrl$text';
    return '$_baseUrl/$text';
  }

  static void _appendMediaUrls(
    List<String> out,
    Object? mediaRaw,
    String domainPrefix,
  ) {
    final text = '${mediaRaw ?? ''}'.trim();
    if (text.isEmpty || text == 'null') return;
    final prefix = domainPrefix.trim() == 'null' ? '' : domainPrefix.trim();
    for (final part in text.split(',')) {
      final p = part.trim();
      if (p.isEmpty || p == 'null') continue;
      final full = p.startsWith('http://') || p.startsWith('https://')
          ? p
          : '$prefix$p';
      if (full.startsWith('http://') || full.startsWith('https://')) {
        if (!out.contains(full)) out.add(full);
      }
    }
  }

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
