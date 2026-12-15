import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/auth/portal_session.dart';
import '../../core/auth/service_auth_spec.dart';
import '../../core/auth/session_executor.dart';
import '../../core/config/campus_config.dart';
import '../../core/html_table.dart';
import '../../core/logging/app_log.dart';
import '../../core/logging/diagnostic_error.dart';
import 'academic_models.dart';

/// 安徽工程大学学业完成情况接口（树维 EAMS）。
///
/// 主接口 `GET /ahpu/myPlanCompl.action` 提供培养计划要求/实修学分与官方总 GPA；
/// 补充接口 `GET /ahpu/teach/grade/course/person!historyCourseGrade.action?projectType=MAJOR`
/// 提供官方各学期绩点汇总表（学年度/学期/门数/总学分/平均绩点 + 在校汇总）与全部课程明细，
/// 用于生成可切换查看的各学期绩点、加权平均分、算术平均分与通过率。
class AcademicApi {
  AcademicApi._();

  static final _log = AppLog.logger('academic.api');
  static final _base = 'http://${CampusHosts.jwxt}';
  static const _planComplPath = '/ahpu/myPlanCompl.action';
  static const _gradeEntryPath = '/ahpu/teach/grade/course/person.action';
  static const _gradeHistoryPath =
      '/ahpu/teach/grade/course/person!historyCourseGrade.action?projectType=MAJOR';

  static const _spec = AhpuJwxtSpec(
    moduleId: 'academic',
    refererPath: '/ahpu/homeExt!newMain.action',
  );

  static const _gradeSpec = AhpuJwxtSpec(
    moduleId: 'academic',
    entryPath: _gradeEntryPath,
    refererPath: _gradeEntryPath,
  );

  /// 测试时替换统一鉴权执行器。
  @visibleForTesting
  static SessionExecutor? debugExecutor;

  /// 测试时覆盖教务防抖退避延迟（默认 1500ms）。
  @visibleForTesting
  static Duration rateLimitRetryDelay = const Duration(milliseconds: 1500);

  static bool _isRateLimitedHtml(String html) =>
      (html.contains('请不要过快点击') || html.contains('操作过于频繁')) &&
      !html.contains('课程名称');

