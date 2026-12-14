import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/auth/portal_session.dart';
import '../../core/auth/service_auth_spec.dart';
import '../../core/auth/session_executor.dart';
import '../../core/config/campus_config.dart';
import '../../core/html_table.dart';
import '../../core/logging/diagnostic_error.dart';
import '../../core/schedule/ahpu_calendar.dart';
import 'student_info_models.dart';

/// 安徽工程大学学籍信息接口（树维 EAMS `/ahpu/stdDetail.action`）。
///
/// 解析 `#studentInfoTb` 表格中的学号、姓名、学生类别、学历层次、院系、专业与所属班级，
/// 不落盘证件号/手机号等敏感隐私字段。
class StudentInfoApi {
  StudentInfoApi._();

  static final _base = 'http://${CampusHosts.jwxt}';
  static const _detailPath = '/ahpu/stdDetail.action';

  static const _spec = AhpuJwxtSpec(
    moduleId: 'student_info',
    refererPath: '/ahpu/homeExt!newMain.action',
  );

  /// 测试时替换统一鉴权执行器。
  @visibleForTesting
  static SessionExecutor? debugExecutor;

  static SessionExecutor get _executor =>
      debugExecutor ?? PortalSession.instance.executor;

  static Future<StudentInfo> fetch() async {
    final now = DateTime.now();
    final response = await _executor.execute(
      _spec,
      () => RequestOptions(
        path: '$_base$_detailPath',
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
      endpoint: 'student_info.detail',
      service: 'jwxt',
    );
    final user = parseEamsStudentDetailHtml('${response.data ?? ''}');
    final cal = AhpuCalendar.semesterForDate(now);
    final semester = SemesterInfo(
      year: cal.year,
      term: cal.term,
      start: cal.start,
      end: cal.end,
      maxWeeks: cal.maxWeeks,
    );
    return StudentInfo(
      user: user,
      semester: semester,
      fetchedAt: now,
    );
  }

  /// 解析树维 EAMS `/ahpu/stdDetail.action` 学籍表格。
  @visibleForTesting
  static PortalUser parseEamsStudentDetailHtml(String html) {
    final info = parseHtmlInfoTable(html, tableId: 'studentInfoTb');
    final map = info.isNotEmpty ? info : parseHtmlInfoTable(html);
    final studentId = (map['学号'] ?? '').trim();
    final name = (map['姓名'] ?? '').trim();
    if (studentId.isEmpty && name.isEmpty) {
      throw const DiagnosticException(
        '学籍信息页未包含有效学生字段',
        code: 'response_schema_mismatch',
        stage: 'response.validate',
        context: {'endpoint': 'student_info.detail', 'service': 'jwxt'},
      );
    }

    final categoryParts = [
      (map['学生类别'] ?? '').trim(),
      (map['学历层次'] ?? '').trim(),
    ].where((e) => e.isNotEmpty).toList();
    final categoryName = categoryParts.isEmpty
        ? '学生'
        : categoryParts.join('/');

    final deptParts = [
      categoryName,
      (map['院系'] ?? map['行政管理院系'] ?? '').trim(),
      (map['专业'] ?? '').trim(),
      (map['所属班级'] ?? '').trim(),
    ].where((e) => e.isNotEmpty).toList();

    return PortalUser(
      name: name,
      studentId: studentId,
      categoryName: categoryName,
      deptName: deptParts.join('/'),
    );
  }
}
