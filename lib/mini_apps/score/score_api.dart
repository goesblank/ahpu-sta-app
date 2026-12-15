import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/auth/portal_session.dart';
import '../../core/auth/service_auth_spec.dart';
import '../../core/auth/session_executor.dart';
import '../../core/config/campus_config.dart';
import '../../core/html_table.dart';
import '../../core/logging/diagnostic_error.dart';
import 'score_models.dart';

/// 安徽工程大学教务系统（树维 EAMS）成绩查询接口。
///
/// 使用 `GET /ahpu/teach/grade/course/person!historyCourseGrade.action?projectType=MAJOR`
/// 拉取全部学期成绩表格并映射为 [ScoreReport]。
class ScoreApi {
  ScoreApi._();

  static final _base = 'http://${CampusHosts.jwxt}';
  static const _entryPath = '/ahpu/teach/grade/course/person.action';
  static const _historyPath =
      '/ahpu/teach/grade/course/person!historyCourseGrade.action?projectType=MAJOR';

  static const _spec = AhpuJwxtSpec(
    moduleId: 'score',
    entryPath: _entryPath,
    refererPath: _entryPath,
  );

  /// 测试时替换统一鉴权执行器。
  @visibleForTesting
  static SessionExecutor? debugExecutor;

  /// 测试时覆盖教务防抖退避延迟（默认 1500ms）。
  @visibleForTesting
  static Duration rateLimitRetryDelay = const Duration(milliseconds: 1500);

  /// 判断是否为树维 EAMS 服务端防抖提示页（如「请不要过快点击」）。
  @visibleForTesting
  static bool isEamsRateLimitedHtml(String html) =>
      (html.contains('请不要过快点击') || html.contains('操作过于频繁')) &&
      !html.contains('课程名称');

  /// 查询全部有效课程成绩；若与学业概览并发触发教务防抖提示，自动退避重试。
  static Future<ScoreReport> fetch() async {
    final executor = debugExecutor ?? PortalSession.instance.executor;
    String html = '';
    for (var attempt = 0; attempt < 3; attempt++) {
      final response = await executor.execute(
        _spec,
        () => RequestOptions(
          path: '$_base$_historyPath',
          method: 'GET',
          responseType: ResponseType.plain,
          headers: {
            'Accept':
                'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
            'X-Requested-With': 'XMLHttpRequest',
          },
        ),
        idempotent: true,
      );
      requireServiceSuccess(
        response,
        endpoint: 'score.history',
        service: 'jwxt',
      );
      html = '${response.data ?? ''}';
      if (!isEamsRateLimitedHtml(html) || attempt == 2) break;
      await Future<void>.delayed(rateLimitRetryDelay);
    }
    if (isEamsRateLimitedHtml(html)) {
      throw const DiagnosticException(
        '教务系统请求过于频繁，请稍后重试',
        code: 'eams_rate_limited',
        stage: 'response.validate',
        context: {'endpoint': 'score.history', 'service': 'jwxt'},
      );
    }
    return parseEamsHistoryGradesHtml(html);
  }

  /// 安工程树维教务不提供独立体测成绩批次接口，默认返回空列表以保持成绩页兼容。
  static Future<List<FitnessScoreBatch>> fetchFitnessScores() async =>
      const <FitnessScoreBatch>[];

  /// 解析树维 EAMS `person!historyCourseGrade.action`（及 `person!search.action`）HTML 成绩表。
  @visibleForTesting
  static ScoreReport parseEamsHistoryGradesHtml(
    String html, {
    DateTime? fetchedAt,
  }) {
    final tables = parseAllHtmlTables(html);
    HtmlTableData? gradeTable;
    for (final table in tables) {
      if (table.headers.any((h) => h.contains('课程名称')) &&
          table.headers.any((h) => h.contains('学分'))) {
        gradeTable = table;
      }
    }
    if (gradeTable == null) {
      throw const DiagnosticException(
        '教务成绩页面未返回课程成绩表格',
        code: 'response_table_missing',
        stage: 'response.validate',
        context: {'endpoint': 'score.history', 'service': 'jwxt'},
      );
    }

    final records = <ScoreRecord>[];
    for (final row in gradeTable.toMaps()) {
      final courseName = (row['课程名称'] ?? '').trim();
      if (courseName.isEmpty) continue;
      final termRaw = (row['学年学期'] ?? '').trim();
      final term = normalizeEamsTerm(termRaw);
      final courseCode = _firstNonEmpty([row['课程代码'], row['课程序号']]);
      final finalGrade = _firstNonEmpty([row['最终'], row['总评成绩'], row['期末成绩']]);
      final credit = (row['学分'] ?? '').trim();
      final gradePoint = (row['绩点'] ?? '').trim();
      final usualScore = (row['平时成绩'] ?? '').trim();
      final examFinalScore = (row['期末成绩'] ?? '').trim();
      final examType = (row['课程类别'] ?? '').trim();

      records.add(
        ScoreRecord(
          term: term,
          courseName: courseName,
          courseCode: courseCode,
          score: finalGrade,
          credit: credit,
          gradePoint: gradePoint,
          passStatus: '',
          examType: examType,
          usualScore: usualScore,
          finalScore: examFinalScore,
          retakeType: '',
        ),
      );
    }

    return ScoreReport(
      records: records,
      fetchedAt: fetchedAt ?? DateTime.now(),
    );
  }

  /// 将树维学期文本（如 `"2025-2026 1"`）规范化为 `"2025-2026-1"`。
  @visibleForTesting
  static String normalizeEamsTerm(String raw) {
    final trimmed = raw.trim();
    final match = RegExp(r'^(\d{4}-\d{4})\s+(\d+)$').firstMatch(trimmed);
    if (match != null) {
      return '${match.group(1)}-${match.group(2)}';
    }
    return trimmed;
  }

  static String _firstNonEmpty(List<String?> candidates) {
    for (final item in candidates) {
      final value = item?.trim() ?? '';
      if (value.isNotEmpty) return value;
    }
    return '';
  }
}
