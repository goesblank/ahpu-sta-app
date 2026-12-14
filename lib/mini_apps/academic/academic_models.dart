import 'dart:math' as math;

/// 格式化绩点显示：空串返回 `--`；整数或 1 位小数补足至 2 位小数（如 `"4"` → `"4.00"`），
/// 已有 2 位及以上小数的字符串保持教务原样（如 `"2.84"`、`"3.880"`）。
String formatAcademicGpa(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return '--';
  final value = double.tryParse(text);
  if (value == null || !value.isFinite) return text;
  final dot = text.indexOf('.');
  if (dot < 0 || text.length - dot - 1 < 2) {
    return value.toStringAsFixed(2);
  }
  return text;
}

/// 格式化比例（`0~1`）为百分数文本（如 `"1"` → `"100%"`，`"0.875"` → `"87.5%"`）。
String formatAcademicPassRate(String raw) {
  final text = raw.trim();
  final ratio = double.tryParse(text);
  if (ratio == null) return text.isEmpty ? '--' : text;
  if (!ratio.isFinite) return '--';
  final pct = (ratio * 100).toStringAsFixed(1);
  return '${pct.replaceFirst(RegExp(r'\.0$'), '')}%';
}

/// 去除数字末尾多余的 `.0`（如 `17.0` → `"17"`，`17.50` → `"17.5"`）。
String formatAcademicDecimal(double value) {
  if (!value.isFinite) return '--';
  if (value == value.roundToDouble()) return value.toStringAsFixed(0);
  return value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
}

/// 按学年学期倒序比较（如 `2026-2027-1` 排在 `2025-2026-2` 前面）。
int compareAcademicTermsDesc(String a, String b) {
  final aParts = RegExp(r'^(\d{4})-(\d{4})-(\d+)$').firstMatch(a);
  final bParts = RegExp(r'^(\d{4})-(\d{4})-(\d+)$').firstMatch(b);
  if (aParts != null && bParts != null) {
    for (var i = 1; i <= 3; i++) {
      final diff = int.parse(bParts.group(i)!) - int.parse(aParts.group(i)!);
      if (diff != 0) return diff;
    }
  }
  return b.compareTo(a);
}

/// 单个学期的学业绩点与成绩统计（源自树维教务 `person!historyCourseGrade.action`）。
class AcademicTermGpa {
  const AcademicTermGpa({
    required this.term,
    required this.gpa,
    this.courseCount = 0,
    this.credits = '',
    this.averageScore = '',
    this.weightedAverageScore = '',
    this.passRate = '',
    this.passedCount = 0,
    this.failedCount = 0,
  });

  /// 规范化后的学年学期，如 `"2025-2026-2"`。
  final String term;

  /// 该学期官方平均绩点，如 `"2.57"`。
  final String gpa;

  /// 该学期计入统计的课程门数。
  final int courseCount;

  /// 该学期计入统计的总学分。
  final String credits;

  /// 该学期算术平均分。
  final String averageScore;

  /// 该学期学分加权平均分。
  final String weightedAverageScore;

  /// 该学期课程通过率（`0~1` 比例字符串）。
  final String passRate;

  /// 该学期通过门数。
  final int passedCount;

  /// 该学期未通过门数。
  final int failedCount;

  /// 规范展示用的绩点文本。
  String get gpaText => formatAcademicGpa(gpa);

  /// 规范展示用的通过率文本。
  String get passRateText => formatAcademicPassRate(passRate);

  /// 门数展示文本（如 `"15 门"`）。
  String get courseCountText => courseCount > 0 ? '$courseCount 门' : '--';

  /// 通过 / 未通过展示文本（如 `"15 / 0"`）。
  String get passFailText =>
      passedCount + failedCount > 0 ? '$passedCount / $failedCount' : '--';

  factory AcademicTermGpa.fromJson(Map<String, dynamic> json) {
    String s(String key) {
      final v = (json[key] ?? '').toString().trim();
      return v.toLowerCase() == 'null' ? '' : v;
    }

    int n(String key) {
      final v = json[key];
      if (v is int) return v;
      if (v is num) return v.toInt();
      return int.tryParse('${v ?? ''}'.trim()) ?? 0;
    }

    return AcademicTermGpa(
      term: s('term'),
      gpa: s('gpa'),
      courseCount: n('courseCount'),
      credits: s('credits'),
      averageScore: s('averageScore'),
      weightedAverageScore: s('weightedAverageScore'),
      passRate: s('passRate'),
      passedCount: n('passedCount'),
      failedCount: n('failedCount'),
    );
  }

