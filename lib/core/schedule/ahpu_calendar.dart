import '../config/campus_config.dart';

/// 安徽工程大学单节作息时间。
class AhpuBellPeriod {
  const AhpuBellPeriod({
    required this.node,
    required this.section,
    required this.start,
    required this.end,
  });

  /// 节次编号（1..12）。
  final int node;

  /// 时段名称（上午 / 下午 / 晚上）。
  final String section;

  /// 上课时间（HH:mm）。
  final String start;

  /// 下课时间（HH:mm）。
  final String end;

  /// 展示用时间区间（如 `08:00-08:45`）。
  String get range => '$start-$end';
}

/// 预备铃时刻。
class AhpuPrepBell {
  const AhpuPrepBell({required this.section, required this.time});

  final String section;
  final String time;
}

/// 校历重要日期标记（法定节假日、报到、放假等）。
class AhpuCalendarDayMark {
  const AhpuCalendarDayMark({
    required this.month,
    required this.day,
    required this.year,
    required this.label,
    this.isStatutoryHoliday = false,
  });

  final int year;
  final int month;
  final int day;
  final String label;

  /// 是否为法定节假日（中秋、国庆、元旦等）。
  final bool isStatutoryHoliday;

  DateTime get date => DateTime(year, month, day);
}

/// 学期重要事项安排条目。
class AhpuCalendarMilestone {
  const AhpuCalendarMilestone({
    required this.title,
    required this.detail,
    this.start,
    this.end,
  });

  final String title;
  final String detail;
  final DateTime? start;
  final DateTime? end;

  bool containsDate(DateTime date) {
    final s = start;
    if (s == null) return false;
    final d = DateTime(date.year, date.month, date.day);
    final e = end ?? s;
    return !d.isBefore(DateTime(s.year, s.month, s.day)) &&
        !d.isAfter(DateTime(e.year, e.month, e.day));
  }
}

/// 单个学期的校历定义（教务处制）。
class AhpuSemesterCalendar {
  const AhpuSemesterCalendar({
    required this.year,
    required this.term,
    required this.title,
    required this.prepWeekStart,
    required this.start,
    required this.end,
    required this.maxWeeks,
    required this.vacationStart,
    required this.vacationWeeks,
    required this.milestones,
    required this.dayMarks,
  });

  /// 学年起始年份，如 2026。
  final int year;

  /// 学期序号，如 `'1'`。
  final String term;

  /// 完整展示标题，如 `2026-2027学年第一学期`。
  final String title;

  /// 第 0 周（预备周）周一日期。
  final DateTime prepWeekStart;

  /// 第 1 周周一（正式上课日）。
  final DateTime start;

  /// 最后一周周日（第 [maxWeeks] 周末）。
  final DateTime end;

  /// 教学周总数。
  final int maxWeeks;

  /// 假期开始日期（如寒假 2027-01-16 开始）。
  final DateTime vacationStart;

  /// 校历末尾附带的假期周数（按周一至周日展示）。
  final int vacationWeeks;

  /// 重要事项安排。
  final List<AhpuCalendarMilestone> milestones;

  /// 特殊日期与法定节假日标记。
  final List<AhpuCalendarDayMark> dayMarks;

  /// 标准学期代码，如 `2026-2027-1`。
  String get termCode => '$year-${year + 1}-$term';

  /// 校历展示的最后一天（含寒暑假周）。
  DateTime get calendarEnd =>
      end.add(Duration(days: vacationWeeks * 7));

  static DateTime _dayOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  bool isBeforeStart(DateTime date) => _dayOnly(date).isBefore(_dayOnly(start));

  bool isInPrepWeek(DateTime date) {
    final d = _dayOnly(date);
    return !d.isBefore(_dayOnly(prepWeekStart)) && d.isBefore(_dayOnly(start));
  }

  bool isEnded(DateTime date) => _dayOnly(date).isAfter(_dayOnly(end));

  bool isInVacation(DateTime date) {
    final d = _dayOnly(date);
    return !d.isBefore(_dayOnly(vacationStart)) &&
        !d.isAfter(_dayOnly(calendarEnd));
  }

  /// 计算 [date] 相对第 1 周周一的教学周次（第 1 周为 1，预备周为 0）。
  int weekOf(DateTime date) {
    final diff = DateTime.utc(date.year, date.month, date.day)
        .difference(DateTime.utc(start.year, start.month, start.day))
        .inDays;
    return (diff / 7).floor() + 1;
  }

