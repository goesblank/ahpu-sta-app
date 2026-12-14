import 'dart:convert';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/auth/portal_session.dart';
import '../../core/auth/service_auth_spec.dart';
import '../../core/auth/session_executor.dart';
import '../../core/config/campus_config.dart';
import '../../core/html_table.dart';
import '../../core/schedule/ahpu_calendar.dart';
import 'timetable_api.dart';
import 'timetable_exam_parser.dart';
import 'timetable_models.dart';
import 'timetable_multi_models.dart';
import 'timetable_schedule_event.dart';

/// 安工程教务系统底层厂商协议类型（实网为树维 EAMS，同时保留正方/金智 EMAP 兼容）。
enum AhpuJwxtVendor { supwisdomEams, zhengfang, wiseduEmap }

/// 课表远程数据源抽象：屏蔽教务厂商差异，向上游 Controller / Store / Android 小组件
/// 统一输出原生 [TimetableSnapshot]、[ExamFetchResult] 与 [UnscheduledExamCourse]。
abstract interface class TimetableRemoteSource {
  Future<List<JwxtTermOption>> fetchAvailableTerms();

  Future<TimetableSnapshot> fetchTermSnapshot(
    String termCode, {
    TimetableSettings? baseSettings,
    DateTime? now,
    bool followCurrentSemester = false,
  });

  Future<ExamFetchResult> fetchExamsWithMeta(String termCode);

  Future<List<UnscheduledExamCourse>> fetchUnscheduledExams(String termCode);
}

/// 树维 EAMS 考试批次选项（`<select name="examBatch.id">`）。
class EamsExamBatchOption {
  const EamsExamBatchOption({required this.id, required this.name});

  final String id;
  final String name;
}

/// 树维 EAMS 课表/考试入口页解析出的上下文参数。
class EamsCoursePageContext {
  const EamsCoursePageContext({
    required this.ids,
    required this.currentSemesterId,
    required this.tagId,
    this.examBatchOptions = const [],
  });

  final String ids;
  final String currentSemesterId;
  final String tagId;
  final List<EamsExamBatchOption> examBatchOptions;
}

/// 树维 EAMS 学期日历条目（`dataQuery.action`）。
class EamsSemesterItem {
  const EamsSemesterItem({
    required this.id,
    required this.termCode,
    required this.displayName,
  });

  final String id;
  final String termCode;
  final String displayName;
}

/// 安徽工程大学教务课表与考试适配器（默认实网树维 EAMS `/ahpu/*.action`）。
class AhpuJwxtTimetableSource implements TimetableRemoteSource {
  const AhpuJwxtTimetableSource({
    this.vendor = AhpuJwxtVendor.supwisdomEams,
    this.zhengfangKbPath = '/jwglxt/kbcx/xskbcx_cxXsgrkb.html?gnmkdm=N2151',
    this.zhengfangIndexPath =
        '/jwglxt/kbcx/xskbcx_cxXskbcxIndex.html?gnmkdm=N2151',
  });

  final AhpuJwxtVendor vendor;
  final String zhengfangKbPath;
  final String zhengfangIndexPath;

  static const instance = AhpuJwxtTimetableSource();

  /// 测试时替换统一鉴权执行器。
  @visibleForTesting
  static SessionExecutor? debugExecutor;

  static final Map<String, String> _semesterIdByTermCode = {};
  static String? _cachedStudentIds;

  /// 测试清理内存缓存。
  @visibleForTesting
  static void debugClearCache() {
    _semesterIdByTermCode.clear();
    _cachedStudentIds = null;
  }

  static SessionExecutor get _executor =>
      debugExecutor ?? PortalSession.instance.executor;

  static final _eamsBase = 'http://${CampusHosts.jwxt}';
  static const _eamsCourseEntryPath = '/ahpu/courseTableForStd.action';
  static const _eamsCourseTablePath =
      '/ahpu/courseTableForStd!courseTable.action';
  static const _eamsDataQueryPath = '/ahpu/dataQuery.action';
  static const _eamsExamEntryPath = '/ahpu/stdExamTable.action';
  static const _eamsExamTablePath = '/ahpu/stdExamTable!examTable.action';

  static const _eamsCourseSpec = AhpuJwxtSpec(
    moduleId: 'timetable',
    refererPath: _eamsCourseEntryPath,
  );

  static const _eamsExamSpec = AhpuJwxtSpec(
    moduleId: 'exams',
    refererPath: _eamsExamEntryPath,
  );

  @override
  Future<List<JwxtTermOption>> fetchAvailableTerms() async {
    if (vendor == AhpuJwxtVendor.wiseduEmap) {
      return TimetableApi.fetchAvailableTerms();
    }
    if (vendor == AhpuJwxtVendor.zhengfang) {
      final now = DateTime.now();
      final baseYear = now.month >= 8 ? now.year : now.year - 1;
      return [
        for (var y = baseYear; y >= baseYear - 3; y--) ...[
          JwxtTermOption(
            termCode: '$y-${y + 1}-2',
            displayName: '$y-${y + 1} 第二学期',
          ),
          JwxtTermOption(
            termCode: '$y-${y + 1}-1',
            displayName: '$y-${y + 1} 第一学期',
          ),
        ],
      ];
    }

    final context = await _fetchEamsCourseContext();
    final semesters = await _fetchEamsSemesters(context);
    return [
      for (final item in semesters)
        JwxtTermOption(termCode: item.termCode, displayName: item.displayName),
    ];
  }

