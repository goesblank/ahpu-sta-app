import 'dart:convert';

import 'package:dio/dio.dart';

import '../../core/auth/portal_session.dart';
import '../../core/auth/service_auth_spec.dart';
import '../../core/config/campus_config.dart';
import 'timetable_api.dart';
import 'timetable_models.dart';
import 'timetable_multi_models.dart';
import 'timetable_schedule_event.dart';

/// 安工程教务系统底层厂商协议类型（可根据实测抓包切换，默认优先支持新正方并兼容金智 EMAP）。
enum AhpuJwxtVendor { zhengfang, wiseduEmap }

/// 课表远程数据源抽象：屏蔽教务厂商差异，向上游 Controller / Store / Android 小组件
/// 统一输出原生 [TimetableSnapshot] 与 [ExamFetchResult]。
abstract interface class TimetableRemoteSource {
  Future<List<JwxtTermOption>> fetchAvailableTerms();

  Future<TimetableSnapshot> fetchTermSnapshot(
    String termCode, {
    TimetableSettings? baseSettings,
    DateTime? now,
  });

  Future<ExamFetchResult> fetchExamsWithMeta(String termCode);
}

/// 安徽工程大学教务课表适配器（支持新正方 `jwglxt` 与金智 `jwapp` 双协议）。
class AhpuJwxtTimetableSource implements TimetableRemoteSource {
  const AhpuJwxtTimetableSource({
    this.vendor = AhpuJwxtVendor.zhengfang,
    this.zhengfangKbPath = '/jwglxt/kbcx/xskbcx_cxXsgrkb.html?gnmkdm=N2151',
    this.zhengfangIndexPath = '/jwglxt/kbcx/xskbcx_cxXskbcxIndex.html?gnmkdm=N2151',
  });

  final AhpuJwxtVendor vendor;
  final String zhengfangKbPath;
  final String zhengfangIndexPath;

  static const instance = AhpuJwxtTimetableSource();

  @override
  Future<List<JwxtTermOption>> fetchAvailableTerms() {
    if (vendor == AhpuJwxtVendor.wiseduEmap) {
      return TimetableApi.fetchAvailableTerms();
    }
    // 新正方按近 4 学年生成标准选项（可在抓包后改为解析页面 <select name="xnm">）。
    final now = DateTime.now();
    final baseYear = now.month >= 8 ? now.year : now.year - 1;
    return Future.value([
      for (var y = baseYear; y >= baseYear - 3; y--) ...[
        JwxtTermOption(termCode: '$y-${y + 1}-2', displayName: '$y-${y + 1} 第二学期'),
        JwxtTermOption(termCode: '$y-${y + 1}-1', displayName: '$y-${y + 1} 第一学期'),
      ],
    ]);
  }

  @override
  Future<TimetableSnapshot> fetchTermSnapshot(
    String termCode, {
    TimetableSettings? baseSettings,
    DateTime? now,
  }) async {
    if (vendor == AhpuJwxtVendor.wiseduEmap) {
      return TimetableApi.fetchTermSnapshot(
        termCode,
        baseSettings: baseSettings,
        now: now,
      );
    }

    final (xnm, xqm) = toZhengfangTermParams(termCode);
    final spec = AhpuJwxtSpec(
      moduleId: 'timetable',
      entryPath: zhengfangIndexPath,
      refererPath: zhengfangIndexPath,
    );
    final response = await PortalSession.instance.executor.execute(
      spec,
      () => RequestOptions(
        path: Uri.https(CampusHosts.jwxt, zhengfangKbPath).toString(),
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

  @override
  Future<ExamFetchResult> fetchExamsWithMeta(String termCode) {
    if (vendor == AhpuJwxtVendor.wiseduEmap) {
      return TimetableApi.fetchExamsWithMeta(termCode);
    }
    return Future.value(const ExamFetchResult(exams: [], details: {}));
  }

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
        final classId = '${map['jxb_id'] ?? map['jxbmc'] ?? ''}'.trim();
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

    final courses = <Course>[];
    for (final entry in meta.entries) {
      final map = entry.value;
      final name = '${map['kcmc'] ?? ''}'.trim();
      final code = '${map['kch_id'] ?? map['kch'] ?? ''}'.trim();
      final classId = '${map['jxb_id'] ?? map['jxbmc'] ?? ''}'.trim();
      final credit = double.tryParse('${map['xf'] ?? ''}'.trim());
      courses.add(
        Course(
          id: code.isNotEmpty ? 'ahpu:$code' : 'ahpu:${name.hashCode}',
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
        final start = int.parse(rangeMatch.group(1)!);
        final end = int.parse(rangeMatch.group(2)!);
        for (var w = start; w <= end; w++) {
          if (w < 1 || w > maxWeeks) continue;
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
}