  /// 学期进度 0.0–1.0（按教学周计算）。
  double progressAt(DateTime date) {
    if (maxWeeks <= 0) return 0;
    if (isBeforeStart(date)) return 0;
    if (isEnded(date)) return 1;
    return (weekOf(date) / maxWeeks).clamp(0.0, 1.0);
  }

  /// 返回 [date] 的人类可读教学周/假期状态文案。
  String statusLabelAt(DateTime date) {
    if (isInPrepWeek(date)) return '预备周（第 0 周）';
    if (isBeforeStart(date)) return '未开学';
    if (isInVacation(date) || isEnded(date)) return '寒假中';
    return '第 ${weekOf(date)} 周';
  }

  /// 返回指定周次的 7 天（周一至周日）；`week == 0` 为预备周，`week > maxWeeks` 为假期周。
  List<DateTime> datesOfWeek(int week) {
    final monday = DateTime(start.year, start.month, start.day + (week - 1) * 7);
    return List.unmodifiable([
      for (var i = 0; i < 7; i++)
        DateTime(monday.year, monday.month, monday.day + i),
    ]);
  }

  /// 查找指定日期的特殊标记（节假日/报到日等）。
  AhpuCalendarDayMark? markOn(DateTime date) {
    for (final mark in dayMarks) {
      if (mark.year == date.year &&
          mark.month == date.month &&
          mark.day == date.day) {
        return mark;
      }
    }
    return null;
  }

  /// 查找覆盖指定日期的重要事项安排。
  List<AhpuCalendarMilestone> milestonesOn(DateTime date) => [
    for (final item in milestones)
      if (item.containsDate(date)) item,
  ];
}

/// 安徽工程大学官方校历与作息表单一事实来源。
///
/// 供 `calendar`、`timetable` 与 `student_info` 共同引用，
/// 满足 `mini_apps` 只能依赖 `core/` 的依赖方向约束。
abstract final class AhpuCalendar {
  /// 教务处官网校历栏目地址（公网直连可达）。
  static Uri get officialCalendarListUri =>
      Uri.https(CampusHosts.jwc, '/593/list.htm');

  /// 校训与大学精神。
  static const motto = '尚德敏学 · 唯实惟新';
  static const spirit = '雨耕勤作 · 赤铸精工';

  /// 官方预备铃时刻。
  static const List<AhpuPrepBell> prepBells = [
    AhpuPrepBell(section: '上午', time: '07:50'),
    AhpuPrepBell(section: '下午', time: '14:20'),
    AhpuPrepBell(section: '晚上', time: '18:50'),
  ];

  /// 安徽工程大学标准 12 节作息表（每节 45 分钟，教务处制）。
  static const List<AhpuBellPeriod> standardPeriods = [
    AhpuBellPeriod(node: 1, section: '上午', start: '08:00', end: '08:45'),
    AhpuBellPeriod(node: 2, section: '上午', start: '08:50', end: '09:35'),
    AhpuBellPeriod(node: 3, section: '上午', start: '09:55', end: '10:40'),
    AhpuBellPeriod(node: 4, section: '上午', start: '10:45', end: '11:30'),
    AhpuBellPeriod(node: 5, section: '上午', start: '11:35', end: '12:20'),
    AhpuBellPeriod(node: 6, section: '下午', start: '14:30', end: '15:15'),
    AhpuBellPeriod(node: 7, section: '下午', start: '15:20', end: '16:05'),
    AhpuBellPeriod(node: 8, section: '下午', start: '16:15', end: '17:00'),
    AhpuBellPeriod(node: 9, section: '下午', start: '17:05', end: '17:50'),
    AhpuBellPeriod(node: 10, section: '晚上', start: '19:00', end: '19:45'),
    AhpuBellPeriod(node: 11, section: '晚上', start: '19:50', end: '20:35'),
    AhpuBellPeriod(node: 12, section: '晚上', start: '20:40', end: '21:25'),
  ];

  /// 官方教学场所说明。
  static const List<String> campusVenueNotes = [
    '本部大一、大二年级主要在 5 教、6 教上课，大三及以上年级主要在 4 教上课；研究生主要在 2 教上课。国际工程师学院主要在学习中心上课。',
    '其他教学场所参照执行。',
  ];