  @override
  Future<TimetableSnapshot> fetchTermSnapshot(
    String termCode, {
    TimetableSettings? baseSettings,
    DateTime? now,
    bool followCurrentSemester = false,
  }) async {
    if (vendor == AhpuJwxtVendor.wiseduEmap) {
      return TimetableApi.fetchTermSnapshot(
        termCode,
        baseSettings: baseSettings,
        now: now,
      );
    }
    if (vendor == AhpuJwxtVendor.zhengfang) {
      return _fetchZhengfangSnapshot(termCode, baseSettings: baseSettings);
    }

    final context = await _fetchEamsCourseContext();
    final ids = context.ids.isNotEmpty ? context.ids : (_cachedStudentIds ?? '');
    if (ids.isEmpty) {
      throw const FormatException('教务课表页未返回学生实体标识 ids');
    }
    _cachedStudentIds = ids;

    final hasExplicitTerm =
        !followCurrentSemester &&
        baseSettings != null &&
        baseSettings.termCode.trim().isNotEmpty;
    final String semesterId;
    if (!hasExplicitTerm && context.currentSemesterId.isNotEmpty) {
      if (_termCodeForSemesterId(context.currentSemesterId) == null) {
        try {
          await _fetchEamsSemesters(context);
        } catch (_) {
          // 学期日历拉取失败时仍使用页面默认 semester.id 查课表。
        }
      }
      semesterId = context.currentSemesterId;
    } else {
      semesterId = await _resolveSemesterId(termCode, context);
    }
    final mappedTermCode = _termCodeForSemesterId(semesterId);
    final effectiveTermCode =
        mappedTermCode ??
        (termCode.trim().isNotEmpty ? termCode.trim() : '2026-2027-1');

    final response = await _executor.execute(
      _eamsCourseSpec,
      () => RequestOptions(
        path: '$_eamsBase$_eamsCourseTablePath',
        method: 'POST',
        data: {
          'ignoreHead': '1',
          'setting.kind': 'std',
          'startWeek': '',
          'semester.id': semesterId,
          'ids': ids,
        },
        contentType: Headers.formUrlEncodedContentType,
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
      endpoint: 'ahpu.eams.timetable',
      service: 'jwxt',
    );
    return parseEamsCourseTableHtml(
      '${response.data ?? ''}',
      termCode: effectiveTermCode,
      baseSettings: baseSettings,
    );
  }

  @override
  Future<ExamFetchResult> fetchExamsWithMeta(String termCode) async {
    if (vendor == AhpuJwxtVendor.wiseduEmap) {
      return TimetableApi.fetchExamsWithMeta(termCode);
    }
    if (vendor == AhpuJwxtVendor.zhengfang) {
      return const ExamFetchResult(exams: [], details: {});
    }
    final parsed = await _fetchEamsExamPage(termCode);
    return parsed.result;
  }

  @override
  Future<List<UnscheduledExamCourse>> fetchUnscheduledExams(
    String termCode,
  ) async {
    if (vendor == AhpuJwxtVendor.wiseduEmap) {
      return TimetableApi.fetchUnscheduledExams(termCode);
    }
    if (vendor == AhpuJwxtVendor.zhengfang) {
      return const [];
    }
    final parsed = await _fetchEamsExamPage(termCode);
    return parsed.unscheduled;
  }

  /// 单次请求同时获取已排考试与未排考务课程，避免同一学期同步时重复请求。
  Future<({ExamFetchResult result, List<UnscheduledExamCourse> unscheduled})>
  fetchExamsBundle(String termCode) async {
    if (vendor == AhpuJwxtVendor.wiseduEmap) {
      final result = await TimetableApi.fetchExamsWithMeta(termCode);
      final unscheduled = await TimetableApi.fetchUnscheduledExams(termCode);
      return (result: result, unscheduled: unscheduled);
    }
    if (vendor == AhpuJwxtVendor.zhengfang) {
      return (
        result: const ExamFetchResult(exams: [], details: {}),
        unscheduled: const <UnscheduledExamCourse>[],
      );
    }
    return _fetchEamsExamPage(termCode);
  }

  Future<({ExamFetchResult result, List<UnscheduledExamCourse> unscheduled})>
  _fetchEamsExamPage(String termCode) async {
    final entryResponse = await _executor.execute(
      _eamsExamSpec,
      () => RequestOptions(
        path: '$_eamsBase$_eamsExamEntryPath',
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
      entryResponse,
      endpoint: 'ahpu.eams.exams_entry',
      service: 'jwxt',
    );
    final entryHtml = '${entryResponse.data ?? ''}';
    final context = parseEamsCoursePageContext(entryHtml);
    final entryParsed = parseEamsExamTableHtml(entryHtml);

    String semesterId = context.currentSemesterId;
    if (semesterId.isEmpty && termCode.trim().isNotEmpty) {
      semesterId = await _resolveSemesterId(termCode, context);
    }

    if (context.examBatchOptions.isEmpty) {
      final ts = DateTime.now().millisecondsSinceEpoch;
      final query = <String>[
        if (semesterId.isNotEmpty) 'semester.id=$semesterId',
        '_=$ts',
      ].join('&');
      final response = await _executor.execute(
        _eamsExamSpec,
        () => RequestOptions(
          path: '$_eamsBase$_eamsExamTablePath?$query',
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
        endpoint: 'ahpu.eams.exams',
        service: 'jwxt',
      );
      final tableParsed = parseEamsExamTableHtml('${response.data ?? ''}');
      if (tableParsed.result.exams.isNotEmpty ||
          tableParsed.unscheduled.isNotEmpty) {
        return tableParsed;
      }
      return entryParsed;
    }

    final mergedExams = <ScheduleEvent>[];
    final seenExamKeys = <String>{};
    final mergedDetails = <String, ExamDisplayMeta>{};
    final mergedUnscheduled = <UnscheduledExamCourse>[];
    final seenUnscheduled = <String>{};

    void mergeBatch(
      ({ExamFetchResult result, List<UnscheduledExamCourse> unscheduled}) batch,
    ) {
      for (final exam in batch.result.exams) {
        final key = exam.jwxtKey ?? exam.id;
        if (seenExamKeys.add(key)) {
          mergedExams.add(exam);
        }
        final meta = batch.result.details[key];
        if (meta != null && !meta.isEmpty) {
          mergedDetails.putIfAbsent(key, () => meta);
        }
      }
      for (final course in batch.unscheduled) {
        final key = '${course.courseCode}::${course.courseName}';
        if (seenUnscheduled.add(key)) {
          mergedUnscheduled.add(course);
        }
      }
    }

    for (final batch in context.examBatchOptions) {
      final ts = DateTime.now().millisecondsSinceEpoch;
      final query = <String>[
        'examBatch.id=${Uri.encodeQueryComponent(batch.id)}',
        if (semesterId.isNotEmpty) 'semester.id=$semesterId',
        '_=$ts',
      ].join('&');
      final response = await _executor.execute(
        _eamsExamSpec,
        () => RequestOptions(
          path: '$_eamsBase$_eamsExamTablePath?$query',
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
        endpoint: 'ahpu.eams.exams',
        service: 'jwxt',
      );
      mergeBatch(
        parseEamsExamTableHtml(
          '${response.data ?? ''}',
          defaultBatchName: batch.name,
        ),
      );
    }

    if (mergedExams.isEmpty &&
        mergedUnscheduled.isEmpty &&
        (entryParsed.result.exams.isNotEmpty ||
            entryParsed.unscheduled.isNotEmpty)) {
      return entryParsed;
    }

    return (
      result: ExamFetchResult(exams: mergedExams, details: mergedDetails),
      unscheduled: mergedUnscheduled,
    );
  }

  Future<EamsCoursePageContext> _fetchEamsCourseContext() async {
    final response = await _executor.execute(
      _eamsCourseSpec,
      () => RequestOptions(
        path: '$_eamsBase$_eamsCourseEntryPath',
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
      endpoint: 'ahpu.eams.timetable_entry',
      service: 'jwxt',
    );
    return parseEamsCoursePageContext('${response.data ?? ''}');
  }

  Future<List<EamsSemesterItem>> _fetchEamsSemesters(
    EamsCoursePageContext context,
  ) async {
    final response = await _executor.execute(
      _eamsCourseSpec,
      () => RequestOptions(
        path: '$_eamsBase$_eamsDataQueryPath',
        method: 'POST',
        data: {
          if (context.tagId.isNotEmpty) 'tagId': context.tagId,
          'dataType': 'semesterCalendar',
          'value': context.currentSemesterId,
          'empty': 'false',
        },
        contentType: Headers.formUrlEncodedContentType,
        responseType: ResponseType.plain,
        headers: {
          'Accept': '*/*',
          'X-Requested-With': 'XMLHttpRequest',
        },
      ),
      idempotent: true,
    );
    requireServiceSuccess(
      response,
      endpoint: 'ahpu.eams.semesters',
      service: 'jwxt',
    );
    final semesters = parseEamsSemesterCalendar('${response.data ?? ''}');
    for (final item in semesters) {
      _semesterIdByTermCode[item.termCode] = item.id;
    }
    return semesters;
  }

  Future<String> _resolveSemesterId(
    String termCode,
    EamsCoursePageContext context,
  ) async {
    final normalized = termCode.trim();
    if (normalized.isEmpty) {
      return context.currentSemesterId;
    }
    final cached = _semesterIdByTermCode[normalized];
    if (cached != null && cached.isNotEmpty) return cached;
    final semesters = await _fetchEamsSemesters(context);
    for (final item in semesters) {
      if (item.termCode == normalized) return item.id;
    }
    throw FormatException('教务系统未找到学期 $normalized');
  }

  static String? _termCodeForSemesterId(String semesterId) {
    for (final entry in _semesterIdByTermCode.entries) {
      if (entry.value == semesterId) return entry.key;
    }
    return null;
  }

  Future<TimetableSnapshot> _fetchZhengfangSnapshot(
    String termCode, {
    TimetableSettings? baseSettings,
  }) async {
    final (xnm, xqm) = toZhengfangTermParams(termCode);
    final spec = AhpuJwxtSpec(
      moduleId: 'timetable',
      entryPath: zhengfangIndexPath,
      refererPath: zhengfangIndexPath,
    );
    final response = await _executor.execute(
      spec,
      () => RequestOptions(
        path: Uri.http(CampusHosts.jwxt, zhengfangKbPath).toString(),
        method: 'POST',
        data: {'xnm': xnm, 'xqm': xqm, 'kzlx': 'ck'},
        contentType: Headers.formUrlEncodedContentType,
        responseType: ResponseType.plain,
      ),
      idempotent: true,
    );
    requireServiceSuccess(
      response,
      endpoint: 'ahpu.jwxt.timetable',
      service: 'jwxt',
    );
    final raw = response.data is String
        ? jsonDecode(response.data as String)
        : response.data;
    if (raw is! Map<String, dynamic>) {
      throw const FormatException('教务课表接口未返回有效 JSON 对象');
    }
    return parseZhengfangKbJson(
      raw,
      termCode: termCode,
      baseSettings: baseSettings,
    );
  }

  // ==================== 树维 EAMS 纯函数解析器 ====================

  /// 从 `/ahpu/courseTableForStd.action`（或 `/ahpu/stdExamTable.action`）提取 `ids`、`semester.id`、`tagId` 与考试批次选项。
  @visibleForTesting
  static EamsCoursePageContext parseEamsCoursePageContext(String html) {
    final ids =
        _extractInputValue(html, 'ids') ??
        RegExp(
          r'''addInput\([^,]+,\s*["']ids["']\s*,\s*["'](\d+)["']\)''',
        ).firstMatch(html)?.group(1) ??
        RegExp(r'''["']ids["']\s*[,:=]\s*["'](\d+)["']''').firstMatch(html)?.group(1) ??
        RegExp(r'[?&]ids=(\d+)').firstMatch(html)?.group(1) ??
        '';
    final semId =
        _extractInputValue(html, 'semesterCalendar_target') ??
        _extractInputValue(html, 'semester.id') ??
        RegExp(r'''semester\.id["']?\s*[:=]\s*["']?(\d+)''').firstMatch(html)?.group(1) ??
        RegExp(r'''value\s*:\s*["']?(\d+)["']?\s*,\s*empty''').firstMatch(html)?.group(1) ??
        '';
    final tagId =
        RegExp(r'semesterBar\d+Semester').firstMatch(html)?.group(0) ?? '';
    final examBatchOptions = _extractExamBatchOptions(html);
    return EamsCoursePageContext(
      ids: ids,
      currentSemesterId: semId,
      tagId: tagId,
      examBatchOptions: examBatchOptions,
    );
  }

  static List<EamsExamBatchOption> _extractExamBatchOptions(String html) {
    final selectMatch = RegExp(
      r'''<select\b[^>]*(?:name|id)\s*=\s*["']examBatch\.id["'][^>]*>([\s\S]*?)</select>''',
      caseSensitive: false,
    ).firstMatch(html);
    if (selectMatch == null) return const [];
    final body = selectMatch.group(1)!;
    final options = <EamsExamBatchOption>[];
    final seen = <String>{};
    final optionPattern = RegExp(
      r'''<option\b[^>]*value\s*=\s*["']([^"']*)["'][^>]*>([\s\S]*?)</option>''',
      caseSensitive: false,
    );
    for (final match in optionPattern.allMatches(body)) {
      final id = match.group(1)!.trim();
      final name = match
          .group(2)!
          .replaceAll(RegExp(r'<[^>]+>'), '')
          .replaceAll('&nbsp;', ' ')
          .trim();
      if (id.isEmpty || id == '-1' || !seen.add(id)) continue;
      options.add(EamsExamBatchOption(id: id, name: name));
    }
    return options;
  }

  /// 解析 `POST /ahpu/dataQuery.action` 返回的树维 `semesterCalendar` JS 对象字面量。
  @visibleForTesting
  static List<EamsSemesterItem> parseEamsSemesterCalendar(String raw) {
    final pattern = RegExp(
      r'''\{\s*["']?id["']?\s*:\s*["']?(\d+)["']?\s*,\s*["']?schoolYear["']?\s*:\s*["'](\d{4}-\d{4})["']\s*,\s*["']?name["']?\s*:\s*["']([^"']+)["']''',
    );
    final byTerm = <String, EamsSemesterItem>{};
    for (final match in pattern.allMatches(raw)) {
      final id = match.group(1)!;
      final schoolYear = match.group(2)!;
      final termName = match.group(3)!.trim();
      final termCode = '$schoolYear-$termName';
      final display = switch (termName) {
        '1' => '$schoolYear 第一学期',
        '2' => '$schoolYear 第二学期',
        '3' => '$schoolYear 第三学期',
        _ => '$schoolYear $termName',
      };
      byTerm[termCode] = EamsSemesterItem(
        id: id,
        termCode: termCode,
        displayName: display,
      );
    }
    final list = byTerm.values.toList()
      ..sort((a, b) => _compareTermDesc(a.termCode, b.termCode));
    return list;
  }

  /// 解析树维 EAMS `/ahpu/courseTableForStd!courseTable.action` HTML/JS 响应为 [TimetableSnapshot]。
  @visibleForTesting
  static TimetableSnapshot parseEamsCourseTableHtml(
    String html, {
    required String termCode,
    TimetableSettings? baseSettings,
    int units = 12,
    int maxWeeks = 24,
  }) {
    // 1. 解析底部课程列表表格，补齐学分与标准课程代码。
    final creditByClassId = <String, double>{};
    final codeByClassId = <String, String>{};
    final creditByName = <String, double>{};
    final codeByName = <String, String>{};
    for (final table in parseAllHtmlTables(html)) {
      if (!table.headers.any((h) => h.contains('课程名称')) ||
          !table.headers.any((h) => h.contains('学分'))) {
        continue;
      }
      for (final row in table.toMaps()) {
        final name = (row['课程名称'] ?? '').trim();
        final code = (row['课程代码'] ?? '').trim();
        final classId = (row['课程序号'] ?? '').trim();
        final credit = double.tryParse((row['学分'] ?? '').trim());
        if (classId.isNotEmpty) {
          if (credit != null) creditByClassId[classId] = credit;
          if (code.isNotEmpty) codeByClassId[classId] = code;
        }
        if (name.isNotEmpty) {
          if (credit != null) creditByName[name] = credit;
          if (code.isNotEmpty) codeByName[name] = code;
        }
      }
    }

    // 2. 扫描每个 `new TaskActivity(...)` 及其后紧跟的 `index = ...` 格子排课语句。
    final matches = _scanTaskActivities(html);

    final courseInfo =
        <String, ({String name, String code, String classId, double? credit})>{};
    final rawNodesByCourse =
        <
          String,
          Map<({int day, String weeks, String teacher, String location, String remark}), Set<int>>
        >{};

    for (var i = 0; i < matches.length; i++) {
      final match = matches[i];
      final args = _parseJsCallArgs(match.rawArgs);
      if (args.length < 7) continue;

      final teacher = args[1].trim();
      final rawCourseId = args[2].trim();
      final rawCourseName = args[3].trim();
      final roomName = args[5].trim();
      final rawValidWeeks = args[6].trim();
      final remark = args.length > 8 ? args[8].trim() : '';

      final (displayName, parsedClassId) = _splitEamsCourseName(rawCourseName);
      if (displayName.isEmpty) continue;

      final code =
          codeByClassId[parsedClassId] ??
          codeByName[displayName] ??
          rawCourseId;
      final credit =
          creditByClassId[parsedClassId] ?? creditByName[displayName];
      final courseKey = code.isNotEmpty ? '$code::$displayName' : displayName;
      courseInfo.putIfAbsent(
        courseKey,
        () => (
          name: displayName,
          code: code,
          classId: parsedClassId,
          credit: credit,
        ),
      );

      final weeks = normalizeEamsValidWeeks(rawValidWeeks, maxWeeks: maxWeeks);

      final segmentStart = match.end;
      final segmentEnd = i + 1 < matches.length
          ? matches[i + 1].start
          : math.min(html.length, match.end + 4096);
      final segment = html.substring(segmentStart, segmentEnd);

      final placements = _extractEamsSlotPlacements(segment, units: units);
      for (final (day, node) in placements) {
        final slotKey = (
          day: day,
          weeks: weeks,
          teacher: teacher,
          location: roomName,
          remark: remark,
        );
        rawNodesByCourse
            .putIfAbsent(courseKey, () => {})
            .putIfAbsent(slotKey, () => <int>{})
            .add(node);
      }
    }

    // 3. 将连续节次合并成 CourseSlot，并构建 Course 与 TimetableSnapshot。
    final codeCounts = <String, int>{};
    for (final info in courseInfo.values) {
      if (info.code.isNotEmpty) {
        codeCounts[info.code] = (codeCounts[info.code] ?? 0) + 1;
      }
    }
    final courses = <Course>[];
    for (final entry in courseInfo.entries) {
      final info = entry.value;
      final slots = <CourseSlot>[];
      final slotMap = rawNodesByCourse[entry.key] ?? const {};
      for (final slotEntry in slotMap.entries) {
        final key = slotEntry.key;
        final nodes = slotEntry.value.toList()..sort();
        if (nodes.isEmpty) continue;
        final weeksLabel = formatWeeksBitstringLabel(key.weeks);
        var start = nodes.first;
        var prev = nodes.first;
        void emit(int s, int e) {
          slots.add(
            CourseSlot(
              day: key.day,
              startNode: s,
              endNode: e,
              weeks: key.weeks,
              weeksLabel: weeksLabel,
              teacher: key.teacher,
              location: key.location,
              note: key.remark,
              isLab: info.name.contains('实验') || key.location.contains('实验'),
            ),
          );
        }

        for (var idx = 1; idx < nodes.length; idx++) {
          final current = nodes[idx];
          if (current == prev + 1) {
            prev = current;
          } else {
            emit(start, prev);
            start = current;
            prev = current;
          }
        }
        emit(start, prev);
      }

      final id = info.code.isEmpty
          ? 'ahpu:${_stableHashHex(entry.key)}'
          : (codeCounts[info.code] ?? 0) > 1
          ? 'ahpu:${info.code}:${_stableHashHex(info.name)}'
          : 'ahpu:${info.code}';
      courses.add(
        Course(
          id: id,
          name: info.name,
          code: info.code,
          classId: info.classId,
          credit: info.credit,
          source: CourseSource.jwxt,
          slots: slots,
        ),
      );
    }

    final calendar = AhpuCalendar.semesterForCode(termCode);
    final base = baseSettings ?? const TimetableSettings();
    final settings = base.copyWith(
      termCode: termCode,
      scheduleName: formatTermScheduleName(termCode),
      nodesPerDay: units,
      termStartDate: base.termStartDate ?? calendar?.start,
    );
    return TimetableSnapshot(
      courses: courses,
      settings: settings,
      syncedAt: DateTime.now(),
    );
  }

  /// 解析树维 EAMS `/ahpu/stdExamTable!examTable.action` 的已排考试表与未排考务课程表。
  @visibleForTesting
  static ({ExamFetchResult result, List<UnscheduledExamCourse> unscheduled})
  parseEamsExamTableHtml(String html, {String defaultBatchName = ''}) {
    final tables = parseAllHtmlTables(html);
    final exams = <ScheduleEvent>[];
    final details = <String, ExamDisplayMeta>{};
    final unscheduled = <UnscheduledExamCourse>[];
    final seenUnscheduled = <String>{};
    final cleanDefaultBatch = ExamParser.cleanBatchName(defaultBatchName);

    String firstOf(Map<String, String> row, List<String> keys) {
      for (final key in keys) {
        final v = (row[key] ?? '').trim();
        if (v.isNotEmpty) return v;
      }
      for (final entry in row.entries) {
        for (final key in keys) {
          if (entry.key.contains(key) && entry.value.trim().isNotEmpty) {
            return entry.value.trim();
          }
        }
      }
      return '';
    }

    for (final table in tables) {
      final hasCourseName = table.headers.any((h) => h.contains('课程名称'));
      if (!hasCourseName) continue;

      final isScheduleTable =
          table.headers.any((h) => h.contains('考试日期') || h.contains('考试时间'));
      if (isScheduleTable) {
        for (final row in table.toMaps()) {
          final courseName = firstOf(row, const ['课程名称']);
          if (courseName.isEmpty) continue;
          final courseCode = firstOf(row, const ['课程序号', '课程代码']);
          final dateText = firstOf(row, const ['考试日期', '日期']);
          final timeText = firstOf(row, const ['考试时间', '时间']);
          final location = firstOf(row, const ['考试地点', '考场地点', '考场', '教室']);
          final seat = firstOf(row, const ['座位号', '考试座位号', '座号']);
          final examType = firstOf(row, const ['考试类型']);
          final examStatus = firstOf(row, const ['考试情况', '考试状态', '状态']);
          final rawBatch = firstOf(row, const ['批次', '考试批次']);
          final batch = rawBatch.isNotEmpty
              ? ExamParser.cleanBatchName(rawBatch)
              : cleanDefaultBatch;
          final remark = firstOf(row, const ['备注', '其它说明', '其他说明']);
          final teacher = firstOf(row, const ['任课教师', '主讲教师', '教师']);

          final parsedDateTime = _parseEamsExamDateAndRange(
            dateText: dateText,
            timeText: timeText,
          );
          if (parsedDateTime == null) {
            final code = courseCode.isNotEmpty ? courseCode : courseName;
            if (seenUnscheduled.add('$code::$courseName')) {
              final status = examStatus.isNotEmpty
                  ? examStatus
                  : (timeText.isNotEmpty ? timeText : '待排考');
              unscheduled.add(
                UnscheduledExamCourse(
                  courseCode: code,
                  courseName: courseName,
                  teacher: teacher,
                  status: status,
                ),
              );
            }
            continue;
          }

          final (:date, :start, :end) = parsedDateTime;
          final noteParts = [
            if (examType.isNotEmpty) examType,
            if (remark.isNotEmpty) remark,
          ];
          final key = ScheduleEvent.examKeyOf(courseCode, date, start);
          final event = ScheduleEvent(
            id: 'eams:$key',
            kind: ScheduleKind.exam,
            source: ScheduleSource.jwxt,
            title: courseName,
            date: date,
            start: start,
            end: end,
            location: location,
            note: noteParts.join(' · '),
            courseCode: courseCode.isEmpty ? null : courseCode,
          );
          exams.add(event);
          final meta = ExamDisplayMeta(
            roomName: location,
            seatNumber: seat,
            examBatchName: batch,
            examStatus: examStatus,
          );
          if (!meta.isEmpty && event.jwxtKey != null) {
            details[event.jwxtKey!] = meta;
          }
        }
      } else if (table.headers.any(
        (h) => h.contains('开课院系') || h.contains('课程类别') || h.contains('考试情况'),
      )) {
        for (final row in table.toMaps()) {
          final courseName = firstOf(row, const ['课程名称']);
          if (courseName.isEmpty) continue;
          final rawCode = firstOf(row, const ['课程序号', '课程代码']);
          final code = rawCode.isNotEmpty ? rawCode : courseName;
          final teacher = firstOf(row, const ['任课教师', '主讲教师', '教师']);
          final examStatus = firstOf(row, const ['考试情况', '考试状态', '状态']);
          if (seenUnscheduled.add('$code::$courseName')) {
            unscheduled.add(
              UnscheduledExamCourse(
                courseCode: code,
                courseName: courseName,
                teacher: teacher,
                status: examStatus.isNotEmpty ? examStatus : '待排考',
              ),
            );
          }
        }
      }
    }

    return (
      result: ExamFetchResult(exams: exams, details: details),
      unscheduled: unscheduled,
    );
  }

  static ({DateTime date, TimeOfDayMinutes start, TimeOfDayMinutes end})?
  _parseEamsExamDateAndRange({
    required String dateText,
    required String timeText,
  }) {
    final combined = '$dateText $timeText';
    final dateMatch = RegExp(
      r'(\d{4})[-/年](\d{1,2})[-/月](\d{1,2})日?',
    ).firstMatch(dateText.isNotEmpty ? dateText : combined);
    if (dateMatch == null) return null;
    final y = int.tryParse(dateMatch.group(1)!);
    final m = int.tryParse(dateMatch.group(2)!);
    final d = int.tryParse(dateMatch.group(3)!);
    if (y == null || m == null || d == null) return null;
    final date = DateTime(y, m, d);
    if (date.year != y || date.month != m || date.day != d) return null;

    final timeMatch = RegExp(
      r'(\d{1,2}:\d{2})\s*[-~至—–]+\s*(\d{1,2}:\d{2})',
    ).firstMatch(timeText.isNotEmpty ? timeText : combined);
    if (timeMatch == null) return null;
    final start = TimeOfDayMinutes.tryParse(timeMatch.group(1));
    final end = TimeOfDayMinutes.tryParse(timeMatch.group(2));
    if (start == null || end == null || end.compareTo(start) < 0) return null;
    return (date: date, start: start, end: end);
  }

  /// 将树维 EAMS 53 位 `validWeeks`（下标 0 为第 0 周占位，下标 1 为第 1 周）
  /// 转换为本应用标准 `CourseSlot.weeks`（下标 0 = 第 1 周）。
  @visibleForTesting
  static String normalizeEamsValidWeeks(
    String validWeeks, {
    int maxWeeks = 24,
  }) {
    final cleaned = validWeeks.trim();
    if (cleaned.length <= 1) {
      return List.filled(maxWeeks, '0').join();
    }
    final shifted = cleaned.substring(1);
    final lastOne = shifted.lastIndexOf('1');
    final targetLen = math.max(maxWeeks, lastOne + 1);
    final buf = StringBuffer();
    for (var i = 0; i < targetLen; i++) {
      buf.write(i < shifted.length && shifted[i] == '1' ? '1' : '0');
    }
    return buf.toString();
  }

  /// 根据 0/1 周次位串生成人类可读标签（如 `1-8周`、`2-8周(双)`）。
  @visibleForTesting
  static String formatWeeksBitstringLabel(String bits) {
    final weeks = <int>[
      for (var i = 0; i < bits.length; i++)
        if (bits[i] == '1') i + 1,
    ];
    if (weeks.isEmpty) return '';
    final segments = <String>[];
    var i = 0;
    while (i < weeks.length) {
      final start = weeks[i];
      var step = 1;
      if (i + 1 < weeks.length &&
          (weeks[i + 1] - start == 1 || weeks[i + 1] - start == 2)) {
        step = weeks[i + 1] - start;
      }
      var end = start;
      var j = i + 1;
      while (j < weeks.length && weeks[j] - end == step) {
        end = weeks[j];
        j++;
      }
      if (step == 2 && end > start + 2) {
        final tag = start.isOdd ? '(单)' : '(双)';
        segments.add('$start-$end周$tag');
        i = j;
      } else if (step == 1 && end > start) {
        segments.add('$start-$end周');
        i = j;
      } else {
        segments.add('$start周');
        i++;
      }
    }
    return segments.join(',');
  }

  // ==================== 正方教务兼容解析器 ====================

  /// 将统一学期码（如 `2025-2026-1`）转换为正方教务参数 `xnm`（`2025`）与 `xqm`（`3`/`12`/`16`）。
  static (String xnm, String xqm) toZhengfangTermParams(String termCode) {
    final match = RegExp(r'^(\d{4})-\d{4}-(\d+)$').firstMatch(termCode.trim());
    if (match == null) return ('', '');
    final xnm = match.group(1)!;
    final term = match.group(2)!;
    final xqm = switch (term) {
      '1' => '3',
      '2' => '12',
      '3' => '16',
      _ => term,
    };
    return (xnm, xqm);
  }

  /// 解析新正方 `xskbcx_cxXsgrkb.html` JSON 响应为原生 [TimetableSnapshot]。
  static TimetableSnapshot parseZhengfangKbJson(
    Map<String, dynamic> raw, {
    required String termCode,
    TimetableSettings? baseSettings,
    int maxWeeks = 24,
  }) {
    final kbList = raw['kbList'];
    final grouped = <String, List<CourseSlot>>{};
    final meta = <String, Map<String, dynamic>>{};

    if (kbList is List) {
      for (final item in kbList) {
        if (item is! Map) continue;
        final map = Map<String, dynamic>.from(item);
        final name = '${map['kcmc'] ?? ''}'.trim();
        if (name.isEmpty) continue;

        final code = '${map['kch_id'] ?? map['kch'] ?? ''}'.trim();
        final courseKey = code.isNotEmpty ? '$code::$name' : name;
        meta.putIfAbsent(courseKey, () => map);

        final day = int.tryParse('${map['xqj'] ?? ''}'.trim()) ?? 0;
        final (startNode, endNode) = parseZhengfangNodes(
          '${map['jcs'] ?? map['jcor'] ?? ''}',
        );
        final weeksLabel = '${map['zcd'] ?? ''}'.trim();
        final weeks = parseZhengfangWeeksBitstring(
          weeksLabel,
          maxWeeks: maxWeeks,
        );
        final teacher = '${map['xm'] ?? ''}'.trim();
        final location = '${map['cdmc'] ?? ''}'.trim();

        if (day >= 1 && day <= 7 && startNode > 0 && endNode >= startNode) {
          grouped
              .putIfAbsent(courseKey, () => [])
              .add(
                CourseSlot(
                  day: day,
                  startNode: startNode,
                  endNode: endNode,
                  weeks: weeks,
                  weeksLabel: weeksLabel,
                  teacher: teacher,
                  location: location,
                  isLab: name.contains('实验') || location.contains('实验'),
                ),
              );
        }
      }
    }

    final zfCodeCounts = <String, int>{};
    for (final map in meta.values) {
      final code = '${map['kch_id'] ?? map['kch'] ?? ''}'.trim();
      if (code.isNotEmpty) {
        zfCodeCounts[code] = (zfCodeCounts[code] ?? 0) + 1;
      }
    }
    final courses = <Course>[];
    for (final entry in meta.entries) {
      final map = entry.value;
      final name = '${map['kcmc'] ?? ''}'.trim();
      final code = '${map['kch_id'] ?? map['kch'] ?? ''}'.trim();
      final classId = '${map['jxb_id'] ?? map['jxbmc'] ?? ''}'.trim();
      final credit = double.tryParse('${map['xf'] ?? ''}'.trim());
      final id = code.isEmpty
          ? 'ahpu:${_stableHashHex(name)}'
          : (zfCodeCounts[code] ?? 0) > 1
          ? 'ahpu:$code:${_stableHashHex(name)}'
          : 'ahpu:$code';
      courses.add(
        Course(
          id: id,
          name: name,
          code: code,
          classId: classId,
          credit: credit,
          source: CourseSource.jwxt,
          slots: grouped[entry.key] ?? const [],
        ),
      );
    }

    final settings = (baseSettings ?? const TimetableSettings()).copyWith(
      termCode: termCode,
      scheduleName: formatTermScheduleName(termCode),
    );
    return TimetableSnapshot(
      courses: courses,
      settings: settings,
      syncedAt: DateTime.now(),
    );
  }

  /// 解析正方节次字段（如 `"1-2"`、`"3-4"`、`"5"`）。
  static (int start, int end) parseZhengfangNodes(String raw) {
    final trimmed = raw.trim();
    final range = RegExp(r'(\d+)\s*-\s*(\d+)').firstMatch(trimmed);
    if (range != null) {
      return (int.parse(range.group(1)!), int.parse(range.group(2)!));
    }
    final single = RegExp(r'(\d+)').firstMatch(trimmed);
    if (single != null) {
      final n = int.parse(single.group(1)!);
      return (n, n);
    }
    return (0, 0);
  }

  /// 解析正方周次表达式（如 `"1-16周(单)"`、`"1-8周,10-16周"`、`"第5周"`）为 0/1 位串。
  static String parseZhengfangWeeksBitstring(
    String raw, {
    int maxWeeks = 24,
  }) {
    final bits = List<bool>.filled(maxWeeks, false);
    final segments = raw.split(RegExp(r'[,，、;；]'));
    for (final seg in segments) {
      final s = seg.trim();
      if (s.isEmpty) continue;
      final oddOnly = s.contains('单');
      final evenOnly = s.contains('双');
      final rangeMatch = RegExp(r'(\d+)\s*-\s*(\d+)').firstMatch(s);
      if (rangeMatch != null) {
        final rawStart = int.parse(rangeMatch.group(1)!);
        final rawEnd = int.parse(rangeMatch.group(2)!);
        if (rawEnd < 1 || rawStart > maxWeeks || rawStart > rawEnd) continue;
        final start = math.max(1, rawStart);
        final end = math.min(maxWeeks, rawEnd);
        for (var w = start; w <= end; w++) {
          if (oddOnly && w.isEven) continue;
          if (evenOnly && w.isOdd) continue;
          bits[w - 1] = true;
        }
        continue;
      }
      final singleMatch = RegExp(r'(\d+)').firstMatch(s);
      if (singleMatch != null) {
        final w = int.parse(singleMatch.group(1)!);
        if (w >= 1 && w <= maxWeeks) bits[w - 1] = true;
      }
    }
    return bits.map((b) => b ? '1' : '0').join();
  }

  // ==================== 内部辅助 ====================

  static String? _extractInputValue(String html, String nameOrId) {
    final escaped = RegExp.escape(nameOrId);
    final patterns = [
      RegExp(
        '''<input[^>]+(?:name|id)=["']$escaped["'][^>]+value=["']([^"']*)["']''',
        caseSensitive: false,
      ),
      RegExp(
        '''<input[^>]+value=["']([^"']*)["'][^>]+(?:name|id)=["']$escaped["']''',
        caseSensitive: false,
      ),
    ];
    for (final p in patterns) {
      final m = p.firstMatch(html);
      if (m != null) return m.group(1);
    }
    return null;
  }

  static List<String> _parseJsCallArgs(String rawArgs) {
    final args = <String>[];
    final buf = StringBuffer();
    String? quote;
    var escaped = false;
    for (var i = 0; i < rawArgs.length; i++) {
      final ch = rawArgs[i];
      if (escaped) {
        buf.write(ch);
        escaped = false;
        continue;
      }
      if (quote != null) {
        if (ch == r'\') {
          escaped = true;
          continue;
        }
        if (ch == quote) {
          quote = null;
          continue;
        }
        buf.write(ch);
        continue;
      }
      if (ch == '"' || ch == "'") {
        quote = ch;
        continue;
      }
      if (ch == ',') {
        final token = buf.toString().trim();
        args.add(token == 'null' || token == 'undefined' ? '' : token);
        buf.clear();
        continue;
      }
      buf.write(ch);
    }
    final tail = buf.toString().trim();
    if (tail.isNotEmpty || args.isNotEmpty) {
      args.add(tail == 'null' || tail == 'undefined' ? '' : tail);
    }
    return args;
  }

  static (String name, String classId) _splitEamsCourseName(String raw) {
    final trimmed = raw.trim();
    final match = RegExp(r'^(.+?)\(([A-Za-z0-9._-]+)\)$').firstMatch(trimmed);
    if (match != null) {
      return (match.group(1)!.trim(), match.group(2)!.trim());
    }
    return (trimmed, '');
  }

  static String _stableHashHex(String input) {
    // 跨进程确定性非负 32 位 FNV-1a 哈希，避免持久化 Dart 运行时随机加盐的 String.hashCode。
    var hash = 0x811c9dc5;
    for (final byte in utf8.encode(input)) {
      hash ^= byte;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  /// 扫描引号感知且括号配对的 `new TaskActivity(...)`，避免课程名/备注含分号导致截断。
  static List<({String rawArgs, int start, int end})> _scanTaskActivities(
    String html,
  ) {
    final prefix = RegExp(r'new\s+TaskActivity\s*\(');
    final found = <({String rawArgs, int start, int end})>[];
    var cursor = 0;
    while (cursor < html.length) {
      final m = prefix.firstMatch(html, cursor);
      if (m == null) break;
      final matchStart = m.start;
      final argsStart = m.end;
      var depth = 1;
      String? quote;
      var escaped = false;
      var pos = argsStart;
      while (pos < html.length && depth > 0) {
        final ch = html[pos];
        if (escaped) {
          escaped = false;
        } else if (quote != null) {
          if (ch == r'\') {
            escaped = true;
          } else if (ch == quote) {
            quote = null;
          }
        } else {
          if (ch == '"' || ch == "'") {
            quote = ch;
          } else if (ch == '(') {
            depth++;
          } else if (ch == ')') {
            depth--;
            if (depth == 0) break;
          }
        }
        pos++;
      }
      if (depth == 0) {
        found.add((
          rawArgs: html.substring(argsStart, pos),
          start: matchStart,
          end: pos + 1,
        ));
        cursor = pos + 1;
      } else {
        cursor = argsStart;
      }
    }
    return found;
  }

  static List<(int day, int node)> _extractEamsSlotPlacements(
    String segment, {
    required int units,
  }) {
    final result = <(int, int)>[];
    final exprPattern = RegExp(
      r'(?:index\s*=\s*|activities\[)(\d+)\s*\*\s*(?:unitCount|units|\d+)\s*\+\s*(\d+)\s*(?:;|\]|\))',
    );
    for (final m in exprPattern.allMatches(segment)) {
      final day = int.parse(m.group(1)!) + 1;
      final node = int.parse(m.group(2)!) + 1;
      if (day >= 1 && day <= 7 && node >= 1 && node <= units) {
        result.add((day, node));
      }
    }
    if (result.isNotEmpty) return result;

    final flatPattern = RegExp(
      r'(?:index\s*=\s*(\d+)\s*;|table0\.activities\[(\d+)\])',
    );
    for (final m in flatPattern.allMatches(segment)) {
      final flat = int.parse(m.group(1) ?? m.group(2)!);
      final day = flat ~/ units + 1;
      final node = flat % units + 1;
      if (day >= 1 && day <= 7 && node >= 1 && node <= units) {
        result.add((day, node));
      }
    }
    return result;
  }

  static int _compareTermDesc(String a, String b) {
    final aMatch = RegExp(r'^(\d{4})-(\d{4})-(\d+)$').firstMatch(a);
    final bMatch = RegExp(r'^(\d{4})-(\d{4})-(\d+)$').firstMatch(b);
    if (aMatch != null && bMatch != null) {
      for (var i = 1; i <= 3; i++) {
        final diff =
            int.parse(bMatch.group(i)!) - int.parse(aMatch.group(i)!);
        if (diff != 0) return diff;
      }
    }
    return b.compareTo(a);
  }
}
