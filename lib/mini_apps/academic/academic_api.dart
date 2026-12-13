import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/auth/portal_session.dart';
import '../../core/auth/service_auth_spec.dart';
import '../../core/auth/session_executor.dart';
import '../../core/config/campus_config.dart';
import '../../core/html_table.dart';
import '../../core/logging/diagnostic_error.dart';
import 'academic_models.dart';

/// 安徽工程大学学业完成情况接口（树维 EAMS `/ahpu/myPlanCompl.action`）。
///
/// 解析培养计划完成情况汇总表（要求学分/实修学分、平均学分绩点 GPA）
/// 与课程修读明细表（推算课程通过率与平均分），输出原生 [AcademicSummary]。
class AcademicApi {
  AcademicApi._();

  static final _base = 'http://${CampusHosts.jwxt}';
  static const _planComplPath = '/ahpu/myPlanCompl.action';

  static const _spec = AhpuJwxtSpec(
    moduleId: 'academic',
    refererPath: '/ahpu/homeExt!newMain.action',
  );

  /// 测试时替换统一鉴权执行器。
  @visibleForTesting
  static SessionExecutor? debugExecutor;

  static Future<AcademicSummary> fetchSummary() async {
    final response = await (debugExecutor ?? PortalSession.instance.executor)
        .execute(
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
    return parseEamsPlanCompletionHtml('${response.data ?? ''}');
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
    var completedCount = 0;
    var passedCount = 0;
    var scoreSum = 0.0;
    var numericScoreCount = 0;
    var weightedSum = 0.0;
    var weightedCredits = 0.0;

    for (final table in parseAllHtmlTables(html)) {
      if (!table.headers.any((h) => h.contains('是否通过')) ||
          !table.headers.any((h) => h.contains('课程名称'))) {
        continue;
      }
      for (final row in table.toMaps()) {
        final indexText = (row['序号'] ?? '').trim();
        if (!RegExp(r'^\d+$').hasMatch(indexText)) continue;
        final remark = (row['备注'] ?? '').trim();
        final scoreText = (row['成绩'] ?? '').trim();
        final passText = (row['是否通过'] ?? '').trim();
        if (remark.contains('在读') || scoreText.isEmpty || scoreText == '--') {
          continue;
        }
        completedCount++;
        if (passText == '是' || passText.contains('通过')) {
          passedCount++;
        }
        final numeric = double.tryParse(scoreText);
        if (numeric != null) {
          scoreSum += numeric;
          numericScoreCount++;
          final credit =
              double.tryParse((row['实修学分'] ?? row['要求学分'] ?? '').trim()) ?? 0;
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
    );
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
