import 'package:ahpu_campus_app/mini_apps/academic/academic_api.dart';
import 'package:ahpu_campus_app/mini_apps/score/score_api.dart';
import 'package:ahpu_campus_app/mini_apps/student_info/student_info_api.dart';
import 'package:ahpu_campus_app/mini_apps/timetable/timetable_remote_source.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AhpuJwxtTimetableSource (树维 EAMS 协议)', () {
    test('extracts ids, semester.id, tagId, and examBatchOptions from HTML', () {
      const html = '''
      <form id="courseTableForm">
        <input type="hidden" name="ids" value="987654" />
        <input type="hidden" id="semesterCalendar_target" name="semester.id" value="62" />
        <input id="semesterBar123456Semester" type="text" />
        <select name="examBatch.id">
          <option value="">请选择...</option>
          <option value="101">2026-2027-1 期末集中考试</option>
          <option value="102">2026-2027-1 缓考补考</option>
        </select>
      </form>
      ''';
      final ctx = AhpuJwxtTimetableSource.parseEamsCoursePageContext(html);
      expect(ctx.ids, '987654');
      expect(ctx.currentSemesterId, '62');
      expect(ctx.tagId, 'semesterBar123456Semester');
      expect(ctx.examBatchOptions, hasLength(2));
      expect(ctx.examBatchOptions[0].id, '101');
      expect(ctx.examBatchOptions[0].name, '2026-2027-1 期末集中考试');
      expect(ctx.examBatchOptions[1].id, '102');
    });

    test('parses TaskActivity containing semicolons in course title or remark', () {
      const html = '''
      <script>
        var unitCount = 12;
        activity = new TaskActivity("1001","张老师","10001","工程制图;CAD(ME101.01)","201","3教102","01111000000000000000000000000000000000000000000000000",null,"备注;带工具","","","");
        index = 1*unitCount+2;
        table0.activities[index][table0.activities[index].length]=activity;
      </script>
      ''';
      final snapshot = AhpuJwxtTimetableSource.parseEamsCourseTableHtml(
        html,
        termCode: '2026-2027-1',
        maxWeeks: 8,
      );
      expect(snapshot.courses, hasLength(1));
      expect(snapshot.courses.single.name, '工程制图;CAD');
      expect(snapshot.courses.single.slots.single.day, 2);
      expect(snapshot.courses.single.slots.single.startNode, 3);
    });

    test('parses dataQuery semesterCalendar JS object literal sorted newest first', () {
      const raw = '''
      {
        yearDom: "<tr></tr>",
        semesters: {
          y0: [{id: 40, schoolYear: "2024-2025", name: "1"}, {id: 41, schoolYear: "2024-2025", name: "2"}],
          y1: [{id: 62, schoolYear: "2025-2026", name: "1"}]
        }
      }
      ''';
      final terms = AhpuJwxtTimetableSource.parseEamsSemesterCalendar(raw);
      expect(terms.map((t) => t.termCode), [
        '2025-2026-1',
        '2024-2025-2',
        '2024-2025-1',
      ]);
      expect(terms.first.id, '62');
      expect(terms.first.displayName, '2025-2026 第一学期');
    });

    test('shifts 1-based EAMS validWeeks bitmap into 0-based CourseSlot weeks', () {
      // 下标 0 为占位 0，下标 1..4 为第 1~4 周有课
      final bits = AhpuJwxtTimetableSource.normalizeEamsValidWeeks(
        '01111000000000000000000000000000000000000000000000000',
        maxWeeks: 8,
      );
      expect(bits, '11110000');
      expect(AhpuJwxtTimetableSource.formatWeeksBitstringLabel(bits), '1-4周');
    });

    test('parses EAMS TaskActivity course table and bottom credit table', () {
      const html = '''
      <script>
        var unitCount = 12;
        activity = new TaskActivity("1001","李老师","10001","高等数学(CS101.01)","201","5教201","01111111100000000000000000000000000000000000000000000",null,"","","","");
        index = 0*unitCount+0;
        table0.activities[index][table0.activities[index].length]=activity;
        index = 0*unitCount+1;
        table0.activities[index][table0.activities[index].length]=activity;
        activity = new TaskActivity("1002","王老师","10002","电路实验(EE202.01)","202","电气实验楼301","00101010100000000000000000000000000000000000000000000",null,"","","","");
        index = 2*unitCount+4;
        table0.activities[index][table0.activities[index].length]=activity;
        index = 2*unitCount+5;
        table0.activities[index][table0.activities[index].length]=activity;
      </script>
      <table class="gridtable">
        <thead>
          <tr><th>序号</th><th>课程代码</th><th>课程名称</th><th>学分</th><th>课程序号</th></tr>
        </thead>
        <tbody>
          <tr><td>1</td><td>MATH101</td><td>高等数学</td><td>4.5</td><td>CS101.01</td></tr>
          <tr><td>2</td><td>EE202</td><td>电路实验</td><td>1.5</td><td>EE202.01</td></tr>
        </tbody>
      </table>
      ''';

      final snapshot = AhpuJwxtTimetableSource.parseEamsCourseTableHtml(
        html,
        termCode: '2025-2026-1',
        maxWeeks: 10,
      );
      expect(snapshot.settings.nodesPerDay, 12);
      expect(snapshot.courses, hasLength(2));

      final mathCourse = snapshot.courses.firstWhere((c) => c.name == '高等数学');
      expect(mathCourse.code, 'MATH101');
      expect(mathCourse.classId, 'CS101.01');
      expect(mathCourse.credit, 4.5);
      expect(mathCourse.slots, hasLength(1));
      expect(mathCourse.slots.single.day, 1);
      expect(mathCourse.slots.single.startNode, 1);
      expect(mathCourse.slots.single.endNode, 2);
      expect(mathCourse.slots.single.weeks, '1111111100');
      expect(mathCourse.slots.single.weeksLabel, '1-8周');
      expect(mathCourse.slots.single.teacher, '李老师');
      expect(mathCourse.slots.single.location, '5教201');
      expect(mathCourse.slots.single.isLab, isFalse);

      final labCourse = snapshot.courses.firstWhere((c) => c.name == '电路实验');
      expect(labCourse.credit, 1.5);
      expect(labCourse.slots.single.day, 3);
      expect(labCourse.slots.single.startNode, 5);
      expect(labCourse.slots.single.endNode, 6);
      expect(labCourse.slots.single.isLab, isTrue);
      expect(labCourse.slots.single.weeks, '0101010100');
      expect(labCourse.slots.single.weeksLabel, '2-8周(双)');
    });

    test('parses EAMS exam schedule and unscheduled courses tables', () {
      const html = '''
      <table class="gridtable">
        <thead>
          <tr>
            <th>课程序号</th><th>课程名称</th><th>考试类型</th><th>考试日期</th>
            <th>考试时间</th><th>考试地点</th><th>座位号</th><th>考试情况</th>
            <th>备注</th><th>批次</th><th>时间已过</th>
          </tr>
        </thead>
        <tbody>
          <tr>
            <td>CS101.01</td><td>高等数学</td><td>期末考试</td><td>2026-12-20</td>
            <td>08:30-10:30</td><td>X101</td><td>12</td><td>正常</td>
            <td>闭卷</td><td>2026-2027-1期末考试</td><td>否</td>
          </tr>
        </tbody>
      </table>
      <table class="gridtable">
        <thead>
          <tr><th>课程序号</th><th>课程名称</th><th>课程类别</th><th>开课院系</th><th>学分</th></tr>
        </thead>
        <tbody>
          <tr><td>PE001.01</td><td>大学体育</td><td>公共必修课</td><td>体育学院</td><td>1</td></tr>
        </tbody>
      </table>
      ''';

      final parsed = AhpuJwxtTimetableSource.parseEamsExamTableHtml(html);
      expect(parsed.result.exams, hasLength(1));
      final exam = parsed.result.exams.single;
      expect(exam.title, '高等数学');
      expect(exam.date, DateTime(2026, 12, 20));
      expect(exam.start.format(), '08:30');
      expect(exam.end.format(), '10:30');
      expect(exam.location, 'X101');
      expect(exam.courseCode, 'CS101.01');
      final meta = parsed.result.details[exam.jwxtKey]!;
      expect(meta.roomName, 'X101');
      expect(meta.seatNumber, '12');
      expect(meta.examBatchName, '2026-2027-1期末考试');
      expect(meta.examStatus, '正常');

      expect(parsed.unscheduled, hasLength(1));
      expect(parsed.unscheduled.single.courseCode, 'PE001.01');
      expect(parsed.unscheduled.single.courseName, '大学体育');
      expect(parsed.unscheduled.single.status, '待排考');
    });

    test('parses combined date-time cell, exam status, and pending rows from examTable', () {
      const html = '''
      <table class="gridtable">
        <thead>
          <tr>
            <th>课程序号</th><th>课程名称</th><th>考试时间</th>
            <th>考场</th><th>考试座位号</th><th>考试情况</th><th>其它说明</th>
          </tr>
        </thead>
        <tbody>
          <tr>
            <td>EE301.01</td><td>数字电子技术</td><td>2026-12-22 14:00~16:00</td>
            <td>5教302</td><td>24</td><td>缓考</td><td>带直尺</td>
          </tr>
          <tr>
            <td>CS205.01</td><td>计算机组成原理</td><td>时间另行通知</td>
            <td></td><td></td><td>未排考</td><td></td>
          </tr>
        </tbody>
      </table>
      ''';
      final parsed = AhpuJwxtTimetableSource.parseEamsExamTableHtml(
        html,
        defaultBatchName: '(本)2026-2027-1学期 期末集中考试',
      );
      expect(parsed.result.exams, hasLength(1));
      final exam = parsed.result.exams.single;
      expect(exam.date, DateTime(2026, 12, 22));
      expect(exam.start.format(), '14:00');
      expect(exam.end.format(), '16:00');
      expect(exam.location, '5教302');
      final meta = parsed.result.details[exam.jwxtKey]!;
      expect(meta.examStatus, '缓考');
      expect(meta.examBatchName, '期末集中考试');
      expect(meta.seatNumber, '24');

      expect(parsed.unscheduled, hasLength(1));
      expect(parsed.unscheduled.single.courseCode, 'CS205.01');
      expect(parsed.unscheduled.single.courseName, '计算机组成原理');
      expect(parsed.unscheduled.single.status, '未排考');
    });
  });

  group('树维 EAMS 成绩 / 学籍 / 学业解析', () {
    test('parses EAMS historyCourseGrade 13-column table into ScoreReport', () {
      const html = '''
      <table class="gridtable">
        <thead>
          <tr><th>学年度</th><th>学期</th><th>门数</th><th>总学分</th><th>平均绩点</th></tr>
        </thead>
        <tbody>
          <tr><td>2025-2026</td><td>1</td><td>1</td><td>3</td><td>4.0</td></tr>
        </tbody>
      </table>
      <table class="gridtable">
        <thead>
          <tr>
            <th>学年学期</th><th>课程代码</th><th>课程序号</th><th>课程名称</th>
            <th>课程类别</th><th>学分</th><th>期中成绩</th><th>实验成绩</th>
            <th>平时成绩</th><th>期末成绩</th><th>总评成绩</th><th>最终</th><th>绩点</th>
          </tr>
        </thead>
        <tbody>
          <tr>
            <td>2025-2026 1</td><td>CS101</td><td>CS101.01</td><td>数据结构</td>
            <td>专业必修课</td><td>3</td><td>85</td><td></td>
            <td>92</td><td>90</td><td>90</td><td>90</td><td>4.0</td>
          </tr>
        </tbody>
      </table>
      ''';

      final report = ScoreApi.parseEamsHistoryGradesHtml(html);
      expect(report.records, hasLength(1));
      final rec = report.records.single;
      expect(rec.term, '2025-2026-1');
      expect(rec.courseCode, 'CS101');
      expect(rec.courseName, '数据结构');
      expect(rec.credit, '3');
      expect(rec.score, '90');
      expect(rec.gradePoint, '4.0');
      expect(rec.usualScore, '92');
      expect(rec.finalScore, '90');
    });

    test('ScoreApi.isEamsRateLimitedHtml 识别树维防抖提示页', () {
      expect(
        ScoreApi.isEamsRateLimitedHtml(
          '<div class="actionError"><span>请不要过快点击</span></div>',
        ),
        isTrue,
      );
      expect(
        ScoreApi.isEamsRateLimitedHtml(
          '<table><thead><tr><th>课程名称</th><th>学分</th></tr></thead></table>',
        ),
        isFalse,
      );
    });

    test('parses EAMS stdDetail infoTable into PortalUser', () {
      const html = '''
      <table id="studentInfoTb" class="infoTable">
        <tr><td class="title">学号：</td><td>202512340001</td><td class="title">姓名：</td><td>张三</td></tr>
        <tr><td class="title">学生类别：</td><td>本科生</td><td class="title">学历层次：</td><td>本科</td></tr>
        <tr><td class="title">院系：</td><td>计算机与信息学院</td><td class="title">专业：</td><td>软件工程</td></tr>
        <tr><td class="title">所属校区：</td><td>校本部</td><td class="title">所属班级：</td><td>软件251</td></tr>
      </table>
      ''';

      final user = StudentInfoApi.parseEamsStudentDetailHtml(html);
      expect(user.studentId, '202512340001');
      expect(user.name, '张三');
      expect(user.categoryName, '本科生/本科');
      expect(user.orgLine, '计算机与信息学院 · 软件工程 · 软件251');
    });

    test('parses EAMS myPlanCompl summary and completion table into AcademicSummary', () {
      const html = '''
      <table class="infoTable">
        <tr>
          <td class="title">学号:</td><td>202512340001</td>
          <td class="title">姓名:</td><td>张三</td>
          <td class="title">年级:</td><td>2025</td>
        </tr>
        <tr>
          <td class="title">专业/专业方向:</td><td>软件工程</td>
          <td class="title">要求学分/实修学分:</td><td>170 / 85</td>
          <td class="title">平均学分绩点（GPA）:</td><td>3.65</td>
        </tr>
      </table>
      <table class="formTable">
        <thead>
          <tr><th>序号</th><th>课程序号</th><th>课程名称</th><th>要求学分</th><th>实修学分</th><th>成绩</th><th>是否通过</th><th>备注</th></tr>
        </thead>
        <tbody>
          <tr><td>1</td><td>CS101</td><td>数据结构</td><td>4</td><td>4</td><td>90</td><td>是</td><td></td></tr>
          <tr><td>2</td><td>CS102</td><td>操作系统</td><td>2</td><td>2</td><td>84</td><td>是</td><td></td></tr>
          <tr><td>3</td><td>CS103</td><td>编译原理</td><td>3</td><td>0</td><td>--</td><td>是</td><td>在读</td></tr>
        </tbody>
      </table>
      ''';

      final summary = AcademicApi.parseEamsPlanCompletionHtml(html);
      expect(summary.studentId, '202512340001');
      expect(summary.requiredCredits, '170');
      expect(summary.earnedCredits, '85');
      expect(summary.gpa, '3.65');
      expect(summary.creditProgressRatio, closeTo(0.5, 1e-6));
      expect(summary.passRateText, '100%');
      expect(summary.averageScore, '87.00');
      expect(summary.weightedAverageScore, '88.00');
    });

    test('parses td-header myPlanCompl table and merges EAMS per-term GPA summary', () {
      const planHtml = '''
      <table class="infoTable">
        <tr>
          <td class="title">学号:</td><td>202512340001</td>
          <td class="title">要求学分/实修学分:</td><td>171&nbsp;/&nbsp;154</td>
          <td class="title">平均学分绩点（GPA）:</td><td>2.84</td>
        </tr>
      </table>
      <table class="formTable">
        <tr><td>序号</td><td>课程序号</td><td>课程名称</td><td>要求学分</td><td>实修学分</td><td>成绩</td><td>是否通过</td><td>备注</td></tr>
        <tr><td>1</td><td>16311100</td><td>线性代数</td><td>3</td><td>3</td><td>80</td><td>是</td><td></td></tr>
        <tr><td>2</td><td>16312022</td><td>体育</td><td>1</td><td>1</td><td>良好</td><td>是</td><td></td></tr>
      </table>
      ''';
      const gradeHtml = '''
      <table>
        <thead><tr><th>学年度</th><th>学期</th><th>门数</th><th>总学分</th><th>平均绩点</th></tr></thead>
        <tbody>
          <tr><td>2024-2025</td><td>2</td><td>2</td><td>5</td><td>3.04</td></tr>
          <tr><td>2026-2027</td><td>1</td><td>1</td><td>1</td><td>4</td></tr>
          <tr><td>2024-2025</td><td>1</td><td>1</td><td>3</td><td>3.22</td></tr>
          <tr><th>在校汇总</th><th>4</th><th>9</th><th>2.84</th></tr>
          <tr><th>统计时间:2026-12-14 22:12</th></tr>
        </tbody>
      </table>
      <table>
        <thead><tr><th>学年学期</th><th>课程代码</th><th>课程名称</th><th>学分</th><th>最终</th><th>绩点</th></tr></thead>
        <tbody>
          <tr><td>2026-2027 1</td><td>C1</td><td>课程甲</td><td>1</td><td>95</td><td>4.0</td></tr>
          <tr><td>2024-2025 2</td><td>C2</td><td>课程乙</td><td>3</td><td>80</td><td>3.0</td></tr>
          <tr><td>2024-2025 2</td><td>C3</td><td>课程丙</td><td>2</td><td>良好</td><td>3.5</td></tr>
          <tr><td>2024-2025 1</td><td>C4</td><td>课程丁</td><td>3</td><td>50</td><td>0</td></tr>
        </tbody>
      </table>
      ''';

      final plan = AcademicApi.parseEamsPlanCompletionHtml(planHtml);
      expect(plan.passRateText, '100%');
      expect(plan.averageScore, '82.50');
      expect(plan.weightedAverageScore, '81.25');

      final merged = AcademicApi.mergeGradeHistoryHtml(plan, gradeHtml);
      expect(merged.requiredCredits, '171');
      expect(merged.earnedCredits, '154');
      expect(merged.remainingCreditsText, '17');
      expect(merged.totalCourseCount, '4');
      expect(merged.gradedCredits, '9');
      expect(merged.passRateText, '75%');
      expect(merged.termGpas.map((e) => e.term), [
        '2026-2027-1',
        '2024-2025-2',
        '2024-2025-1',
      ]);
      expect(merged.termGpaFor('2026-2027-1')?.gpaText, '4.00');
      expect(merged.termGpaFor('2024-2025-2')?.gpaText, '3.04');
      expect(merged.termGpaFor('2024-2025-2')?.weightedAverageScore, '82.00');
      expect(merged.termGpaFor('2024-2025-2')?.passFailText, '2 / 0');
      expect(merged.termGpaFor('2024-2025-1')?.passFailText, '0 / 1');
    });
  });

  group('AhpuJwxtTimetableSource (正方兼容)', () {
    test('converts termCode to Zhengfang xnm and xqm parameters', () {
      expect(
        AhpuJwxtTimetableSource.toZhengfangTermParams('2025-2026-1'),
        ('2025', '3'),
      );
      expect(
        AhpuJwxtTimetableSource.toZhengfangTermParams('2025-2026-2'),
        ('2025', '12'),
      );
      expect(
        AhpuJwxtTimetableSource.toZhengfangTermParams('2025-2026-3'),
        ('2025', '16'),
      );
    });

    test('parses odd/even/multi-range week expressions into bitstrings', () {
      final odd = AhpuJwxtTimetableSource.parseZhengfangWeeksBitstring(
        '1-5周(单)',
        maxWeeks: 8,
      );
      expect(odd, '10101000');

      final multi = AhpuJwxtTimetableSource.parseZhengfangWeeksBitstring(
        '2-4周(双),7周',
        maxWeeks: 8,
      );
      expect(multi, '01010010');
    });

    test('parses Zhengfang kbList JSON into TimetableSnapshot', () {
      final snapshot = AhpuJwxtTimetableSource.parseZhengfangKbJson(
        {
          'kbList': [
            {
              'kcmc': '单片机原理及应用',
              'kch_id': 'EE301',
              'jxb_id': '2025-EE301-01',
              'xf': '3.5',
              'xqj': '2',
              'jcs': '3-4',
              'zcd': '1-16周',
              'xm': '张老师',
              'cdmc': '5教204',
            },
            {
              'kcmc': '单片机原理及应用',
              'kch_id': 'EE301',
              'jxb_id': '2025-EE301-01',
              'xf': '3.5',
              'xqj': '4',
              'jcs': '5-6',
              'zcd': '2-8周(双)',
              'xm': '张老师',
              'cdmc': '电气实验楼302',
            },
          ],
        },
        termCode: '2025-2026-2',
        maxWeeks: 16,
      );

      expect(snapshot.courses, hasLength(1));
      final course = snapshot.courses.first;
      expect(course.name, '单片机原理及应用');
      expect(course.credit, 3.5);
      expect(course.slots, hasLength(2));
      expect(course.slots[0].day, 2);
      expect(course.slots[0].startNode, 3);
      expect(course.slots[0].endNode, 4);
      expect(course.slots[0].isLab, isFalse);
      expect(course.slots[1].day, 4);
      expect(course.slots[1].isLab, isTrue);
      expect(course.slots[1].weeks, '0101010100000000');
    });

    test('clamps out-of-range Zhengfang week spans and stabilizes hash IDs', () {
      final clamped = AhpuJwxtTimetableSource.parseZhengfangWeeksBitstring(
        '1-20260000周',
        maxWeeks: 18,
      );
      expect(clamped, '1' * 18);

      const html = '''
      <script>
        var unitCount = 12;
        activity = new TaskActivity("1","王老师","","离散数学","","1教101","01000000000000000000",null,"","","","");
        index = 0*unitCount+0;
        table0.activities[index][table0.activities[index].length]=activity;
      </script>
      ''';
      final a = AhpuJwxtTimetableSource.parseEamsCourseTableHtml(
        html,
        termCode: '2026-2027-1',
        maxWeeks: 8,
      );
      final b = AhpuJwxtTimetableSource.parseEamsCourseTableHtml(
        html,
        termCode: '2026-2027-1',
        maxWeeks: 8,
      );
      expect(a.courses.single.id, b.courses.single.id);
      expect(a.courses.single.id, isNot('ahpu:${'离散数学'.hashCode}'));
    });
  });
}