  static Future<AcademicSummary> fetchSummary() async {
    final executor = debugExecutor ?? PortalSession.instance.executor;
    final response = await executor.execute(
      _spec,
      () => RequestOptions(
        path: '$_base$_planComplPath',
        method: 'GET',
        responseType: ResponseType.plain,
        headers: {
          'Accept':
              'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        },
      ),
      idempotent: true,
    );
    requireServiceSuccess(
      response,
      endpoint: 'academic.summary',
      service: 'jwxt',
    );
    final planSummary = parseEamsPlanCompletionHtml('${response.data ?? ''}');

    // 主数据已建立有效教务会话，顺带拉取历年成绩汇总表补齐各学期绩点与均分；
    // 若与成绩查询并发命中树维防抖（「请不要过快点击」），退避重试后再平滑降级。
    try {
      String gradeHtml = '';
      for (var attempt = 0; attempt < 3; attempt++) {
        final gradeResponse = await executor.execute(
          _gradeSpec,
          () => RequestOptions(
            path: '$_base$_gradeHistoryPath',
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
          gradeResponse,
          endpoint: 'academic.grade_history',
          service: 'jwxt',
        );
        gradeHtml = '${gradeResponse.data ?? ''}';
        if (!_isRateLimitedHtml(gradeHtml) || attempt == 2) break;
        await Future<void>.delayed(rateLimitRetryDelay);
      }
      if (_isRateLimitedHtml(gradeHtml)) {
        return planSummary;
      }
      return mergeGradeHistoryHtml(planSummary, gradeHtml);
    } catch (error, stackTrace) {
      _log.warning(
        'grade_history.degraded',
        error: error,
        stackTrace: stackTrace,
      );
      return planSummary;
    }
  }

  /// 解析树维 EAMS `/ahpu/myPlanCompl.action` HTML 页面为 [AcademicSummary]。
  @visibleForTesting
  static AcademicSummary parseEamsPlanCompletionHtml(
    String html, {
    DateTime? fetchedAt,
  }) {
    final info = parseHtmlInfoTable(html);
    final studentId = (info['学号'] ?? '').trim();
    final creditsPair = _firstValueByKeyPrefix(info, '要求学分/实修学分');
    final gpa = _firstValueByKeyPrefix(info, '平均学分绩点');

    if (studentId.isEmpty && creditsPair.isEmpty && gpa.isEmpty) {
      throw const DiagnosticException(
        '学业完成情况页缺少汇总字段',
        code: 'response_schema_mismatch',
        stage: 'response.validate',
        context: {'endpoint': 'academic.summary', 'service': 'jwxt'},
      );
    }

    var requiredCredits = '';
    var earnedCredits = '';
    final creditMatch = RegExp(
      r'([0-9]+(?:\.[0-9]+)?)\s*/\s*([0-9]+(?:\.[0-9]+)?)',
    ).firstMatch(creditsPair);
    if (creditMatch != null) {
      requiredCredits = creditMatch.group(1)!;
      earnedCredits = creditMatch.group(2)!;
    }

    // 从明细表（formTable）推算已完成课程的通过率与算术/加权平均分。
    // 树维实机页面中明细表首行表头使用 <td> 而非 <th>，这里同时兼容两种写法。
    var completedCount = 0;
    var passedCount = 0;
    var failedCount = 0;
    var scoreSum = 0.0;
    var numericScoreCount = 0;
    var weightedSum = 0.0;
    var weightedCredits = 0.0;

    for (final rows in _extractAllTableRows(html)) {
      if (rows.length < 2) continue;
      final headers = rows.first;
      final idxCol = headers.indexWhere((h) => h.contains('序号'));
      final nameCol = headers.indexWhere((h) => h.contains('课程名称'));
      final scoreCol = headers.indexWhere((h) => h == '成绩' || h.contains('成绩'));
      if (idxCol < 0 || nameCol < 0 || scoreCol < 0) continue;
      final passCol = headers.indexWhere((h) => h.contains('是否通过'));
      final earnedCreditCol = headers.indexWhere((h) => h.contains('实修学分'));
      final reqCreditCol = headers.indexWhere((h) => h.contains('要求学分'));
      final remarkCol = headers.indexWhere((h) => h.contains('备注'));

      for (var i = 1; i < rows.length; i++) {
        final cells = rows[i];
        if (idxCol >= cells.length || scoreCol >= cells.length) continue;
        final indexText = cells[idxCol].trim();
        if (!RegExp(r'^\d+$').hasMatch(indexText)) continue;
        final remark = remarkCol >= 0 && remarkCol < cells.length
            ? cells[remarkCol].trim()
            : '';
        final scoreText = cells[scoreCol].trim();
        if (remark.contains('在读') || scoreText.isEmpty || scoreText == '--') {
          continue;
        }
        final passText = passCol >= 0 && passCol < cells.length
            ? cells[passCol].trim()
            : '';
        final numeric = _parseScoreNumber(scoreText);
        completedCount++;
        final passed = _isCoursePassed(
          passText: passText,
          numericScore: numeric,
        );
        if (passed) {
          passedCount++;
        } else {
          failedCount++;
        }
        if (numeric != null) {
          scoreSum += numeric;
          numericScoreCount++;
          final rawCredit = earnedCreditCol >= 0 && earnedCreditCol < cells.length
              ? cells[earnedCreditCol].trim()
              : (reqCreditCol >= 0 && reqCreditCol < cells.length
                    ? cells[reqCreditCol].trim()
                    : '');
          final credit = double.tryParse(rawCredit) ?? 0;
          if (credit > 0) {
            weightedSum += numeric * credit;
            weightedCredits += credit;
          }
        }
      }
    }

    final passRate = completedCount > 0
        ? (passedCount / completedCount).toStringAsFixed(4)
        : '';
    final avgScore = numericScoreCount > 0
        ? (scoreSum / numericScoreCount).toStringAsFixed(2)
        : '';
    final weightedAvg = weightedCredits > 0
        ? (weightedSum / weightedCredits).toStringAsFixed(2)
        : '';

    return AcademicSummary(
      studentId: studentId,
      requiredCredits: requiredCredits,
      earnedCredits: earnedCredits,
      averageGradePoint: gpa,
      gpa: gpa,
      averageScore: avgScore,
      weightedAverageScore: weightedAvg,
      classRank: '',
      majorRank: '',
      passRate: passRate,
      creditProgress: '',
      fetchedAt: fetchedAt ?? DateTime.now(),
      totalCourseCount: completedCount > 0 ? '$completedCount' : '',
      passedCount: completedCount > 0 ? passedCount : null,
      failedCount: completedCount > 0 ? failedCount : null,
    );
  }

  /// 解析树维 EAMS `person!historyCourseGrade.action` 中的官方分学期绩点汇总表与课程明细，
  /// 合并进 [planSummary]，保留培养方案的应修/实修学分进度。
  @visibleForTesting
  static AcademicSummary mergeGradeHistoryHtml(
    AcademicSummary planSummary,
    String gradeHistoryHtml,
  ) {
    final allTables = _extractAllTableRows(gradeHistoryHtml);
    if (allTables.isEmpty) return planSummary;

    final officialByTerm = <String, _OfficialTermRow>{};
    var overallCourseCount = '';
    var overallGradedCredits = '';
    var overallGpa = '';

    // 1) 官方分学期绩点表：列头通常为 [学年度, 学期, 门数, 总学分, 平均绩点]
    // 底行「在校汇总」在树维中常以 <th> 渲染（4 列：在校汇总 / 总门数 / 总学分 / 平均绩点）。
    for (final rows in allTables) {
      if (rows.length < 2) continue;
      final headers = rows.first;
      final yearCol = headers.indexWhere((h) => h.contains('学年度'));
      final semCol = headers.indexWhere((h) => h == '学期' || h.endsWith('学期'));
      final gpaCol = headers.indexWhere((h) => h.contains('平均绩点'));
      if (yearCol < 0 || semCol < 0 || gpaCol < 0) continue;
      final countCol = headers.indexWhere((h) => h.contains('门数'));
      final creditCol = headers.indexWhere((h) => h.contains('学分'));

      for (var i = 1; i < rows.length; i++) {
        final cells = rows[i];
        if (cells.isEmpty) continue;
        final first = cells.first.trim();
        if (first.contains('在校汇总') || first.contains('总计') || first == '合计') {
          if (cells.length >= 4) {
            overallCourseCount = cells[1].trim();
            overallGradedCredits = cells[2].trim();
            overallGpa = cells[3].trim();
          }
          continue;
        }
        if (first.contains('统计时间')) continue;
        if (yearCol >= cells.length ||
            semCol >= cells.length ||
            gpaCol >= cells.length) {
          continue;
        }
        final year = cells[yearCol].trim();
        final sem = cells[semCol].trim();
        if (!RegExp(r'^\d{4}-\d{4}$').hasMatch(year) || sem.isEmpty) continue;
        final term = '$year-$sem';
        officialByTerm[term] = _OfficialTermRow(
          term: term,
          courseCount: countCol >= 0 && countCol < cells.length
              ? int.tryParse(cells[countCol].trim()) ?? 0
              : 0,
          credits: creditCol >= 0 && creditCol < cells.length
              ? cells[creditCol].trim()
              : '',
          gpa: cells[gpaCol].trim(),
        );
      }
    }

    // 2) 全部课程成绩明细表：按学期与总体聚合均分、加权均分、通过率与门数。
    final courseStatsByTerm = <String, _CourseStatsAccumulator>{};
    final totalStats = _CourseStatsAccumulator();
    for (final rows in allTables) {
      if (rows.length < 2) continue;
      final headers = rows.first;
      final termCol = headers.indexWhere((h) => h.contains('学年学期'));
      final nameCol = headers.indexWhere((h) => h.contains('课程名称'));
      final creditCol = headers.indexWhere((h) => h == '学分' || h.contains('学分'));
      if (termCol < 0 || nameCol < 0 || creditCol < 0) continue;
      final finalCol = _firstColumnIndex(headers, const [
        '最终',
        '总评成绩',
        '期末成绩',
      ]);
      final gpCol = headers.indexWhere((h) => h == '绩点' || h.endsWith('绩点'));

      for (var i = 1; i < rows.length; i++) {
        final cells = rows[i];
        if (nameCol >= cells.length || cells[nameCol].trim().isEmpty) continue;
        final rawTerm = termCol < cells.length ? cells[termCol].trim() : '';
        final term = _normalizeEamsTerm(rawTerm);
        final credit = creditCol < cells.length
            ? double.tryParse(cells[creditCol].trim())
            : null;
        final scoreText = finalCol >= 0 && finalCol < cells.length
            ? cells[finalCol].trim()
            : '';
        final gp = gpCol >= 0 && gpCol < cells.length
            ? double.tryParse(cells[gpCol].trim())
            : null;
        final numericScore = _parseScoreNumber(scoreText);
        final passed = _isCoursePassed(
          passText: scoreText,
          numericScore: numericScore,
          gradePoint: gp,
        );

        totalStats.add(
          numericScore: numericScore,
          credit: credit,
          gradePoint: gp,
          passed: passed,
        );
        if (term.isNotEmpty) {
          courseStatsByTerm
              .putIfAbsent(term, _CourseStatsAccumulator.new)
              .add(
                numericScore: numericScore,
                credit: credit,
                gradePoint: gp,
                passed: passed,
              );
        }
      }
    }

    // 合并所有已知学期（以官方表为准，缺失时回退课程明细计算）
    final allTerms = <String>{
      ...officialByTerm.keys,
      ...courseStatsByTerm.keys,
    }.toList()..sort(compareAcademicTermsDesc);

    final termGpas = <AcademicTermGpa>[];
    for (final term in allTerms) {
      final official = officialByTerm[term];
      final stats = courseStatsByTerm[term];
      final gpa = (official != null && official.gpa.isNotEmpty)
          ? official.gpa
          : (stats?.computedGpa ?? '');
      final credits = (official != null && official.credits.isNotEmpty)
          ? official.credits
          : (stats != null && stats.totalCredits > 0
                ? formatAcademicDecimal(stats.totalCredits)
                : '');
      final courseCount = (official != null && official.courseCount > 0)
          ? official.courseCount
          : (stats?.courseCount ?? 0);
      termGpas.add(
        AcademicTermGpa(
          term: term,
          gpa: gpa,
          courseCount: courseCount,
          credits: credits,
          averageScore: stats?.averageScoreText ?? '',
          weightedAverageScore: stats?.weightedAverageScoreText ?? '',
          passRate: stats?.passRateText ?? '',
          passedCount: stats?.passedCount ?? 0,
          failedCount: stats?.failedCount ?? 0,
        ),
      );
    }

    final mergedGpa = planSummary.gpa.isNotEmpty
        ? planSummary.gpa
        : (overallGpa.isNotEmpty ? overallGpa : totalStats.computedGpa);
    final mergedAverage = totalStats.averageScoreText.isNotEmpty
        ? totalStats.averageScoreText
        : planSummary.averageScore;
    final mergedWeighted = totalStats.weightedAverageScoreText.isNotEmpty
        ? totalStats.weightedAverageScoreText
        : planSummary.weightedAverageScore;
    final mergedPassRate = totalStats.passRateText.isNotEmpty
        ? totalStats.passRateText
        : planSummary.passRate;
    final mergedCourseCount = overallCourseCount.isNotEmpty
        ? overallCourseCount
        : (totalStats.courseCount > 0
              ? '${totalStats.courseCount}'
              : planSummary.totalCourseCount);
    final mergedGradedCredits = overallGradedCredits.isNotEmpty
        ? overallGradedCredits
        : (totalStats.totalCredits > 0
              ? formatAcademicDecimal(totalStats.totalCredits)
              : planSummary.gradedCredits);

    return AcademicSummary(
      studentId: planSummary.studentId,
      requiredCredits: planSummary.requiredCredits,
      earnedCredits: planSummary.earnedCredits,
      averageGradePoint: mergedGpa,
      gpa: mergedGpa,
      averageScore: mergedAverage,
      weightedAverageScore: mergedWeighted,
      classRank: planSummary.classRank,
      majorRank: planSummary.majorRank,
      passRate: mergedPassRate,
      creditProgress: planSummary.creditProgress,
      fetchedAt: planSummary.fetchedAt,
      termGpas: List.unmodifiable(termGpas),
      totalCourseCount: mergedCourseCount,
      gradedCredits: mergedGradedCredits,
      passedCount: totalStats.courseCount > 0
          ? totalStats.passedCount
          : planSummary.passedCount,
      failedCount: totalStats.courseCount > 0
          ? totalStats.failedCount
          : planSummary.failedCount,
    );
  }

  /// 提取页面中全部 `<table>` 的原始行（同时包含 `<th>` 与 `<td>` 单元格），
  /// 避免树维表头用 `<td>` 或汇总行用 `<th>` 时丢失数据。
  static List<List<List<String>>> _extractAllTableRows(String html) {
    final tables = <List<List<String>>>[];
    final openPattern = RegExp(
      r'<table(?:\s[^>]*)?>',
      caseSensitive: false,
      dotAll: true,
    );
    final closePattern = RegExp(r'</table>', caseSensitive: false);
    final rowPattern = RegExp(
      r'<tr(?:\s[^>]*)?>(.*?)</tr>',
      caseSensitive: false,
      dotAll: true,
    );
    final cellPattern = RegExp(
      r'<(td|th)(?:\s[^>]*)?>(.*?)</\1>',
      caseSensitive: false,
      dotAll: true,
    );

    var cursor = 0;
    while (cursor < html.length) {
      final open = openPattern.firstMatch(html.substring(cursor));
      if (open == null) break;
      final bodyStart = cursor + open.end;
      final closeIdx = html.indexOf(closePattern, bodyStart);
      final bodyEnd = closeIdx < 0 ? html.length : closeIdx;
      final tableHtml = html.substring(bodyStart, bodyEnd);

      final rows = <List<String>>[];
      for (final tr in rowPattern.allMatches(tableHtml)) {
        final cells = [
          for (final cell in cellPattern.allMatches(tr.group(1)!))
            cleanHtmlText(cell.group(2)!),
        ];
        if (cells.isNotEmpty) rows.add(cells);
      }
      if (rows.isNotEmpty) tables.add(rows);
      cursor = closeIdx < 0 ? html.length : closeIdx + 8;
    }
    return tables;
  }

  static int _firstColumnIndex(List<String> headers, List<String> names) {
    for (final name in names) {
      final exact = headers.indexOf(name);
      if (exact >= 0) return exact;
      final partial = headers.indexWhere((h) => h.contains(name));
      if (partial >= 0) return partial;
    }
    return -1;
  }

  static String _normalizeEamsTerm(String raw) {
    final trimmed = raw.trim();
    final match = RegExp(r'^(\d{4}-\d{4})\s+(\d+)$').firstMatch(trimmed);
    if (match != null) return '${match.group(1)}-${match.group(2)}';
    return trimmed;
  }

  static double? _parseScoreNumber(String raw) {
    final text = raw.replaceAll('分', '').trim();
    final numeric = double.tryParse(text);
    if (numeric != null && numeric.isFinite) return numeric;
    return switch (text) {
      '优秀' || '优' => 95,
      '良好' || '良' => 85,
      '中等' || '中' => 75,
      '及格' || '合格' || '通过' => 60,
      '不及格' || '不合格' || '不通过' => 0,
      _ => null,
    };
  }

  static bool _isCoursePassed({
    required String passText,
    double? numericScore,
    double? gradePoint,
  }) {
    final status = passText.trim();
    if (status.contains('不及格') ||
        status.contains('不合格') ||
        status.contains('不通过') ||
        status == '否') {
      return false;
    }
    if (status == '是' ||
        status.contains('及格') ||
        status.contains('合格') ||
        status.contains('通过')) {
      return true;
    }
    if (numericScore != null) return numericScore >= 60;
    if (gradePoint != null) return gradePoint > 0;
    return false;
  }

  static String _firstValueByKeyPrefix(
    Map<String, String> map,
    String prefix,
  ) {
    for (final entry in map.entries) {
      if (entry.key.startsWith(prefix)) return entry.value.trim();
    }
    return '';
  }
}

class _OfficialTermRow {
  const _OfficialTermRow({
    required this.term,
    required this.courseCount,
    required this.credits,
    required this.gpa,
  });

  final String term;
  final int courseCount;
  final String credits;
  final String gpa;
}

class _CourseStatsAccumulator {
  int courseCount = 0;
  int passedCount = 0;
  int failedCount = 0;
  double scoreSum = 0;
  int numericScoreCount = 0;
  double weightedScoreSum = 0;
  double weightedScoreCredits = 0;
  double weightedGpSum = 0;
  double weightedGpCredits = 0;
  double totalCredits = 0;

  void add({
    required double? numericScore,
    required double? credit,
    required double? gradePoint,
    required bool passed,
  }) {
    courseCount++;
    if (passed) {
      passedCount++;
    } else {
      failedCount++;
    }
    final validCredit = credit != null && credit.isFinite && credit > 0
        ? credit
        : 0.0;
    if (validCredit > 0) totalCredits += validCredit;
    if (numericScore != null) {
      scoreSum += numericScore;
      numericScoreCount++;
      if (validCredit > 0) {
        weightedScoreSum += numericScore * validCredit;
        weightedScoreCredits += validCredit;
      }
    }
    if (gradePoint != null && gradePoint.isFinite && validCredit > 0) {
      weightedGpSum += gradePoint * validCredit;
      weightedGpCredits += validCredit;
    }
  }

  String get averageScoreText => numericScoreCount > 0
      ? (scoreSum / numericScoreCount).toStringAsFixed(2)
      : '';

  String get weightedAverageScoreText => weightedScoreCredits > 0
      ? (weightedScoreSum / weightedScoreCredits).toStringAsFixed(2)
      : '';

  String get passRateText =>
      courseCount > 0 ? (passedCount / courseCount).toStringAsFixed(4) : '';

  String get computedGpa => weightedGpCredits > 0
      ? (weightedGpSum / weightedGpCredits).toStringAsFixed(2)
      : '';
}