  Map<String, dynamic> toJson() => {
    'term': term,
    'gpa': gpa,
    'courseCount': courseCount,
    'credits': credits,
    'averageScore': averageScore,
    'weightedAverageScore': weightedAverageScore,
    'passRate': passRate,
    'passedCount': passedCount,
    'failedCount': failedCount,
  };
}

/// 学业概览结果模型。
///
/// 兼容旧版信息门户字段（`XH`/`YXZXF`/`YHXF`/`GPA` 等）与安工程树维教务
/// 培养计划完成情况 + 分学期绩点汇总表。
class AcademicSummary {
  const AcademicSummary({
    required this.studentId,
    required this.requiredCredits,
    required this.earnedCredits,
    required this.averageGradePoint,
    required this.gpa,
    required this.averageScore,
    required this.weightedAverageScore,
    required this.classRank,
    required this.majorRank,
    required this.passRate,
    required this.creditProgress,
    required this.fetchedAt,
    this.termGpas = const [],
    this.totalCourseCount = '',
    this.gradedCredits = '',
    this.passedCount,
    this.failedCount,
  });

  /// 学号（XH）。
  final String studentId;

  /// 应修总学分（YXZXF）。
  final String requiredCredits;

  /// 已获学分（YHXF）。
  final String earnedCredits;

  /// 平均绩点（PJJD）。
  final String averageGradePoint;

  /// GPA。
  final String gpa;

  /// 平均分（PJF）。
  final String averageScore;

  /// 学分加权平均分（JQPJF）。
  final String weightedAverageScore;

  /// 班级排名（BJPM，安工程教务不提供）。
  final String classRank;

  /// 专业排名（ZYPM，安工程教务不提供）。
  final String majorRank;

  /// 课程通过率（KCTGL），0~1 的比例字符串，如 `"1"`。
  final String passRate;

  /// 学分进度（XFJD），如 `"32.9%"`。
  final String creditProgress;

  /// 这条数据是什么时候拉到的。
  final DateTime fetchedAt;

  /// 按学年学期倒序排列的各学期绩点与成绩统计。
  final List<AcademicTermGpa> termGpas;

  /// 计入统计的已修课程总门数（如 `"65"`）。
  final String totalCourseCount;

  /// 成绩单计入绩点的总学分（如 `"118"`）。
  final String gradedCredits;

  /// 全部课程通过门数。
  final int? passedCount;

  /// 全部课程未通过门数。
  final int? failedCount;

  factory AcademicSummary.fromJson(
    Map<String, dynamic> json, {
    required DateTime fetchedAt,
  }) {
    // 新生的字段可能是 JSON null 或字符串 "null"，统一归为空串，展示层显示 `--`。
    String s(String key) {
      final v = (json[key] ?? '').toString().trim();
      return v.toLowerCase() == 'null' ? '' : v;
    }

    int? optInt(String key) {
      final v = json[key];
      if (v == null) return null;
      if (v is int) return v;
      if (v is num) return v.toInt();
      return int.tryParse(v.toString().trim());
    }

    final rawTerms = json['termGpas'];
    final terms = <AcademicTermGpa>[
      if (rawTerms is List)
        for (final item in rawTerms)
          if (item is Map<String, dynamic>)
            AcademicTermGpa.fromJson(item)
          else if (item is Map)
            AcademicTermGpa.fromJson(Map<String, dynamic>.from(item)),
    ]..removeWhere((e) => e.term.isEmpty);
    terms.sort((a, b) => compareAcademicTermsDesc(a.term, b.term));

    return AcademicSummary(
      studentId: s('XH'),
      requiredCredits: s('YXZXF'),
      earnedCredits: s('YHXF'),
      averageGradePoint: s('PJJD'),
      gpa: s('GPA'),
      averageScore: s('PJF'),
      weightedAverageScore: s('JQPJF'),
      classRank: s('BJPM'),
      majorRank: s('ZYPM'),
      passRate: s('KCTGL'),
      creditProgress: s('XFJD'),
      fetchedAt: fetchedAt,
      termGpas: List.unmodifiable(terms),
      totalCourseCount: s('totalCourseCount'),
      gradedCredits: s('gradedCredits'),
      passedCount: optInt('passedCount'),
      failedCount: optInt('failedCount'),
    );
  }