  /// 2026-2027 学年第一学期官方校历。
  static final AhpuSemesterCalendar semester2026Fall = AhpuSemesterCalendar(
    year: 2026,
    term: '1',
    title: '2026-2027学年第一学期',
    prepWeekStart: DateTime(2026, 8, 24),
    start: DateTime(2026, 8, 31),
    end: DateTime(2027, 1, 17),
    maxWeeks: 20,
    vacationStart: DateTime(2027, 1, 16),
    vacationWeeks: 4,
    milestones: [
      AhpuCalendarMilestone(
        title: '报到注册',
        detail: '老生 2026 年 8 月 29 日报到注册（8 月 31 日上课），新生 9 月 12、13 日报到。',
        start: DateTime(2026, 8, 29),
        end: DateTime(2026, 9, 13),
      ),
      const AhpuCalendarMilestone(
        title: '法定节假日',
        detail: '2026 年 9 月 25 日中秋放假、10 月 1 日国庆放假，2027 年 1 月 1 日元旦放假。',
      ),
      AhpuCalendarMilestone(
        title: '期中教学检查',
        detail: '2026 年 10 月 26 日—11 月 8 日（第 9–10 周）。',
        start: DateTime(2026, 10, 26),
        end: DateTime(2026, 11, 8),
      ),
      AhpuCalendarMilestone(
        title: '考试及实践周',
        detail: '2027 年 1 月 4 日—1 月 15 日（第 19–20 周）。',
        start: DateTime(2027, 1, 4),
        end: DateTime(2027, 1, 15),
      ),
      AhpuCalendarMilestone(
        title: '寒假',
        detail: '2027 年 1 月 16 日开始（2 月 5 日除夕、2 月 6 日春节、2 月 20 日元宵节）。',
        start: DateTime(2027, 1, 16),
        end: DateTime(2027, 2, 14),
      ),
    ],
    dayMarks: const [
      AhpuCalendarDayMark(year: 2026, month: 8, day: 29, label: '老生报到'),
      AhpuCalendarDayMark(year: 2026, month: 8, day: 31, label: '开学上课'),
      AhpuCalendarDayMark(year: 2026, month: 9, day: 10, label: '教师节'),
      AhpuCalendarDayMark(year: 2026, month: 9, day: 12, label: '新生报到'),
      AhpuCalendarDayMark(year: 2026, month: 9, day: 13, label: '新生报到'),
      AhpuCalendarDayMark(
        year: 2026,
        month: 9,
        day: 25,
        label: '中秋节',
        isStatutoryHoliday: true,
      ),
      AhpuCalendarDayMark(
        year: 2026,
        month: 10,
        day: 1,
        label: '国庆节',
        isStatutoryHoliday: true,
      ),
      AhpuCalendarDayMark(
        year: 2027,
        month: 1,
        day: 1,
        label: '元旦',
        isStatutoryHoliday: true,
      ),
      AhpuCalendarDayMark(year: 2027, month: 1, day: 16, label: '寒假开始'),
      AhpuCalendarDayMark(year: 2027, month: 2, day: 5, label: '除夕'),
      AhpuCalendarDayMark(year: 2027, month: 2, day: 6, label: '春节'),
    ],
  );

  /// 所有已内置的学期校历（按时间倒序）。
  static final List<AhpuSemesterCalendar> semesters = List.unmodifiable([
    semester2026Fall,
  ]);

  /// 供课表模块使用的内置学期开学日（第 1 周周一）映射表。
  static const Map<String, String> builtinTermStartDates = {
    '2026-2027-1': '2026-08-31',
  };

  /// 按标准学期代码（如 `2026-2027-1`）查找内置校历。
  static AhpuSemesterCalendar? semesterForCode(String termCode) {
    final normalized = termCode.trim();
    for (final semester in semesters) {
      if (semester.termCode == normalized) return semester;
    }
    return null;
  }

  /// 按日期定位当前所属学期；若处于内置校历时间范围外，回退到最新内置学期。
  static AhpuSemesterCalendar semesterForDate(DateTime date) {
    final day = DateTime(date.year, date.month, date.day);
    for (final semester in semesters) {
      if (!day.isBefore(semester.prepWeekStart) &&
          !day.isAfter(semester.calendarEnd)) {
        return semester;
      }
    }
    return semesters.first;
  }
}