  /// 落盘格式保留原有字段名，并追加分学期绩点汇总列表。
  Map<String, dynamic> toJson() => {
    'XH': studentId,
    'YXZXF': requiredCredits,
    'YHXF': earnedCredits,
    'PJJD': averageGradePoint,
    'GPA': gpa,
    'PJF': averageScore,
    'JQPJF': weightedAverageScore,
    'BJPM': classRank,
    'ZYPM': majorRank,
    'KCTGL': passRate,
    'XFJD': creditProgress,
    'fetchedAt': fetchedAt.toIso8601String(),
    if (termGpas.isNotEmpty)
      'termGpas': [for (final item in termGpas) item.toJson()],
    if (totalCourseCount.isNotEmpty) 'totalCourseCount': totalCourseCount,
    if (gradedCredits.isNotEmpty) 'gradedCredits': gradedCredits,
    if (passedCount != null) 'passedCount': passedCount,
    if (failedCount != null) 'failedCount': failedCount,
  };

  /// 展示用的总绩点（优先 `gpa`，缺失时回退 `averageGradePoint`）。
  String get effectiveGpaText =>
      formatAcademicGpa(gpa.isNotEmpty ? gpa : averageGradePoint);

  /// 展示用的已修总门数（如 `"65 门"`）。
  String get totalCourseCountText =>
      totalCourseCount.isNotEmpty ? '$totalCourseCount 门' : '--';

  /// 待修学分（`max(0, 应修 - 已获)`），任一学分缺失返回 `--`。
  String get remainingCreditsText {
    final earned = double.tryParse(earnedCredits);
    final required = double.tryParse(requiredCredits);
    if (earned == null || required == null || required <= 0) return '--';
    return formatAcademicDecimal(math.max(0, required - earned));
  }

  /// 按学期查找对应绩点统计，未找到返回 null。
  AcademicTermGpa? termGpaFor(String? term) {
    if (term == null || term.isEmpty) return null;
    for (final item in termGpas) {
      if (item.term == term) return item;
    }
    return null;
  }

  /// 「100%」：把 0~1 的比例转成百分数，最多一位小数。解析不了就原样返回。
  String get passRateText => formatAcademicPassRate(passRate);

  /// 学分进度条用的 0~1 比例，永远是有限值。
  ///
  /// 优先解析 XFJD：带 `%` 按百分数；不带 `%` 时 `>1` 视为百分数、`0~1`
  /// 视为比例。XFJD 解析不了再用「已获 / 应修」推算。都不行（如大一新生
  /// 字段全空或全为 `"0"`）返回 0，避免进度条拿到 null 变成无限转圈。
  double get creditProgressRatio =>
      _creditProgressFromApi ?? _creditProgressByCredits;

  /// 「32.9%」：学分进度的展示文本，与 [creditProgressRatio] 同源。
  ///
  /// 没有数据时不是 `--` 而是 `0%`：进度条此时就是 0，文本显示 `--`
  /// 会让人以为是解析失败。
  String get creditProgressText {
    final ratio = creditProgressRatio;
    final pct = (ratio * 100).toStringAsFixed(1);
    return '${pct.replaceFirst(RegExp(r'\.0$'), '')}%';
  }

  /// XFJD 解析出的比例；解析不了为 null。
  double? get _creditProgressFromApi {
    final fromText = _parseProgress(creditProgress);
    return fromText?.clamp(0.0, 1.0);
  }

  /// 用「已获 / 应修」推算的比例，应修缺失或为 0 时为 0。
  double get _creditProgressByCredits {
    final earned = double.tryParse(earnedCredits);
    final required = double.tryParse(requiredCredits);
    if (earned != null && required != null && required > 0) {
      final r = earned / required;
      if (r.isFinite) return r.clamp(0.0, 1.0);
    }
    return 0;
  }

  /// 「32.9%」/「32.9」→ 0.329，「0.5」→ 0.5；非数字或非有限值返回 null。
  static double? _parseProgress(String text) {
    var t = text.trim();
    final hasPercent = t.endsWith('%');
    if (hasPercent) t = t.substring(0, t.length - 1).trim();
    final n = double.tryParse(t);
    if (n == null || !n.isFinite) return null;
    return hasPercent || n > 1 ? n / 100 : n;
  }
}
